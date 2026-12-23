"""対戦の舞台の音の球（DR-020 [P]。mod/zscript/fc85_viz.zs の FC85Viz）のポリゴンの形と色を書く。uzdoom.py の pk3 が
pk3 に入れる（リポジトリには入れない）。

球は正二十面体を 2 回割った 320 面のローポリの球（頂点 162）。音で頂点が半径の向きに動き、球がぐにゃぐにゃ歪む。
UZDoom で 1 つのモデルの頂点を毎 tic 動かす口は骨しかないので、頂点ごとに骨を 1 本持たせた IQM に書く。骨はすべて原点に
置く（向きなし、大きさ 1）。こうすると、ZScript の SetBoneTranslation の移しが、そのまま頂点の動き（IQM の座標。
x 東、y 北、z 上で、角 0 の物では世界の向きと同じ）になる。面は頂点を分けて持ち（面ごとの法線）、角ばった面に見せる。

見た目の型（LOOKS。台本の viz の look=）：
- 金属の型：絵は面ごとの金属の色と、DOOM の壁の絵のような細かい汚れ。models/viz/gldefs.txt が材質の
  シェーダ mod/shaders/fc85metal.fp を掛け、面の向き（骨で歪んだ後）と見る向きで、作り物の景色の映り込みを描く。
  rust（錆びた青銅）・doom（鈍い鋼）と、DOOM のパレットの色の段を下から上へのグラデーションにした fire（既定。炎：黄 →
  橙 → 赤 → 暗い赤）・nukage（毒の緑：明るい緑 → 暗い緑）・flesh（肉：暗い赤 → 淡い桃）・tech（青：濃い紺 → 淡い青）は
  地獄の照り返し（グラデーションの型は熾火：暗い地に、映り込みの明るい所だけがその面の色で、音に合わせて光る）（真下から溶岩の赤橙、赤い灯、ゆらぎ）、chrome は明るいスタジオ。どれも最後に色を DOOM の 256 色の
  パレット（Freedoom の PLAYPAL）に落とす（色の表 textures/F8VPAL.png）
- flat：シェーダなし。面の陰を絵に焼く（下のマゼンタから上のシアンへ 8 段の色 × 決まった光の向き（南西の上から）との
  角で 6 段の濃さ）
どちらも、面ごとに絵の升（高さの段 × 濃さの段）の中の三角に貼る。縁は描かない（網目に見えるので）。

- models/viz/blob.iqm         球（骨 162 本）
- textures/F8VB<型>.png       型ごとの升の絵（8 × 6、1 升 16 画素。名前は TEXNAME。材質を掛けるには、GLDEFS を読む前に
                              絵になっている textures/ の短い名前が要る）
- textures/F8VPAL.png         RGB（各 32 段）から DOOM のパレットのいちばん近い色への表（1024 × 32。x が青 × 32 + 赤、y が緑）
- MODELDEF.viz.txt            型ごとの物 FC85VizBlob_<型>（DECOUPLEDANIMATIONS。BaseFrame）
- models/viz/gldefs.txt       金属の型の材質（mod/GLDEFS.txt が #include で読む。根に GLDEFS.viz.txt と置くと、8 文字の名前が
                              GLDEFS.v になって読まれない）
- zscript/fc85_viz_faces.zs   頂点ごとの元の位置（単位の球の上）の表 FC85VizData と、型ごとの物の型
"""
import math
import os
import struct
import zlib

SUBDIV = 2   # 正二十面体を割る回数（2 で 320 面、頂点 162）
COLORS = [   # flat の型の色。下（低い音）から上（高い音）へ
    (255, 60, 200), (225, 70, 255), (165, 90, 255), (105, 110, 255),
    (60, 150, 255), (40, 200, 255), (40, 240, 240), (80, 255, 210),
]
SHADES = (0.26, 0.38, 0.5, 0.63, 0.78, 0.95)   # 光との角で選ぶ濃さ
LIGHT = (-0.45, -0.6, 0.66)        # 光の来る向き（南西の上）
CELL = 16
TRI = ((1.5, 14.5), (14.5, 14.5), (8.0, 1.5))   # 升の中の三角（画素）
LUT = 32                           # パレットの表の段


def _lerp(a, b, u):
    return tuple(a[i] + (b[i] - a[i]) * u for i in range(3))


