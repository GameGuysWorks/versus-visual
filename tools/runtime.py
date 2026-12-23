#!/usr/bin/env python3
"""runtime/（動かすのに要る、組んだもの）をそろえる。

    py tools/runtime.py                 足りないものを言う
    py tools/runtime.py collect         隣のリポジトリ（ingame-emulation・fc85）から集める（元の作り手の機械で）
    py tools/runtime.py fetch           GitHub のリリースの zip を落として取り出す
    py tools/runtime.py unpack <zip>    手もとの zip から取り出す

runtime/ は git に入れない（組んだ UZDoom、Freedoom、ROM）。tools/pack.py の zip（GitHub のリリース）で渡す。
"""
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RT = os.path.join(ROOT, "runtime")
URL = "https://github.com/GameGuysWorks/versus-visual/releases/latest/download/versus-visual.zip"
NEAR = os.path.dirname(ROOT)
MAIN = os.environ.get("INGAME_DIR") or os.path.join(NEAR, "ingame-emulation")
FC85 = os.environ.get("FC85_DIR") or os.path.join(NEAR, "fc85")
UZ_TAG, UZ_URL = "5.0.3", "https://github.com/UZDoom/UZDoom"
DROP = (".pdb", ".ilk", ".exp", ".lib", ".ini", ".log")

# 置く名前 → (元, 何か)
FILES = {
    "uzdoom/uzdoom.exe": ("build/uzdoom-build/RelWithDebInfo/uzdoom.exe", "fc85 の橋渡しを足した UZDoom（GPLv3+。ソースは runtime/source/）"),
    "uzdoom/fc85emu.dll": ("build/uzdoom-build/RelWithDebInfo/fc85emu.dll", "fc85 のエミュレータ（MIT）"),
    "base.pk3": ("build/uzdoom-trial/fc85trial.pk3", "本体で組んだ舞台の pk3（ここで直せないもの：ほかのマップ、fc85 の盤の形、音）"),
    "freedoom/freedoom2.wad": ("build/freedoom/freedoom-0.13.0/freedoom2.wad", "Freedoom 0.13.0（BSD-3-Clause）"),
    "fc85/boot.bin": ("fc85:firmware/boot/build/boot.bin", "fc85 の Boot ROM（MIT）"),
    "fc85/char.bin": ("build/charrom/char.bin", "文字 ROM"),
    "fc85/versus.bin": ("carts/versus/build/rom.bin", "対戦のカートリッジ"),
    "fc85/perform.bin": ("carts/perform/build/rom.bin", "演奏のカートリッジ（決闘のあとの控えに舞台が読む）"),
    "fc85/mix.seq": ("carts/perform/build/mix.seq", "曲の表"),
    "licenses/UZDoom-LICENSE.txt": ("build/uzdoom/LICENSE", ""),
    "licenses/OpenAL-Soft-COPYING.txt": ("build/openal-soft/openal-soft-1.25.2-bin/COPYING", ""),
    "licenses/Freedoom-COPYING.txt": ("build/freedoom/freedoom-0.13.0/COPYING.txt", ""),
    "licenses/fc85-LICENSE.txt": ("fc85:LICENSE", ""),
}
# フォルダごと写すもの：置く先 → 元
TREES = {"uzdoom": "build/uzdoom-build/RelWithDebInfo", "licenses/uzdoom": "build/uzdoom/docs/licenses",
         "source/engine": "trials/uzdoom/engine"}
SOURCE = """runtime/ の中身の出どころ

作った日：{when}
ingame-emulation {main}、fc85 {fc85}（https://github.com/gameguys-jp/fc85 、MIT）

uzdoom/uzdoom.exe は、UZDoom {tag}（GPLv3+）に手を入れたもの。ソースは次の 2 つを合わせたもの：
  1. UZDoom のタグ {tag}：{url}/tree/{tag}
  2. このフォルダの source/：engine/ を UZDoom の木に重ね、hooks.patch を当てる（git apply hooks.patch）
組み方：Visual Studio 2022 で
  cargo build --release --locked -p fc85-capi --manifest-path <fc85>/emulator/Cargo.toml
  cmake -S <UZDoom の木> -B <組む所> -A x64 -DFC85_INCLUDE_DIR=<fc85>/emulator/crates/capi/include
        -DFC85_LIBRARY=<fc85 を組んだ所>/release/fc85emu.dll.lib -DFC85_RUNTIME=<fc85 を組んだ所>/release/fc85emu.dll
  cmake --build <組む所> --config RelWithDebInfo --parallel
この exe を人に渡すときは、source/ とこの文と licenses/ も一緒に渡す（GPL の条件）。

uzdoom/soft_oal.dll：OpenAL Soft 1.25.2（licenses/OpenAL-Soft-COPYING.txt）
freedoom/：Freedoom 0.13.0（licenses/Freedoom-COPYING.txt）
fc85/boot.bin・uzdoom/fc85emu.dll：fc85（licenses/fc85-LICENSE.txt）
"""


