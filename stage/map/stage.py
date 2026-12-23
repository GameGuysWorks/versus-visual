"""上演の舞台のマップ FC85STAGE（UDMF）を組む（docs/impl/uzdoom-stage.md）。uzdoom.py の pk3 が呼ぶ。

マップは多角形の区画を並べて書き、線は組むときに作る。
- 区画の外周は時計回り（右手が内側）に書く。中の穴（柱や、別の区画として立てる木箱）は holes に同じく時計回りで書く。
- 2 つの区画が同じ辺を逆向きに持てば、両面の線にする。片方だけなら壁（片面の線）。
- 辺の途中に別の区画の頂点があれば、そこで辺を分ける（T 字のつなぎ目）。
- 同じ区画が同じ辺を逆向きに 2 つ持てば、消し合う（外周に接する穴）。
- 両面の線の上下の面は、見る側の区画から見て、相手の床が高ければ下の面、相手の天井が低ければ上の面を貼る。
  貼る絵は相手の区画の lower・upper、なければ見る側の区画の壁の絵。両面の線の真ん中の絵は mid2 で貼る。
- 両面の線の表（sidedef 0）は、辺の属性に front がある側。なければ先に出た側。
- 穴の辺ごとの属性は、穴の属性の edges（番号 → 属性）。番号は、穴を外から見た向き（逆回り）の順。
- 3D の小物（art/props.py）は物（thing）として置く。番号は props.MODELS の DoomEdNum。

物の番号（thing の id）は ZScript（mod/zscript/fc85_stage.zs）と合わせる。
"""
import os
import sys

# 小物の寸法は、リポジトリの上の art/props.py（Godot と分け合う素材の元。docs/impl/stage-art.md）
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "art"))
import props  # noqa: E402

# 物の番号（ZScript と合わせる）
TID_LAMP_HALL = 50   # 倉庫の天井の明かり
TID_LAMP_LAB = 51    # 試験室の天井の明かり
TID_LED = 60         # 試験盤のスイッチの表示の明かり（60＋スイッチの番号）
TID_MARK = 70        # カメラや歩く道の目印（台本で名前の代わりに使える。今は使っていない）
LINE_SWITCH = 100    # 試験盤のスイッチの線の id（100＋番号。1〜8）
SEC_DOOR = 20        # 倉庫と試験室の間の扉
SEC_LAMP_HALL = 10   # 倉庫の天井の明かりの区画（10＋1〜4）
SEC_LAMP_LAB = 30    # 試験室の天井の明かりの区画（30＋1〜4）
SEC_HALL = 1         # 倉庫の床（明るさをまとめて変える）
SEC_LAB = 2          # 試験室の床


class Sector:
    def __init__(self, poly, floor, ceil, ftex, ctex, light, wall, lower=None, upper=None, tag=0,
                 holes=(), edges=None):
        self.poly, self.floor, self.ceil = poly, floor, ceil
        self.ftex, self.ctex, self.light, self.wall = ftex, ctex, light, wall
        self.lower, self.upper, self.tag = lower, upper, tag
        self.holes = holes            # [(多角形, 辺の属性)]。辺の属性は穴の側から見た壁（柱の絵など）
        self.edges = edges or {}      # 外周の辺の番号 → 属性（mid、scale、id など）


