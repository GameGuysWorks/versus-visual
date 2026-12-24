# AGENTS.md：このプロジェクトで作業するエージェントへ

Claude Code・Codex など、どのエージェントにも共通の手引き。人向けの始め方は `README.md`。

## 始める前に読む

1. `README.md`：動かし方と、直すと何が起きるか。
2. `docs/handoff.md`：作品の狙い、今の章立て、決まっていること、ここでできること・できないこと。
3. `docs/recipes.md`：場面・ショット・別の場所・動く物・絵の足し方。動くのを確かめた見本つき。
4. `docs/proposals/README.md`：できたものの渡し方。

## これは何か

fc85（架空の 1985年のゲーム機）2 台の上演の、画だけを切り出したプロジェクト。場面や演出を足してもらい、良いものを本体（上演のプロジェクト。非公開）に取り込む。
取り込みは道具がファイルの差分で行うので、次を守る。

- `origin.json` を手で直さない・消さない（写しの元の版。本体の側の道具が書く）。
- 写したファイル（`stage/`・`art/`・`app/wincap.py`）は、名前を変えず、動かさず、関係のない行を整形しない。
- 新しいファイルは `stage/mod/`・`stage/map/`・`art/` の下に置く。ここに足したものは、そのまま本体に入る。
- 文字は UTF-8、改行は LF（`.bat` だけ CRLF）。

## 守ること

- 会話と文書は日本語。
- **決めるのは人。** 章立て・名前・見せ方・意匠・曲。エージェントが選んだ値や案には [P] を付け、提案メモに書く。
- 既存のゲームの人物・絵・音・題は使わない（id Software の DOOM のものも）。使えるのは Freedoom、自作、CC0。「あのゲームのように」と頼まれたら、遊びの仕組みだけを借りる。
- 足した素材は、出どころと許諾を提案メモに書く。わからないものは本体に入れられない。
- fc85 の画の乱れは、線のベンド（`wire`・`dial`・`bendpat`）で作る。画面全体の崩れは `comp` の値で作る（本番では映像信号の回路の計算から出る）。どちらでもない「グリッチ風の飾り」や、演出として描いた乱れを足さない。
- `runtime/`・`build/` は git に入れない。ローカルの絶対パスや個人情報を書かない（このリポジトリは公開）。
- push・プルリクエスト・リリースは外に出る操作なので、人に聞いてから。

## 作業の流れ

1. `git config core.hooksPath tools/hooks`（クローンした後に一度。個人情報の走査）、`git pull`、枝を切る（`git switch -c scene-<短い名前>`）。1 つの枝に 1 つの案。
2. 直す前の写真と重さを控える（`--shots … --tag 前`、`--perf`）。直した後に同じ命令を `--tag 後 --vs 前` で回すと、左が前・右が後の 1 枚になる。
3. 作る。まず台本だけでできないかを考え、足りなければ ZScript やマップを足す（`docs/recipes.md`）。
4. `py app/build.py --check` → 写真を撮って、**必ず画像を開いて見る**。暗すぎないか、狙った物が写っているか。
5. `py tools/check.py`。「問題なし」になるまで直す。
6. 提案メモを `docs/proposals/` に書く。写真も一緒に置く。
7. 人に見せる。良ければコミットし、人に聞いてから push とプルリクエスト。
   このリポジトリに書けないときは fork から出す（`gh repo fork --remote`）。git を使わない人は、フォルダごと zip で送る。

## コマンド