def src(p):
    return os.path.join(FC85, *p[5:].split("/")) if p.startswith("fc85:") else os.path.join(MAIN, *p.split("/"))


def missing():
    return [n for n in FILES if not n.startswith("licenses/") and not os.path.isfile(os.path.join(RT, n))]


def head(d):
    r = subprocess.run(["git", "-C", d, "rev-parse", "--short=7", "HEAD"], capture_output=True, encoding="utf-8")
    return r.stdout.strip() or "?"


def copy(a, b):
    os.makedirs(os.path.dirname(b), exist_ok=True)
    shutil.copyfile(a, b)
    if b.endswith((".exe", ".dll")):
        scrub(b)


def collect():
    for to, frm in TREES.items():
        base = src(frm)
        for d, _ds, fs in os.walk(base):
            for f in fs:
                if not f.lower().endswith(DROP):
                    p = os.path.join(d, f)
                    copy(p, os.path.join(RT, *to.split("/"), os.path.relpath(p, base)))
    copy(src("trials/uzdoom/hooks.patch"), os.path.join(RT, "source", "hooks.patch"))
    for n, (frm, what) in FILES.items():
        if os.path.isfile(src(frm)):
            copy(src(frm), os.path.join(RT, *n.split("/")))
        else:
            print(f"  元がない：{n}（{what}）")
    with open(os.path.join(RT, "SOURCE.txt"), "w", encoding="utf-8-sig", newline="\r\n") as f:
        f.write(SOURCE.format(when=time.strftime("%Y-%m-%d"), main=head(MAIN), fc85=head(FC85), tag=UZ_TAG, url=UZ_URL))


def unpack(path):
    with zipfile.ZipFile(path) as z:
        for i in z.infolist():
            parts = i.filename.split("/")
            if i.is_dir() or "runtime" not in parts:
                continue
            rel = parts[parts.index("runtime") + 1:]
            if not rel or any(p in ("", ".", "..") or ":" in p or "\\" in p for p in rel):
                continue
            to = os.path.join(RT, *rel)
            os.makedirs(os.path.dirname(to), exist_ok=True)
            with z.open(i) as r, open(to, "wb") as w:
                shutil.copyfileobj(r, w)


def _home():
    """組んだ exe・dll に埋め込まれる、この機械の道：(探す道, 消す部分の長さ)。利用者の名前と、作業の場所。"""
    home = os.path.expanduser("~")
    return [(home, len(os.path.basename(home))), (NEAR, len(NEAR) - 3)]


def scrub(path, look=False):
    """それを同じ長さの x で埋める（中の番地は変わらない）。見つけた数を返す。look なら数えるだけ。"""
    with open(path, "rb") as f:
        b = f.read()
    n = 0
    for p, tail in _home():
        for enc in ("utf-8", "utf-16-le"):
            for q in {p, p.replace("\\", "/")}:
                k, keep, x = q.encode(enc), len(q[:-tail].encode(enc)), "x".encode(enc)
                b, c = re.subn(re.escape(k), lambda m: m.group(0)[:keep] + x * ((len(k) - keep) // len(x)), b, flags=re.I)
                n += c
    if n and not look:
        with open(path, "wb") as f:
            f.write(b)
    return n


def leaks():
    """runtime/ の中で、この機械の道が残っているファイル。"""
    return [os.path.relpath(os.path.join(d, f), RT) for d, _ds, fs in os.walk(RT) for f in fs
            if scrub(os.path.join(d, f), look=True)]


def fetch():
    """GitHub のリリースのいちばん新しい zip を落として、runtime を取り出す。"""
    to = os.path.join(ROOT, "build", os.path.basename(URL))
    os.makedirs(os.path.dirname(to), exist_ok=True)
    print("落とす：" + URL)
    try:
        urllib.request.urlretrieve(URL, to)
    except urllib.error.URLError as e:
        sys.exit(f"落とせない（{e}）。zip を別にもらって py tools/runtime.py unpack <zip>")
    unpack(to)
    os.remove(to)


def main():
    a = sys.argv[1:]
    if a[:1] == ["collect"]:
        collect()
    elif a == ["fetch"]:
        fetch()
    elif a[:1] == ["unpack"] and len(a) == 2:
        unpack(a[1])
    elif a:
        sys.exit(__doc__)
    m = missing()
    for n in FILES:
        if not n.startswith("licenses/"):
            print(("  ない  " if n in m else "  ある  ") + n + "  " + FILES[n][1])
    if m:
        sys.exit("足りない：py tools/runtime.py fetch で落とす（README の「はじめに」）")


if __name__ == "__main__":
    for s in (sys.stdout, sys.stderr):
        s.reconfigure(encoding="utf-8")
    main()
