"""対戦の舞台のマップ FC85VS（UDMF）を組む（docs/story/versus.md、docs/impl/uzdoom-stage.md §10）。uzdoom.py の pk3 が呼ぶ。

DOOM の基地の広間の真ん中に丸い段を作り、そのまわりを緑の廃液の溝で囲む。段の上に fc85 の卓を円く 4 つ置き、人物は段の
真ん中を向いて卓の前に立つ。初めの 2 台（席 0・1）は西と東で向き合い（モニタが背中合わせ）、3 台目と 4 台目（席 2・3）は
北と南に足す。動いていない席の卓と人物は隠しておき、席を足したときに出す（mod/zscript/fc85_versus.zs）。卓は FC85STAGE
（stage.py）と同じ 3D の小物（作業台・モニタ・fc85。art/props.py）で、モニタの画面に席ごとのテクスチャを貼る（席 0 は
FC85SCRN、席 1〜3 は FC85SCR1〜FC85SCR3。engine/src/fc85/fc85_bridge.cpp の席）。北の壁に大会のような大きな画面を 1 つ
置き、席の画を切り替えて映す（FC85BIG。卓の fc85big、台本の big）。その下の床に、輪の外の演者の fc85（席 4、FC85SCR4。
DR-019）の卓を段に向けて置く（人物はいない）。
人物（仮）は、Freedoom の IWAD のプレイヤーの絵を DOOM の協力プレイの 4 色で立たせる。すべて仮の案 [P]。
"""
import math

import stage
from stage import Map, props, rect

MM = props.MM_PER_UNIT
ZMM = props.MAP_Z_MM

C = (0, 128)                                  # 段の真ん中
STAGE_R = 176                                 # 段の半径（約 4.5 m）
POOL_R = 208                                  # 溝の外の半径
SEGS = 48                                     # 円を何角形にするか
STAGE_Z = 24                                  # 段の高さ（約 730 mm）
POOL_Z = -8
# 席 i の卓が段の真ん中から見てどの方角にあるか（度。DOOM の角度で 0 が東、90 が北）。人物はその方角に立ち、真ん中を向く
SEAT_DIR = (180, 0, 90, 270)
FRONT_R = 84                                  # 作業台の人物の側の縁の、段の真ん中からの距離（向こうの縁は 48）
PERSON_BACK = 28                              # 人物は作業台の縁から 28 手前（段の真ん中から 112）
SEAT_TEX = ("FC85SCRN", "FC85SCR1", "FC85SCR2", "FC85SCR3", "FC85SCR4")
SEAT_ACTOR = 20121                            # 人物（仮）の DoomEdNum（＋席の番号。MAPINFO.txt）
TID_SEAT = 80                                 # 席 i の卓の小物と人物の物の番号（80＋i）
LINE_SEAT = 90                                # 席 i のモニタの画面の線の id（90＋i）
# 演者の fc85（席 4。輪の外で、シーケンサが曲を流す。engine/src/fc85/fc85_bridge.cpp）：大きな画面の下の床に、段の方へ
# 画面を向けた卓を 1 つ置く（人物はいない）[P]。AUX_FRONT は作業台の段の側の縁の真ん中
AUX = 4
AUX_FRONT = (0, 540)
# 演者の卓のモニタの右（局所の +x）に、fc85 の盤の 3D の形（部品込み。art/fc85board.py）を 7 枚ばらして、作業台に外した
# 盤を積んでおくように置く [P]（ユーザー：「合体した状態もいいけど、ばらして置いた方がいいんじゃないかな」、並べすぎたら
# 「きれいに並べすぎじゃない？普通に積み上げるみたいに並べるのがいいんじゃないかな？」）。筐体の形が決まるまでの、中身を
# 見せる見本。手前の山は A の上に B を少しずらして斜めに重ね、いちばん上に音声。奥の山は DSP・Temporal・DOC。入力は右に
# 1 枚、横に向けて。盤の名前: (局所の x, y の盤の板の真ん中 mm, 回し 度, 下の盤)。回し 0 は前（KiCad の +y、入力基板の
# 端子の側）が卓の手前（南）を向き、DOOM の角度と同じく左回り。上の盤は、下の盤のいちばん高い部品の上に足で乗る高さ
# （BOARD_H。art/fc85board.py が書く「高さ」。盤の足は板の裏から 8〜9 mm）。物の引数 0 が盤（BOARDS の順。
# mod/zscript/fc85_board.zs）
BOARD_ED = 20040
BOARD_LAYOUT = {
    "a": (495, 180, -5, None),
    "b": (535, 230, 8, "a"),
    "audio": (590, 255, 27, "b"),
    "dsp": (430, 590, 4, None),
    "temporal": (445, 600, -6, "dsp"),
    "doc": (420, 585, 9, "temporal"),
    "input": (770, 545, 78, None),
}
BOARD_H = {"a": 30, "b": 25, "doc": 19, "dsp": 19, "temporal": 17, "input": 19, "audio": 19}   # 足の先から部品の上まで mm
BOARDS = ["a", "b", "doc", "dsp", "temporal", "input", "audio"]   # art/fc85board.py の BOARDS（絵の駒 A〜G）と同じ順


