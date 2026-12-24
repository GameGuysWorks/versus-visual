# versus-visual（仮）：fc85 2 台の上演の、画だけのプロジェクト

架空の 1985年のゲーム機 **fc85** を 2 台、MIDI の輪でつないで演奏する上演（20 分、2 人で操る）の、画の部分だけを切り出したもの。
舞台は UZDoom（DOOM のエンジン）の中にあり、2 台の fc85 の画面も、その中のモニタに映る本物のエミュレータの画。

- 組んだ UZDoom が入っているので、C++ を組む道具は要らない。舞台のマップ・人物・カメラ・光・画の崩れ・台本を直せる。
- 曲は決まった表のものが鳴る（音を作るのは別のプロジェクト versus-sound）。`start.bat --mute` で音なし。
- ブラウザの画面が、本番の VJ の卓（Launch Control 3）の代わりになる。

ここで試して良かったことは、本体（上演のプロジェクト）に取り込む。手順は「直したものを渡す」。

| 読むもの | 中身 |
|---|---|
| [docs/handoff.md](docs/handoff.md) | 作品の狙い、今の章立て、決まっていること、ここでできること・できないこと |
| [docs/recipes.md](docs/recipes.md) | 場面・ショット・別の場所・動く物の足し方（動く見本つき） |
| [docs/proposals/](docs/proposals/README.md) | できたものを渡すときのメモの書き方 |
| [AGENTS.md](AGENTS.md) | Claude Code・Codex などのエージェントへの手引き |

## はじめに

要るもの：Windows 10・11（64 bit）、Vulkan の動く GPU、Python 3.10 以上。あると良いもの：numpy（音の球の形と模様を直すとき）、
Pillow（写真を 1 枚に並べる。`py -m pip install pillow`）、ffmpeg（映像を録る）。

