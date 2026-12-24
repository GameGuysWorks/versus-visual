"""UZDoom を動かす：始める・止める・入れ替える、命令を送る（UDP）、様子を受ける（OSC）、記録を読む。"""
import os
import re
import socket
import struct
import subprocess
import threading
import time

import build as B

RT, OUT, ROOT = B.RT, B.OUT, B.ROOT
# 本体の trials/uzdoom/uzdoom.py の PRESETS["low"] と LOOKS["360"]（本番と同じ音の出し方と画の粗さ）
LOW = ("fc85_audio_out 2 fc85_buffer_ms 10 fc85_slice_us 2000 fc85_margin_ms 16 fc85_extra_ms 20 fc85_dev_fill_ms 10 "
       "fc85_thread_prio 2").split()
LOOK = ("language enu vid_scalemode 5 vid_scale_customwidth 640 vid_scale_customheight 360 vid_scale_custompixelaspect 1 "
        "gl_texture_filter 0 gl_lightmode 2 fc85_cam_doom 1 cl_capfps 1").split()
PLAIN = ("screenblocks 12 crosshair 0 show_messages 0 snd_musicvolume 0 vid_fullscreen 0 i_pauseinbackground 0 "
         "vid_activeinbackground 1 i_soundinbackground 1").split()


def sets(words):
    return [x for k, v in zip(words[::2], words[1::2]) for x in ("+set", k, v)]


def osc(data):
    """OSC のメッセージ 1 つ → (宛名, 値の列)。"""
    def text(p):
        e = data.index(b"\0", p)
        return data[p:e].decode("utf-8", "replace"), (e + 4) & ~3
    addr, p = text(0)
    tags, p = text(p)
    out = []
    for t in tags[1:]:
        if t == "s":
            v, p = text(p)
        else:
            v = struct.unpack(">f" if t == "f" else ">i", data[p:p + 4])[0]
            p += 4
        out.append(v)
    return addr, out


def tie(p):
    """このプログラムが（窓を閉じられて）急に終わっても、UZDoom が残らないように、Windows の job に入れる。"""
    import ctypes
    import ctypes.wintypes as WT
    k = ctypes.WinDLL("kernel32", use_last_error=True)
    k.CreateJobObjectW.restype = WT.HANDLE
    k.SetInformationJobObject.argtypes = [WT.HANDLE, ctypes.c_int, ctypes.c_void_p, WT.DWORD]
    k.AssignProcessToJobObject.argtypes = [WT.HANDLE, WT.HANDLE]
    job = k.CreateJobObjectW(None, None)
    info = (ctypes.c_uint64 * 18)()                       # JOBOBJECT_EXTENDED_LIMIT_INFORMATION（64 bit で 144 byte）
    ctypes.c_uint32.from_buffer(info, 16).value = 0x2000  # LimitFlags = KILL_ON_JOB_CLOSE
    if k.SetInformationJobObject(job, 9, info, ctypes.sizeof(info)):
        k.AssignProcessToJobObject(job, int(p._handle))
    return job                                            # 閉じると UZDoom も終わるので、持っておく


