"""舞台の 3D の小物の形（docs/impl/stage-art.md）。art.py（絵を描く）と blender/build.py（Blender で形を組む）と、
UZDoom の舞台のマップ（trials/uzdoom/stage.py。寸法を読む）が読む。Python だけで書き、bpy も numpy も読まない。

寸法は mm で書き、モデルの単位（1 単位 = 1 インチ = 25.4 mm）に直して使う。UZDoom はモデルを本当の比で描き、
マップの高さは 1.2 倍に伸ばして描くので、モデルの 1 単位は横の 1 マップ単位と同じ、マップの高さでは 1/1.2。
つまり、床から h mm の所は、マップの高さで h / 30.48。

向き：モデルの +X が前（物が向く方）、+Y が左、+Z が上。原点は床の上の、足元の真ん中。物を置くときの向き（thing の
angle）は前の向き（0 = 東、90 = 北、270 = 南）。

部品：
  box(名前, x0, x1, y0, y1, z0, z1, 面, bevel=mm) … 箱。面は {"+x": 材質, "-x": …, "+y", "-y", "+z", "-z", "*": 残り}。
      bevel は角の面取りの幅（Blender が丸める。省くと 1 mm（薄い板は厚さの 2 割）、0 なら角のまま）
  taper(名前, x0, x1, y0, y1, z0, z1, (幅の比, 高さの比), 面, bevel=mm) … 後ろ（-x の面）を真ん中に向けて縮めた箱
      （ブラウン管の後ろ）
  cyl(名前, a, b, s0, s1, 半径, 面, axis="z", n=16) … 円柱。axis="z" なら中心 (x, y) = (a, b) で z が s0〜s1、
      axis="x" なら中心 (y, z) = (a, b) で x が s0〜s1、axis="y" なら中心 (x, z) = (a, b) で y が s0〜s1。
      面は {"side", "cap"}。n=6 なら六角のナット
  rot(部品, rx, ry, rz, piv=(x, y, z)) … 部品を piv（mm）を中心に回す（度）。面の絵の向きは回す前の面で決まる
  tube(名前, 点の列, 半径, 材質, r1=None, n=8) … 点（mm）を滑らかに通る管（ケーブル）。半径は終わりの r1 へ線形
  lathe(名前, cx, cy, (半径, 高さ) の列, 面, bands, n=16) … 回転体（湯呑み、灰皿、ペン立て）。帯ごとに面の区画
  box(…, seg=段) … 面取りの段の数を決める（小さな鍵など。省くと幅から決める）
部品の名前は、1 つのモデルの中で重ならないようにする（面の区画の名前になる）。
材質の名前は paint.py の描き手と合わせる。shared の材質（paint.SHARED）は、どの面も同じ小さな区画を使う（単色）。
「key:A」のように : の後ろに引数を書くと、描き手 key に "A" を渡す（鍵の字、ファイルの色）。
"""

import math

MM_PER_UNIT = 25.4
MAP_Z_MM = 30.48   # マップの高さの 1 単位の mm


def u(mm):
    return mm / MM_PER_UNIT


def box(name, x0, x1, y0, y1, z0, z1, faces, bevel=None, seg=None):
    d = {"kind": "box", "name": name, "min": (u(x0), u(y0), u(z0)), "max": (u(x1), u(y1), u(z1)), "faces": faces,
         "bevel": None if bevel is None else u(bevel)}
    if seg:
        d["seg"] = seg
    return d


def lathe(name, cx, cy, prof, faces, bands=None, n=16):
    """回転体（z の軸の周り。中心 (cx, cy)）：prof は (半径, 高さ) の点の列（mm）。底の真ん中から外へ、上へ、縁を返して内へ下る、
    と中身を左に見て進む（面は進む向きの右を向く）。半径 0 の点は軸の上の 1 点。bands は区間ごとの帯の名前（区間の数 =
    点の数 - 1。省くとすべて "side"）。帯ごとに面の区画を 1 つ持ち、横が 1 周、縦が帯の長さ（帯の始めが下）"""
    if bands is None:
        bands = ["side"] * (len(prof) - 1)
    assert len(bands) == len(prof) - 1
    return {"kind": "lathe", "name": name, "c": (u(cx), u(cy)), "prof": [(u(r), u(z)) for r, z in prof], "bands": bands,
            "faces": faces, "n": n}


def taper(name, x0, x1, y0, y1, z0, z1, back, faces, bevel=None):
    d = box(name, x0, x1, y0, y1, z0, z1, faces, bevel)
    d["kind"] = "taper"
    d["back"] = back
    return d


def cushion(name, x0, x1, y0, y1, z0, z1, faces, r_plan, r_edge, axis="z", bend=0.0, seg=(6, 4)):
    """角の丸いクッション：axis に平行な 4 つの角を r_plan（mm）で丸め、残りの縁を r_edge で丸める（段の数は seg）。
    bend は y の両端を +x へ反らせる量（mm。椅子の背）"""
    d = box(name, x0, x1, y0, y1, z0, z1, faces, 0)
    d["round"] = (u(r_plan), u(r_edge), axis, seg[0], seg[1])
    if bend:
        d["bend"] = u(bend)
    return d


def cyl(name, a, b, s0, s1, r, faces, axis="z", n=16, spin=0.0):
    """円柱。spin は端の面の絵を軸の回りに回す角度（度。形は変わらない）。axis z で spin=90 なら、絵の上が -x（+x の側から見た人の奥）"""
    d = {"kind": "cyl", "name": name, "c": (u(a), u(b)), "s": (u(s0), u(s1)), "r": u(r), "faces": faces, "axis": axis, "n": n}
    if spin:
        d["spin"] = spin
    return d


def rot(part, rx=0.0, ry=0.0, rz=0.0, piv=(0.0, 0.0, 0.0)):
    """部品を piv（mm）を中心に x・y・z の回りに回す（度。x、y、z の順）"""
    part["rot"] = (rx, ry, rz)
    part["piv"] = tuple(u(v) for v in piv)
    return part


# ---- 作業台（1800 × 900 × 740 mm。天板に緑のゴムのマット、後ろに上棚）

def bench():
    W, D, H = 1800, 900, 740
    hx, hy = D / 2, W / 2
    p = []
    p.append(box("top", -hx, hx, -hy, hy, H - 30, H, {"+z": "bench_board", "*": "bench_edge"}, 4))
    p.append(box("mat", -hx + 40, hx - 20, -hy + 40, hy - 40, H, H + 3, {"+z": "mat_green", "*": "mat_edge"}, 1))
    for sx in (-1, 1):
        for sy in (-1, 1):
            x = sx * (hx - 50)
            y = sy * (hy - 50)
            p.append(box(f"leg{sx}{sy}", x - 20, x + 20, y - 20, y + 20, 0, H - 30, {"*": "steel"}, 3))
            p.append(cyl(f"foot{sx}{sy}", x, y, 0, 12, 22, {"side": "rubber", "cap": "rubber"}))
    for sy in (-1, 1):   # 左右の横の桟
        y = sy * (hy - 50)
        p.append(box(f"rail_side{sy}", -hx + 50, hx - 50, y - 15, y + 15, 110, 140, {"*": "steel"}, 2))
    p.append(box("rail_back", -hx + 30, -hx + 70, -hy + 70, hy - 70, 110, 140, {"*": "steel"}, 2))
    p.append(box("rail_front", hx - 70, hx - 30, -hy + 70, hy - 70, H - 90, H - 30, {"*": "steel"}, 2))   # 幕板
    p.append(box("shelf_low", -hx + 70, hx - 70, -hy + 70, hy - 70, 140, 158, {"+z": "steel_shelf", "*": "steel"}, 2))
    # 上棚：後ろの柱 2 本と、天板から 560 の棚板（奥行 260）と、棚板の下のコンセントの帯
    for sy in (-1, 1):
        y = sy * (hy - 20)
        p.append(box(f"post{sy}", -hx, -hx + 30, y - 15, y + 15, H, H + 600, {"*": "steel"}, 3))
    p.append(box("riser", -hx, -hx + 260, -hy, hy, H + 560, H + 580, {"+z": "steel_shelf", "*": "steel"}, 2))
    p.append(box("riser_lip", -hx + 250, -hx + 262, -hy, hy, H + 545, H + 580, {"*": "steel"}, 2))
    p.append(box("outlets", -hx + 200, -hx + 240, -hy + 120, hy - 120, H + 510, H + 545,
                 {"+x": "outlet_strip", "*": "ivory"}, 3))
    return p


# ---- 業務用のビデオモニタ（20 型。480 × 460 × 500 mm）。画面の開き口は 406 × 305（4:3）。
# 画面そのものは、マップの線（FC85SCRN を貼る）を開き口のガラスの面のすぐ前に置く（stage.py）。

MON_W, MON_H, MON_D = 480, 460, 500
MON_SCREEN = (406, 305)        # 開き口の幅・高さ
MON_SCREEN_Z0 = 100            # 開き口の下の縁（床から。モニタの底が 0）
MON_GLASS_X = 225              # ガラスの面（前の縁は 250）


def monitor():
    hw = MON_W / 2
    sw, sh = MON_SCREEN
    z0, z1 = MON_SCREEN_Z0, MON_SCREEN_Z0 + sh
    gx = MON_GLASS_X
    fx = MON_D / 2   # 前の縁 250
    p = []
    p.append(box("body", -100, gx, -hw, hw, 12, MON_H, {"+x": "glass", "*": "mon_case"}, 8))
    # 後ろ：ブラウン管を包む、後ろへ細くなる箱
    p.append(taper("neck", -fx, -100, -hw + 15, hw - 15, 30, MON_H - 15, (0.62, 0.66), {"-x": "mon_back", "*": "mon_case"},
                   8))
    # 縁：開き口のまわりの枠（ガラスより 25 前）
    p.append(box("bezel_top", gx, fx, -hw, hw, z1, MON_H, {"+x": "mon_bezel_top", "*": "mon_case"}, 4))
    p.append(box("bezel_l", gx, fx, sw / 2, hw, z0, z1, {"*": "mon_case"}, 3))
    p.append(box("bezel_r", gx, fx, -hw, -sw / 2, z0, z1, {"*": "mon_case"}, 3))
    p.append(box("bezel_bot", gx, fx, -hw, hw, 70, z0, {"*": "mon_case"}, 3))
    p.append(box("controls", gx, fx + 5, -hw, hw, 12, 70, {"+x": "mon_controls", "*": "mon_case"}, 3))
    for i, y in enumerate((-150, -110, -70, 90, 130)):   # つまみ
        p.append(cyl(f"knob{i}", y, 41, fx + 5, fx + 18, 9, {"side": "knob", "cap": "knob_face"}, axis="x", n=16))
    p.append(box("feet", -fx + 30, fx - 30, -hw + 30, hw - 30, 0, 12, {"*": "rubber"}))
    return p


# ---- fc85 の本体（最終試作機。430 × 310 × 95 mm、足 7 mm）。形は ../fc85/docs/design/enclosure.md。
# 色は中立の灰色、ロゴと名前なし（DR-006。意匠が決まったら差し替える）

def fc85():
    W, D, H, F = 430, 310, 95, 7
    hx, hy = D / 2, W / 2
    p = []
    p.append(box("case", -hx, hx, -hy, hy, F, F + H,
                 {"+x": "fc85_front", "-x": "fc85_back", "+z": "fc85_top", "+y": "fc85_side", "-y": "fc85_side_r",
                  "-z": "fc85_bottom"}, 5))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(cyl(f"foot{sx}{sy}", sx * (hx - 30), sy * (hy - 30), 0, F, 12, {"side": "rubber", "cap": "rubber"}))
    return p


# ---- 事務机（スチール。片袖 1000 × 700、両袖 1200 × 700、高さ 700。docs/sources.md §04）。灰色の鋼板の箱に、
# リノリウムを張った天板とアルミの縁。+x が座る人の側で、人から見て右（+y）に袖（3 段の引出し）、上に平引出し、
# 後ろに幕板（島型の対向で向かいの机と背中合わせになる）

DESK_H = 700