1. [**versus-visual.zip を落とす**](https://github.com/GameGuysWorks/versus-visual/releases/latest/download/versus-visual.zip)（約 57 MB。いつもいちばん新しい版）。解く。
   git で取った人は、代わりにそのフォルダで `py tools/runtime.py fetch`（同じ zip から、組んだものだけを取り出す）。
2. `start.bat` を開く。UZDoom の窓とブラウザの操作盤（http://127.0.0.1:8795/）が出て、1 章から始まる。
3. 章のボタンで好きな章へ。8 つの枠、fc85 の画、基板を叩くボタン、つまみは、本番の VJ の卓と同じもの。枠を押すか混ぜ具合を動かすと「手」になり、「自動」に戻すまで勝手には替わらない。

止めるときは、黒い窓で Ctrl+C を押す（窓を閉じたときは、UZDoom の窓も閉じる）。

## エージェントに頼む

このフォルダで Claude Code や Codex を開くと、`AGENTS.md`（`CLAUDE.md`）を読んで、作る・写真で確かめる・渡すメモを書くところまで進められる。
はじめは、たとえばこう頼む：

> AGENTS.md と docs を読んで、4 章の停電の後に、廊下のような別の場所へ 4 小節だけ移る場面を足して。写真を見せて。

見せ方を決めるのは人なので、エージェントが選んだ値には [P] が付く。写真か、`start.bat` で動かして見て、違うと思ったら言葉で直す。

## 直して見る

動かしたままファイルを保存すると、自動で効く。

| 直すもの | 効き方 |
|---|---|
| `stage/mod/fc85cues-vs.txt`（台本） | すぐ読み直して、今の章の頭から |
| ほかの `stage/`・`art/` のファイル | 組んで UZDoom に読ませ、誤りがなければ入れ替えて、今の章の頭から（約 10 秒） |

誤りは操作盤の上に、ファイルと行の番号で出る。そのときは入れ替えないので、前の画が動き続ける。

### カメラ（台本）

`shot 名前` が 1 つのショット、`bank 名前 …` が章ごとの 8 つの枠。新しい所を探すときは、操作盤の「飛んで探す」を押してから UZDoom の
窓で動く（WASD とマウス、跳ぶ・屈むで上下、左右のボタンで画角）。良い所で「今の位置を出す」を押すと、台本に写せる `key` の行が
知らせの欄に出る。もう一度「飛んで探す」で戻る。

### 章の中身（台本）

`flow vs2` の下が章。`chapter c1 …` の後の `bar 小節 手順` が、その小節で起きること。操作盤の「手順」の欄に同じ手順を打つと、その場で
試せる（例：`light hall 96`、`comp on 1`、`viz on 1 radius=40 look=fire`、`cam vs_low`）。

### 画の中身

| 直すもの | ファイル |
|---|---|
| 舞台の形・卓の並び・光の置き場所 | `stage/map/versus_map.py`（壁の絵は `stage/mod/textures`・`flats`） |
| 小物の寸法 | `art/props.py`・`stage/map/stage.py` |
| 音の球の形と模様 | `stage/map/viz_models.py`、材質は `stage/mod/shaders/fc85metal.fp`、動きは `stage/mod/zscript/fc85_viz.zs` |
| 画面全体の崩れ（コンポジット） | `stage/mod/shaders/fc85comp.fp`、値は台本の `compmap` |
| 人物 | `stage/mod/zscript/fc85_versus.zs`（絵は Freedoom の人物の色替え） |
| カメラの動きと VJ の卓 | `stage/mod/zscript/fc85_vj.zs` |

`fc85comp.fp` の計算は、本番では客席の画面になる別のプログラム（Godot）にも同じものがある。直したときは一言添える（本体の側で
両方をそろえる）。

fc85 の画面の中の画（ゲームや音楽ソフトの画面）はカートリッジのプログラムなので、ここでは直せない。作りたい画があれば、絵や動きの
案を送ってほしい。

## 写真と映像

```
py app/main.py --shots c3 --at 4,12,20            章の頭から数えた秒で写真を撮る（build/shots/）
py app/main.py --still vs_low,vs_viz --chapter c6    カメラのショットごとに撮る
py app/main.py --film c3 --seconds 20             映像（音なし、build/film/）
py app/main.py --perf c3                          1 枚を描くのにかかる時間を測る
```

どれにも、`--bar 64`（章の途中の小節から）と `--do "scene 名前"`（始まってすぐに台本の手順を行う）を足せる。

直す前と後で同じ秒の写真を並べると、変わった所がわかる。操作盤の「写真を撮る」は今の画を 1 枚撮る。

## 直したものを渡す

git を使う人：枝を切ってコミットし、プルリクエスト（このリポジトリに書けなければ fork から）。使わない人：フォルダごと（`runtime/` は除いてよい）zip で送る。
どちらでも、本体の側の道具が、元の版との差分を出して取り込む（`origin.json` が元の版を覚えている。消さない・直さない）。

1. `py tools/check.py` で、UZDoom が読めることと、台本の誤りがないことを確かめる。
2. [docs/proposals/](docs/proposals/README.md) の形で、何を・なぜ・どこで見られるかを 1 枚に書き、写真を添える。
3. 新しい絵や音を足したときは、どこから取ったか（自作、CC0 など）を書く。出どころのわからないものは本体に入れられない。

`stage/`・`art/` と `app/wincap.py` は本体のファイルの写しなので、直しがそのまま本体に入る。`app/`・`web/`・`tools/` は
このプロジェクトだけのもので、使いやすくする直しも歓迎。

## うまく動かないとき

| 様子 | 手 |
|---|---|
| 「Windows によって PC が保護されました」と出る | 署名のない個人の作ったものなので出る。zip を解く前に、zip の「プロパティ」で「許可する」を付けると出なくなる |
| UZDoom の窓が出ない | `build/log-visual.txt` の終わりを見る。Visual C++ の再頒布可能パッケージ（x64）が要る |
| `py …` で「python3 が見つからない」と出る | `py -3 …` にする |
| 「ポートを開けない」 | もう 1 つ動いている。前の黒い窓を閉じる |
| 画がカクつく | UZDoom の窓を小さくする。ほかの重いアプリを閉じる |
| 直したのに変わらない | 操作盤の右下の知らせと、上の赤い欄を見る。「組み直す」で始めから |

## 中身

| 道 | 中身 |
|---|---|
| `stage/mod/` | 舞台の MOD（ZScript、台本、絵、シェーダ） |
| `stage/map/`・`art/` | マップと音の球を組む Python |
| `app/` | 組む（`build.py`）、動かす（`uz.py`）、見張って入れ替える（`main.py`）、操作盤の口（`server.py`） |
| `web/` | 操作盤（素の HTML・CSS・JavaScript） |
| `runtime/` | 組んだもの（git に入らない）：UZDoom とそのソースの差分、Freedoom、ROM |

本番と違う所：客席の画面（別のプロセスの Godot。最後に部屋が見える）はない。`comp` は UZDoom の中で掛かる。曲は表のもの。

## 扱い

共同開発のために、しばらくの間だけ公開している。このリポジトリ全体の使用許諾はまだ決めていない。`runtime/uzdoom/uzdoom.exe` は手を入れた UZDoom（GPLv3+）で、人に渡すときは
`runtime/source/`・`runtime/SOURCE.txt`・`runtime/licenses/` も一緒に渡す（`py tools/pack.py` の zip には入っている）。

人物・絵・音に id Software の DOOM のものは使わない（Freedoom と自作と CC0 だけ）。壁・床の絵の元になった CC0 の素材：Poly Haven の
`painted_plaster_wall`・`concrete_floor_worn_001`・`corrugated_iron_02`・`kloofendal_overcast_puresky`（空）、ambientCG の `Terrazzo005`。
小物の盤面の字は Aileron（CC0）。
