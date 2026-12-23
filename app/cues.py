"""台本（stage/mod/fc85cues-vs.txt）から、操作盤に並べるもの（ショット・カメラの組・線・つまみ・章・場面）を拾う。

台本の正しい読み手は UZDoom の中の zscript/fc85_cues.zs。ここは名前を拾うだけで、誤りは UZDoom の知らせを見る。
"""
import re


def num(s, default=0.0):
    try:
        return float(s)
    except ValueError:
        return default


def load(path):
    o = {"shots": [], "banks": {}, "wires": [], "dials": [], "vj": [], "chapters": [], "scenes": [], "views": [], "looks": []}
    names, flow = {}, None
    note = ""
    with open(path, encoding="utf-8") as f:
        for ln in f:
            s = ln.strip()
            if s.startswith("#"):
                note = s.lstrip("# ")
                continue
            w = s.split()
            if not w:
                note = ""
                continue
            if w[0] == "duo":
                w = w[1:]
            elif w[0] == "trio":
                continue
            v = w[0].lower()
            if v == "shot" and len(w) > 1:
                o["shots"].append({"n": w[1], "note": note})
            elif v == "bank" and len(w) > 3 and flow is None:
                o["banks"][w[1]] = w[2:]
            elif v == "wire" and len(w) > 3 and w[2] == "pic":
                o["wires"].append({"n": w[1], "c": " ".join(w[3:])})
            elif v == "dial" and len(w) > 3 and w[2] in ("pic", "num"):
                o["dials"].append({"n": w[1], "c": " ".join(w[3:]), "k": w[2],
                                   "z": [num(x) for x in w[3:] if x != "log"] if w[2] == "num" else []})
            elif v == "ledname" and len(w) > 3 and w[1] == "vj":
                names[w[2]] = " ".join(w[3:])
            elif v == "vj" and len(w) > 5 and w[1] == "cc" and w[3] not in ("dial", "pick", "do"):
                o["vj"].append({"cc": w[2], "n": w[3], "lo": num(w[4]), "hi": num(w[5]), "log": w[-1] == "log"})
            elif v == "scene" and len(w) > 1 and flow is None and not ln[0].isspace():
                o["scenes"].append({"n": w[1], "title": " ".join(w[2:])})
            elif v == "flow" and len(w) > 1 and not ln[0].isspace():
                flow = w[1]
            elif v == "end" and not ln[0].isspace():
                flow = None
            elif v == "chapter" and flow == "vs2" and len(w) > 2:
                o["chapters"].append({"n": w[1], "bars": num(w[2]), "title": " ".join(x for x in w[3:] if x != "auto"), "bank": ""})
            if v in ("bar", "every") and flow == "vs2" and " bank " in s and o["chapters"] and not o["chapters"][-1]["bank"]:
                o["chapters"][-1]["bank"] = re.search(r" bank (\S+)", s)[1]
            for m in re.finditer(r"\blook=(\w+)", s):
                if m[1] not in o["looks"]:
                    o["looks"].append(m[1])
    for x in o["vj"]:
        x["label"] = names.get(x["cc"], x["n"])
    for x in ("rust", "doom", "fire", "nukage", "flesh", "tech", "chrome", "flat"):
        if x not in o["looks"]:
            o["looks"].append(x)
    o["views"] = "desk bars ring stripe scope grid type wire echo zoom road duel rally dive drive clash range tape".split()
    return o


if __name__ == "__main__":
    import json
    import sys
    sys.stdout.reconfigure(encoding="utf-8")
    d = load(sys.argv[1])
    print({k: len(v) for k, v in d.items()})
    print(json.dumps(d["chapters"], ensure_ascii=False))
