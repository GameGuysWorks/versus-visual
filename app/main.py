"""上演の舞台（UZDoom）の、画だけを直して見る。

    py app/main.py [--chapter c3]       組んで窓で動かし、ブラウザに操作盤を開く（start.bat と同じ）
    py app/main.py --mute               音を出さずに
    py app/main.py --shots c3 [--at 4,12,20]
                                        章の頭から数えた秒で写真を撮り、build/shots/ に並べて閉じる
    py app/main.py --film c3 [--seconds 20]
                                        章の頭から映像（音なし）を build/film/ に録って閉じる（ffmpeg が PATH に要る）
    py app/main.py --still vs_low,vs_top [--chapter c6]
                                        カメラのショットごとに写真を撮って閉じる
    py app/main.py --perf c6 [--seconds 20]
                                        1 枚を描くのにかかる時間を測って閉じる（直す前と後で比べる）

    上の 4 つに足せるもの：
      --bar 64                          章の途中の小節から（それより前の光・色・画・カメラは、そろえてから始める。崩れと場面は
                                        やり直さず、飛ばしたものを知らせる）。秒は、この小節の頭が聞こえた時から数える
      --tag 前                          写真の名前の頭に付ける（直す前と後を別の名前で残す）
      --vs 前                           その名前で撮ってある同じ写真を左に並べて、1 枚にする
      --do "scene 名前" --do "light hall 96 & comp on 1"
                                        始まってすぐに台本の手順を行う（章に入れる前の場面や手順を試す。--do だけなら --at の写真）

動かしている間は、保存すると自動で効く：台本（stage/mod/fc85cues-vs.txt）は読み直し、ほかのファイルは組み直して UZDoom を
入れ替え、同じ章の頭から続ける。ZScript などに誤りがあれば、入れ替えずに知らせる。
"""
import argparse
import os
import re
import sys
import threading
import time
import webbrowser

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build as B  # noqa: E402
import cues  # noqa: E402
import server  # noqa: E402
from uz import Uz, sets  # noqa: E402


def stamps():
    """直せるファイルの時刻。"""
    o = {}
    for top in (B.MOD, B.MAP, os.path.join(B.ROOT, "art")):
        for d, ds, fs in os.walk(top):
            ds[:] = [x for x in ds if x != "__pycache__"]
            for f in fs:
                p = os.path.join(d, f)
                try:
                    o[p] = os.stat(p).st_mtime_ns
                except OSError:
                    pass
    return o