def desk(W=1000, two=False):
    D, H, T, PW = 700, DESK_H, 28, 400   # 奥行、高さ、天板の厚さ、袖の幅
    hx, hy = D / 2, W / 2
    p = [box("top", -hx, hx, -hy, hy, H - T, H, {"+z": "desk_top", "*": "desk_trim"}, 5)]
    sides = (1, -1) if two else (1,)
    for s in sides:
        y0, y1 = (hy - PW, hy - 5) if s > 0 else (-hy + 5, -hy + PW)
        k = "r" if s > 0 else "l"
        p.append(box(f"ped_{k}", -hx + 10, hx - 25, y0, y1, 45, H - T, {"*": "desk_steel"}, 3))
        p.append(box(f"plinth_{k}", -hx + 40, hx - 70, y0 + 25, y1 - 25, 0, 45, {"*": "desk_dark"}))
        yc = (y0 + y1) / 2
        for i, (z0, z1) in enumerate(((52, 372), (378, 552), (558, H - T - 6))):
            p.append(box(f"drw_{k}{i}", hx - 25, hx - 21, y0 + 4, y1 - 4, z0, z1,
                         {"+x": "drawer_top" if i == 2 else "drawer", "*": "desk_steel"}, 2.5))
            p.append(box(f"hdl_{k}{i}", hx - 21, hx - 8, yc - 60, yc + 60, z1 - 42, z1 - 26, {"*": "alu"}, 2.5))
    if not two:   # 左は脚の板
        p.append(box("leg", -hx + 10, hx - 25, -hy + 5, -hy + 32, 12, H - T, {"*": "desk_steel"}, 3))
        p.append(box("leg_foot", -hx + 20, hx - 35, -hy + 8, -hy + 29, 0, 12, {"*": "rubber"}))
    ya = -hy + 32 if not two else -hy + PW
    yb = hy - PW
    yc = (ya + yb) / 2
    p.append(box("cdrw_body", -hx + 40, hx - 25, ya + 4, yb - 4, H - T - 78, H - T, {"*": "desk_steel"}, 2))
    p.append(box("cdrw", hx - 25, hx - 21, ya + 8, yb - 8, H - T - 74, H - T - 4, {"+x": "drawer", "*": "desk_steel"}, 2.5))
    p.append(box("cdrw_hdl", hx - 21, hx - 9, yc - 90, yc + 90, H - T - 50, H - T - 34, {"*": "alu"}, 2.5))
    p.append(box("modesty", -hx + 10, -hx + 22, ya + 4, yb - 4, 230, H - T - 78, {"*": "desk_steel"}, 2))
    return p


# ---- 事務用の回転椅子（肘なし。座の高さ 420。布張りの座と背、黒い樹脂、5 本の脚にキャスター）。+x が座る人の前

def chair():
    """座と背は角の丸いクッション（背は体に沿って左右の端を前へ反らせる）、黒い樹脂の受け、先へ細くなる 5 本の脚と
    双輪のキャスター、ガスの支柱"""
    p = [cyl("hub", 0, 0, 70, 118, 40, {"*": "chair_plastic"}, n=24)]
    for k in range(5):
        a = k * 72 + 18
        # 脚：taper の縮める面（-x）を外の端にして 180° 回す
        p.append(rot(taper(f"leg{k}", -292, -30, -22, 22, 74, 112, (0.7, 0.55), {"*": "chair_plastic"}, 7), rz=a + 180))
        p.append(rot(box(f"cst{k}", 264, 300, -13, 13, 50, 84, {"*": "chair_plastic"}, 6), rz=a))
        for i, (s0, s1) in enumerate(((262, 276), (288, 302))):   # 双輪
            p.append(rot(cyl(f"whl{k}{i}", 0, 25, s0, s1, 25, {"*": "caster"}, axis="x", n=12), rz=a))
    p.append(cyl("shroud", 0, 0, 118, 270, 30, {"*": "chair_plastic"}, n=24))
    p.append(cyl("column", 0, 0, 270, 372, 22, {"*": "chrome"}, n=24))
    p.append(cushion("mech", -120, 110, -110, 110, 360, 388, {"*": "chair_plastic"}, 30, 5, seg=(3, 2)))
    p.append(cushion("shell", -208, 232, -228, 228, 382, 404, {"*": "chair_plastic"}, 70, 6, seg=(6, 2)))
    p.append(cushion("seat", -214, 240, -234, 234, 398, 472, {"*": "chair_fabric"}, 80, 28))
    p.append(cushion("bar_low", -262, -100, -30, 30, 370, 396, {"*": "chair_plastic"}, 12, 6, seg=(3, 2)))
    p.append(rot(cushion("bar", -264, -236, -30, 30, 383, 640, {"*": "chair_plastic"}, 12, 6, axis="x", seg=(3, 2)), ry=-8,
                 piv=(-250, 0, 383)))
    p.append(rot(cushion("back", -274, -222, -216, 216, 545, 890, {"*": "chair_fabric"}, 90, 22, axis="x", bend=26),
                 ry=-10, piv=(-248, 0, 540)))
    p.append(rot(cushion("back_shell", -286, -270, -206, 206, 556, 878, {"*": "chair_plastic"}, 84, 6, axis="x",
                         bend=26, seg=(6, 2)), ry=-10, piv=(-248, 0, 540)))
    return p


# ---- 書庫（鋼製。900 × 450 × 1790。上は棚 1 段のオープンの書架にファイル、下は両開きの扉）。+x が扉の側

def cabinet():
    W, D, H = 900, 450, 1790
    hx, hy = D / 2, W / 2
    p = [box("base", -hx + 25, hx - 45, -hy + 25, hy - 25, 0, 60, {"*": "desk_dark"}),
         box("lower", -hx, hx - 3, -hy, hy, 60, 900, {"*": "desk_steel"}, 3)]
    for s, k in ((1, "l"), (-1, "r")):
        y0, y1 = (2, hy - 3) if s > 0 else (-hy + 3, -2)
        p.append(box(f"door_{k}", hx - 3, hx, y0, y1, 66, 894, {"+x": "cab_door", "*": "desk_steel"}, 2.5))
        p.append(box(f"dhdl_{k}", hx, hx + 12, s * 32 - 8, s * 32 + 8, 440, 580, {"*": "alu"}, 3))
    p.append(box("u_left", -hx, hx, hy - 20, hy, 900, H - 20, {"*": "desk_steel"}, 2.5))
    p.append(box("u_right", -hx, hx, -hy, -hy + 20, 900, H - 20, {"*": "desk_steel"}, 2.5))
    p.append(box("u_top", -hx, hx, -hy, hy, H - 20, H, {"*": "desk_steel"}, 3))
    p.append(box("u_back", -hx, -hx + 12, -hy + 20, hy - 20, 900, H - 20, {"*": "desk_steel"}))
    p.append(box("u_shelf", -hx + 12, hx - 8, -hy + 20, hy - 20, 1322, 1340, {"*": "desk_steel"}, 2))
    # ファイル（背表紙を絵に描いた箱）。下の段は端まで、上の段は右に空き
    p.append(box("files0", hx - 50 - 290, hx - 50, -hy + 22, hy - 22, 900, 1225,
                 {"+x": "binders", "+z": "binder_top", "*": "binder_side"}, 4))
    p.append(box("files1", hx - 50 - 290, hx - 50, -hy + 170, hy - 22, 1340, 1665,
                 {"+x": "binders", "+z": "binder_top", "*": "binder_side"}, 4))
    p.append(rot(box("files1_lean", hx - 50 - 290, hx - 50, -hy + 150, -hy + 200, 1340, 1660,
                     {"+x": "binders", "+z": "binder_top", "*": "binder_side"}, 4), rx=-12, piv=(0, -hy + 150, 1340)))
    return p


# ---- 中量棚（ボルトレス。1800 × 600 × 2100、5 段。docs/sources.md §06）に段ボールの箱。+x が出し入れの側。
# 中身の並びは seed で変える（rack_a、rack_b）。段ボールの横の面は 3 つの色の共用の材質から選ぶ

CARTONS = ("carton", "carton2", "carton3")

def rack(seed):
    import random
    rng = random.Random(seed)
    W, D, H = 1800, 600, 2100
    hx, hy = D / 2, W / 2
    p = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (hx - 25), sy * (hy - 25)
            k = f"{'f' if sx > 0 else 'b'}{'l' if sy > 0 else 'r'}"
            # 柱は L 形の山形鋼（外の 2 つの面。厚さ 2.5）
            p.append(box(f"post_{k}a", x - 25, x + 25, min(y + 22.5 * sy, y + 25 * sy), max(y + 22.5 * sy, y + 25 * sy),
                         0, H, {"*": "rack_post"}))
            p.append(box(f"post_{k}b", min(x + 22.5 * sx, x + 25 * sx), max(x + 22.5 * sx, x + 25 * sx), y - 25, y + 25,
                         0, H, {"*": "rack_post"}))
            p.append(box(f"foot_{k}", x - 30, x + 30, y - 30, y + 30, 0, 6, {"*": "rack_steel"}))
    levels = (120, 560, 1000, 1440, 1880)
    for i, z in enumerate(levels):
        p.append(box(f"shelf{i}", -hx + 2, hx - 2, -hy + 2, hy - 2, z - 40, z, {"+z": "rack_board", "*": "rack_steel"}, 2.5))
    # 横の面の筋交い（左右）
    L = math.hypot(D - 60, levels[2] - levels[0])
    ang = math.degrees(math.atan2(levels[2] - levels[0], D - 60))
    for sy, k in ((1, "l"), (-1, "r")):
        y = sy * (hy - 2)
        zc = (levels[0] + levels[2]) / 2
        p.append(rot(box(f"brace_{k}", -L / 2, L / 2, min(y, y + 2 * sy), max(y, y + 2 * sy), zc - 9, zc + 9,
                         {"*": "rack_steel"}), ry=-ang, piv=(0, y, zc)))
    # 段ボールの箱：下の 4 段に、幅の向きに並べる（すき間と、空いた所を少し）
    sizes = ((420, 320, 260), (520, 360, 300), (320, 260, 220), (600, 400, 330), (380, 300, 380))
    n = 0
    for i, z in enumerate(levels[:4] if seed % 2 == 0 else levels[:5]):
        top = (levels[i + 1] - 40 - 30) if i + 1 < len(levels) else z + 420
        y = -hy + 40 + rng.uniform(0, 80)
        while True:
            w, d, h = sizes[rng.randrange(len(sizes))]
            if rng.random() < 0.5:
                w, d = d, w
            d = min(d, D - 60)
            h = min(h, top - z)
            if y + w > hy - 40:
                break
            if rng.random() < 0.16:   # 空き
                y += w * 0.8
                continue
            x1 = hx - 20 - rng.uniform(0, 60)
            side = CARTONS[rng.randrange(3)]
            p.append(box(f"cb{n}", x1 - d, x1, y, y + w, z, z + h, {"+z": "carton_top", "*": side}, 6))
            n += 1
            if h < 240 and z + 2 * h < top and rng.random() < 0.6:   # 低い箱は重ねる
                p.append(box(f"cb{n}", x1 - d + 10, x1 - 10, y + 10, y + w - 10, z + h, z + 2 * h - 10,
                             {"+z": "carton_top", "*": side}, 6))
                n += 1
            y += w + rng.uniform(15, 60)
    return p


# ---- パレット（T11、1100 × 1100 × 144、木製、二方差し。docs/sources.md §06）。load なら段ボールを 2 段に積む

def pallet(load=False):
    S, hs = 1100, 550
    p = []
    for i, y in enumerate((-hs + 50, 0, hs - 50)):           # けた（3 本、x の向き）
        p.append(box(f"str{i}", -hs, hs, y - 38, y + 38, 22, 122, {"*": "pallet_wood"}, 3))
    for i in range(7):                                      # 上の板（y の向き）
        x = -hs + 50 + i * (S - 100) / 6
        p.append(box(f"top{i}", x - 50, x + 50, -hs, hs, 122, 144, {"*": "pallet_wood"}, 3))
    for i, x in enumerate((-hs + 50, -170, 170, hs - 50)):  # 下の板
        p.append(box(f"bot{i}", x - 50, x + 50, -hs, hs, 0, 22, {"*": "pallet_wood"}, 3))
    if load:
        for layer in range(2):
            z0 = 144 + layer * 330
            for i in range(2):
                for j in range(3 - layer):
                    x0 = -hs + 20 + i * 540
                    y0 = -hs + 20 + j * 360 + layer * 170
                    p.append(box(f"ld{layer}{i}{j}", x0, x0 + 520, y0, y0 + 345, z0, z0 + 325,
                                 {"+z": "carton_top", "*": CARTONS[(i + j + layer) % 3]}, 6))
    return p


# ---- 計器の盤面の部品（つまみ、BNC、端子、スイッチ、表示灯）。x0 は盤面（+x 向きの面）の x。盤面の文字と目盛りは
# paint.py が同じ表（SCOPE_CTRL、PSU_CTRL）から描く。表の y は +y（前から見て右）、z は床から（mm）

def _turn(name):
    """つまみの回り（度。名前から決まる値。指す線の向きがそろわないように）"""
    return (sum(ord(ch) * (i + 3) for i, ch in enumerate(name)) * 37) % 230 - 115


