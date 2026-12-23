"""舞台の pk3 を組む：元の pk3（runtime/base.pk3）に、ここで直せるもの（stage/mod、マップ、音の球）を重ねる。

    py app/build.py          build/visual.pk3 に組む
    py app/build.py --check  組んで、UZDoom に ZScript と定義を読ませて誤りを見る（窓は出ない）
"""
import json
import os
import re
import struct
import subprocess
import sys
import time
import zipfile

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RT = os.path.join(ROOT, "runtime")
MOD = os.path.join(ROOT, "stage", "mod")
MAP = os.path.join(ROOT, "stage", "map")
OUT = os.path.join(ROOT, "build")
PK3 = os.path.join(OUT, "visual.pk3")
NEXT = os.path.join(OUT, "next.pk3")         # 動いている UZDoom が visual.pk3 をつかんでいる間に組むもの
CUES = os.path.join(MOD, "fc85cues-vs.txt")
IWAD = os.path.join(RT, "freedoom", "freedoom2.wad")
EXE = os.path.join(RT, "uzdoom", "uzdoom.exe")
# 操作盤が使う卓の命令（本体の pk3 には入らない。外から送れるのは fc85 で始まる命令だけなので、別の名前を付ける）
DEV_KEYCONF = '\n// 操作盤（app/）が使う\nalias fc85quit "quit"\n'


def wad(lumps):
    """PWAD を組む。lumps は (名前, バイト列) の列（本体の uzdoom.py の wad と同じ）。"""
    data, dirs = b"", []
    for name, body in lumps:
        dirs.append((12 + len(data), len(body), name))
        data += body
    return struct.pack("<4sii", b"PWAD", len(lumps), 12 + len(data)) + data + \
        b"".join(struct.pack("<ii8s", off, size, name.encode("ascii")) for off, size, name in dirs)


def generated():
    """マップと音の球。Python の誤りは、道と行をそのまま知らせる。別のプロセスで回すので、直した .py がすぐ効く。"""
    code = ("import sys, os, json, base64\n"
            "sys.dont_write_bytecode = True\n"
            "sys.path.insert(0, sys.argv[1])\n"
            "import versus_map\n"
            "o = {'map': versus_map.versus_map()}\n"
            "try:\n"
            "    import viz_models\n"
            "    o.update(viz_models.files(sys.argv[2]))\n"
            "except ImportError as x:\n"
            "    print('音の球は元のまま（numpy がない）：%s' % x, file=sys.stderr)\n"
            "sys.stdout.write(json.dumps({k: base64.b64encode(v if isinstance(v, bytes) else v.encode()).decode() for k, v in o.items()}))\n")
    r = subprocess.run([sys.executable, "-B", "-c", code, MAP, IWAD], capture_output=True, encoding="utf-8", errors="replace",
                       env={**os.environ, "PYTHONUTF8": "1"})
    if r.returncode:
        raise RuntimeError("マップを組めない：\n" + r.stderr.strip())
    import base64
    o = {k: base64.b64decode(v) for k, v in json.loads(r.stdout).items()}
    m = o.pop("map")
    return {"maps/FC85VS.wad": wad([("FC85VS", b""), ("TEXTMAP", m), ("ENDMAP", b"")]), **o}


def build(out=PK3):
    if not os.path.isfile(os.path.join(RT, "base.pk3")):
        raise RuntimeError("runtime/ がない：受け取った zip を py tools/runtime.py unpack <zip> で取り出す")
    new = {}
    for d, _ds, fs in os.walk(MOD):
        for f in sorted(fs):
            p = os.path.join(d, f)
            with open(p, "rb") as h:
                new[os.path.relpath(p, MOD).replace(os.sep, "/")] = h.read()
    new["KEYCONF"] = new.get("KEYCONF", b"") + DEV_KEYCONF.encode()
    new.update(generated())
    with open(os.path.join(ROOT, "origin.json"), encoding="utf-8") as f:
        was = {k[len("stage/mod/"):] for k in json.load(f)["files"] if k.startswith("stage/mod/")}
    os.makedirs(OUT, exist_ok=True)
    tmp = out + ".tmp"
    with zipfile.ZipFile(os.path.join(RT, "base.pk3")) as b, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=1) as z:
        for i in b.infolist():
            if i.filename not in new and i.filename not in was and not i.is_dir():   # was にあって new にないのは、消したもの
                z.writestr(i, b.read(i))
        for n, d in new.items():
            z.writestr(n, d)
    os.replace(tmp, out)
    return out


def check(pk3=PK3):
    """UZDoom に読ませて、誤りの行を返す（なければ空）。"""
    log = os.path.join(OUT, "log-check.txt")
    if os.path.exists(log):
        os.remove(log)
    p = subprocess.Popen([EXE, "-iwad", IWAD, "-file", pk3, "-config", os.path.join(OUT, "check.ini"), "-noautoload", "-norun",
                          "+logfile", "check"], cwd=OUT, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    t0, size, since = time.monotonic(), -1, time.monotonic()
    text = ""
    while p.poll() is None:                     # 誤りがあると窓を出して待つので、記録が止まったら閉じる
        time.sleep(0.1)
        try:
            with open(log, encoding="utf-8", errors="replace") as f:
                text = f.read()
        except OSError:
            pass
        now = time.monotonic()
        if len(text) != size:
            size, since = len(text), now
        if now - since > 1.5 and errors(text) or now - t0 > 40:
            p.kill()
            p.wait(5)
            return errors(text) or ["UZDoom が終わらない（build/log-check.txt）"]
    try:
        with open(log, encoding="utf-8", errors="replace") as f:
            return errors(f.read())
    except OSError:
        return ["UZDoom の記録がない（Visual C++ の再頒布可能パッケージが要る）"]


def errors(text):
    """記録から、直す人に見せる行。"""
    text = re.sub("\x1c(\\[[^\\]]*\\]|.)", "", text)
    out, keep = [], 0
    for x in text.splitlines():
        if re.search(r"Script error|Execution could not continue|errors? while parsing|error:|GLDEFS|Unknown texture", x):
            keep = 3
        if keep > 0 and x.strip():
            out.append(x.strip())
            keep -= 1
    return out[:20]


if __name__ == "__main__":
    for s in (sys.stdout, sys.stderr):
        s.reconfigure(encoding="utf-8")
    try:
        build()
    except RuntimeError as x:
        sys.exit(str(x))
    print("組んだ：build/visual.pk3")
    if "--check" in sys.argv:
        bad = check()
        print("\n".join(bad) or "UZDoom が読めた（誤りなし）")
        sys.exit(bool(bad))