class App:
    def __init__(self, port, volume):
        self.clients, self.lock, self.quit = set(), threading.Lock(), threading.Event()
        self.log, self.busy, self.errors = [], "", []
        self.uz = Uz(port, volume, self.say)
        self.defs = cues.load(B.CUES)
        self.work = threading.Lock()

    def say(self, s):
        print(s, flush=True)
        if re.match(r"fc85 台本 [1-9]\d* 行", s):
            self.errors = (self.errors + [s])[-12:]
        self.log.append([time.strftime("%H:%M:%S"), s])
        del self.log[:-200]
        with self.lock:
            cs = list(self.clients)
        for c in cs:
            c.text({"t": "log", "l": self.log[-1:]})

    def hello(self, c):
        c.text({"t": "def", **self.defs})
        c.text({"t": "log", "l": self.log[-60:]})

    def state(self):
        g = self.uz.get
        return {"t": "s", "run": self.uz.alive(), "busy": self.busy, "errors": self.errors, "vol": self.uz.volume,
                "show": int(g("show", 0) or 0), "chap": self.uz.chapter(), "bar": g("bar", 0), "left": g("left", 0), "armed": g("armed", 0),
                "bpm": g("bpm", 0), "beat": g("beat", 0), "next": g("text/next", ""), "vj": g("text/vj", ""), "bend": g("text/bend", ""),
                "scene": g("text/scene", "")}

    # ---- 押したもの
    def handle(self, m):
        t, u = m.get("t"), self.uz
        if t == "do":
            u.do(str(m["s"])[:1000])
        elif t == "cam":
            u.send("fc85cam " + str(m["n"]))
        elif t == "scene":
            u.send("fc85scene " + str(m["n"]))
        elif t == "jump":
            threading.Thread(target=self.jump, args=(str(m["c"]),), daemon=True).start()
        elif t == "vol":
            u.volume = min(1.0, max(0.0, float(m["v"])))
            u.send(f"fc85_volume {u.volume:.3f}")
        elif t == "cmd" and m["c"] in ("fc85fly", "fc85campos"):
            u.send(m["c"])
        elif t == "photo":
            threading.Thread(target=self.photo, daemon=True).start()
        elif t == "restart":
            threading.Thread(target=self.rebuild, daemon=True).start()

    def photo(self):
        p = self.uz.photo()
        self.say(f"写真：build/shots/{os.path.basename(p)}" if p else "写真を撮れなかった")
        if p:
            with self.lock:
                cs = list(self.clients)
            for c in cs:
                c.text({"t": "photo", "f": os.path.basename(p)})

    def jump(self, chapter):
        """章の頭へ。開演を待っているときや止めた後は、2 台を起こしてから。"""
        u = self.uz
        if (u.get("bpm") or 0) <= 0:
            u.send("fc85scene count2")
            u.do("fade in 0.5")
            u.playing()
            time.sleep(0.5)
        u.send(f"fc85flow vs2 {chapter}")

    # ---- 組んで入れ替える
    def rebuild(self, chapter=None, full_check=True):
        with self.work:
            chapter = chapter or self.uz.chapter()
            self.busy = "組んでいる"
            try:
                try:
                    B.build(B.NEXT)
                except (RuntimeError, OSError) as x:
                    self.errors = str(x).splitlines()[-6:]
                    return self.say("組めない：" + self.errors[-1])
                if full_check and self.uz.alive():
                    bad = B.check(B.NEXT)
                    if bad:
                        self.errors = bad
                        return self.say("UZDoom が読めないので、入れ替えない：" + bad[0])
                self.errors = []
                self.busy = "UZDoom を始めている"
                self.uz.stop()
                os.replace(B.NEXT, B.PK3)
                self.uz.start()
                if not self.uz.ready():
                    self.errors = B.errors(open(os.path.join(B.OUT, "log-visual.txt"), encoding="utf-8", errors="replace").read()) \
                        or ["UZDoom が始まらない（build/log-visual.txt）"]
                    return self.say("UZDoom が始まらない：" + self.errors[0])
                self.defs = cues.load(B.CUES)
                self.say("入れ替えた" + (f"（{chapter} の頭から）" if chapter else ""))
                self.uz.playing()
                if chapter:
                    time.sleep(0.5)
                    self.uz.send(f"fc85flow vs2 {chapter}")
            finally:
                self.busy = ""

    def reload(self):
        ch = self.uz.chapter()
        self.errors = []
        self.uz.send("fc85reload")
        try:
            self.defs = cues.load(B.CUES)
        except (OSError, IndexError, TypeError) as x:
            self.say(f"台本を読めない：{x}")
        with self.lock:
            cs = list(self.clients)
        for c in cs:
            c.text({"t": "def", **self.defs})
        if ch:
            time.sleep(0.3)
            self.uz.send(f"fc85flow vs2 {ch}")
        self.say("台本を読み直した" + (f"（{ch} の頭から）" if ch else ""))

    def watch(self):
        last = stamps()
        while not self.quit.wait(0.5):
            now = stamps()
            if now == last:
                continue
            time.sleep(0.2)                     # 続けて書いているのを待つ
            now = stamps()
            ch = {p for p in now.keys() | last.keys() if now.get(p) != last.get(p)}
            last = now
            names = "、".join(sorted(os.path.relpath(p, B.ROOT).replace(os.sep, "/") for p in ch)[:3])
            self.say(f"直された：{names}" + (f" ほか {len(ch) - 3}" if len(ch) > 3 else ""))
            if ch == {B.CUES} and self.uz.alive():
                self.reload()
            else:
                self.rebuild()


