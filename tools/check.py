"""渡す前の確かめ：構文、JSON、UZDoom が ZScript と定義を読めるか、舞台が動いて台本に誤りがないか。

    py tools/check.py            全部（約 20 秒。UZDoom の窓が一度出る。音は出ない）
    py tools/check.py --quick    UZDoom を動かさない（1 秒）
    py tools/check.py --uz-port 9295    ほかに同じものが動いているとき（main.py と同じ）
"""
import ast
import json
import os
import re
import subprocess
import sys

sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "app"))
SKIP = {"build", "runtime", ".git", "__pycache__"}
TEXT = (".py", ".json", ".txt", ".md", ".js", ".zs", ".fp", ".bat")


def main():
    bad = []
    for d, ds, fs in os.walk(ROOT):
        ds[:] = [x for x in ds if x not in SKIP]
        for f in fs:
            if not f.endswith(TEXT):
                continue
            p = os.path.join(d, f)
            rel = os.path.relpath(p, ROOT).replace(os.sep, "/")
            try:
                with open(p, encoding="utf-8") as h:
                    t = h.read()
                if f.endswith(".py"):
                    ast.parse(t)
                elif f.endswith(".json"):
                    json.loads(t)
            except (SyntaxError, ValueError) as x:
                bad.append(f"{rel}：{x}")
                continue
            if re.search(r"(?i)\b[a-z]:[\\/]+(users|work|home)[\\/]", t):
                bad.append(f"{rel}：この機械だけの道が書いてある")
    if "--quick" not in sys.argv:
        import build as B
        try:
            B.build()
            e = B.check()
            print("UZDoom の読み込み：" + ("誤りなし" if not e else "誤り"))
            bad += e
        except RuntimeError as x:
            bad.append(str(x))
        if not bad:
            r = subprocess.run([sys.executable, "-B", os.path.join(ROOT, "app", "main.py"), "--shots", "c1", "--at", "1",
                                *(sys.argv[sys.argv.index("--uz-port"):][:2] if "--uz-port" in sys.argv else [])],
                               capture_output=True, encoding="utf-8", errors="replace", env={**os.environ, "PYTHONUTF8": "1"})
            with open(os.path.join(B.OUT, "log-visual.txt"), encoding="utf-8", errors="replace") as h:
                log = h.read()
            m = re.search(r"台本を読んだ（.*誤り (\d+)）", log)
            print(m[0] if m else "台本を読んでいない")
            if r.returncode or not m:
                bad.append("舞台が動かない：\n" + (r.stderr or r.stdout).strip())
            elif m[1] != "0":
                bad += [x.strip() for x in log.splitlines() if re.match(r"fc85 台本 \d+ 行", x)][:20] or [f"台本の誤り {m[1]}（build/log-visual.txt）"]
    for x in bad:
        print("  " + x)
    print("問題なし" if not bad else f"直す所 {len(bad)}")
    return 1 if bad else 0


if __name__ == "__main__":
    for s in (sys.stdout, sys.stderr):
        s.reconfigure(encoding="utf-8")
    sys.exit(main())