class Uz:
    def __init__(self, port=9095, volume=1.0, log=print):
        self.port, self.volume, self.say = port, volume, log
        self.p = None
        self.state, self.heard = {}, 0.0         # OSC の宛名 → 値
        self.rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.rx.bind(("127.0.0.1", port + 1))
        self.tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.closing = False
        threading.Thread(target=self._recv, daemon=True).start()
        threading.Thread(target=self._tail, daemon=True).start()

    # ---- 命令と様子
    def send(self, *cmds):
        for c in cmds:
            self.tx.sendto(c.encode("utf-8"), ("127.0.0.1", self.port))

    def do(self, steps):
        """台本の手順（& でつないでよい）。1 つずつ送る。"""
        for s in steps.split("&"):
            w = s.split()
            if len(w) > 1 and w[0].lower() == "scene":      # fc85do の scene は、場面の中の wait を飛ばす
                self.send("fc85scene " + w[1])
            elif w:
                self.send("fc85do " + s.strip())

    def _recv(self):
        while True:
            try:
                addr, v = osc(self.rx.recv(65536))
            except (OSError, ValueError, struct.error):
                continue
            if v:
                self.state[addr] = v[0]
                self.heard = time.monotonic()

    def get(self, k, default=None):
        return self.state.get("/fc85/" + k, default)

    def chapter(self):
        w = str(self.get("text/chapter", "")).split()
        return w[0] if w and self.get("chapters", 0) else None

    # ---- 動かす
    def alive(self):
        return self.p is not None and self.p.poll() is None

    def start(self, extra=(), standby=False, cues=B.CUES):
        os.makedirs(os.path.join(OUT, "shots"), exist_ok=True)
        os.makedirs(os.path.join(OUT, "states"), exist_ok=True)
        r = lambda *p: os.path.join(RT, *p)  # noqa: E731
        log = os.path.join(OUT, "log-visual.txt")
        try:
            os.remove(log)
        except OSError:
            pass
        self.state.clear()
        self.heard = 0.0
        a = [B.EXE, "-iwad", B.IWAD, "-file", B.PK3, "-config", os.path.join(OUT, "uzdoom.ini"), "-savedir", os.path.join(OUT, "save"),
             "-noautoload", "+map", "FC85VS", "-fc85seats", "2", "-fc85boot", r("fc85", "boot.bin"), "-fc85char", r("fc85", "char.bin"),
             "-fc85cart", r("fc85", "versus.bin")]
        a += sets(PLAIN) + sets(LOW) + sets(LOOK)
        # +set の値は、空白の所で切れる。解いた場所の道に空白があってもよいように、build/ からの相対の道で渡す
        rel = lambda p: os.path.relpath(p, OUT).replace(os.sep, "/")  # noqa: E731
        a += ["+set", "fc85_cues", rel(cues), "+set", "fc85_state_dir", "states", "+set", "fc85_media_dir", ".",
              "+set", "fc85_aux_cart", rel(r("fc85", "perform.bin")), "+set", "fc85_seq_file", rel(r("fc85", "mix.seq")), "+set", "fc85_duo", "1",
              "+set", "fc85_standby", "1" if standby else "0",
              "+set", "fc85_osc_port", str(self.port), "+set", "fc85_osc_out", f"127.0.0.1:{self.port + 1}",
              "+set", "fc85_volume", f"{self.volume:.3f}", "+set", "win_w", "1280", "+set", "win_h", "720",
              "+bind", "enter", "fc85do start", "+bind", "end", "fc85do finish", "+logfile", "visual", *extra]
        self.p = subprocess.Popen(a, cwd=OUT)
        self.job = tie(self.p)

    def ready(self, timeout=60):
        """舞台が様子を送ってくるまで待つ。"""
        t = time.monotonic()
        while time.monotonic() - t < timeout:
            if not self.alive():
                return False
            if self.heard and self.get("show") is not None:
                return True
            time.sleep(0.1)
        return False

    def playing(self, timeout=30):
        """2 台が鳴り始める（クロックが回る）まで待つ。"""
        t = time.monotonic()
        while time.monotonic() - t < timeout and self.alive():
            if (self.get("bpm") or 0) > 0:
                return True
            time.sleep(0.1)
        return False

    def stop(self):
        if not self.alive():
            return
        self.send("fc85quit")
        try:
            self.p.wait(6)
        except subprocess.TimeoutExpired:
            self.p.kill()
            self.p.wait(6)

    def photo(self, name=None):
        """写真を 1 枚撮り、できたファイルの道を返す（なければ None）。"""
        import shot
        p = os.path.join(OUT, "shots", (name or time.strftime("%Y%m%d-%H%M%S")) + ".png")
        return p if self.alive() and shot.photo(self.p.pid, p) else None

    def _tail(self):
        """記録の新しい行のうち、作る人に要るものを知らせる。"""
        path, pos, seen = os.path.join(OUT, "log-visual.txt"), 0, None
        while not self.closing:
            time.sleep(0.25)
            if self.p is None:                  # 前に動かしたときの記録を読まない
                continue
            if self.p is not seen:
                seen, pos = self.p, 0
            try:
                with open(path, "rb") as f:
                    f.seek(pos)
                    b = f.read()
            except OSError:
                continue
            cut = b.rfind(b"\n") + 1
            pos += cut
            for x in re.sub("\x1c(\\[[^\\]]*\\]|.)", "", b[:cut].decode("utf-8", "replace")).splitlines():
                if re.search(r"^(fc85:? 台本|fc85.*(ない|読めない|誤り|章 ))|^key -?\d|^fc85: 飛ぶカメラ|Script error|VM execution|error:", x) and "VK_" not in x:
                    self.say(x.strip())
