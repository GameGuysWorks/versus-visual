#!/usr/bin/env python3
"""共同開発者に渡す zip を作る：コミットしたファイルの全部と runtime/（組んだ UZDoom とそのソースの差分、Freedoom、ROM）。

    py tools/pack.py [--dirty]      build/pack/versus-visual-<日付>-<版>.zip

解いて start.bat で動く（Python が要る）。GitHub から取った人は tools/runtime.py unpack でこの zip から runtime だけを取り出す。
"""
import os
import subprocess
import sys
import time
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import runtime  # noqa: E402


def git(*a):
    return subprocess.run(["git", "-C", ROOT, "-c", "core.quotepath=off", *a], capture_output=True, check=True).stdout.decode("utf-8")


def main():
    dirty = git("status", "--porcelain").strip()
    if dirty and "--dirty" not in sys.argv:
        sys.exit("コミットしていない直しがある（--dirty で構わず作る）：\n" + dirty)
    if runtime.missing() or not os.path.isfile(os.path.join(ROOT, "runtime", "source", "hooks.patch")):
        sys.exit("runtime/ が足りない：py tools/runtime.py collect")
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


if __name__ == "__main__":
    for s in (sys.stdout, sys.stderr):
        s.reconfigure(encoding="utf-8")
    main()