def sheet(files, out, cols=0):
    """写真を 1 枚に並べる（Pillow があれば）。提案メモにそのまま置ける大きさに。"""
    try:
        from PIL import Image
    except ImportError:
        return None
    im = [Image.open(f).convert("RGB") for f in files]
    w, h, n = 640, 360, cols or (2 if len(im) < 5 else 3)
    s = Image.new("RGB", (w * n, h * -(-len(im) // n)))
    for i, x in enumerate(im):
        s.paste(x.resize((w, h)), (i % n * w, i // n * h))
    s.save(out, quality=85)
    return out


def faults():
    """台本の誤り（ないショット、読めない手順など）を出す。写真だけを見ていると気づかないので。"""
    with open(os.path.join(B.OUT, "log-visual.txt"), encoding="utf-8", errors="replace") as f:
        for x in dict.fromkeys(re.findall(r"fc85 台本 \d+ 行.*", f.read())):
            print("台本の誤り：" + x)


def perf(u, name, seconds):
    """描けるだけ描かせて、1 枚の時間を測る。"""
    time.sleep(1)
    u.send("fc85stat reset")
    time.sleep(seconds)
    u.send("fc85stat")
    time.sleep(0.5)
    u.stop()
    with open(os.path.join(B.OUT, "log-visual.txt"), encoding="utf-8", errors="replace") as f:
        x = [dict(re.findall(r"(\w+)=([\d.]+)", s)) for s in f if s.startswith("fc85stat:")]
    if len(x) < 2 or "p99" not in x[-1]:
        sys.exit("測れなかった（build/log-visual.txt）")
    s = x[-1]
    print(f"{name}：1 枚に平均 {s['display_ms']} ms、遅い方の 1% で {s['p99']} ms（この PC。直す前と後で比べる）")


def photos(app, a):
    """写真を撮って閉じる。"""
    u = app.uz
    u.volume = 0
    ch = a.shots or a.film or a.perf or a.chapter
    B.build()
    mid = B.CUES
    if a.bar and ch:
        mid = os.path.join(B.OUT, "cues-midway.txt")
        lost = cues.midway(B.CUES, ch, a.bar, mid)
        if lost:
            print(f"飛ばした手順（{a.bar:g} 小節より前の、その時だけのもの）：" + "、".join(lost[-8:]))
    # 測るときは、35 コマ／秒の止めと画面の同期を外して、描けるだけ描かせる
    u.start(sets("cl_capfps 0 vid_vsync 0 vid_maxfps 0".split()) if a.perf else (), cues=mid)
    if not u.ready() or not u.playing():
        u.stop()
        sys.exit("UZDoom が始まらない：\n" + "\n".join(app.errors or ["build/log-visual.txt を見る"]))
    time.sleep(0.5)
    if ch:
        u.state.pop("/fc85/bar", None)
        u.send(f"fc85flow vs2 {ch}")
        t = time.monotonic()
        while (u.chapter() != ch or not u.get("bar")) and time.monotonic() - t < 12:    # 章の頭の小節が聞こえるまで
            time.sleep(0.01)
        if u.chapter() != ch:
            u.stop()
            sys.exit(f"章がない：{ch}")
    t0, got = time.monotonic(), []

    def shoot(n):
        """1 枚撮る。章の中なら、撮った時の小節（0 から数える）も。"""
        p = u.photo(f"{a.tag + '-' if a.tag else ''}{name}-{n}")
        got.append((n, p, f"（{a.bar + u.get('bar', 1) - 1:g} 小節目）" if ch else ""))
    for s in a.do:
        u.do(s)
    name = (ch or "free") + (f"-b{a.bar:g}" if a.bar else "")
    if a.perf:
        return perf(u, name, a.seconds)
    if a.film:
        import shot
        os.makedirs(os.path.join(B.OUT, "film"), exist_ok=True)
        ok = shot.film(u.p.pid, os.path.join(B.OUT, "film", name + ".mp4"), a.seconds)
        u.stop()
        faults()
        return print(f"build/film/{name}.mp4") if ok else sys.exit("録れなかった")
    if a.still:
        time.sleep(1)
        for n in a.still.split(","):
            u.send("fc85cam " + n)
            time.sleep(0.6)
            shoot(n)
    else:
        for s in sorted(float(x) for x in a.at.split(",")):
            time.sleep(max(0, t0 + s - time.monotonic()))
            shoot(f"{s:g}s")
    u.stop()
    faults()
    fs, head = [], a.tag + "-" if a.tag else ""
    for n, p, where in got:
        if p:
            print("build/shots/" + os.path.basename(p) + where)
            old = os.path.join(B.OUT, "shots", f"{a.vs}-{name}-{n}.png")
            if a.vs and not os.path.isfile(old):
                print(f"  前の写真がない：build/shots/{os.path.basename(old)}（--tag {a.vs} で撮る）")
            fs += [old, p] if a.vs and os.path.isfile(old) else [p]
    s = sheet(fs, os.path.join(B.OUT, "shots", f"{head}{name}-sheet.jpg"), 2 if a.vs else 0) if len(fs) > 1 else None
    if s:
        print("build/shots/" + os.path.basename(s))
    bad = sum(p is None for _n, p, _w in got)
    if bad:
        sys.exit(f"撮れなかった写真 {bad}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--chapter")
    ap.add_argument("--mute", action="store_true")
    ap.add_argument("--port", type=int, default=8795, help="操作盤のポート（既定 8795）")
    ap.add_argument("--uz-port", type=int, default=9095, help="UZDoom とやりとりする UDP のポート（この番号と次の番号）")
    ap.add_argument("--lan", action="store_true")
    ap.add_argument("--no-browser", action="store_true")
    ap.add_argument("--shots", metavar="章")
    ap.add_argument("--at", default="2,6,12,20")
    ap.add_argument("--film", metavar="章")
    ap.add_argument("--seconds", type=float, default=20)
    ap.add_argument("--still", metavar="ショット,…")
    ap.add_argument("--perf", metavar="章")
    ap.add_argument("--bar", type=float, default=0, metavar="小節")
    ap.add_argument("--do", action="append", default=[], metavar="手順")
    ap.add_argument("--tag", default="", metavar="名前")
    ap.add_argument("--vs", default="", metavar="名前")
    a = ap.parse_args()
    app = App(a.uz_port, 0.0 if a.mute else 1.0)
    if a.shots or a.still or a.film or a.perf or a.do:
        return photos(app, a)
    try:
        srv = server.serve(app, a.port, a.lan)
    except OSError as x:
        sys.exit(f"ポート {a.port} を開けない（もう 1 つ動いていないか。--port で変えられる）：{x}")
    threading.Thread(target=server.pump, args=(app,), daemon=True).start()
    url = f"http://127.0.0.1:{a.port}/"
    print(f"操作盤：{url}   止めるのは Ctrl+C", flush=True)
    if not a.no_browser:
        webbrowser.open(url)
    threading.Thread(target=app.watch, daemon=True).start()
    app.rebuild(a.chapter or "c1", full_check=False)
    try:
        while True:
            time.sleep(0.5)
    except KeyboardInterrupt:
        pass
    app.quit.set()
    app.uz.closing = True
    app.uz.stop()
    srv.shutdown()


if __name__ == "__main__":
    for st in (sys.stdout, sys.stderr):
        st.reconfigure(encoding="utf-8")
    try:
        main()
    except RuntimeError as x:
        sys.exit(str(x))