def knob_parts(name, y, z, x0, r, inner=0.0):
    """つば付きのつまみ（縦の溝の付いた横、指す線の付いた頭）。inner があれば、真ん中に赤い小さなつまみ（可変）を重ねる"""
    piv = (x0, y, z)
    n = 24 if r >= 10 else 16
    h = 8 if inner else min(14.0, 0.8 * r + 6)
    p = [cyl(f"{name}_sk", y, z, x0, x0 + 2, r + 3, {"*": "knob_skirt"}, axis="x", n=n + 4),
         rot(cyl(name, y, z, x0 + 2, x0 + 2 + h, r, {"side": "knob", "cap": "knob_face"}, axis="x", n=n), rx=_turn(name),
             piv=piv)]
    if inner:
        p.append(rot(cyl(f"{name}_in", y, z, x0 + 2 + h, x0 + 12 + h, inner, {"side": "knob", "cap": "knob_red"}, axis="x",
                         n=16), rx=_turn(name + "i"), piv=piv))
    return p


def bnc_parts(name, y, z, x0):
    """BNC の差込み口：六角のナット、筒、差込みの爪 2 つ。頭は白い絶縁と真ん中の芯（bnc_face）"""
    return [cyl(f"{name}_nut", y, z, x0, x0 + 3, 9, {"*": "chrome"}, axis="x", n=6),
            cyl(name, y, z, x0 + 3, x0 + 14, 6.5, {"side": "chrome", "cap": "bnc_face"}, axis="x", n=16),
            box(f"{name}_p0", x0 + 9, x0 + 12, y + 6, y + 8.5, z - 1, z + 1, {"*": "chrome"}, 0),
            box(f"{name}_p1", x0 + 9, x0 + 12, y - 8.5, y - 6, z - 1, z + 1, {"*": "chrome"}, 0)]


def post_parts(name, y, z, x0, mat, k=1.0):
    """出力の端子（六角の台、締める頭）。k は大きさの倍率"""
    return [cyl(f"{name}_nut", y, z, x0, x0 + 4 * k, 9 * k, {"*": "chrome"}, axis="x", n=6),
            cyl(name, y, z, x0 + 4 * k, x0 + 15 * k, 5.5 * k, {"*": mat}, axis="x", n=16),
            cyl(f"{name}_cap", y, z, x0 + 15 * k, x0 + 23 * k, 7.5 * k, {"*": mat}, axis="x", n=16)]


def slide_parts(name, y, z, x0, n_pos, at, pitch=6):
    """縦に動くスイッチのつまみ（溝は盤面の絵）。at は上から何番目の位置か"""
    zc = z + ((n_pos - 1) / 2 - at) * pitch
    return [box(name, x0, x0 + 5, y - 2.5, y + 2.5, zc - 2.5, zc + 2.5, {"*": "inst_trim"}, 1)]


def toggle_parts(name, y, z, x0, up=True):
    """トグルスイッチ（六角のナットと、上か下へ倒したレバー）"""
    piv = (x0 + 3, y, z)
    return [cyl(f"{name}_nut", y, z, x0, x0 + 3, 6, {"*": "chrome"}, axis="x", n=6),
            rot(cyl(name, y, z, x0 + 3, x0 + 17, 2, {"*": "chrome"}, axis="x", n=10), ry=-25 if up else 25, piv=piv)]


def ctrl_parts(ctrl, x0):
    """盤面の表（SCOPE_CTRL など）から部品を組む"""
    p = []
    for c in ctrl:
        k, n, y, z = c["k"], c["n"], c["y"], c["z"]
        if k == "knob":
            p += knob_parts(n, y, z, x0, c["r"])
        elif k == "dual":
            p += knob_parts(n, y, z, x0, c["r"], c.get("inner", 0.0))
        elif k == "bnc":
            p += bnc_parts(n, y, z, x0)
        elif k == "post":
            p += post_parts(n, y, z, x0, c["mat"], c.get("size", 1.0))
        elif k == "slide":
            p += slide_parts(n, y, z, x0, len(c["pos"]), c["at"])
        elif k == "toggle":
            p += toggle_parts(n, y, z, x0)
        elif k == "button":
            p.append(box(n, x0, x0 + 6, y - c["w"] / 2, y + c["w"] / 2, z - c["h"] / 2, z + c["h"] / 2, {"*": "btn_grey"}, 1.5))
        elif k == "led":
            p.append(cyl(f"{n}_bz", y, z, x0, x0 + 1.5, 4.5, {"*": "chrome"}, axis="x", n=12))
            p.append(cyl(n, y, z, x0 + 1.5, x0 + 4, 2.6, {"*": c["mat"]}, axis="x", n=12))
        elif k == "pot":   # 半固定（ドライバで回す。盤面とほぼ同じ高さ）
            p.append(rot(cyl(n, y, z, x0, x0 + 1.5, c["r"], {"side": "chrome", "cap": "screw_slot"}, axis="x", n=12),
                         rx=_turn(n), piv=(x0, y, z)))
    return p


SLIDE_PITCH = 6   # 縦に動くスイッチの位置の間（mm）


# ---- オシロスコープ（2 現象。320 × 450 × 170、足 14。ブラウン管は 8 × 10 目盛り（1 目盛り 10 mm））。+x が前。
# 左にブラウン管とその調整、右に垂直（CH1・CH2）・水平・トリガのつまみ。横の取っ手は後ろの上へ倒してある。
# 銘板と名前は描かない（DR-006）

SCOPE_W, SCOPE_D, SCOPE_H, SCOPE_FOOT = 320, 450, 170, 14
SCOPE_PANEL = (-150, 150, 26, 172)     # 盤面の y・z の範囲。盤面は x = 225
SCOPE_CRT = (-134, -22, 66, 156)       # ブラウン管の面（盤面の 3 mm 前。縁はその 11 mm 前まで出る）
SCOPE_CTRL = [
    # ブラウン管の下：輝度・焦点・目盛りの照明・線の傾き（半固定）、電源と表示灯
    dict(k="knob", n="inten", y=-132, z=38, r=6, label="INTEN"),
    dict(k="knob", n="focus", y=-112, z=38, r=6, label="FOCUS"),
    dict(k="knob", n="illum", y=-92, z=38, r=6, label="SCALE"),
    dict(k="pot", n="trot", y=-74, z=38, r=3, label="TRACE ROT"),
    dict(k="button", n="power", y=-50, z=37, w=14, h=9, label="POWER"),
    dict(k="led", n="pwr_led", y=-33, z=37, mat="led_green", label=""),
    # 垂直
    dict(k="knob", n="pos1", y=17, z=156, r=6, label="POSITION"),
    dict(k="knob", n="pos2", y=61, z=156, r=6, label="POSITION"),
    dict(k="dual", n="vdiv1", y=17, z=114, r=11, inner=4.5, label="VOLTS/DIV", scale="volts"),
    dict(k="dual", n="vdiv2", y=61, z=114, r=11, inner=4.5, label="VOLTS/DIV", scale="volts"),
    dict(k="slide", n="cpl1", y=6, z=76, pos=["AC", "GND", "DC"], at=2, label="CH1"),
    dict(k="slide", n="mode", y=36, z=76, pos=["CH1", "CH2", "DUAL", "ADD"], at=2, label="MODE"),
    dict(k="slide", n="cpl2", y=70, z=76, pos=["AC", "GND", "DC"], at=0, label="CH2"),
    dict(k="bnc", n="in1", y=17, z=40, label="CH1 X"),
    dict(k="bnc", n="in2", y=61, z=40, label="CH2 Y"),
    # 水平
    dict(k="knob", n="hpos", y=104, z=156, r=6, label="POSITION"),
    dict(k="dual", n="tdiv", y=104, z=114, r=12, inner=4.5, label="TIME/DIV", scale="time"),
    dict(k="button", n="mag", y=104, z=78, w=10, h=8, label="X10 MAG"),
    dict(k="post", n="cal", y=104, z=40, mat="chrome", size=0.5, label="CAL 0.5V"),
    # トリガ
    dict(k="knob", n="level", y=135, z=156, r=6, label="LEVEL"),
    dict(k="slide", n="src", y=132, z=110, pos=["CH1", "CH2", "LINE", "EXT"], at=0, label="SOURCE"),
    dict(k="slide", n="tmode", y=132, z=76, pos=["AUTO", "NORM", "TV"], at=0, label="TRIG"),
    dict(k="bnc", n="ext", y=135, z=40, label="EXT TRIG"),
]


def scope():
    W, D, H, F = SCOPE_W, SCOPE_D, SCOPE_H, SCOPE_FOOT
    hx, hy = D / 2, W / 2
    py0, py1, pz0, pz1 = SCOPE_PANEL
    cy0, cy1, cz0, cz1 = SCOPE_CRT
    fx = hx   # 盤面
    p = [box("case", -hx, hx - 12, -hy, hy, F, F + H,
             {"+z": "inst_top", "+y": "inst_side", "-y": "inst_side", "-x": "scope_back", "-z": "inst_trim",
              "*": "inst_case"}, 6),
         box("panel", hx - 14, fx, py0, py1, pz0, pz1, {"+x": "scope_front", "*": "inst_trim"}, 0.5)]
    # 前の枠（盤面より 4 mm 前へ出る）
    for name, a in (("trim_t", (pz1, F + H)), ("trim_b", (F, pz0))):
        p.append(box(name, hx - 14, fx + 4, -hy, hy, a[0], a[1], {"*": "inst_trim"}, 3))
    for name, a in (("trim_l", (-hy, py0)), ("trim_r", (py1, hy))):
        p.append(box(name, hx - 14, fx + 4, a[0], a[1], pz0, pz1, {"*": "inst_trim"}, 2))
    # ブラウン管：奥の面と、前へ 14 mm 出る縁
    p.append(box("crt", fx - 2, fx + 3, cy0, cy1, cz0, cz1, {"+x": "scope_crt", "*": "inst_trim"}, 0))
    bz = 12
    for name, (ya, yb, za, zb) in (("crt_t", (cy0 - bz, cy1 + bz, cz1, cz1 + bz)), ("crt_b", (cy0 - bz, cy1 + bz, cz0 - bz, cz0)),
                                   ("crt_l", (cy0 - bz, cy0, cz0, cz1)), ("crt_r", (cy1, cy1 + bz, cz0, cz1))):
        p.append(box(name, fx - 2, fx + 14, ya, yb, za, zb, {"*": "inst_trim"}, 3))
    p += ctrl_parts(SCOPE_CTRL, fx)
    # 取っ手：横の真ん中の軸から後ろの上へ倒してある
    for i, s in enumerate((-1, 1)):
        y0, y1 = (hy, hy + 12) if s > 0 else (-hy - 12, -hy)
        p.append(cyl(f"hub{i}", -60, 112, y0, y1, 24, {"*": "inst_trim"}, axis="y", n=24))
        p.append(rot(box(f"arm{i}", -60 - 185, -60, y0 + 1, y1 - 1, 104, 120, {"*": "inst_trim"}, 4), ry=25,
                     piv=(-60, 0, 112)))
    p.append(box("grip", -236, -214, -hy - 12, hy + 12, 182, 200, {"*": "inst_trim"}, 6))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(cyl(f"foot{sx}{sy}", sx * (hx - 40), sy * (hy - 30), 0, F, 13, {"*": "rubber"}, n=16))
    return p


# ---- 直流安定化電源（0〜30 V・0〜3 A。220 × 300 × 150、足 10）。上に電圧計と電流計、下に電圧（粗・細）と電流の
# つまみ、出力の端子（+・GND・−）、電源のスイッチ、定電圧・定電流の表示灯。+x が前

PSU_W, PSU_D, PSU_H, PSU_FOOT = 220, 300, 150, 10
PSU_PANEL = (-102, 102, 20, 150)      # 盤面の y・z の範囲。盤面は x = 150
PSU_METERS = (("meter_v", -52), ("meter_a", 52))   # (材質, 真ん中の y)。縁の外 90 × 54、窓 78 × 42、z 92〜146
PSU_METER_Z = (92, 146)
PSU_CTRL = [
    dict(k="dual", n="volt", y=-76, z=62, r=11, inner=0.0, label="VOLTAGE"),
    dict(k="knob", n="fine", y=-48, z=62, r=6, label="FINE"),
    dict(k="knob", n="curr", y=-20, z=62, r=9, label="CURRENT"),
    dict(k="post", n="pos", y=30, z=62, mat="post_red", label="+"),
    dict(k="post", n="gnd", y=56, z=62, mat="post_green", label="GND"),
    dict(k="post", n="neg", y=82, z=62, mat="post_black", label="-"),
    dict(k="toggle", n="power", y=-80, z=36, label="POWER"),
    dict(k="led", n="cv", y=-46, z=36, mat="led_green", label="C.V"),
    dict(k="led", n="cc", y=-30, z=36, mat="led_off", label="C.C"),
]


