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
            elif w[0] in ("trio", "board"):      # board：FPGA の板で動かすときだけの行（本体の側）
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


# その時だけのもの（途中から始めるときは、前の分をやらない）
ONCE = {"white", "black", "blackout", "lane", "choose", "vchoose", "turn", "hit", "say", "atbar", "glitch", "fix", "scene"}


def midway(path, chapter, bar, out):
    """章を途中の小節から始める台本を out に書く。それより前の手順は、残るもの（光、色、画、カメラなど）だけを章の頭に集める。
    集めなかった手順（その時だけのもの、崩れ、章の頭でない場面）を返す。"""
    with open(path, encoding="utf-8") as f:
        lines = f.read().splitlines()
    head, rest, o, lost, flow, inside, found = [], [], [], [], None, False, False

    def flush():
        o.extend(x for _b, x in sorted(head, key=lambda y: y[0]))
        o.extend(rest)
        head.clear()
        rest.clear()
    for ln in lines:
        w = ln.split("#")[0].split()
        form = w.pop(0) + " " if w and w[0] in ("duo", "trio", "board") else ""
        v = w[0].lower() if w else ""
        top = bool(ln) and not ln[0].isspace()
        if v == "flow" and top:
            flow = w[1]
        if v == "chapter" or v == "end" and top:
            flush()
            inside = v == "chapter" and flow == "vs2" and w[1] == chapter
            found |= inside
            if inside:
                w[2] = f"{max(num(w[2]) - bar, 1):g}"
                ln = "  " + " ".join(w)
        if inside and v == "bar" and len(w) > 2:
            b, s = num(w[1]), " ".join(w[2:])
            if w[2].lower() == "clock" and len(w) > 4 and b + num(w[4]) <= bar:
                s = " ".join(w[2:4])                      # 小節をかけて動かすテンポは、動き終わった形で
            if b >= bar:
                rest.append(f"    {form}bar {b - bar:g} {s}")
            elif w[2].lower() in ONCE and not (b == 0 and w[2].lower() == "scene"):
                if form != "trio ":
                    lost.append(f"{b:g} 小節 {s}")
            else:
                head.append((b, f"    {form}bar 0 " + re.sub(r" t=[\d.]+", "", s)))
        elif inside and v == "every" and len(w) > 2:
            step, k, a, z = num(w[1]), 2, 0.0, None
            while k < len(w) and re.match(r"(from|until)=", w[k]):
                x = num(w[k].split("=")[1])
                a, z = (x, z) if w[k][0] == "f" else (a, x)
                k += 1
            while a < bar:
                a += step
            if z is None or z > a:
                rest.append(f"    {form}every {step:g} from={a - bar:g}" + ("" if z is None else f" until={z - bar:g}") + " " + " ".join(w[k:]))
        else:
            o.append(ln)
    flush()
    if not found:
        raise RuntimeError(f"章がない：{chapter}")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(o) + "\n")
    return lost


if __name__ == "__main__":
    import json
    import sys
    sys.stdout.reconfigure(encoding="utf-8")
    d = load(sys.argv[1])
    print({k: len(v) for k, v in d.items()})
    print(json.dumps(d["chapters"], ensure_ascii=False))