def board_z(b):
    """盤 b の足の先の、卓のマットの上からの高さ（mm）"""
    under = BOARD_LAYOUT[b][3]
    return 0 if under is None else board_z(under) + BOARD_H[under]

SEC_HALL = 1
SEC_STAGE = 2
SEC_SEAT = 40                                 # 席 i の卓と人物のまわりの区画のタグ（40＋i。明かり）
SEC_POOL = 50                                 # 廃液の溝
SEC_BIG = 60                                  # 大きな画面の窪み

HALL = (-640, -512, 640, 640)                 # 広間（約 32.5 m × 29 m）
CEIL = 320
PILLARS = [(x, y) for x in (-448, 448) for y in (-224, 448)]

BIG_W = 384                                   # 大きな画面の幅（約 9.8 m）
BIG_H = round(BIG_W * 9 / 16 * MM / ZMM)      # 16:9（mm で）
BIG_Z0 = 72
BIG_Y = HALL[3]

WALL = "STARTAN3"
FLOOR = "FLOOR4_8"
STAGE_FLOOR = "FLOOR7_2"
CEILT = "CEIL3_5"
TRIM = "SHAWN2"
LAMP = "TLITE6_5"
POOL_FLAT = "NUKAGE1"

# 卓の寸法（stage.py の console と同じ作り。床の高さからの相対）
SCREEN_W = stage.SCREEN_W
TOP_Z = (740 + 3) / ZMM                       # マットの上の高さ
SCREEN_Z0 = TOP_Z + props.MON_SCREEN_Z0 / ZMM
SCREEN_Z1 = SCREEN_Z0 + props.MON_SCREEN[1] / ZMM
MON_Y = 100 / MM + (props.MON_D / 2) / MM     # モニタの真ん中（局所の y）
SCREEN_Y = round(MON_Y - props.MON_GLASS_X / MM - 0.25, 2)   # 画面の線（ガラスの 0.25 単位前）

UNIT = {0: (1, 0), 90: (0, 1), 180: (-1, 0), 270: (0, -1)}


def seat_dir(i):
    """席 i の卓の方角（段の真ん中から見た向き。局所の y はその逆を向く）。演者の卓は南の席と同じ向き（局所の y が北、
    画面が南の段を向く）"""
    return 270 if i == AUX else SEAT_DIR[i]


def place(i):
    """席 i の卓の局所の座標（原点は作業台の人物の側の縁の真ん中、x は人物の右、y は人物から段の真ん中へ）を広間の座標にする
    関数。90 度ずつしか回さないので、軸に沿った辺は軸に沿ったまま"""
    th = seat_dir(i)
    ux, uy = UNIT[th]
    c, s = UNIT[(th + 90) % 360]
    ox, oy = AUX_FRONT if i == AUX else (C[0] + ux * FRONT_R, C[1] + uy * FRONT_R)

    def f(x, y):
        return (round(ox + c * x - s * y, 3), round(oy + s * x + c * y, 3))
    return f


def circle(r):
    """段の真ん中のまわりの時計回りの多角形"""
    return [(round(C[0] + r * math.cos(-2 * math.pi * k / SEGS), 3),
             round(C[1] + r * math.sin(-2 * math.pi * k / SEGS), 3)) for k in range(SEGS)]


def console(m, i, floor, light, tag):
    """席 i の作業台・モニタ・fc85 と、モニタの画面の線。作業台の多角形を返す（外の区画の穴にする）"""
    f = place(i)
    th = seat_dir(i)
    bench = [f(x, y) for x, y in rect(-36, 0, 36, 36)]
    screen = [f(x, y) for x, y in rect(-SCREEN_W / 2, SCREEN_Y, SCREEN_W / 2, SCREEN_Y + 3)]
    sy = round(240 / (SCREEN_Z1 - SCREEN_Z0), 3)
    edge = {"mid2": SEAT_TEX[i], "front": True, "scalex_mid": 320 / SCREEN_W, "scaley_mid": sy,
            "offsety_mid": round(SCREEN_Z0 * sy, 2), "dontpegbottom": True, "light_mid": 255,
            "lightabsolute_mid": True, "blockhitscan": True, "id": LINE_SEAT + i}
    solid = {k: {"solid": True} for k in range(4)}
    m.add(bench, floor, CEIL, STAGE_FLOOR, CEILT, light, WALL, tag=tag, edges=solid,
          holes=[(screen, {"edges": {0: edge}})])
    m.add(screen, floor, CEIL, STAGE_FLOOR, CEILT, light, WALL, tag=tag)
    ed = {n: v[1] for n, v in props.MODELS.items()}
    tid = TID_SEAT + i
    for name, (x, y) in (("bench", (0, 450 / MM)), ("monitor", (0, MON_Y)),
                         ("fc85", (-(props.MON_W / 2) / MM - 2 - 215 / MM, 1.5 + 155 / MM))):
        px, py = f(x, y)
        m.thing(px, py, ed[name], angle=th, z=TOP_Z if name != "bench" else 0, tid=tid)
    return bench