# グラデーションの型の色：DOOM のパレット（Freedoom の PLAYPAL）の色の段から 8 つ、下（低い音）から上（高い音）へ。
# 番号は PLAYPAL の何番目か
RAMPS = {
    "fire": [(228, 0xffff6b), (213, 0xffa35b), (215, 0xff7f1b), (218, 0xdf670f),
             (176, 0xff0000), (180, 0xcb0000), (184, 0x9b0000), (188, 0x670000)],
    "nukage": [(112, 0x77ff6f), (114, 0x67df5f), (116, 0x5bbf4f), (118, 0x4b9f3f),
               (120, 0x3f832f), (122, 0x2f6323), (124, 0x1f4317), (126, 0x13230b)],
    "flesh": [(44, 0x530707), (40, 0x6b0f0f), (36, 0x831f1f), (32, 0x9b3333),
              (28, 0xb34f4f), (24, 0xcb6b6b), (20, 0xe78f8f), (17, 0xf7abab)],
    "tech": [(206, 0x00006b), (204, 0x00009b), (202, 0x0000cb), (200, 0x0000ff),
             (198, 0x3737ff), (196, 0x7373ff), (194, 0xababff), (193, 0xc7c7ff)],
}


def _ramp(name):
    """高さの段 h（0〜1）でその段の色、濃さの段 s で面ごとに 0.72〜1 倍"""
    def tint(h, s):
        _, rgb = RAMPS[name][min(int(h * len(RAMPS[name])), len(RAMPS[name]) - 1)]
        k = min(1.0, 0.72 + 0.34 * s)
        return tuple(((rgb >> sh) & 255) / 255 * k for sh in (16, 8, 0))
    return tint


# 見た目の型 [P]：shader（金属の材質を掛けるか）、defines（fc85metal.fp の切り替え）、tint（高さの段 0〜1 と濃さの段 0〜1
# から金属の色。濃さの段で面ごとに少し違えて、隣の面と映り込みの明るさを変える）、grit（汚れの深さ）
LOOKS = {
    "doom": dict(shader=True, defines=["ENV_HELL", "PALETTE"], grit=0.22,
                 tint=lambda h, s: _lerp((0.48, 0.48, 0.48), (0.72, 0.72, 0.70), s)),
    "rust": dict(shader=True, defines=["ENV_HELL", "PALETTE"], grit=0.3,
                 tint=lambda h, s: _lerp((0.50, 0.32, 0.18), (0.74, 0.52, 0.30), s)),
    "chrome": dict(shader=True, defines=["PALETTE"], grit=0.12,
                   tint=lambda h, s: _lerp((0.60, 0.62, 0.66), (0.86, 0.88, 0.92), s)),
    "fire": dict(shader=True, defines=["ENV_HELL", "EMBER", "LIFT", "PALETTE"], grit=0.26, tint=_ramp("fire")),
    "nukage": dict(shader=True, defines=["ENV_HELL", "EMBER", "PALETTE"], grit=0.26, tint=_ramp("nukage")),
    "flesh": dict(shader=True, defines=["ENV_HELL", "EMBER", "PALETTE"], grit=0.26, tint=_ramp("flesh")),
    "tech": dict(shader=True, defines=["ENV_HELL", "EMBER", "PALETTE"], grit=0.26, tint=_ramp("tech")),
    "flat": dict(shader=False, defines=[], grit=0.0,
                 tint=lambda h, s: tuple(c / 255 * SHADES[round(s * (len(SHADES) - 1))]
                                         for c in COLORS[min(int(h * len(COLORS)), len(COLORS) - 1)])),
}
DEFAULT_LOOK = "fire"   # ユーザーが決めた（2026-12-15、DR-021）
TEXNAME = {"doom": "F8VBDOOM", "rust": "F8VBRUST", "chrome": "F8VBCHRM", "fire": "F8VBFIRE", "nukage": "F8VBNUKE",
           "flesh": "F8VBFLSH", "tech": "F8VBTECH", "flat": "F8VBFLAT"}   # 絵の短い名前（textures/）
PALNAME = "F8VPAL"


# ---- 形

def norm(p):
    ln = math.sqrt(sum(x * x for x in p))
    return tuple(x / ln for x in p)