class Map:
    def __init__(self):
        self.sectors = []
        self.things = []

    def add(self, *a, **kw):
        s = Sector(*a, **kw)
        self.sectors.append(s)
        return s

    def thing(self, x, y, type_, angle=0, z=None, tid=0, **kw):
        self.things.append(dict(x=x, y=y, type=type_, angle=angle, z=z, tid=tid, **kw))

    def build(self):
        # 向きのある辺：(a, b, 区画の番号か None, 属性)。区画は辺の右手
        directed = []
        for si, s in enumerate(self.sectors):
            n = len(s.poly)
            for i in range(n):
                directed.append((s.poly[i], s.poly[(i + 1) % n], si, s.edges.get(i, {})))
            for hole, attrs in s.holes:
                # 穴は時計回りで書くので、外の区画から見ると逆回り
                h = list(reversed(hole))
                for i in range(len(h)):
                    a = {k: v for k, v in attrs.items() if k != "edges"}
                    a.update(attrs.get("edges", {}).get(i, {}))
                    directed.append((h[i], h[(i + 1) % len(h)], si, a))
        verts = sorted({p for a, b, _, _ in directed for p in (a, b)})

        # T 字のつなぎ目で分ける
        def split(a, b):
            (ax, ay), (bx, by) = a, b
            on = []
            for p in verts:
                if p in (a, b):
                    continue
                px, py = p
                if (bx - ax) * (py - ay) - (by - ay) * (px - ax) != 0:
                    continue
                t = ((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / ((bx - ax) ** 2 + (by - ay) ** 2)
                if 0 < t < 1:
                    on.append((t, p))
            pts = [a] + [p for _, p in sorted(on)] + [b]
            return list(zip(pts, pts[1:]))

        pieces = []
        for a, b, si, attrs in directed:
            for p, q in split(a, b):
                pieces.append((p, q, si, attrs))
        own = {(p, q, si) for p, q, si, _ in pieces}
        pieces = [x for x in pieces if (x[1], x[0], x[2]) not in own]  # 同じ区画の逆向きの辺は消し合う
        by_key = {}
        for p, q, si, attrs in pieces:
            key = (p, q)
            if key in by_key:
                raise ValueError(f"同じ向きの辺が 2 つある：{p}→{q}")
            by_key[key] = (si, attrs)

        vid = {p: i for i, p in enumerate(verts)}
        sides, lines = [], []
        done = set()

        def side_of(si, oi, attrs):
            s = self.sectors[si]
            d = {"sector": si}
            if oi is None:
                d["texturemiddle"] = attrs.get("mid", s.wall)
            else:
                if "mid2" in attrs:
                    d["texturemiddle"] = attrs["mid2"]
                o = self.sectors[oi]
                if o.floor > s.floor:
                    d["texturebottom"] = attrs.get("lower", o.lower or s.wall)
                if o.ceil < s.ceil:
                    d["texturetop"] = attrs.get("upper", o.upper or s.wall)
            for k in ("scalex_mid", "scaley_mid", "offsetx", "offsety", "offsety_mid", "offsety_top",
                      "offsety_bottom", "light_mid", "lightabsolute_mid"):
                if k in attrs:
                    d[k] = attrs[k]
            sides.append(d)
            return len(sides) - 1

        for (p, q), (si, attrs) in by_key.items():
            if (p, q) in done:
                continue
            done.add((p, q))
            back = by_key.get((q, p))
            if back is not None and back[1].get("front") and not attrs.get("front"):
                p, q = q, p   # 表にする側を先に
                (si, attrs), back = back, (si, attrs)
                done.add((p, q))
            line = {"v1": vid[p], "v2": vid[q]}
            if back is None:
                line["sidefront"] = side_of(si, None, attrs)
                line["blocking"] = True
            else:
                done.add((q, p))
                bi, battrs = back
                line["sidefront"] = side_of(si, bi, attrs)
                line["sideback"] = side_of(bi, si, battrs)
                line["twosided"] = True
            for k in ("id", "dontpegtop", "dontpegbottom", "blocking", "special", "arg0", "arg1", "blockhitscan"):
                if k in attrs:
                    line[k] = attrs[k]
            if attrs.get("solid") or (back is not None and back[1].get("solid")):  # 両面でも通れない（机など）
                line["blocking"] = True
            lines.append(line)

        sectors = []
        for s in self.sectors:
            d = {"heightfloor": s.floor, "heightceiling": s.ceil, "texturefloor": s.ftex,
                 "textureceiling": s.ctex, "lightlevel": s.light}
            if s.tag:
                d["id"] = s.tag
            sectors.append(d)
        return write_udmf(verts, lines, sides, sectors, [thing_dict(t) for t in self.things])


# ---- UDMF の書き出し（FC85STAGE と、平面図から起こす FC85BLDG（building_map.py）で分け合う）

def fmt(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return f'"{v}"'
    if isinstance(v, float):
        return repr(v)
    return str(v)


def thing_dict(t):
    """Map.thing の辞書を UDMF の thing の項目に（どの難しさ・遊び方でも出す）"""
    d = {"x": float(t["x"]), "y": float(t["y"]), "type": t["type"], "angle": t["angle"]}
    if t["z"] is not None:
        d["height"] = float(t["z"])
    if t["tid"]:
        d["id"] = t["tid"]
    for k in ("arg0", "arg1", "arg2", "arg3", "arg4"):
        if t.get(k):
            d[k] = int(t[k])
    for k in ("skill1", "skill2", "skill3", "skill4", "skill5", "single", "coop", "dm"):
        d[k] = True
    return d


def write_udmf(verts, lines, sides, sectors, things):
    """verts は [(x, y)]、lines・sides・sectors・things は UDMF の項目の辞書（並んだ順に、そのまま書く）"""
    o = ['namespace = "zdoom";']
    for x, y in verts:
        o.append(f"vertex {{ x = {float(x)}; y = {float(y)}; }}")
    for kind, items in (("linedef", lines), ("sidedef", sides), ("sector", sectors), ("thing", things)):
        for it in items:
            o.append(kind + " { " + " ".join(f"{k} = {fmt(v)};" for k, v in it.items()) + " }")
    return ("\n".join(o) + "\n").encode("ascii")


def rect(x0, y0, x1, y1):
    """時計回りの長方形（x0 < x1、y0 < y1）"""
    return [(x0, y1), (x1, y1), (x1, y0), (x0, y0)]


# ---- 卓（DR-006）：作業台、モニタ、fc85 の本体は 3D の小物（art/props.py）。北の壁の前で、南を向く。
# 作業台の床は試験室と同じ高さで、縁の線（通れない）で人を止める。画面は、モニタのガラスのすぐ前に置いた両面の線に
# FC85SCRN を貼る（画面の明かりと、「使う」で卓につくのは、この線で見つける。fc85_stage.zs）。
# 線の向こうの小さな区画は、線を両面にするためだけのもので、床と天井は試験室と同じ（段を作ると、絵のない段の面に
# 床の絵がにじむ）。真ん中の絵は下の縁を床に合わせ（dontpegbottom）、ずらしで画面の高さに上げる（ずらしは絵の点で数え、
# 縦の倍率で割った分だけ上がる）

# 試験室の壁・床・天井（art/surfaces.py。DR-006）
LAB_WALL = "FCLWALL"      # 下の縁を床に合わせて貼る（腰壁）
LAB_FLOOR = "FCLFLOR"
LAB_CEIL = "FCLCEIL"
LAB_LITE = "FCLLITE"
LAB_LITE_SIDE = "FCLLFRM"

MM = props.MM_PER_UNIT
CX = 448                                        # 卓の真ん中の x
BENCH_FRONT = 402                               # 作業台の前の縁の y
BENCH_Y = BENCH_FRONT + 450 / MM                # 作業台の真ん中（奥行 900）
BENCH = (412, BENCH_FRONT, 484, 438)            # 人を止める範囲（作業台 1800 × 900 を含む）
TOP_Z = (740 + 3) / props.MAP_Z_MM              # マットの上の高さ
MON_FRONT = BENCH_FRONT + 100 / MM              # モニタの前の縁（作業台の縁から 100 mm 奥）
MON_Y = MON_FRONT + (props.MON_D / 2) / MM
SCREEN_Y = round(MON_Y - props.MON_GLASS_X / MM - 0.25, 2)   # ガラスの 0.25 単位前
SCREEN_W = 16                                   # 406 mm
SCREEN_Z0 = TOP_Z + props.MON_SCREEN_Z0 / props.MAP_Z_MM
SCREEN_Z1 = SCREEN_Z0 + props.MON_SCREEN[1] / props.MAP_Z_MM
FC85_X = CX - (props.MON_W / 2) / MM - 2 - 215 / MM          # モニタの左（西）
FC85_Y = BENCH_FRONT + 1.5 + 155 / MM


def console(m):
    sx0, sx1 = CX - SCREEN_W / 2, CX + SCREEN_W / 2
    screen = rect(sx0, SCREEN_Y, sx1, SCREEN_Y + 3)
    sy = round(240 / (SCREEN_Z1 - SCREEN_Z0), 3)
    edge = {"mid2": "FC85SCRN", "front": True, "scalex_mid": 320 / SCREEN_W, "scaley_mid": sy,
            "offsety_mid": round(SCREEN_Z0 * sy, 2), "dontpegbottom": True, "light_mid": 255,
            "lightabsolute_mid": True, "blockhitscan": True}
    solid = {i: {"solid": True} for i in range(4)}
    m.add(rect(*BENCH), 0, 320, LAB_FLOOR, LAB_CEIL, 128, LAB_WALL, tag=SEC_LAB, edges=solid,
          holes=[(screen, {"edges": {0: edge}})])
    m.add(screen, 0, 320, LAB_FLOOR, LAB_CEIL, 128, LAB_WALL, tag=SEC_LAB)
    ed = {n: v[1] for n, v in props.MODELS.items()}
    m.thing(CX, BENCH_Y, ed["bench"], angle=270, z=0)
    m.thing(CX, MON_Y, ed["monitor"], angle=270, z=TOP_Z)
    m.thing(FC85_X, FC85_Y, ed["fc85"], angle=270, z=TOP_Z)


def stage_map():
    """FC85STAGE：西の倉庫（通路の両側に木箱）→ 扉のある廊下 → 東の試験室（北の壁に卓の画面、東の壁に大きな画面、
    南の壁に試験盤のスイッチ 8 つ）。座標は docs/impl/uzdoom-stage.md §02 と同じ"""
    m = Map()
    WALL_HALL = "BROWN96"
    WALL_LAB = LAB_WALL

    # ---- 倉庫（x -1600〜-256、y -448〜448）
    crates = []   # (x0, y0, x1, y1, 高さ, 絵)
    north = [(-1536, -1408, 192, "CRATWIDE"), (-1344, -1216, 128, "CRATWIDE"), (-1152, -1088, 64, "CRATE1"),
             (-1024, -896, 192, "CRATWIDE"), (-832, -768, 128, "CRATE2"), (-704, -576, 128, "CRATWIDE"),
             (-512, -448, 64, "CRATE1")]
    south = [(-1536, -1472, 64, "CRATE1"), (-1408, -1280, 128, "CRATWIDE"), (-1216, -1088, 192, "CRATWIDE"),
             (-1024, -960, 128, "CRATE2"), (-896, -768, 64, "CRATWIDE"), (-704, -576, 192, "CRATWIDE"),
             (-512, -384, 128, "CRATWIDE")]
    for x0, x1, h, tex in north:
        crates.append((x0, 224, x1, 352, h, tex))
    for x0, x1, h, tex in south:
        crates.append((x0, -352, x1, -224, h, tex))
    pillars = [(x, y) for x in (-1280, -960, -640) for y in (-176, 176)]
    lamps_hall = [(-1408, 1), (-1088, 2), (-768, 3), (-448, 4)]

    holes = []
    for x0, y0, x1, y1, h, tex in crates:
        holes.append((rect(x0, y0, x1, y1), {}))
    for x, y in pillars:
        holes.append((rect(x - 16, y - 16, x + 16, y + 16), {"mid": "SUPPORT3"}))
    for x, n in lamps_hall:
        holes.append((rect(x - 32, -32, x + 32, 32), {}))
    m.add(rect(-1600, -448, -256, 448), 0, 288, "FLOOR4_8", "CEIL5_1", 96, WALL_HALL, tag=SEC_HALL, holes=holes)
    for x0, y0, x1, y1, h, tex in crates:
        m.add(rect(x0, y0, x1, y1), h, 288, "CRATOP1", "CEIL5_1", 96, WALL_HALL, lower=tex, tag=SEC_HALL)
    for x, n in lamps_hall:
        m.add(rect(x - 32, -32, x + 32, 32), 0, 280, "FLOOR4_8", "TLITE6_5", 176, WALL_HALL, upper="METAL",
              tag=SEC_LAMP_HALL + n)
        m.thing(x, 0, 9001, z=240, tid=TID_LAMP_HALL)

    # ---- 廊下と扉（x -256〜0、y -64〜64）
    m.add(rect(-256, -64, -136, 64), 0, 128, "FLOOR4_8", "CEIL5_1", 112, WALL_HALL)
    m.add(rect(-136, -64, -120, 64), 0, 0, "FLOOR4_8", "CEIL5_1", 112, "DOORTRAK", upper="BIGDOOR2", tag=SEC_DOOR,
          edges={0: {"mid": "DOORTRAK", "dontpegbottom": True}, 2: {"mid": "DOORTRAK", "dontpegbottom": True}})
    m.add(rect(-120, -64, 0, 64), 0, 128, "FLOOR4_8", "CEIL5_1", 112, WALL_LAB)

    # ---- 試験室（x 0〜896、y -448〜448）
    lamps_lab = [(224, -224, 1), (672, -224, 2), (224, 224, 3), (672, 224, 4)]
    lab_holes = [(rect(x - 32, y - 32, x + 32, y + 32), {}) for x, y, n in lamps_lab]   # 64 の格子に合わせる
    lab_holes.append((rect(*BENCH), {}))
    # 外周：壁の絵は下の縁を床に合わせる
    peg = {i: {"dontpegbottom": True} for i in range(4)}
    m.add(rect(0, -448, 896, 448), 0, 320, LAB_FLOOR, LAB_CEIL, 128, WALL_LAB, tag=SEC_LAB,
          holes=lab_holes, edges=peg)
    for x, y, n in lamps_lab:
        m.add(rect(x - 32, y - 32, x + 32, y + 32), 0, 312, LAB_FLOOR, LAB_LITE, 176, WALL_LAB, upper=LAB_LITE_SIDE,
              tag=SEC_LAMP_LAB + n)
        m.thing(x, y, 9001, z=280, tid=TID_LAMP_LAB)

    console(m)

    # 大きな画面：東の壁（x 896）に 320×240
    m.add(rect(896, -160, 904, 160), 40, 280, "FLAT18", "FLAT18", 255, "METAL", lower=WALL_LAB, upper=WALL_LAB,
          edges={1: {"mid": "FC85SCRN"}})

    # 試験盤：南の壁（y -448）にスイッチ 8 つ（64×128、深さ 8）
    for i in range(8):
        x0 = 128 + i * 80
        m.add(rect(x0, -456, x0 + 64, -448), 24, 152, "FLAT18", "FLAT18", 160, "METAL", lower=WALL_LAB,
              upper=WALL_LAB, edges={0: {"solid": True}, 2: {"mid": "SW1COMP", "id": LINE_SWITCH + 1 + i}})
        m.thing(x0 + 32, -432, 9001, z=168, tid=TID_LED + 1 + i)

    # 人の始まり：倉庫の西の端で東を向く
    m.thing(-1520, 0, 1, angle=0)
    return m.build()
