# 場面と演出の足し方

どの見本も、2026年12月24日に動かして確かめた。上から順に手軽。まず 1〜3（台本だけ）で足りないかを考える。
手順（`light`・`cam` など）の一覧は `stage/mod/fc85cues.txt` の頭（「場面の手順」と「対戦の舞台の手順」）、行う所は `stage/mod/zscript/fc85_cues.zs` の `Exec`。

長さの単位は横が約 2.5 cm、高さが約 3 cm。段の真ん中が (0, 128)、広間は x −640〜640・y −512〜640・高さ 320。北（y が大きい方）の壁に大きな画面。
ほかの座標は `py stage/map/versus_map.py` が出す。

## 1. 章の中に出来事を足す（台本）

`flow vs2` の中の、その章の `bar 小節 手順` の行。小節は章の頭から 0 で数え、`72.5` のように書くと小節の途中（0.25 が 1 拍）。

```
    bar 40 blackout 2                 2 拍だけ広間を暗く（自分で戻る。fc85 の画は残る）
    bar 40 mix 0.8 4                  4 拍かけて fc85 の画を前に（0 が DOOM だけ、0.5 で両方、1 が fc85 だけ。戻らない）
    bar 40.5 white                    白く光る（自分で戻る）
    bar 40.5 cut vs_top               カメラを切る
    bar 40.5 tint hall 20b8ff t=2     2 秒かけて光の色を変える（戻らない）
    every 4 from=41 until=48 hit 0    4 小節ごとに、席 0 の人物が卓を叩く
```

- 光・色・`pulse`・`flicker` は、変えたら次に変えるまで残る。出来事の終わりに、元の値へ戻す行も書く。
- 似た手順は、ほかの章の行を探して写すのが早い。
- 1 小節は 240 ÷ BPM 秒（4 章で約 1.8 秒）。上の例を見るのは `py app/main.py --shots c4 --bar 40 --at 0.3,1.1,2,5`。
- `blackout` は拍から数えた時間で終わるので、同じ小節でカメラを切る行より 1 コマ早く灯りが戻ることがある。隠したいときは少し長くする。

## 2. ショットを足す（台本）

```
# 何が写るか、1 行で
shot vs_mine
  key -300 -200 60 fov=70
  key -120 -140 60 t=8
  look 0 128 60
  sweep                              着いたら止まらず、行って戻り続ける
end
```

- `key x y 高さ` を並べると、その間を `t=` 秒で動く。`look` の点を見続ける。水平に見る決まりなので、`look` の高さは効かない。真上や見下ろしにするときは `vs_top` を見る。
- **止まるカメラは作らない**（人が見て決めた）。`sweep` を付けるか、`key` が 1 つなら `arc 12 7`（`look` の点のまわりを 12 度、7 秒で左右に振れ続ける）を付ける。
- 画角を狭めて寄るだけの見せ方もしない（人が見て、いい演出にならないと決めた）。寄りたいときは、カメラが動いて近づくか、fc85 の画を混ぜる。
- fc85 の画だけのショットは `scr_a`・`scr_b`・`scr_ab`。カメラと同じに `cam`・`cut`・`bank` に書ける。
- 位置は、操作盤の「飛んで探す」で動いて「今の位置を出す」を押すと、`key` の行で出る。
- 章の自動の切り替えに混ぜるときは `bank` の行の枠を入れ替える。枠の順は役が決まっている（1 引き、2 二人、3 A の側、4 B の側、5 fc85 の A の画、6 B の画、7 2 台の画、8 見せ物）。自動で切る長さは 2 小節より短くしない。
- 見るのは `py app/main.py --still vs_mine --chapter c4`。

## 3. 場面を足す（台本）

まとまった出来事に名前を付けたもの。上から順に行い、`wait 秒` で待つ。

```
scene mine 題
  blackout 1
  cut vs_corner
  wait 4
  white
  cut vs_low
end
```

試すのは `py app/main.py --do "scene mine" --at 1,3,6`。操作盤の「場面」にも出る。章に入れるときは、

```
    bar 40 bank clash2 0                       カメラの自動の切り替えを止める
    bar 40 scene mine
    bar 46 bank clash2 4,2,2 shuffle         終わったら戻す（その章の元の行を写す）
```

- 自動の切り替えを止めないと、場面のカメラが途中で奪われる。VJ が手で持っている間は、`cut`・`cam`・`mix`・`bank` のどれでも画は替わらない（自動に戻すと効く）。
- 場面が走っていても、章の `bar` の行は止まらない。場面の間にある行とぶつからないかを見る。
- `wait` は秒なので、テンポが変わるとずれる。また `--bar` で途中から始めると、それより前の場面はやり直されない。拍に合わせたいものと、後に残るものを変えるものは、場面でなく `bar` の行で書く。
- 音が切れる手順（`cart`・`power`・`prog`・`clock stop`）を入れない。前の形の場面（`ch1`〜`ch7`・`dg1` など）を丸ごと写すと入ることがある。