def sub(a, b):
    return tuple(a[i] - b[i] for i in range(3))


def cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def dot(a, b):
    return sum(a[i] * b[i] for i in range(3))


def icosphere(subdiv=SUBDIV):
    """単位の球の上の頂点と、外を向いた面（頂点の番号 3 つ）。z が上"""
    t = (1 + math.sqrt(5)) / 2
    v = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t),
         (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
    v = [norm(p) for p in v]
    f = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6),
         (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10),
         (8, 6, 7), (9, 8, 1)]
    for _ in range(subdiv):
        mid = {}

        def half(a, b):
            k = (min(a, b), max(a, b))
            if k not in mid:
                v.append(norm([(v[a][j] + v[b][j]) / 2 for j in range(3)]))
                mid[k] = len(v) - 1
            return mid[k]

        nf = []
        for a, b, c in f:
            ab, bc, ca = half(a, b), half(b, c), half(c, a)
            nf += [(a, ab, ca), (b, bc, ab), (c, ca, bc), (ab, bc, ca)]
        f = nf
    v = [(p[0], -p[2], p[1]) for p in v]   # y が上の式を z が上に（右手のまま）
    out = []
    for a, b, c in f:
        n = cross(sub(v[b], v[a]), sub(v[c], v[a]))
        cen = [(v[a][i] + v[b][i] + v[c][i]) / 3 for i in range(3)]
        out.append((a, b, c) if dot(n, cen) > 0 else (a, c, b))
    return v, out


def face_cell(v, face, idx):
    """面の升：高さの段（重心の高さ）と濃さの段（光との角。面ごとに少し揺らす）"""
    pa, pb, pc = (v[i] for i in face)
    cen = tuple((pa[i] + pb[i] + pc[i]) / 3 for i in range(3))
    n = norm(cross(sub(pb, pa), sub(pc, pa)))
    color = max(0, min(len(COLORS) - 1, int((cen[2] / math.sqrt(dot(cen, cen)) + 1) / 2 * len(COLORS))))
    lit = 0.5 + 0.5 * dot(n, norm(LIGHT))   # 裏も少し明るく（半分のランバート）
    lit += ((idx * 7919) % 13 - 6) * 0.025   # 面ごとの揺れ（隣の面と濃さが違い、ローポリの面が並んで見えるよう）
    shade = max(0, min(len(SHADES) - 1, int(lit * len(SHADES))))
    return color, shade, n


# ---- 絵

def png(w, h, px):
    raw = b"".join(b"\0" + bytes(px[y * w * 3:(y + 1) * w * 3]) for y in range(h))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def _hash(x, y, k):
    n = (x * 374761393 + y * 668265263 + k * 2147483647) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFF) / 65535.0


