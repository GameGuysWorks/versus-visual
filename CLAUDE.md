# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 前提

- 会話は日本語で行う。始めに `README.md` を読む。
- fc85 2 台の上演の、画だけを切り出したプロジェクト。直したものは、本体（ingame-emulation）の `tools/split.py` が元の版との差分にして取り込む。だから：
  - `origin.json` を手で直さない・消さない（写しの元の版。本体の側の道具が書く）。
  - 写したファイル（`stage/`・`art/`・`app/wincap.py`）は、名前を変えず、動かさず、関係のない行を整形しない。
  - 文字は UTF-8、改行は LF（`.bat` だけ CRLF）。
- 章立て・名前・見せ方・意匠を決めるのは人。エージェントが選んだ値には [P] を付ける。
- 既存のゲームの人物・絵・音は使わない（id Software の DOOM のものも。使えるのは Freedoom と自作と CC0）。足した素材は出どころを書く。
- 画の乱れは、fc85 の線のベンド（`wire`・`dial`。fc85 の画面の中）か、DOOM の側の `comp`（画面全体）で作る。
- `runtime/`・`build/` は git に入れない。ローカルの絶対パスや個人情報を書かない。

## コマンド

- 動かす：`py app/main.py [--no-browser] [--mute] [--chapter c3]`。操作盤は http://127.0.0.1:8795/ 。保存すると自動で効く。
- 画を確かめる：`py app/main.py --shots c3 --at 4,12,20`、`--still vs_low,vs_viz --chapter c6`（`build/shots/`。Pillow があれば `-sheet.png` に並べる）。直したら必ず写真を見る。
- 組んで読ませるだけ：`py app/build.py --check`（約 5 秒。ZScript の誤りの行が出る）。
- 渡す前：`py tools/check.py`（約 20 秒。UZDoom の窓が一度出る）。
- 渡す zip：`py tools/pack.py`（`build/pack/`）。GitHub のリリースに上げるのは `--release`（人に聞いてから。push 済みのコミットだけ）。リリースから `runtime/` を取るのは `py tools/runtime.py fetch`。`runtime/` を集め直すのは `py tools/runtime.py collect`（元の作り手の機械で）。
- 同じポート（8795、UDP 9095・9096）を使うので、2 つ同時に動かさない。動かすなら `--port`・`--uz-port`。

## 仕組み

- `build.py` は `runtime/base.pk3`（本体で組んだもの）に `stage/mod/` と、`versus_map.py`・`viz_models.py` の作るものを重ねて `build/visual.pk3` を書く。`stage/mod/` から消したファイルは pk3 からも消える。
- `uz.py` は UZDoom を窓で動かし、UDP で卓の命令を送り、OSC で様子（章、小節、拍、カメラ、ベンド）を受ける。外から送れるのは `fc85` で始まる命令だけで、台本の手順は `fc85do <手順>` で送る。
- `main.py` はファイルを 0.5 秒ごとに見る。台本だけの直しは `fc85reload`、ほかは `next.pk3` に組み、`-norun` で読ませて誤りがなければ入れ替える。
- ZScript は大文字と小文字を区別しない。文が誤っていると UZDoom は窓を出して止まるので、`build.py --check` を先に通す。
- 舞台は 640×360、35 コマ／秒で描き、カメラは DOOM の文法（目の高さ一定、水平に見る）。粗さも作風なので、上げない。
- 舞台の時計は fc85 の音の時計。拍や小節に合わせるものは、台本の `bar`・`every`・`atbar` か、ZScript の `FC85.ClockHeard` で数える。
- 台本の書き方は `stage/mod/fc85cues.txt` の頭と、`fc85cues-vs.txt` の中の説明。読み手は `stage/mod/zscript/fc85_cues.zs`。
- 行の頭の `duo` は 2 台だけの形（本番）、`trio` は 3 台の形だけで読む行。