def psu():
    W, D, H, F = PSU_W, PSU_D, PSU_H, PSU_FOOT
    hx, hy = D / 2, W / 2
    py0, py1, pz0, pz1 = PSU_PANEL
    fx = hx
    p = [box("case", -hx, hx - 10, -hy, hy, F, F + H,
             {"+z": "inst_top", "+y": "inst_side", "-y": "inst_side", "-x": "psu_back", "-z": "inst_trim",
              "*": "inst_case"}, 6),
         box("panel", hx - 12, fx, py0, py1, pz0, pz1, {"+x": "psu_front", "*": "inst_trim"}, 0.5)]
    for name, a in (("trim_t", (pz1, F + H)), ("trim_b", (F, pz0))):
        p.append(box(name, hx - 12, fx + 4, -hy, hy, a[0], a[1], {"*": "inst_trim"}, 3))
    for name, a in (("trim_l", (-hy, py0)), ("trim_r", (py1, hy))):
        p.append(box(name, hx - 12, fx + 4, a[0], a[1], pz0, pz1, {"*": "inst_trim"}, 2))
    z0, z1 = PSU_METER_Z
    for mat, yc in PSU_METERS:   # メータ：奥の目盛りの板と、前へ 7 mm 出る縁
        n = mat[-1]
        p.append(box(f"dial_{n}", fx - 4, fx + 1, yc - 39, yc + 39, z0 + 6, z1 - 6, {"+x": mat, "*": "inst_trim"}, 0))
        for name, (ya, yb, za, zb) in ((f"mb_t{n}", (yc - 45, yc + 45, z1 - 6, z1)), (f"mb_b{n}", (yc - 45, yc + 45, z0, z0 + 6)),
                                       (f"mb_l{n}", (yc - 45, yc - 39, z0 + 6, z1 - 6)), (f"mb_r{n}", (yc + 39, yc + 45, z0 + 6, z1 - 6))):
            p.append(box(name, fx - 2, fx + 7, ya, yb, za, zb, {"*": "inst_trim"}, 2))
    p += ctrl_parts(PSU_CTRL, fx)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(cyl(f"foot{sx}{sy}", sx * (hx - 30), sy * (hy - 25), 0, F, 11, {"*": "rubber"}, n=16))
    return p


# ---- ケーブル（tube）：点を滑らかに通る線に沿った管。計器のコードとプローブ（作業台の上の置き方は art/building.py の
# model_parts。コードの先は作業台の上棚のコンセントの帯に差す）

