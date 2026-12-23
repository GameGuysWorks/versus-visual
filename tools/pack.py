#!/usr/bin/env python3
"""共同開発者に渡す zip を作る：コミットしたファイルの全部と runtime/（組んだ UZDoom とそのソースの差分、Freedoom、ROM）。

    py tools/pack.py [--dirty] [--release]      build/pack/versus-visual-<日付>-<版>.zip

解いて start.bat で動く（Python が要る）。git で取った人は tools/runtime.py fetch で、リリースの zip から runtime だけを取り出す。

--release は、作った zip を GitHub のリリースに上げる（gh。push 済みのコミットだけ。タグは zip と同じ名前、落とす名前は
いつも versus-visual.zip）。書けるアカウントのトークンを環境変数 GH_TOKEN で渡してもよい。上げるのは人に聞いてから。
"""
import os
import shutil
import subprocess
import sys
import time
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import runtime  # noqa: E402

NOTES = """fc85 2 台の上演の、画だけのプロジェクト。`versus-visual.zip` を解いて `start.bat` を開くと、UZDoom の窓とブラウザの VJ の卓が出る。

要るもの：Windows 10・11（64 bit）、Vulkan の動く GPU、Python 3.10 以上。

zip には、手を入れた UZDoom（GPLv3+。ソースの差分と組み方は zip の `runtime/source/`・`runtime/SOURCE.txt`、元のソースは
https://github.com/UZDoom/UZDoom/tree/5.0.3 ）、Freedoom、fc85 のエミュレータと ROM が入っている。許諾は `runtime/licenses/`。
下の Source code には組んだものが入っていない。
"""


def git(*a):
    return subprocess.run(["git", "-C", ROOT, "-c", "core.quotepath=off", *a], capture_output=True, check=True).stdout.decode("utf-8")


def release(out, name):
    """落とす道がいつも同じになるように、名前を versus-visual.zip にして上げる。"""
    head = git("rev-parse", "HEAD").strip()
    git("fetch", "origin")
    if not git("branch", "-r", "--contains", head).strip():
        sys.exit("今のコミットが origin にない。push してから --release")
    asset = os.path.join(os.path.dirname(out), "versus-visual.zip")
    shutil.copyfile(out, asset)
    repo = "/".join(runtime.URL.split("/")[3:5])
    try:
        subprocess.run(["gh", "release", "create", name, asset, "--repo", repo, "--target", head, "--title", name, "--notes", NOTES], check=True)
    finally:
        os.remove(asset)


def main():
    dirty = git("status", "--porcelain").strip()
    if dirty and "--dirty" not in sys.argv:
        sys.exit("コミットしていない直しがある（--dirty で構わず作る）：\n" + dirty)
    if runtime.missing() or not os.path.isfile(os.path.join(ROOT, "runtime", "source", "hooks.patch")):
        sys.exit("runtime/ が足りない：py tools/runtime.py collect")
    bad = runtime.leaks()
    if bad:
        sys.exit("この機械の道が残っている（py tools/runtime.py collect で消える）：" + "、".join(bad))
    name = f"versus-visual-{time.strftime('%Y%m%d')}-{git('rev-parse', '--short=7', 'HEAD').strip()}" + ("-dirty" if dirty else "")
    out = os.path.join(ROOT, "build", "pack", name + ".zip")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    fs = git("ls-files").splitlines()
    for d, _ds, ns in os.walk(os.path.join(ROOT, "runtime")):
        fs += [os.path.relpath(os.path.join(d, n), ROOT).replace(os.sep, "/") for n in sorted(ns)]
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for f in fs:
            z.write(os.path.join(ROOT, *f.split("/")), f"{name}/{f}")
    print(f"作った：build/pack/{name}.zip（{os.path.getsize(out) / 1e6:.1f} MB、{len(fs)} 個）")

    if "--release" in sys.argv:
        if dirty:
            sys.exit("--dirty の zip は上げない")
        release(out, name)


if __name__ == "__main__":
    for s in (sys.stdout, sys.stderr):
        s.reconfigure(encoding="utf-8")
    main()