def versus_map():
    m = Map()
    x0, y0, x1, y1 = HALL

    # ---- 段の上：席ごとの区画（卓、人物の上の明かり）
    strips = []
    for i in range(4):
        f = place(i)
        tag = SEC_SEAT + i
        bench = console(m, i, STAGE_Z, 192, tag)
        lamp = [f(x, y) for x, y in rect(-32, -60, 32, -4)]
        strip = [f(x, y) for x, y in rect(-40, -64, 40, 40)]
        m.add(strip, STAGE_Z, CEIL, STAGE_FLOOR, CEILT, 192, WALL, tag=tag, holes=[(bench, {}), (lamp, {})])
        m.add(lamp, STAGE_Z, CEIL - 8, STAGE_FLOOR, LAMP, 192, WALL, upper=TRIM, tag=tag)
        px, py = f(0, -PERSON_BACK)
        m.thing(px, py, SEAT_ACTOR + i, angle=(SEAT_DIR[i] + 180) % 360, tid=TID_SEAT + i)
        strips.append((strip, {}))

    # ---- 丸い段と、まわりの溝（緑の廃液）
    inner, outer = circle(STAGE_R), circle(POOL_R)
    m.add(inner, STAGE_Z, CEIL, STAGE_FLOOR, CEILT, 160, WALL, lower=TRIM, tag=SEC_STAGE, holes=strips)
    m.add(outer, POOL_Z, CEIL, POOL_FLAT, CEILT, 200, TRIM, tag=SEC_POOL, holes=[(inner, {})])

    # ---- 演者の fc85 の卓（大きな画面の下の床。まわりの区画に明かり。卓と画面は席 4 が動くまで隠れる）
    f = place(AUX)
    tag = SEC_SEAT + AUX
    bench = console(m, AUX, 0, 176, tag)
    lamp = [f(x, y) for x, y in rect(-32, -56, 32, -8)]
    aux_area = [f(x, y) for x, y in rect(-48, -64, 48, 48)]
    m.add(aux_area, 0, CEIL, STAGE_FLOOR, CEILT, 176, WALL, tag=tag, holes=[(bench, {}), (lamp, {})])
    m.add(lamp, 0, CEIL - 8, STAGE_FLOOR, LAMP, 176, WALL, upper=TRIM, tag=tag)
    for b, (x, y, rot, _) in BOARD_LAYOUT.items():   # 席 4 が動くまで卓と一緒に隠れる
        bx, by = f(x / MM, y / MM)
        m.thing(bx, by, BOARD_ED, angle=(seat_dir(AUX) + rot) % 360, z=round(TOP_Z + board_z(b) / ZMM, 3),
                tid=TID_SEAT + AUX, arg0=BOARDS.index(b))

    # ---- 北の壁の大きな画面（窪み。画面は窪みの奥の片面の線。960×540 の FC85BIG）
    edge = {"mid": "FC85BIG", "scalex_mid": 960 / BIG_W, "scaley_mid": round(540 / BIG_H, 4)}
    m.add(rect(-BIG_W / 2, BIG_Y, BIG_W / 2, BIG_Y + 8), BIG_Z0, BIG_Z0 + BIG_H, "FLAT18", "FLAT18", 255,
          TRIM, lower=TRIM, upper=TRIM, tag=SEC_BIG, edges={0: edge})

    # ---- 広間（段と溝、柱は穴）
    holes = [(outer, {}), (aux_area, {})]
    for x, y in PILLARS:
        holes.append((rect(x - 16, y - 16, x + 16, y + 16), {"mid": "SUPPORT3"}))
    m.add(rect(x0, y0, x1, y1), 0, CEIL, FLOOR, CEILT, 144, WALL, tag=SEC_HALL, holes=holes)

    # 人の始まり：南の端で北を向く（カメラは台本のショットで動かす）
    m.thing(0, y0 + 64, 1, angle=90)
    return m.build()


if __name__ == "__main__":
    # 座標のめやす（台本のショットを書くとき）
    for i in range(4):
        f = place(i)
        print(f"席 {i}: 人物 {f(0, -PERSON_BACK)}、画面の線の真ん中 {f(0, SCREEN_Y)}、"
              f"画面の高さ {STAGE_Z + (SCREEN_Z0 + SCREEN_Z1) / 2:.1f}")
    f = place(AUX)
    print(f"演者の fc85：画面の線の真ん中 {f(0, SCREEN_Y)}、画面の高さ {(SCREEN_Z0 + SCREEN_Z1) / 2:.1f}")
    for b, (x, y, rot, _) in BOARD_LAYOUT.items():
        print(f"fc85 の盤 {b}：真ん中 {f(x / MM, y / MM)}、回し {rot}、足の先 {TOP_Z + board_z(b) / ZMM:.2f}")
    print(f"卓の上 {TOP_Z:.1f}")
    print(f"大きな画面：x {-BIG_W / 2}〜{BIG_W / 2}、y {BIG_Y}、z {BIG_Z0}〜{BIG_Z0 + BIG_H}")
    versus_map()