| すること | コマンド |
|---|---|
| 動かす（操作盤は http://127.0.0.1:8795/ 。保存すると自動で効く） | `py app/main.py [--no-browser] [--mute] [--chapter c3]` |
| 組んで UZDoom に読ませるだけ（約 5 秒。ZScript の誤りの行が出る） | `py app/build.py --check` |
| 章の頭からの秒で写真（`build/shots/`。撮った時の小節も出る） | `py app/main.py --shots c3 --at 4,12,20` |
| 章の途中の小節から（秒は、その小節の頭から数える） | `py app/main.py --shots c4 --bar 64 --at 2,10` |
| 章に入れる前の場面や手順を試す | `py app/main.py --do "scene 名前" --at 1,3,6` |
| ショットごとの写真 | `py app/main.py --still vs_low,vs_viz --chapter c6` |
| 映像（音なし、`build/film/`。ffmpeg が要る） | `py app/main.py --film c3 --bar 32 --seconds 20` |
| 描く重さ | `py app/main.py --perf c4 --bar 38 --seconds 10` |
| 渡す前の確かめ（約 20 秒。UZDoom の窓が一度出る） | `py tools/check.py` |

- `py` で「python3 が見つからない」のような誤りが出る PC では、`py -3` にする。
- `--bar` は、それより前の光・色・画・カメラ・テンポをそろえてから始める。**崩れ（`glitch`）と、章の頭でない場面（`scene`）はやり直さない**ので、通しで流したときと違って見えることがある。飛ばした手順は始めに出る。崩れたままの画が要るときは `--do "glitch 0 & glitch 1"` を足す。
- 写真と映像と測りは、終わると UZDoom を閉じて戻る。`--shots`・`--still`・`--film`・`--perf` のどれにも `--bar` と `--do` を足せる。
- 写真を撮った後に「台本の誤り」が出たら、画が合っていても直す。
- 同じポート（8795、UDP 9095・9096）を使うので、2 つ同時に動かさない。動かすなら `--port`・`--uz-port`（`check.py` にも `--uz-port`）。人が `start.bat` で動かしているときも同じ。
- UZDoom の窓は、最小化すると写真が撮れない。

## 仕組み

- `app/build.py` は `runtime/base.pk3`（本体で組んだもの）に `stage/mod/` と、`versus_map.py`・`viz_models.py` の作るものを重ねて `build/visual.pk3` を書く。`stage/mod/` に足したファイルは自動で入り、消したファイルは pk3 からも消える。
- `app/uz.py` は UZDoom を窓で動かし、UDP で卓の命令を送り、OSC で様子（章、小節、拍、カメラ、ベンド）を受ける。外から送れるのは `fc85` で始まる命令だけで、台本の手順は `fc85do <手順>` で送る。
- `app/main.py` はファイルを 0.5 秒ごとに見る。台本だけの直しは `fc85reload`、ほかは `next.pk3` に組み、`-norun` で読ませて誤りがなければ入れ替える。
- ZScript は大文字と小文字を区別しない。文が誤っていると UZDoom は窓を出して止まるので、`build.py --check` を先に通す。
- 舞台は 640×360、35 コマ／秒で描き、カメラは DOOM の文法（目の高さ一定、水平に見る）。粗さも作風なので、上げない。
- 舞台の時計は fc85 の音の時計。拍や小節に合わせるものは、台本の `bar`・`every`・`atbar` か、ZScript の `FC85.ClockHeard()`（聞こえている所。1 拍 24、1 小節 96）で数える。
- 台本やコードの注にある `DR-0xx`・`OI-0xx`・`docs/impl/…`・`docs/story/…`・`trials/…`・`carts/…` は、本体（非公開）の文書と道。ここにはない。
- 台本の書き方は `stage/mod/fc85cues.txt` の頭と、`fc85cues-vs.txt` の中の説明。読み手は `stage/mod/zscript/fc85_cues.zs`。
- 行の頭の `duo` は 2 台だけの形（本番）、`trio` は 3 台の形だけで読む行。足すときは、どちらも付けないか `duo`。
- ZScript から fc85 を読む口（音の大きさ、帯、画面の色、時計）は `runtime/source/engine/wadsrc/static/zscript/fc85.zs`。UZDoom の標準の型は `runtime/uzdoom/uzdoom.pk3` の `zscript/`。

## 元の作り手の側だけのもの

`py tools/runtime.py collect`（`runtime/` を集め直す）、`py tools/pack.py [--release]`（zip を作る・リリースに上げる。push 済みのコミットだけ。人に聞いてから）、本体の `tools/split.py`。