def _catmull(ctrl, step):
    """Catmull-Rom の曲線で ctrl の点を通り、step（mm）ほどの間で点を打つ"""
    pts = [ctrl[0]] + list(ctrl) + [ctrl[-1]]
    out = []
    for i in range(1, len(pts) - 2):
        p0, p1, p2, p3 = pts[i - 1], pts[i], pts[i + 1], pts[i + 2]
        n = max(1, math.ceil(math.dist(p1, p2) / step))
        for k in range(n):
            t = k / n
            out.append(tuple(0.5 * (2 * p1[j] + (p2[j] - p0[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t * t
                                    + (3 * p1[j] - p0[j] - 3 * p2[j] + p3[j]) * t ** 3) for j in range(3)))
    out.append(tuple(ctrl[-1]))
    return out


def tube(name, ctrl, r, mat, r1=None, n=8, step=12.0):
    """管：ctrl の点（mm）を滑らかに通る線に沿って、半径 r（終わりは r1。間は線形）。面は材質 1 つ"""
    return {"kind": "tube", "name": name, "path": [tuple(u(v) for v in p) for p in _catmull(ctrl, step)], "r": u(r),
            "r1": u(r if r1 is None else r1), "faces": {"*": mat}, "n": n}


BENCH_OUTLET = (-210, 1267.5 - 743)   # 作業台の上棚のコンセントの帯の面の x と、差込み口の真ん中の高さ（マットの上から。mm）
BENCH_OUTLETS_Y = [-780 + 1560 * (i + 0.5) / 8 for i in range(8)]   # 差込み口の y（作業台の真ん中から。props.bench）


def power_cord(name, back_x, iy, iz, ridge, plug_x, py, pz):
    """電源のコード：コンセントの差込みのプラグ（帯の面から前へ）から垂れて機器の上に掛かり、後ろの縁（ridge = (x, z)。
    取っ手などの高い所）を越えて、後ろの差込み口（back_x の面、(iy, iz)）へ"""
    rr = 3.6
    rx, rz = ridge
    p = [box(f"{name}_ip", back_x - 34, back_x, iy - 13, iy + 13, iz - 10, iz + 10, {"*": "cord_black"}, 3),
         tube(f"{name}_ib", [(back_x - 34, iy, iz), (back_x - 54, iy, iz - 2)], 5, "cord_black", r1=rr, n=10),
         box(f"{name}_pp", plug_x, plug_x + 28, py - 16, py + 16, pz - 12, pz + 12, {"*": "cord_black"}, 3),
         tube(f"{name}_pb", [(plug_x + 28, py, pz), (plug_x + 44, py, pz - 3)], 5, "cord_black", r1=rr, n=10)]
    top = rz   # 機器の上の面の高さ（ridge と同じ高さを通る）
    ctrl = [(plug_x + 44, py, pz - 3), (plug_x + 60, py + 4, pz - 40), (plug_x + 52, py + 8, pz - 170),
            (plug_x + 18, py + 12, top + 50), (plug_x - 45, py + 10, top + rr), ((plug_x - 45 + rx) / 2, (py + iy) / 2, top + rr),
            (rx + 12, iy, top + rr + 1), (rx - 22, iy, top - 25), (back_x - 66, iy, (top + iz) / 2), (back_x - 70, iy, iz + 12),
            (back_x - 54, iy, iz - 2)]
    p.append(tube(name, ctrl, rr, "cord_black", n=8, step=14))
    return p


def probe(name, y0, z0, x0, path, tip_dir):
    """オシロスコープのプローブ：BNC の差込み（x0 から前へ）、ケーブル（path の点を通って台の上に寝る）、プローブの本体と先、
    本体から出るアースの線とわにぐち。tip_dir は本体の向き（度。0 が +x、90 が +y）"""
    p = [tube(f"{name}_bnc", [(x0, y0, z0), (x0 + 22, y0, z0)], 7.5, "chrome", n=16),
         tube(f"{name}_boot", [(x0 + 22, y0, z0), (x0 + 44, y0, z0 - 1)], 5, "cord_black", r1=2.6, n=10)]
    ctrl = [(x0 + 44, y0, z0 - 1)] + path
    p.append(tube(name, ctrl, 2.6, "cord_black", n=8, step=12))
    ex, ey, ez = path[-1]
    a = math.radians(tip_dir)
    dx, dy = math.cos(a), math.sin(a)
    b0 = (ex, ey, 6)
    b1 = (ex + 95 * dx, ey + 95 * dy, 6)
    b2 = (ex + 125 * dx, ey + 125 * dy, 4)
    p.append(tube(f"{name}_body", [b0, b1], 6, "probe_grey", n=12))
    p.append(tube(f"{name}_tip", [b1, b2], 2.4, "chrome", r1=0.8, n=10))
    # アースの線（本体の根元から横へ輪を描いて、わにぐち）
    gx, gy = ex + 15 * dx, ey + 15 * dy
    nx, ny = -dy, dx
    g = [(gx, gy, 8), (gx + 30 * nx + 20 * dx, gy + 30 * ny + 20 * dy, 1.2), (gx + 60 * nx + 70 * dx, gy + 60 * ny + 70 * dy, 1.2),
         (gx + 45 * nx + 120 * dx, gy + 45 * ny + 120 * dy, 1.2)]
    p.append(tube(f"{name}_gnd", g, 1.0, "cord_black", n=6, step=10))
    cx, cy = g[-1][0], g[-1][1]
    p.append(rot(box(f"{name}_clip", cx, cx + 26, cy - 3.5, cy + 3.5, 0, 6, {"*": "chrome"}, 1), rz=tip_dir, piv=(cx, cy, 0)))
    return p


def lead(name, y0, z0, x0, path, mat, clip_dir):
    """電源のリード線：バナナの差込み（端子の頭から前へ）、線（台の上に寝る）、わにぐち（色の付いた覆い）"""
    p = [tube(f"{name}_plug", [(x0, y0, z0), (x0 + 26, y0, z0)], 4.5, mat, n=12),
         tube(name, [(x0 + 26, y0, z0)] + path, 1.7, mat, n=6, step=10)]
    ex, ey, _ = path[-1]
    p.append(rot(taper(f"{name}_clip", ex, ex + 42, ey - 5, ey + 5, 0, 9, (0.5, 0.6), {"*": mat}, 2), rz=clip_dir,
                 piv=(ex, ey, 0)))
    p.append(rot(box(f"{name}_jaw", ex + 42, ex + 54, ey - 2.5, ey + 2.5, 1, 6, {"*": "chrome"}, 0.8), rz=clip_dir,
                 piv=(ex, ey, 0)))
    return p


def cords_scope():
    """作業台のオシロスコープ（props.scope と同じ原点と向き）のプローブ 2 本と電源のコード。オシロスコープは作業台の
    x = -165、差込み口の真ん中の y に置く（art/building.py）"""
    hx = SCOPE_D / 2
    fx = hx + 14   # BNC の頭
    b = {c["n"]: c for c in SCOPE_CTRL}
    p = []
    y1, z1 = b["in1"]["y"], b["in1"]["z"]
    # CH1 は左へ回って前で寝かせ、CH2 は右へ（2 本が交わらない。マットの手前の縁はここから x = 595）
    p += probe("pr1", y1, z1, fx, [(fx + 70, y1 - 2, 28), (fx + 100, y1 - 14, 2.6), (fx + 160, y1 - 50, 2.6),
                                   (fx + 230, y1 - 45, 2.6), (fx + 270, y1 + 5, 2.6), (fx + 265, y1 + 50, 2.6)], 180)
    y2, z2 = b["in2"]["y"], b["in2"]["z"]
    p += probe("pr2", y2, z2, fx, [(fx + 60, y2 + 3, 25), (fx + 88, y2 + 14, 2.6), (fx + 110, y2 + 70, 2.6),
                                   (fx + 150, y2 + 150, 2.6), (fx + 130, y2 + 230, 2.6), (fx + 80, y2 + 250, 2.6)], 205)
    ox, oz = BENCH_OUTLET
    p += power_cord("pwr", -hx, -53, 60, (-225, 200), ox - (-165), -7.5, oz)
    return p


def cords_psu(plug_dy=-7.5):
    """作業台の電源（props.psu と同じ原点と向き）のリード線 2 本と電源のコード。電源は作業台の x = -200 に置き、
    plug_dy はコンセントの差込み口の y（電源の原点から）"""
    hx = PSU_D / 2
    b = {c["n"]: c for c in PSU_CTRL}
    x0 = hx + 23   # 端子の頭
    p = []
    yp, zp = b["pos"]["y"], b["pos"]["z"]
    p += lead("lr", yp, zp, x0, [(x0 + 50, yp + 2, 40), (x0 + 75, yp + 4, 1.7), (x0 + 140, yp - 20, 1.7), (x0 + 200, yp - 70, 1.7),
                                 (x0 + 210, yp - 140, 1.7)], "lead_red", -100)
    yn, zn = b["neg"]["y"], b["neg"]["z"]
    p += lead("lb", yn, zn, x0, [(x0 + 45, yn, 38), (x0 + 70, yn - 3, 1.7), (x0 + 150, yn - 10, 1.7), (x0 + 230, yn - 60, 1.7),
                                 (x0 + 250, yn - 130, 1.7)], "lead_black", -75)
    ox, oz = BENCH_OUTLET
    p += power_cord("pwr", -hx, -41, 52, (-150, 160), ox - (-200), plug_dy, oz)
    return p


# ---- 実験室の南の壁の機器（docs/sources.md §05）。+x が前（人の側）

def chamber():
    """恒温槽（恒温恒湿器。幅 1000 × 奥行 900 × 1850）：左に蝶番の扉と覗き窓、右上に温度の調節器と記録計、下に機械室の通気口"""
    W, D, H = 1000, 900, 1850
    hx, hy = D / 2, W / 2
    p = [box("body", -hx, hx - 6, -hy, hy, 80, H, {"*": "inst_ivory"}, 6),
         box("base", -hx + 30, hx - 40, -hy + 30, hy - 30, 0, 80, {"*": "desk_dark"}),
         box("door", hx - 6, hx + 30, -hy + 20, hy - 250, 420, H - 60, {"+x": "chamber_door", "*": "inst_ivory"}, 8),
         box("handle", hx + 30, hx + 70, hy - 300, hy - 270, 950, 1250, {"*": "alu"}, 6),
         box("panel", hx - 6, hx, hy - 240, hy - 15, 900, H - 60, {"+x": "chamber_panel", "*": "inst_ivory"}, 3),
         box("louver", hx - 6, hx, -hy + 20, hy - 15, 100, 390, {"+x": "chamber_louver", "*": "inst_ivory"}, 3)]
    for i, z in enumerate((500, H - 160)):   # 蝶番
        p.append(box(f"hinge{i}", hx - 6, hx + 32, -hy + 6, -hy + 22, z, z + 110, {"*": "alu"}, 3))
    return p


def partscab():
    """部品棚（小さな引出しの並ぶ鋼製の箱。900 × 450 × 1800、上に置いた部品箱）"""
    W, D, H = 900, 450, 1800
    hx, hy = D / 2, W / 2
    p = [box("body", -hx, hx - 4, -hy, hy, 60, H, {"*": "desk_steel"}, 3),
         box("base", -hx + 25, hx - 45, -hy + 25, hy - 25, 0, 60, {"*": "desk_dark"}),
         box("front", hx - 4, hx, -hy + 15, hy - 15, 75, H - 15, {"+x": "parts_drawers", "*": "desk_steel"}, 2)]
    for i, (y0, w, h) in enumerate(((-hy + 30, 300, 180), (-hy + 360, 260, 150))):
        p.append(box(f"bin{i}", -hx + 40, -hx + 40 + 380, y0, y0 + w, H, H + h,
                     {"+z": "carton_top", "*": CARTONS[i]}, 5))
    return p


def bookshelf():
    """書架（鋼製の棚 5 段。900 × 450 × 1800）にファイルと本"""
    W, D, H = 900, 450, 1800
    hx, hy = D / 2, W / 2
    p = [box("side_l", -hx, hx, hy - 20, hy, 0, H, {"*": "desk_steel"}, 2.5),
         box("side_r", -hx, hx, -hy, -hy + 20, 0, H, {"*": "desk_steel"}, 2.5),
         box("back", -hx, -hx + 10, -hy + 20, hy - 20, 0, H, {"*": "desk_steel"}),
         box("kick", hx - 40, hx - 20, -hy + 20, hy - 20, 0, 70, {"*": "desk_dark"})]
    levels = (70, 420, 770, 1120, 1470, H - 20)
    for i, z in enumerate(levels):
        p.append(box(f"shelf{i}", -hx + 10, hx, -hy + 20, hy - 20, z, z + 20, {"*": "desk_steel"}, 2.5))
    for i, z in enumerate(levels[:5]):
        top = levels[i + 1] - z - 20 - 15
        h = min(320, top)
        y1 = hy - 22 - (0 if i % 2 else 160)
        p.append(box(f"files{i}", hx - 30 - 290, hx - 30, -hy + 22, y1, z + 20, z + 20 + h,
                     {"+x": "binders", "+z": "binder_top", "*": "binder_side"}, 4))
    return p


def irack():
    """電源の棚（1200 × 450 × 1500、3 段。上に載せる機器は art/building.py の model_parts が置く）"""
    W, D, H = 1200, 450, 1500
    hx, hy = D / 2, W / 2
    p = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (hx - 20), sy * (hy - 20)
            p.append(box(f"post{sx}{sy}", x - 20, x + 20, y - 20, y + 20, 0, H, {"*": "rack_steel"}, 3))
    for i, z in enumerate(IRACK_LEVELS):
        p.append(box(f"shelf{i}", -hx, hx, -hy, hy, z - 30, z, {"+z": "rack_board", "*": "rack_steel"}, 2.5))
    return p


IRACK_LEVELS = (150, 750, 1300)   # 電源の棚の段の上の面（mm）


def projector():
    """三管式プロジェクタ（赤・緑・青の 3 本のレンズ。700 × 900 × 380 を台車に載せる）。+x がレンズの側"""
    W, D, H = 700, 900, 380
    hx, hy = D / 2, W / 2
    z0 = 560   # 台車の天板
    p = [box("cart_top", -hx, hx, -hy, hy, z0 - 25, z0, {"*": "desk_steel"}, 3),
         box("cart_shelf", -hx + 20, hx - 20, -hy + 20, hy - 20, 140, 160, {"*": "desk_steel"}, 3)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = sx * (hx - 30), sy * (hy - 30)
            p.append(box(f"cpost{sx}{sy}", x - 15, x + 15, y - 15, y + 15, 60, z0 - 25, {"*": "desk_steel"}, 2))
            p.append(cyl(f"cwhl{sx}{sy}", y, 35, x - 12, x + 12, 35, {"*": "caster"}, axis="x", n=16))
    p.append(box("body", -hx + 20, hx - 60, -hy + 20, hy - 20, z0, z0 + H,
                 {"-x": "proj_back", "+y": "proj_side", "-y": "proj_side", "+z": "proj_top", "*": "inst_dark"}, 8))
    for i, y in enumerate((-hy + 90, hy - 90)):   # 運ぶ取っ手（上の前後）
        p.append(box(f"grip{i}", -hx + 120, -hx + 150, y - 20, y + 20, z0 + H, z0 + H + 40, {"*": "chair_plastic"}, 6))
        p.append(box(f"grip{i}b", hx - 200, hx - 170, y - 20, y + 20, z0 + H, z0 + H + 40, {"*": "chair_plastic"}, 6))
        p.append(box(f"grip{i}t", -hx + 120, hx - 170, y - 20, y + 20, z0 + H + 40, z0 + H + 62, {"*": "chair_plastic"}, 8))
    p.append(box("front", hx - 60, hx - 40, -hy + 25, hy - 25, z0 + 10, z0 + H - 10, {"+x": "proj_front", "*": "inst_dark"}, 4))
    for i, (y, m) in enumerate(((-180, "lens_red"), (0, "lens_green"), (180, "lens_blue"))):
        p.append(cyl(f"barrel{i}", y, z0 + 200, hx - 40, hx + 90, 70, {"*": "inst_dark"}, axis="x", n=16))
        p.append(cyl(f"lens{i}", y, z0 + 200, hx + 90, hx + 96, 58, {"side": "inst_dark", "cap": m}, axis="x", n=16))
    return p


def screen():
    """壁に掛けた映写のスクリーン（2400 × 1800 の白い面と黒い縁。厚さ 60）。+x が見る側"""
    W, H, T = 2400, 1800, 60
    hy = W / 2
    z0 = 700
    return [box("frame", -T / 2, T / 2, -hy, hy, z0, z0 + H, {"+x": "screen_face", "*": "inst_dark"}, 6)]


# ---- 小さな鍵（キーボード、計器の盤面、電話機、電卓）。字は材質の引数（"key:A"）。面取り 1 段（面を少なく）

def key_up(name, x, y, z0, z1, dx, dy, mat, side="keycap"):
    """上を向いた鍵（真ん中 (x, y)、奥行 dx、幅 dy）。mat は "key:A" の形"""
    return box(name, x - dx / 2, x + dx / 2, y - dy / 2, y + dy / 2, z0, z1, {"+z": mat, "*": side}, 1.0, seg=1)


def hang_cord(name, plug_x, py, pz, path, r=3.6, mat="cord_black"):
    """作業台の上棚のコンセントの差込み口（帯の面の x = plug_x、(py, pz)）に差したプラグと、そこから垂れて path の点を通るコード"""
    return [box(f"{name}_pp", plug_x, plug_x + 28, py - 16, py + 16, pz - 12, pz + 12, {"*": mat}, 3),
            tube(f"{name}_pb", [(plug_x + 28, py, pz), (plug_x + 44, py, pz - 3)], 5, mat, r1=r, n=10),
            tube(name, [(plug_x + 44, py, pz - 3)] + list(path), r, mat, n=8, step=14)]


# ---- 開発システム（docs/sources.md §05 の 1985年の形：1 台に CRT・キーボード・フロッピー 2 台をまとめた机上の機械と、
# リアルタイムエミュレータのポッド）。下の本体（計算機とフロッピー）の上にモニタ、前に離したキーボード。+x が前。
# 作業台の上の置き場所（DEV_AT）に合わせて、電源のコードを上棚のコンセントへ差す。名前と銘板は描かない

DEV_AT = (-150, 300)                         # 作業台の上の置き場所（作業台の真ん中から x・y、mm）
DEV_BASE = (-280, 262, -280, 280, 14, 196)   # 本体の x0、前の面 x1、y0、y1、z0、z1
DEV_MON = (-250, 236, -190, 190, 210, 490)   # モニタの後ろの端、前の面、y0、y1、z0、z1
DEV_CRT = (-118, 118, 282, 458)              # ブラウン管の開き口 y0、y1、z0、z1（236 × 176。12 型の 4:3）
DEV_FDD = ((-190, 101), (-30, 101))          # フロッピーの真ん中 (y, z)。前の面 146 × 82
DEV_KB = (300, 488, -228, 228)               # キーボードの x0、x1、y0、y1（厚さ 26。後ろを 3° 上げる）
DEV_CTRL = [   # 本体の前の右（盤面の表の形。paint.panel_labels が字を刷る）
    dict(k="led", n="pwr_led", y=96, z=100, mat="led_green", label="POWER"),
    dict(k="led", n="dsk_led", y=126, z=100, mat="led_off", label="DISK"),
    dict(k="led", n="run_led", y=156, z=100, mat="led_off", label="RUN"),
    dict(k="button", n="reset", y=196, z=98, w=16, h=10, label="RESET"),
]
KEY_U = 19.0


def dev_keys():
    """キーボードの鍵：[(名前, x, y, 幅 mm, 奥行 mm, 材質)]。x は奥（後ろ）から手前の行、y は左（-y）から"""
    dark = {"ESC", "BS", "TAB", "RET", "CTRL", "SHIFT", "CAPS", "GRPH", "KANA", "CLR", "HOME", "INS", "DEL", ""}
    rows = [(319, [(f"F{i}", 1.0) for i in range(1, 11)]),
            (341, [(c, 1.0) for c in ["ESC", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "^", "\\", "BS"]]),
            (360, [("TAB", 1.5)] + [(c, 1.0) for c in "QWERTYUIOP@["] + [("RET", 1.5)]),
            (379, [("CTRL", 1.75)] + [(c, 1.0) for c in "ASDFGHJKL;:]"] + [("", 1.25)]),
            (398, [("SHIFT", 2.25)] + [(c, 1.0) for c in "ZXCVBNM,./"] + [("SHIFT", 2.75)]),
            (417, [("CAPS", 1.5), ("GRPH", 1.5), (" ", 9.0), ("KANA", 1.5), ("", 1.5)])]
    pad = [(341, [("CLR", 1), ("HOME", 1), ("INS", 1), ("DEL", 1)]), (360, [("7", 1), ("8", 1), ("9", 1), ("/", 1)]),
           (379, [("4", 1), ("5", 1), ("6", 1), ("*", 1)]), (398, [("1", 1), ("2", 1), ("3", 1), ("-", 1)]),
           (417, [("0", 2), (".", 1), ("+", 1)])]
    out = []
    for y_start, rs in ((-185.0, rows), (-185.0 + 15.5 * KEY_U, pad)):
        for x, keys in rs:
            y = y_start
            for lg, w in keys:
                fn = lg.startswith("F") and len(lg) > 1
                mat = ("keyd:" if lg in dark or fn else "key:") + lg
                out.append((f"k{len(out)}", x, y + w * KEY_U / 2, w * KEY_U - 3, 11 if fn else 15, mat))
                y += w * KEY_U
    return out


def devsys():
    x0, fx, y0, y1, z0, zt = DEV_BASE
    p = [box("base", x0, fx, y0, y1, z0, zt, {"+x": "dev_front", "-x": "dev_back", "+y": "dev_side", "-y": "dev_side",
                                               "+z": "dev_top", "-z": "dev_dark", "*": "dev_case"}, 6)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(cyl(f"foot{sx}{sy}", (x0 + fx) / 2 + sx * 230, sy * 240, 0, z0, 14, {"*": "rubber"}))
    # フロッピー 2 台（5 インチ。前の面 146 × 82）。左は差してレバーを縦に、右は開いて横
    for i, (yc, zc) in enumerate(DEV_FDD):
        p.append(box(f"fdd{i}", fx - 4, fx + 2, yc - 73, yc + 73, zc - 41, zc + 41, {"+x": "fdd", "*": "dev_dark"}, 1.5))
        if i == 0:
            p.append(box(f"lever{i}", fx + 2, fx + 11, yc - 5, yc + 5, zc - 22, zc + 14, {"*": "dev_dark2"}, 2))
        else:
            p.append(box(f"lever{i}", fx + 2, fx + 11, yc - 18, yc + 18, zc - 15, zc - 5, {"*": "dev_dark2"}, 2))
    # 右：表示灯とリセット（DEV_CTRL）、鍵のスイッチ、電源のシーソー
    p += ctrl_parts(DEV_CTRL, fx)
    p.append(cyl("keysw", 110, 52, fx, fx + 4, 9, {"side": "chrome", "cap": "keyslot"}, axis="x", n=16))
    p.append(box("rocker", fx, fx + 7, 212, 244, 40, 64, {"+x": "rocker", "*": "dev_dark"}, 2))
    # モニタ：台、本体、後ろへ細くなる箱、ブラウン管（緑の文字）と縁、下の縁の明るさ・コントラストのつまみ
    mx0, mfx, my0, my1, mz0, mz1 = DEV_MON
    p.append(box("plinth", -130, 150, -150, 150, zt, mz0, {"*": "dev_dark"}, 3))
    p.append(box("mbody", -60, mfx - 14, my0, my1, mz0, mz1, {"+z": "dev_mtop", "+x": "dev_dark", "*": "dev_case"}, 8))
    p.append(taper("mneck", mx0, -60, my0 + 12, my1 - 12, mz0 + 8, mz1 - 12, (0.6, 0.66), {"-x": "dev_mback", "*": "dev_case"}, 8))
    cy0, cy1, cz0, cz1 = DEV_CRT
    p.append(box("crt", mfx - 20, mfx - 12, cy0 - 5, cy1 + 5, cz0 - 5, cz1 + 5, {"+x": "dev_crt", "*": "dev_dark"}, 0))
    for name, (ya, yb, za, zb) in (("bz_t", (my0, my1, cz1, mz1)), ("bz_b", (my0, my1, mz0, cz0)),
                                   ("bz_l", (my0, cy0, cz0, cz1)), ("bz_r", (cy1, my1, cz0, cz1))):
        p.append(box(name, mfx - 14, mfx, ya, yb, za, zb, {"+x": "dev_bezel_b" if name == "bz_b" else "dev_case",
                                                           "*": "dev_case"}, 2))
    p += knob_parts("bri", 128, 247, mfx, 5)
    p += knob_parts("con", 152, 247, mfx, 5)
    # キーボード（後ろを 3° 上げ、後ろの足で支える）と、本体の前の左の下へ入る巻いたコード
    kx0, kx1, ky0, ky1 = DEV_KB
    t = dict(ry=3, piv=(kx1, 0, 0))
    p.append(rot(box("kb", kx0, kx1, ky0, ky1, 0, 26, {"+z": "kb_top", "*": "dev_case"}, 5), **t))
    for sy in (-1, 1):
        p.append(rot(box(f"kbfoot{sy}", kx0 + 8, kx0 + 30, sy * 190 - 15, sy * 190 + 15, -8.5, 2, {"*": "rubber"}, 2), **t))
    for name, x, y, w, d, mat in dev_keys():
        p.append(rot(key_up(name, x, y, 22, 32, d, w, mat), **t))
    p.append(tube("kbcord", [(kx0 + 4, -205, 12), (kx0 - 10, -224, 5), (kx0 - 24, -248, 6), (fx + 8, -262, 20),
                             (fx, -266, 26)], 4.5, "coil_beige", n=8, step=6))
    # リアルタイムエミュレータ：本体の右の横からのケーブル、作業台の上のポッド、平たいケーブルの先の 40 ピンの差込み
    p.append(tube("emucab", [(40, y1, 60), (70, y1 + 22, 50), (110, y1 + 52, 14), (150, y1 + 82, 12), (172, y1 + 92, 12)], 5,
                  "cable_grey", n=10))
    p.append(box("pod", 170, 300, 332, 418, 0, 28, {"+z": "pod_top", "*": "dev_dark"}, 4))
    p.append(box("ribbon", 300, 374, 352, 398, 0, 1.4, {"*": "ribbon"}, 0))
    p.append(box("dip40", 372, 394, 349, 401, 0, 11, {"+z": "dip_plug", "*": "ic_body"}, 1))
    # 電源のコード：上棚のいちばん左の差込み口から垂れて、作業台の上を通り、本体の右の横の後ろへ
    ox, oz = BENCH_OUTLET
    px, py = ox - DEV_AT[0], BENCH_OUTLETS_Y[7] - DEV_AT[1]
    p += hang_cord("pwr", px, py, oz, [(px + 58, py + 4, oz - 50), (px + 50, py + 6, oz - 220), (px + 20, py + 2, 120),
                                       (px - 30, py - 10, 22), (px - 90, py - 30, 4), (-200, 332, 6), (-220, 320, 38),
                                       (-225, 318, 62)])
    p.append(box("pwr_ip", -240, -210, y1, y1 + 26, 50, 74, {"*": "cord_black"}, 3))
    p.append(tube("pwr_ib", [(-225, y1 + 26, 62), (-225, 318, 62)], 5, "cord_black", r1=3.6, n=10))
    return p


# ---- ロジックアナライザ（docs/sources.md §05。左に時間の波形のブラウン管、右に機能と 16 進の鍵、前の下にポッドの差込み 4 つ。
# 2 つにケーブルを差し、作業台の上のポッドから色分けしたリード線と掴み）。+x が前。名前と銘板は描かない

LA_AT = (-150, 330)
LA_W, LA_D, LA_H, LA_FOOT = 420, 480, 200, 14
LA_PANEL = (-198, 198, 24, 206)      # 盤面の y・z の範囲。盤面は x = 240
LA_CRT = (-184, -40, 94, 198)        # ブラウン管の面（144 × 104）
LA_PODS_Y = (0, 46, 92, 138)         # ポッドの差込み口の y（z 31〜45）
LA_CTRL = [
    dict(k="knob", n="inten", y=-168, z=64, r=6, label="INTEN"),
    dict(k="knob", n="focus", y=-142, z=64, r=6, label="FOCUS"),
    dict(k="button", n="power", y=-104, z=62, w=16, h=10, label="POWER"),
    dict(k="led", n="pwr_led", y=-82, z=62, mat="led_green", label=""),
    dict(k="knob", n="cursor", y=176, z=150, r=12, label="CURSOR"),
]
LA_WIRES = ("wire_black", "wire_brown", "wire_red", "wire_orange", "wire_yellow", "wire_green", "wire_blue", "wire_violet",
            "wire_white")


def la_keys():
    """盤面の鍵：[(名前, y, z, 幅, 高さ, 材質)]。機能の鍵 2 列と、16 進の鍵 4 × 4 と下の 3 つ"""
    out = []
    fn = (("FORMAT", "RUN"), ("TRACE", "STOP"), ("LIST", "CLEAR"), ("TIMING", "ROLL"), ("COMPARE", "NEXT"), ("PRINT", "PREV"))
    for r, (a, b) in enumerate(fn):
        z = 186 - r * 18
        out.append((f"fk{r}a", 8, z, 24, 12, f"lakeyd:{a}"))
        out.append((f"fk{r}b", 36, z, 24, 12, f"lakeyd:{b}"))
    for r, row in enumerate(("CDEF", "89AB", "4567", "0123")):
        for c, ch in enumerate(row):
            out.append((f"hk{r}{c}", 68 + c * 24, 186 - r * 20, 20, 15, f"lakey:{ch}"))
    out += [("hm", 68, 106, 20, 15, "lakey:-"), ("hp", 92, 106, 20, 15, "lakey:+"), ("he", 128, 106, 44, 15, "lakey:ENTER")]
    return out


def logican():
    W, D, H, F = LA_W, LA_D, LA_H, LA_FOOT
    hx, hy = D / 2, W / 2
    py0, py1, pz0, pz1 = LA_PANEL
    cy0, cy1, cz0, cz1 = LA_CRT
    fx = hx
    p = [box("case", -hx, hx - 12, -hy, hy, F, F + H,
             {"+z": "inst_top", "+y": "inst_side", "-y": "inst_side", "-x": "la_back", "-z": "inst_trim", "*": "inst_case"}, 6),
         box("panel", hx - 14, fx, py0, py1, pz0, pz1, {"+x": "la_front", "*": "inst_trim"}, 0.5)]
    for name, a in (("trim_t", (pz1, F + H)), ("trim_b", (F, pz0))):
        p.append(box(name, hx - 14, fx + 4, -hy, hy, a[0], a[1], {"*": "inst_trim"}, 3))
    for name, a in (("trim_l", (-hy, py0)), ("trim_r", (py1, hy))):
        p.append(box(name, hx - 14, fx + 4, a[0], a[1], pz0, pz1, {"*": "inst_trim"}, 2))
    p.append(box("crt", fx - 2, fx + 3, cy0, cy1, cz0, cz1, {"+x": "la_crt", "*": "inst_trim"}, 0))
    bz = 10
    for name, (ya, yb, za, zb) in (("crt_t", (cy0 - bz, cy1 + bz, cz1, cz1 + bz)), ("crt_b", (cy0 - bz, cy1 + bz, cz0 - bz, cz0)),
                                   ("crt_l", (cy0 - bz, cy0, cz0, cz1)), ("crt_r", (cy1, cy1 + bz, cz0, cz1))):
        p.append(box(name, fx - 2, fx + 12, ya, yb, za, zb, {"*": "inst_trim"}, 3))
    p += ctrl_parts(LA_CTRL, fx)
    for name, y, z, w, h, mat in la_keys():
        p.append(box(name, fx, fx + 7, y - w / 2, y + w / 2, z - h / 2, z + h / 2, {"+x": mat, "*": "keycap_dark"}, 1.0, seg=1))
    for i, y in enumerate(LA_PODS_Y):
        p.append(box(f"pc{i}", fx, fx + 5, y - 17, y + 17, 31, 45, {"+x": "pod_conn", "*": "inst_trim"}, 1.5))
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(cyl(f"foot{sx}{sy}", sx * (hx - 40), sy * (hy - 30), 0, F, 13, {"*": "rubber"}))
    # ポッドのケーブル 2 本（差込みの殻から垂れて、作業台の上のポッドへ）と、ポッドから扇に広がるリード線と掴み
    import random
    rng = random.Random(1985)
    for i, (yc, pod_y) in enumerate(((0, -40), (46, 92))):
        p.append(box(f"ps{i}", fx + 5, fx + 24, yc - 15, yc + 15, 32, 44, {"*": "la_pod_side"}, 2))
        p.append(tube(f"pcab{i}", [(fx + 24, yc, 38), (fx + 46, yc + (pod_y - yc) * 0.15, 30), (fx + 66, yc + (pod_y - yc) * 0.5, 6),
                                   (fx + 84, pod_y, 6), (fx + 98, pod_y, 9)], 4.5, "cable_grey", n=10))
        px0, px1 = fx + 98, fx + 176
        p.append(box(f"pod{i}", px0, px1, pod_y - 25, pod_y + 25, 0, 20, {"+z": "la_pod", "*": "la_pod_side"}, 4))
        for k, mat in enumerate(LA_WIRES):
            sy = pod_y + (k - 4) * 4.6
            ey = pod_y + (k - 4) * (11 + rng.uniform(-2, 3)) + rng.uniform(-6, 6)
            ex = px1 + 60 + rng.uniform(0, 70)
            path = [(px1, sy, 9), (px1 + 14, sy + (ey - sy) * 0.15, 5), (px1 + (ex - px1) * 0.55, sy + (ey - sy) * 0.7, 1.0),
                    (ex, ey, 1.0)]
            p.append(tube(f"w{i}{k}", path, 0.8, mat, n=4, step=14))
            a = math.atan2(ey - path[-2][1], ex - path[-2][0])
            dx, dy = math.cos(a), math.sin(a)
            p.append(tube(f"g{i}{k}", [(ex, ey, 2.4), (ex + 26 * dx, ey + 26 * dy, 2.4)], 2.4, mat, r1=1.9, n=6))
            p.append(tube(f"h{i}{k}", [(ex + 26 * dx, ey + 26 * dy, 2.4), (ex + 32 * dx, ey + 32 * dy, 2.0)], 0.6, "chrome", n=4))
    ox, oz = BENCH_OUTLET
    p += power_cord("pwr", -hx, 120, 70, (-238, F + H), ox - LA_AT[0], BENCH_OUTLETS_Y[6] - LA_AT[1], oz)
    return p


# ---- 作業台の上の小物（art/building.py の model_parts が台ごとに組み合わせ、位置と向きを変える）

IRON_PLUG = (-360, -110)   # こて台の真ん中から見た、コンセントの差込み口の x・y（作業台の x = 150 に置く。y は差込み口 + 110）
IRON_X = 150


def iron():
    """はんだごてとこて台：鋳物の台、水を含ませたスポンジの皿、斜めに立てた巻いたばねの筒に差したこて。こてのコードは台の上を
    後ろへ這って、上棚のコンセントから垂れる"""
    p = [box("base", -55, 65, -45, 45, 0, 7, {"+z": "iron_base", "*": "iron_dark"}, 2.5),
         box("tray", 6, 60, -40, 40, 7, 11, {"*": "chrome"}, 1.5),
         box("sponge", 10, 56, -36, 36, 9, 20, {"+z": "sponge", "*": "sponge_side"}, 2.5),
         cyl("post", -38, 0, 7, 28, 5, {"*": "iron_dark"}),
         box("cradle", -52, -24, -9, 9, 24, 33, {"*": "iron_dark"}, 2)]
    a = math.radians(32)
    d = (math.cos(a), 0.0, math.sin(a))
    A = (-44.0, 0.0, 34.0)

    def at(t, dz=0.0):
        return (A[0] + d[0] * t, A[1], A[2] + d[2] * t + dz)

    nx = (-d[2], 0.0, d[0])
    turns, L, R = 8.5, 80.0, 13.0
    m = int(turns * 8)
    pts = []
    for i in range(m + 1):
        t = i / m
        th = 2 * math.pi * turns * t
        c = at(L * t)
        pts.append(tuple(c[j] + R * (math.cos(th) * nx[j] + math.sin(th) * (1.0 if j == 1 else 0.0)) for j in range(3)))
    p.append(tube("coil", pts, 1.2, "chrome", n=4, step=50))
    p.append(tube("tip", [at(-6), at(-30)], 2.6, "iron_tip", r1=0.8, n=8))
    p.append(tube("barrel", [at(-6), at(98)], 3.6, "chrome", n=10))
    p.append(tube("guard", [at(96), at(103)], 7.0, "iron_dark", r1=8.5, n=12))
    p.append(tube("grip", [at(103), at(196)], 9.5, "iron_grip", r1=10.5, n=12))
    p.append(tube("relief", [at(196), at(224)], 6.5, "cord_grey", r1=3.4, n=10))
    E = at(224)
    px, py = IRON_PLUG
    oz = BENCH_OUTLET[1]
    p.append(tube("cord", [E, at(236, -4), (E[0] + 26, -6, E[2] - 36), (E[0] + 38, -18, 60), (E[0] + 30, -34, 12),
                           (E[0] + 4, -48, 3), (60, -78, 3), (-80, -100, 3), (-220, -108, 3), (-288, -110, 16), (-302, -110, 90),
                           (-305, -110, 300), (px + 58, py, oz - 50), (px + 44, py, oz - 3)], 3.0, "cord_grey", n=6, step=24))
    p.append(tube("plug_b", [(px + 44, py, oz - 3), (px + 28, py, oz)], 3.0, "cord_grey", r1=5, n=10))
    p.append(box("plug", px, px + 28, py - 16, py + 16, oz - 12, oz + 12, {"*": "cord_grey"}, 3))
    return p


PCB = (-80, 80, -57.5, 57.5)   # 試作の基板（ユニバーサル基板、紙フェノール）の x0、x1、y0、y1（160 × 115）
PCB_Z = 8.0                    # 板の下の面（4 隅の足の高さ）
PCB_ICS = [   # (名前, 真ん中 x, y, ピンの数, 列の間 mm（300・600 mil）, EPROM)。長い向きは y、1 番ピンは -y の端
    ("u1", -48, -30, 14, 7.62, False), ("u2", -48, -5, 14, 7.62, False), ("u3", -48, 21, 16, 7.62, False),
    ("u4", -14, -6, 40, 15.24, False), ("u5", 24, -26, 28, 15.24, True), ("u6", 24, 18, 24, 15.24, False),
    ("u7", 58, -36, 14, 7.62, False), ("u8", 58, -12, 14, 7.62, False), ("u9", 58, 12, 16, 7.62, False),
    ("u10", 58, 37, 14, 7.62, False),
]


def dip_len(pins):
    return pins / 2 * 2.54 + 1.3


def pcb():
    """試作の基板：穴の並んだ板を 4 隅の足に載せ、DIP の IC（40 ピンの CPU、窓のある EPROM、論理の IC）、水晶、電解コンデンサ、
    ピンヘッダを差す。足と配線は板の絵（paint.p_pcb_top。同じ表 PCB_ICS から）"""
    x0, x1, y0, y1 = PCB
    top = PCB_Z + 1.6
    p = [box("board", x0, x1, y0, y1, PCB_Z, top, {"+z": "pcb_top", "-z": "pcb_bottom", "*": "pcb_edge"}, 0.4)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.append(cyl(f"st{sx}{sy}", sx * 72, sy * 50, 0, PCB_Z, 3.2, {"*": "chrome"}, n=6))
    for name, x, y, pins, w, ep in PCB_ICS:
        L = dip_len(pins)
        p.append(box(name, x - w / 2 + 0.5, x + w / 2 - 0.5, y - L / 2, y + L / 2, top + 0.7, top + 4.2,
                     {"+z": "eprom_top" if ep else "ic_top", "*": "ic_body"}, 0.5))
    p.append(box("xtal", -20, -8, 30.5, 35.5, top, top + 4.2, {"*": "chrome"}, 1))
    for i, (x, y, r, h) in enumerate(((-70, 46, 4.0, 11), (-70, 32, 3.0, 8), (40, 48, 5.0, 12), (8, 47, 3.0, 8))):
        p.append(cyl(f"c{i}", x, y, top, top + h, r, {"side": "cap_sleeve", "cap": "cap_top"}, n=10))
    p.append(box("hdr", -78, -71, -45, 15, top, top + 8.5, {"+z": "header_top", "*": "ic_body"}, 0.5))
    return p


PBOX = (-120, 120, -85, 85, 42)   # 部品箱の x0、x1、y0、y1、高さ
PBOX_DIV_X = (-40, 40)            # 仕切り（y の向き）の x
PBOX_DIV_Y = (-42.5, 0, 42.5)     # 仕切り（x の向き）の y


def partsbox():
    """部品箱（樹脂の仕切りの箱、3 × 4 の升。中の部品は底の絵）"""
    x0, x1, y0, y1, h = PBOX
    t = 2.5
    p = [box("floor", x0, x1, y0, y1, 0, 3, {"+z": "pbox_floor", "*": "pbox"}, 1),
         box("wall_l", x0, x1, y1 - t, y1, 3, h, {"*": "pbox"}), box("wall_r", x0, x1, y0, y0 + t, 3, h, {"*": "pbox"}),
         box("wall_f", x1 - t, x1, y0 + t, y1 - t, 3, h, {"*": "pbox"}),
         box("wall_b", x0, x0 + t, y0 + t, y1 - t, 3, h, {"*": "pbox"})]
    for i, x in enumerate(PBOX_DIV_X):
        p.append(box(f"dx{i}", x - 1, x + 1, y0 + t, y1 - t, 3, h - 6, {"*": "pbox"}))
    for i, y in enumerate(PBOX_DIV_Y):
        p.append(box(f"dy{i}", x0 + t, x1 - t, y - 1, y + 1, 3, h - 6, {"*": "pbox"}))
    return p


def _ictube(n, x, y, z, L, plug):
    return [box(n, x - 6, x + 6, y - L / 2, y + L / 2, z, z + 8.5,
                {"+z": "ictube_top", "+x": "ictube_side", "-x": "ictube_side", "*": "ictube_end"}, 1.2),
            cyl(f"{n}_p0", x, z + 4.25, y - L / 2 - 3, y - L / 2 + 6, 3.0, {"*": plug}, axis="y", n=8),
            cyl(f"{n}_p1", x, z + 4.25, y + L / 2 - 6, y + L / 2 + 3, 3.0, {"*": plug}, axis="y", n=8)]


def ictube():
    """IC のチューブ（透明の樹脂の筒に DIP の IC を並べ、両端に栓）。3 本を並べ、1 本を斜めに重ねる"""
    p = []
    for i, (x, dy, plug) in enumerate(((-13, -14, "plug_green"), (0, 6, "plug_white"), (13, -4, "plug_green"))):
        p += _ictube(f"t{i}", x, dy, 0, 500, plug)
    p += [rot(q, rz=11, piv=(0, 0, 8.5)) for q in _ictube("t3", 0, 20, 8.5, 460, "plug_white")]
    return p


# テスターの切替えの目盛り：(時計の向きの角度（12 時 = 奥から時計回り、度）, 字, 組)。つまみは DCV の 10 を指す
TESTER_RING = ([(0, "OFF", "")]
               + [(64 + 16 * i, v, "DCV") for i, v in enumerate(("0.1", "0.5", "2.5", "10", "50", "250", "1000"))]
               + [(188 + 16 * i, v, "ACV") for i, v in enumerate(("10", "50", "250", "750"))]
               + [(260 + 15 * i, v, "DCmA") for i, v in enumerate(("2.5", "25", "250"))]
               + [(310 + 15 * i, v, "OHM") for i, v in enumerate(("x1", "x10", "x1k"))])
TESTER_SEL = 180 - 112   # つまみの向き（度。+x から +y へ）。時計の 112°（DCV 10）を指す


def tester():
    """アナログのテスター（回路計）を寝かせて置く：上の半分にメータの窓、下に切替えのつまみ、0 Ω の調整、差込み口 2 つと、
    赤と黒のテスト棒"""
    p = [cushion("body", -80, 80, -52, 52, 0, 36, {"+z": "tester_face", "*": "tester_case"}, 12, 5, seg=(4, 3)),
         box("window", -74, -8, -46, 46, 36, 40.5, {"+z": "tester_meter", "*": "tester_window"}, 2),
         cyl("sel", 38, 0, 36, 45, 20, {"side": "knob", "cap": "tester_sel"}, n=24),
         rot(box("selbar", 38 - 19, 38 + 19, -4.5, 4.5, 45, 51, {"+z": "tester_bar", "*": "knob"}, 2), rz=TESTER_SEL,
             piv=(38, 0, 45)),
         cyl("zadj", 2, 38, 36, 44, 7, {"side": "knob", "cap": "knob_face"}),
         cyl("jk_com", 70, -30, 36, 40, 5, {"side": "chrome", "cap": "jack_black"}, n=12),
         cyl("jk_v", 70, 30, 36, 40, 5, {"side": "chrome", "cap": "jack_red"}, n=12)]
    for s, mat, path, pr in ((1, "lead_red", [(74, 34, 74), (92, 46, 66), (108, 62, 30), (112, 82, 3), (95, 118, 2.4),
                                              (40, 138, 2.4), (4, 140, 4.5)], ((4, 140), (-98, 136))),
                             (-1, "lead_black", [(75, -35, 72), (94, -50, 60), (110, -70, 25), (108, -96, 3), (80, -130, 2.4),
                                                 (30, -150, 2.4), (-4, -152, 4.5)], ((-4, -152), (-104, -160)))):
        y = 30 * s
        p.append(tube(f"pl{s}", [(70, y, 40), (70, y, 64)], 4.2, mat, n=10))
        p.append(tube(f"ld{s}", [(70, y, 62)] + path, 1.8, mat, n=5, step=16))
        (ax, ay), (bx, by) = pr
        ux, uy = (bx - ax) / math.dist((ax, ay), (bx, by)), (by - ay) / math.dist((ax, ay), (bx, by))
        p.append(tube(f"pr{s}", [(ax, ay, 4.5), (bx, by, 4.5)], 4.5, mat, n=10))
        p.append(tube(f"pg{s}", [(bx, by, 4.5), (bx + 4 * ux, by + 4 * uy, 4.5)], 6.5, mat, n=10))
        p.append(tube(f"pt{s}", [(bx + 4 * ux, by + 4 * uy, 4.5), (bx + 12 * ux, by + 12 * uy, 4.3)], 2.6, mat, r1=2.0, n=8))
        p.append(tube(f"pm{s}", [(bx + 12 * ux, by + 12 * uy, 4.3), (bx + 34 * ux, by + 34 * uy, 3.6)], 1.0, "chrome", r1=0.4, n=6))
    return p


# ---- 事務机の上の小物（art/building.py の model_parts が机ごとに組み合わせ、位置と向きを変える）

def papers():
    """書類の束（A4 を縦に）と、上に少し回して置いた決裁の書類（判の欄）"""
    return [box("stack", -148, 148, -104, 104, 0, 8, {"+z": "paper_top", "-z": "paper_white", "*": "paper_edge"}, 1.0),
            rot(box("sheet", -149, 148, -105, 105, 8, 8.5, {"+z": "paper_doc", "*": "paper_white"}, 0), rz=5, piv=(0, 0, 8))]


def binder():
    """ファイルを 3 冊重ねる（厚いパイプ式の上に、薄い紙の表紙のフラットファイル 2 冊）。表紙と背は材質の引数の色"""
    def f(name, x, y, z0, z1, col, bev):
        return box(name, -x, x, -y, y, z0, z1, {"+z": f"file_cover:{col}", "-y": f"file_spine:{col}", "-z": "paper_white",
                                                 "*": f"file_pages:{col}"}, bev)
    return [f("f0", 158, 120, 0, 40, "g", 3),
            rot(f("f1", 152, 113, 40, 56, "b", 2.5), rz=-7, piv=(0, 0, 40)),
            rot(f("f2", 150, 112, 56, 70, "y", 2.5), rz=5, piv=(10, 8, 56))]


PHONE_TILT = dict(ry=14, piv=(98, 0, 26))   # 鍵の板を手前へ下げる
PHONE_DIAL = (42, -8)   # 板の上のダイヤルの真ん中（x, y）


def phone():
    """1985年の事務所のボタン電話機（回転ダイヤル。docs/sources.md の電話機の行）：灰色の角の丸い台、後ろの受話器の受け、
    手前へ下げた板の上に回転ダイヤル（番号の板、透明の指の輪、指止め）と、右に回線の鍵 3 と保留、受話器と巻いたコード。
    名前と銘板なし"""
    p = [cushion("base", -105, 105, -95, 95, 0, 36, {"*": "phone_body"}, 22, 8, seg=(4, 3)),
         cushion("hump", -105, -8, -88, 88, 26, 68, {"*": "phone_body"}, 18, 10, seg=(4, 3)),
         rot(box("kp", -8, 98, -82, 82, 26, 38, {"+z": "phone_plate", "*": "phone_body"}, 5), **PHONE_TILT)]
    dx, dy = PHONE_DIAL
    p += [rot(cyl("bezel", dx, dy, 38, 39.5, 39, {"*": "phone_body"}, n=28), **PHONE_TILT),
          rot(cyl("dial", dx, dy, 39.5, 44, 36, {"side": "phone_body", "cap": "phone_dial"}, n=32, spin=90), **PHONE_TILT)]

    def at(r, z):   # ダイヤルの真ん中から、使う人の見る向きの 4 時（指止めの所）へ r
        return (dx + 0.5 * r, dy + 0.866 * r, z)
    p.append(rot(tube("stop", [at(41.5, 38), at(41.5, 45.5), at(31, 46.2)], 1.6, "chrome", n=6, step=4), **PHONE_TILT))
    for r in range(4):   # 回線の鍵 3（上に表示灯の窓）と保留
        p.append(rot(key_up(f"ln{r}", 20 + r * 18, 56, 36, 43, 13, 18, "pkey:L" if r < 3 else "pkey:H"), **PHONE_TILT))
    p += [cushion("hs", -74, -42, -104, 104, 76, 96, {"*": "phone_body"}, 13, 7, seg=(4, 2)),
          cushion("ear", -84, -30, 58, 114, 64, 90, {"*": "phone_body"}, 22, 8, seg=(4, 2)),
          cushion("mouth", -84, -30, -114, -58, 64, 90, {"*": "phone_body"}, 22, 8, seg=(4, 2))]
    p.append(tube("cord", [(-57, -112, 70), (-50, -128, 52), (-30, -138, 22), (8, -136, 6), (50, -124, 5.5), (74, -108, 12),
                           (82, -96, 18)], 4.5, "coil_grey", n=6, step=8))
    return p


def yunomi():
    """湯呑み（陶器。高台、外の釉薬、口の縁、内と、お茶の面）"""
    prof = [(0, 0), (22, 0), (24, 1.2), (24.5, 5), (26, 6.5), (29, 8), (32, 30), (35.5, 62), (37, 82), (37, 85.5), (36.2, 86.6),
            (35.2, 85.6), (34.6, 82), (33.6, 68), (0, 68)]
    bands = ["foot"] * 4 + ["out"] * 5 + ["rim"] * 2 + ["in"] * 2 + ["tea"]
    return [lathe("cup", 0, 0, prof, {"foot": "clay", "out": "yunomi_out", "rim": "yunomi_rim", "in": "yunomi_in", "tea": "tea"},
                  bands, n=20)]


def ashtray():
    """灰皿（アルミの打ち出し）。底に灰と、吸い殻 2 本"""
    prof = [(0, 0), (52, 0), (55, 1.5), (58, 4), (62, 21), (63.5, 23), (63, 24.2), (61.5, 24), (58.5, 21), (54.5, 6), (51.5, 4.2),
            (0, 4.2)]
    bands = ["out"] * 5 + ["rim"] * 2 + ["in"] * 3 + ["ash"]
    p = [lathe("tray", 0, 0, prof, {"out": "alu_press", "rim": "alu_press", "in": "ashtray_in", "ash": "ash"}, bands, n=20)]
    for i, (x, y, a) in enumerate(((-14, 10, 30), (14, -14, 165))):
        z = 4.2 + 3.9
        p.append(rot(cyl(f"bf{i}", y, z, x - 10, x + 10, 3.9, {"side": "butt_filter", "cap": "butt_filter"}, axis="x", n=10),
                     rz=a, piv=(x, y, 4.2)))
        p.append(rot(cyl(f"bp{i}", y, z, x + 10, x + 22, 3.8, {"side": "paper_white", "cap": "butt_ash"}, axis="x", n=10),
                     rz=a, piv=(x, y, 4.2)))
    return p


def penstand():
    """ペン立て（樹脂の筒）に、ボールペン 3 本、鉛筆、マーカー、鋼の物差し"""
    prof = [(0, 0), (36, 0), (38, 1.5), (38.5, 4), (38.5, 96), (38, 99), (37, 99.6), (36.2, 98.6), (36, 96), (36, 6), (0, 6)]
    bands = ["out"] * 5 + ["rim"] * 2 + ["in"] * 2 + ["floor"]
    p = [lathe("cup", 0, 0, prof, {"out": "pencup", "rim": "pencup_in", "in": "pencup_in", "floor": "pencup_in"}, bands, n=20)]
    # (名前, 下の端 x, y, rx, ry, 長さ, 胴, 蓋)。上の端が口の内に収まる傾き（rx は -y へ、ry は +x へ倒す）
    items = [("pa", -16, 10, -4, -4, 142, "pen_black", "pen_cap_black"), ("pb", 12, -18, 4, 3, 140, "pen_red", "pen_cap_red"),
             ("pc", 16, 12, -4, 4, 138, "pen_blue", "pen_cap_blue"), ("pd", -4, -2, 2, -3, 128, "marker", "pen_cap_black")]
    for n, x, y, rx, ry, L, body, cap in items:
        z1 = 6 + L
        p.append(rot(cyl(f"{n}_b", x, y, 6, z1 - 32, 4.4 if n != "pd" else 6.5, {"*": body}, n=8), rx, ry, 0, (x, y, 6)))
        p.append(rot(cyl(f"{n}_c", x, y, z1 - 34, z1, 5.0 if n != "pd" else 7.2, {"*": cap}, n=8), rx, ry, 0, (x, y, 6)))
        if n != "pd":
            p.append(rot(box(f"{n}_k", x + 4.6, x + 6.2, y - 1.4, y + 1.4, z1 - 30, z1 - 4, {"*": "chrome"}, 0.5), rx, ry, 0,
                         (x, y, 6)))
    x, y, rx, ry = -12, -16, 3, -3   # 鉛筆（削った先を上に）
    p.append(rot(cyl("pn_b", x, y, 6, 160, 3.7, {"side": "pencil", "cap": "pencil_wood"}, n=6), rx, ry, 0, (x, y, 6)))
    p.append(rot(tube("pn_w", [(x, y, 160), (x, y, 176)], 3.4, "pencil_wood", r1=0.9, n=6), rx, ry, 0, (x, y, 6)))
    p.append(rot(tube("pn_l", [(x, y, 176), (x, y, 179)], 0.9, "pencil_lead", r1=0.3, n=6), rx, ry, 0, (x, y, 6)))
    x, y, rx, ry = -22, 0, 0, -5.5   # 物差し（30 cm。口の縁に寄りかかる）
    p.append(rot(box("ruler", x - 0.6, x + 0.6, y - 12.5, y + 12.5, 6, 306, {"+x": "ruler", "-x": "ruler", "*": "chrome"}, 0),
                 rx, ry, 0, (x, y, 6)))
    return p


CALC_TILT = dict(ry=4, piv=(85, 0, 0))   # 後ろを上げる（後ろの足で支える）


def calc():
    """卓上の電卓（液晶の表示、太陽電池、20 の鍵）"""
    t = CALC_TILT
    p = [rot(box("body", -85, 85, -55, 55, 0, 16, {"+z": "calc_top", "*": "calc_case"}, 4), **t),
         rot(box("lcd", -76, -44, -47, 47, 15, 16.6, {"+z": "calc_lcd", "*": "calc_case"}, 0.6), **t),
         rot(box("solar", -38, -29, 8, 47, 15, 16.5, {"+z": "calc_solar", "*": "calc_case"}, 0.5), **t)]
    for r, row in enumerate((("C", "AC", "%", "÷"), ("7", "8", "9", "×"), ("4", "5", "6", "−"), ("1", "2", "3", "+"),
                             ("0", "00", ".", "="))):
        for c, lg in enumerate(row):
            p.append(rot(key_up(f"k{r}{c}", -14 + r * 20, -36 + c * 24, 14, 19.5, 14, 18, f"calckey:{lg}", "keycap_dark"), **t))
    for sy in (-1, 1):
        p.append(cyl(f"foot{sy}", -76, sy * 42, 0, 12, 5, {"*": "rubber"}, n=10))
    return p


MODELS = {
    # 名前：(部品の関数, DoomEdNum, UZDoom の絵の細かさ px／インチ)。Godot の絵は art.HI 倍の細かさ
    "bench": (bench, 20001, 4),
    "monitor": (monitor, 20002, 8),
    "fc85": (fc85, 20003, 10),
    # 建物（DR-007）の家具と機器（docs/impl/stage-art.md §06 の 18）
    "desk": (desk, 20004, 4),
    "desk2": (lambda: desk(1200, True), 20005, 4),
    "chair": (chair, 20006, 6),
    "cabinet": (cabinet, 20007, 4),
    "rack_a": (lambda: rack(1), 20008, 2),
    "rack_b": (lambda: rack(2), 20009, 2),
    "pallet": (pallet, 20010, 3),
    "pallet_load": (lambda: pallet(True), 20011, 2),
    "scope": (scope, 20012, 10),
    "psu": (psu, 20013, 10),
    "chamber": (chamber, 20014, 4),
    "partscab": (partscab, 20015, 4),
    "bookshelf": (bookshelf, 20016, 4),
    "irack": (irack, 20017, 3),
    "projector": (projector, 20018, 4),
    "screen": (screen, 20019, 2),
    # 作業台の上の計器のケーブル（計器と同じ所と向きに置く）
    "cords_scope": (cords_scope, 20020, 6),
    "cords_psu": (cords_psu, 20021, 6),
    "cords_psu2": (lambda: cords_psu(-72.5), 20022, 6),
    # 実験室の機器（docs/impl/stage-art.md §06 の 21）
    "devsys": (devsys, 20023, 8),
    "logican": (logican, 20024, 8),
    # 作業台の上の小物
    "iron": (iron, 20025, 12),
    "pcb": (pcb, 20026, 16),
    "partsbox": (partsbox, 20027, 12),
    "ictube": (ictube, 20028, 10),
    "tester": (tester, 20029, 14),
    # 事務机の上の小物
    "papers": (papers, 20030, 8),
    "binder": (binder, 20031, 6),
    "phone": (phone, 20032, 12),
    "yunomi": (yunomi, 20033, 16),
    "ashtray": (ashtray, 20034, 14),
    "penstand": (penstand, 20035, 14),
    "calc": (calc, 20036, 14),
}


def class_name(name):
    return "FC85Prop" + name[0].upper() + name[1:]


def sprite_name(name):
    """モデルの物の絵の名前（4 文字。絵そのものはない。MODELDEF の FrameIndex で使う）"""
    return "F8" + {"bench": "BN", "monitor": "MN", "fc85": "FC", "desk": "DK", "desk2": "D2", "chair": "CH",
                   "cabinet": "CB", "rack_a": "RA", "rack_b": "RB", "pallet": "PL", "pallet_load": "PD", "scope": "OS",
                   "psu": "PS", "chamber": "TC", "partscab": "PC", "bookshelf": "BS", "irack": "IR", "projector": "PJ",
                   "screen": "SC", "cords_scope": "CS", "cords_psu": "CP", "cords_psu2": "C2", "devsys": "DV", "logican": "LA",
                   "iron": "SI", "pcb": "PB", "partsbox": "PX", "ictube": "IT", "tester": "TS", "papers": "PP", "binder": "BD",
                   "phone": "PH", "yunomi": "YN", "ashtray": "AT", "penstand": "PN", "calc": "CL"}[name]