def skin(look):
    """高さの段 × 濃さの段の升。升はまるごと 1 色（にじんでも同じ色）に、DOOM の壁の絵のような画素の汚れ（明暗の粒と、
    ところどころの暗いしみ）を重ねる"""
    d = LOOKS[look]
    tint, grit = d["tint"], d["grit"]
    w, h = CELL * len(COLORS), CELL * len(SHADES)
    px = bytearray(w * h * 3)
    for ci in range(len(COLORS)):
        for si in range(len(SHADES)):
            base = tint((ci + 0.5) / len(COLORS), si / (len(SHADES) - 1))
            for y in range(CELL):
                for x in range(CELL):
                    gx, gy = ci * CELL + x, si * CELL + y
                    k = 1.0
                    if grit:
                        k = 1 - grit * 0.5 + grit * _hash(gx, gy, 1)                 # 粒
                        if _hash(gx // 3, gy // 3, 2) > 0.86:                         # しみ（3 画素の塊）
                            k *= 1 - grit * 1.4
                    i = (gy * w + gx) * 3
                    px[i:i + 3] = bytes(max(0, min(255, int(c * k * 255 + 0.5))) for c in base)
    return png(w, h, px)


def playpal(iwad):
    """WAD の PLAYPAL の始めの 256 色"""
    with open(iwad, "rb") as fh:
        data = fh.read()
    num, ofs = struct.unpack_from("<ii", data, 4)
    for i in range(num):
        pos, size, name = struct.unpack_from("<ii8s", data, ofs + 16 * i)
        if name.rstrip(b"\0") == b"PLAYPAL":
            raw = data[pos:pos + 768]
            return [tuple(raw[j * 3:j * 3 + 3]) for j in range(256)]
    raise ValueError("PLAYPAL がない：" + iwad)


def palette_lut(pal):
    """RGB（各 LUT 段）→ パレットのいちばん近い色（人の目に近い重み）。x = 青 × LUT + 赤、y = 緑"""
    w, h = LUT * LUT, LUT
    try:
        import numpy as np
        p = np.array(pal, dtype=np.float64)
        lv = np.arange(LUT) * 255.0 / (LUT - 1)
        b, g, r = np.meshgrid(lv, lv, lv, indexing="ij")   # [b, g, r]
        q = np.stack([r, g, b], axis=-1).reshape(-1, 1, 3)
        wt = np.array([0.30, 0.59, 0.11])
        best = np.empty(q.shape[0], dtype=np.int64)
        for s in range(0, q.shape[0], 4096):
            dd = (((q[s:s + 4096] - p[None]) ** 2) * wt).sum(-1)
            best[s:s + 4096] = dd.argmin(-1)
        col = p[best].reshape(LUT, LUT, LUT, 3).astype(np.uint8)   # [b, g, r]
        img = col.transpose(1, 0, 2, 3).reshape(LUT, LUT * LUT, 3)   # [g, b*LUT + r]
        return png(w, h, bytearray(img.tobytes()))
    except ImportError:
        px = bytearray(w * h * 3)
        lv = [i * 255.0 / (LUT - 1) for i in range(LUT)]
        for bi in range(LUT):
            for gi in range(LUT):
                for ri in range(LUT):
                    c = (lv[ri], lv[gi], lv[bi])
                    best = min(pal, key=lambda q: 0.30 * (q[0] - c[0]) ** 2 + 0.59 * (q[1] - c[1]) ** 2
                               + 0.11 * (q[2] - c[2]) ** 2)
                    i = (gi * w + bi * LUT + ri) * 3
                    px[i:i + 3] = bytes(best)
        return png(w, h, px)


# ---- IQM（版 2）

def iqm():
    v, faces = icosphere()
    W, H = CELL * len(COLORS), CELL * len(SHADES)
    pos, uv, nrm, bone = [], [], [], []
    tris = []
    for fi, face in enumerate(faces):
        color, shade, n = face_cell(v, face, fi)
        for k, vi in enumerate(face):
            pos.append(v[vi])
            uv.append(((color * CELL + TRI[k][0]) / W, (shade * CELL + TRI[k][1]) / H))   # IQM の v は上から
            nrm.append(n)
            bone.append(vi)
        tris.append((3 * fi, 3 * fi + 1, 3 * fi + 2))
    nv, nt, nj = len(pos), len(tris), len(v)
    assert nj <= 256

    text = b"\0blob\0blob.png\0"
    name_mesh, name_mat = 1, 6
    joint_names = []
    for i in range(nj):
        joint_names.append(len(text))
        text += f"v{i}\0".encode()
    while len(text) % 4:
        text += b"\0"

    HEADER = 16 + 27 * 4
    ofs_text = HEADER
    ofs_meshes = ofs_text + len(text)
    meshes = struct.pack("<6I", name_mesh, name_mat, 0, nv, 0, nt)
    ofs_va = ofs_meshes + len(meshes)
    arrays = [(0, 7, 3, b"".join(struct.pack("<3f", *p) for p in pos)),
              (1, 7, 2, b"".join(struct.pack("<2f", *t) for t in uv)),
              (2, 7, 3, b"".join(struct.pack("<3f", *n) for n in nrm)),
              (4, 1, 4, b"".join(struct.pack("<4B", b, 0, 0, 0) for b in bone)),
              (5, 1, 4, b"".join(struct.pack("<4B", 255, 0, 0, 0) for _ in bone))]
    ofs_data = ofs_va + 20 * len(arrays)
    va, blobs = b"", b""
    for typ, fmt, size, data in arrays:
        va += struct.pack("<5I", typ, 0, fmt, size, ofs_data + len(blobs))
        blobs += data
    ofs_tris = ofs_data + len(blobs)
    tri_data = b"".join(struct.pack("<3I", *t) for t in tris)
    ofs_adj = ofs_tris + len(tri_data)
    adj_data = struct.pack("<I", 0xFFFFFFFF) * (3 * nt)
    ofs_joints = ofs_adj + len(adj_data)
    joints = b"".join(struct.pack("<Ii3f4f3f", joint_names[i], -1, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1) for i in range(nj))
    end = ofs_joints + len(joints)
    # 見出し：版、大きさ、印、文字、面の組、頂点の並び、三角、隣、骨、姿勢、動き、こま、境、注、拡張
    header = b"INTERQUAKEMODEL\0" + struct.pack(
        "<27I", 2, end, 0, len(text), ofs_text, 1, ofs_meshes, len(arrays), nv, ofs_va, nt, ofs_tris, ofs_adj,
        nj, ofs_joints, 0, end, 0, end, 0, 0, end, end, 0, end, 0, end)
    out = header + text + meshes + va + blobs + tri_data + adj_data + joints
    assert len(out) == end
    return out


# ---- 定義

def modeldef():
    out = "// trials/uzdoom/viz_models.py が書く。手で直さない。音の球（mod/zscript/fc85_viz.zs、DR-020）\n"
    for look in LOOKS:
        out += f"""
Model FC85VizBlob_{look}
{{
	Path "models/viz"
	Model 0 "blob.iqm"
	Skin 0 "{TEXNAME[look]}"
	Scale 1.0 1.0 1.0
	CORRECTPIXELSTRETCH
	BaseFrame
}}
"""
    return out.encode()


def gldefs(with_palette):
    out = "// trials/uzdoom/viz_models.py が書く。手で直さない。音の球の金属の型の材質（shaders/fc85metal.fp、DR-020）\n"
    for look, d in LOOKS.items():
        if not d["shader"]:
            continue
        defines = [x for x in d["defines"] if with_palette or x != "PALETTE"]
        lines = "".join(f"\n\tdefine {x}" for x in defines)
        if "PALETTE" in defines:
            lines += f'\n\ttexture paletteLut "{PALNAME}"'
        out += f"""
material texture "{TEXNAME[look]}"
{{
	shader "shaders/fc85metal.fp"{lines}
}}
"""
    return out.encode()


def zscript():
    v, faces = icosphere()
    table = ",\n\t\t\t".join(f"{p[0]:.6f}, {p[1]:.6f}, {p[2]:.6f}" for p in v)
    classes = "".join(f"class FC85VizBlob_{look} : FC85VizBlob {{}}\n" for look in LOOKS)
    names = " ".join(LOOKS)
    return f"""// trials/uzdoom/viz_models.py が書く（pk3 にだけ入る）。手で直さない。音の球（fc85_viz.zs、DR-020）

// 見た目の型ごとの物（MODELDEF.viz.txt で絵が違う）
{classes}
// 球のモデル（models/viz/blob.iqm）の頂点ごとの元の位置（単位の球の上。x 東、y 北、z 上）。骨 i が頂点 i を動かす
class FC85VizData
{{
	const VERTS = {len(v)};
	const FACES = {len(faces)};
	const LOOKS = "{names}";
	const DEFAULT_LOOK = "{DEFAULT_LOOK}";

	static Vector3 Vert(int i)
	{{
		static const double d[] = {{
			{table}
		}};
		return (d[i * 3], d[i * 3 + 1], d[i * 3 + 2]);
	}}
}}
""".encode()


def files(iwad=None):
    """pk3 の中の道 → 中身。iwad（Freedoom の WAD）があれば、その PLAYPAL からパレットの表を書き、金属の型の色を
    パレットに落とす"""
    pal = playpal(iwad) if iwad and os.path.exists(iwad) else None
    out = {"models/viz/blob.iqm": iqm(), "MODELDEF.viz.txt": modeldef(), "models/viz/gldefs.txt": gldefs(pal is not None),
           "zscript/fc85_viz_faces.zs": zscript()}
    for look in LOOKS:
        out[f"textures/{TEXNAME[look]}.png"] = skin(look)
    if pal:
        out[f"textures/{PALNAME}.png"] = palette_lut(pal)
    return out


if __name__ == "__main__":
    import sys
    fs = files(sys.argv[1] if len(sys.argv) > 1 else None)
    print({k: len(d) for k, d in fs.items()})
