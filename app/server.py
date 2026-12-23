"""操作盤（web/）の口：HTTP で画面のファイルを渡し、WebSocket で押したものを受け、UZDoom の様子を送る。

WebSocket の扱いは versus-sound の app/server.py と同じ（外の部品を使わない）。この機械のブラウザからだけ開ける。--lan で LAN からも。
"""
import base64
import collections
import hashlib
import json
import mimetypes
import os
import socket
import struct
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlsplit

import build as B

WEB = os.path.join(B.ROOT, "web")
SHOTS = os.path.join(B.OUT, "shots")
GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


class Client:
    def __init__(self, sock):
        self.sock, self.cv = sock, threading.Condition()
        self.q, self.slot, self.open = collections.deque(), {}, True
        threading.Thread(target=self._send, daemon=True).start()

    def text(self, obj, key=None):
        """key を付けたものは、送り切れていなければ新しいもので置き換える。"""
        b = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode()
        with self.cv:
            if key:
                self.slot[key] = b
            elif len(self.q) < 500:
                self.q.append(b)
            self.cv.notify()

    def _frame(self, op, d):
        n = len(d)
        h = bytes([0x80 | op, n]) if n < 126 else bytes([0x80 | op, 126]) + struct.pack(">H", n) if n < 65536 \
            else bytes([0x80 | op, 127]) + struct.pack(">Q", n)
        self.sock.sendall(h + d)

    def _send(self):
        try:
            while self.open:
                with self.cv:
                    while self.open and not self.q and not self.slot:
                        self.cv.wait(1)
                    out = list(self.q) + list(self.slot.values())
                    self.q.clear()
                    self.slot = {}
                for d in out:
                    self._frame(1, d)
        except OSError:
            pass
        self.close()

    def close(self):
        self.open = False
        try:
            self.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    def _recv(self, n):
        b = b""
        while len(b) < n:
            c = self.sock.recv(n - len(b))
            if not c:
                raise OSError("closed")
            b += c
        return b

    def read(self):
        msg = b""
        while True:
            a, b = self._recv(2)
            n = b & 127
            if n >= 126:
                n = struct.unpack(">H" if n == 126 else ">Q", self._recv(2 if n == 126 else 8))[0]
            if n > 1 << 20 or not b & 128:
                raise OSError("bad frame")
            key = self._recv(4)
            d = bytes(x ^ key[i & 3] for i, x in enumerate(self._recv(n)))
            op = a & 15
            if op == 8:
                return None
            if op in (9, 10):
                continue
            msg += d
            if a & 0x80:
                return msg.decode("utf-8", "replace")


def make_handler(app, lan):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):
            pass

        def _ok_host(self):
            """ほかのサイトのページから操られないように、Host と Origin を見る。"""
            host = self.headers.get("Host", "")
            name = host.rsplit(":", 1)[0].strip("[]")
            if name not in ("127.0.0.1", "localhost", "::1") and not (lan and name.replace(".", "").isdigit()):
                return False
            org = self.headers.get("Origin")
            return org is None or urlsplit(org).netloc == host

        def do_GET(self):
            if not self._ok_host():
                return self.send_error(403)
            path = unquote(urlsplit(self.path).path)
            if path == "/ws":
                return self._ws()
            base, rel = (SHOTS, path[7:]) if path.startswith("/shots/") else (WEB, path.lstrip("/") or "index.html")
            full = os.path.realpath(os.path.join(base, rel))
            if not full.startswith(os.path.realpath(base) + os.sep) or not os.path.isfile(full):
                return self.send_error(404)
            with open(full, "rb") as f:
                b = f.read()
            ty = "text/javascript" if full.endswith(".js") else mimetypes.guess_type(full)[0] or "application/octet-stream"
            self.send_response(200)
            self.send_header("Content-Type", ty + ("; charset=utf-8" if ty.startswith("text/") else ""))
            self.send_header("Content-Length", str(len(b)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(b)

        def _ws(self):
            key = self.headers.get("Sec-WebSocket-Key")
            if not key:
                return self.send_error(400)
            self.send_response(101)
            self.send_header("Upgrade", "websocket")
            self.send_header("Connection", "Upgrade")
            self.send_header("Sec-WebSocket-Accept", base64.b64encode(hashlib.sha1((key + GUID).encode()).digest()).decode())
            self.end_headers()
            self.wfile.flush()
            self.connection.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            c = Client(self.connection)
            app.hello(c)
            with app.lock:
                app.clients.add(c)
            try:
                while (msg := c.read()) is not None:
                    try:
                        app.handle(json.loads(msg))
                    except (ValueError, KeyError, TypeError, OSError) as x:
                        app.say(f"画面の便りが読めない：{type(x).__name__}: {x}")
            except OSError:
                pass
            finally:
                with app.lock:
                    app.clients.discard(c)
                c.close()
                self.close_connection = True

    return H


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        pass


def serve(app, port, lan=False):
    srv = Server(("0.0.0.0" if lan else "127.0.0.1", port), make_handler(app, lan))
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def pump(app):
    """様子を 10 回／秒で送る。"""
    while not app.quit.is_set():
        time.sleep(0.1)
        o = app.state()
        with app.lock:
            cs = list(app.clients)
        for c in cs:
            c.text(o, "s")