## 4. 別の場所を足す（マップ）

同じマップの、広間から離れた所に部屋を作り、カメラだけを移す。マップを移ると 2 台の fc85 が止まるので、しない。

`stage/map/annex.py`（新しいファイル）：

```python
"""離れの部屋：広間の東に、つながっていない小さな部屋を 1 つ置く。東の壁が、席 0（A）の fc85 の画面。"""
from stage import rect

TAG = 100                                     # 光の組の番号（台本の group annex 100）
ROOM = (1024, -128, 1408, 128)                # 西、南、東、北


def add(m):
    x0, y0, x1, y1 = ROOM
    # 画面の絵は 320×240。辺の番号は rect の順（0 北、1 東、2 南、3 西）
    w, h = y1 - y0, 160
    screen = {"mid": "FC85SCRN", "scalex_mid": 320 / w, "scaley_mid": 240 / h, "light_mid": 255, "lightabsolute_mid": True}
    m.add(rect(*ROOM), 0, h, "FLOOR4_8", "CEIL3_5", 96, "STARTAN3", tag=TAG, edges={1: screen})
```

`stage/map/versus_map.py` で `import annex` し、`return m.build()` の前で `annex.add(m)` を呼ぶ。台本の頭に `group annex 100`、ショットは

```
shot vs_annex
  key 1060 -60 56 fov=80
  key 1230 -10 56 t=8
  look 1408 0 80
end
```

- 画面の絵の名前：席 0 が `FC85SCRN`、席 1 が `FC85SCR1`、大きな画面が `FC85BIG`（960×540）。
- 番号は区画・物・線で別々に数える。今使っているのは、区画（`tag`。台本の `group` が呼ぶ）が 1・2・40〜44・50・60、物（`tid`）が 80〜84、線（`id`）が 90〜94。
  足すときは、どれも 100 から取り、使った番号を提案メモに書く。先に足した人がいないかは、台本の頭の `group` の行と `stage/map/` を見る。
- 灯りの面の絵は 64 単位の升目に合わせて貼られるので、区画の角を 64 の倍数に置かないと絵が切れる。
- 灯りを順に走らせる手順はまだない。灯りごとに区画を分けて番号を付け、5 のやり方で `FC85Stage` の `FadeLight(番号, 明るさ, 秒)` を拍で動かす。
- 区画は時計回りに書く。部屋の中に物を立てるときは `holes`。書き方は `stage/map/stage.py` の頭。
- 壁と床の絵は Freedoom のもの（`STARTAN3` など、DOOM II と同じ名前）か `stage/mod/textures`・`flats` のもの。
- 小物は `m.thing(x, y, 番号)`。番号は `stage/mod/MAPINFO.txt` の `DoomEdNums`。

## 5. 音に応えて動く物を足す（ZScript）

新しいファイル `stage/mod/zscript/fc85_ring.zs`。段の上を回る 12 個の火の玉が、拍の頭で広がる。

```
class FC85RingBall : Actor
{
	Default
	{
		+NOBLOCKMAP
		+NOGRAVITY
		+NOINTERACTION
		+BRIGHT
		RenderStyle "Add";
		Scale 0.6;
	}
	States
	{
	Spawn:
		BAL1 AB 4;      // Freedoom の火の玉
		Loop;
	}
}

class FC85Ring play
{
	const COUNT = 12;
	Actor ball[12];
	double amt, to, step;        // 出ている量 0〜1

	void Show(bool on, double sec)
	{
		to = on ? 1 : 0;
		step = 1. / max(sec * TICRATE, 1.);
	}

	void Tick()
	{
		amt = to > amt ? min(amt + step, to) : max(amt - step, to);
		double clock = FC85.ClockHeard();                              // 聞こえている所。1 拍 24、止まっていれば負
		double beat = clock >= 0 ? clock / 24. : level.maptime / 17.5;
		double hit = 1 - (beat - floor(beat));                         // 拍の頭で 1、次の拍へ向けて 0
		for (int i = 0; i < COUNT; i++)
		{
			if (amt <= 0)
			{
				if (ball[i]) ball[i].Destroy();
				continue;
			}
			double a = i * 360. / COUNT + beat * 22.5;                 // 4 小節で 1 周
			double r = 150 + 40 * hit * hit;
			Vector3 p = (cos(a) * r, 128 + sin(a) * r, 120 + 20 * sin(a * 2));   // 段の真ん中は (0, 128)
			if (!ball[i]) ball[i] = Actor.Spawn("FC85RingBall", p);
			ball[i].SetOrigin(p, true);
			ball[i].Alpha = amt;
		}
	}
}
```

台本から呼べるようにつなぐ（4 か所）：

| ファイル | 足す行 |
|---|---|
| `stage/mod/zscript.zs` | `#include "zscript/fc85_ring.zs"` |
| `zscript/fc85_handler.zs` のフィールド（`FC85Viz viz;` の隣） | `FC85Ring ring;` |
| 同じく `WorldLoaded`（`viz.Init();` の後）と `WorldTick`（`viz.Tick();` の後） | `ring = new("FC85Ring");` と `ring.Tick();` |
| `zscript/fc85_cues.zs` の `Exec`（`v == "viz"` の行の前） | `else if (v == "ringfire" && n >= 1) h.ring.Show(!(st.args[0] ~== "off"), n >= 2 ? Num(st.args[1]) : 0);` |

これで台本と操作盤から `ringfire on 1`・`ringfire off 2` で出し入れできる。`ring` は MIDI の輪の手順なので使わない（手順の名前が重なると、先にある方だけが効く）。

音の大きさは `FC85.AudioLevel()`（全体、0〜1）、`FC85.AudioBand(0〜15)`（40 Hz〜12 kHz の 16 の帯）。曲の中ではどの帯もほぼ同じ大きさなので、
遅い平均からの立ち上がりを使うと、よく動く（`fc85_viz.zs` の `Tick`）。

- `Stop`・`Loop`・`Wait` などは ZScript の決まった語なので、関数や変数の名前にしない（わかりにくい誤りが出る）。
- 毎コマ動かす物は、作り直さず、作っておいて動かす。
- 出していない間は、物を消して何もしない。`Tick` は 20 分ずっと呼ばれる。
- 章の頭から始め直しても正しい見た目になるように、使う章の頭に `ringfire off` の行を書く。

## 6. 絵を足す

- 壁や看板：`stage/mod/textures/` に PNG。名前は英数字の大文字 8 字まで。マップと ZScript からその名前で呼ぶ。床と天井は `flats/`。
- 物の絵：`stage/mod/sprites/` に PNG（`名前4字＋コマ＋向き`、例 `F8XXA0.png`）。
- 3D の形：`stage/mod/models/` に OBJ と PNG、`stage/mod/MODELDEF.txt` に 1 つ足す。すでにある小物が手本。三角形は数百までを目安に [P]。
- 色の数を減らし、点を粗くすると DOOM の画に馴染む。元の絵の描き方（色の数、輪郭）を隣に並べて見比べる。

## 7. 画面全体にかける

`comp on|off [秒]` と `compmap`（どの音の特徴で、どれだけ崩れるか）が台本にある。本番では、別のプログラムが画面の全部を映像信号の回路の計算に
通し、`compmap` の値がその回路の値になる（`noise` 線の雑音、`hum` うなり、`tear`・`jitter` 水平の同期のずれ、`roll` 縦に流れる速さ、`chroma` 色の位相、`color` 色ずれ、`cable` 線の反射、`buzz` うなりの倍音）。
ここで見えるのは質感だけの近似（`stage/mod/shaders/fc85comp.fp`）で、`tear`・`jitter`・`roll`・`color`・`cable` は見えない。値は書いておけて、見え方は本体の側で確かめる。

崩れは、回路の計算から出たものだけを見せる決まり。グリッチ風の後処理や、ゲームの演出として描いた乱れは足さない。ほかの後処理を足したいときは、先に案を書く。本番では DOOM の画を別のプログラムが受け取って映すので、順番を相談したい。

## 8. VJ が呼べるようにする

台本の `vj btn 番号 @面 動作` の行。面は `tap`（叩く線）・`cam`（カメラ）・`scene`（Shift を押しながら）。`do 手順` と書けば、どの手順も割り当てられる。
8 つのボタンはどの面も埋まっているので、何と入れ替えるかを提案メモに書く。LED の行（`led vj btn …`）も合わせて直す。

## 渡す前の見直し

- 直す前と後の写真を、同じ小節・同じ秒で並べたか（`--tag 前`、`--tag 後 --vs 前`）。
- 章の頭から通しても、途中（`--bar`）から始めても、同じ画になるか。
- 出来事の後に、光・色・カメラの組・足した物が元に戻るか。
- 「台本の誤り」が出ていないか。`--perf` は前と比べてどうか。
