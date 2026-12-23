version "4.15.1"

// ingame-emulation の UZDoom の試し（docs/impl/uzdoom-trial.md）。
// FC85 の口（struct FC85）は、試しの UZDoom（trials/uzdoom/engine）にだけある。
//   - zscript/fc85_stage.zs   舞台の仕掛け（画面の明かり、卓、試験盤のスイッチ、明かり、人を歩かせる）
//   - zscript/fc85_camera.zs  カメラ（ショット、切り替え、混ぜ）
//   - zscript/fc85_cues.zs    台本（fc85cues.txt）を読み、場面の手順を進める
//   - zscript/fc85_handler.zs イベントの受け口と卓の命令
//   - zscript/fc85_props.zs   舞台の 3D の小物の型（art.py が書く）
//   - zscript/fc85_people.zs  建物の脇役（Freedoom の SSWV を色の付け替えで）
//   - zscript/fc85_versus.zs  対戦の舞台 FC85VS の人物（仮。Freedoom のプレイヤーの絵を 4 色で）
//   - zscript/fc85_viz.zs     音に応える見せ物（ぐにゃぐにゃ歪むローポリの音の球、画面の崩れ、音の特徴を OSC で外へ）
//   - zscript/fc85_vj.zs      VJ の卓（カメラの組、つまみで重ねる効果）
//   - zscript/fc85_feed.zs    上演の状態を操る人の手もとの表示へ OSC で（tools/cuemon.py）
//   - zscript/fc85_bends.zs   叩くベンド（卓のボタンを押している間の線、つまみの線、曲げる相手、VJ の卓の面）
//   - zscript/fc85_led.zs     卓の LED（役の群の色分けと、崩れ・次の章・VJ の枠などの状態）

#include "zscript/fc85_stage.zs"
#include "zscript/fc85_camera.zs"
#include "zscript/fc85_cues.zs"
#include "zscript/fc85_handler.zs"
#include "zscript/fc85_props.zs"
#include "zscript/fc85_board.zs"
#include "zscript/fc85_people.zs"
#include "zscript/fc85_versus.zs"
#include "zscript/fc85_viz.zs"
#include "zscript/fc85_vj.zs"
#include "zscript/fc85_bends.zs"
#include "zscript/fc85_feed.zs"
#include "zscript/fc85_led.zs"
#include "zscript/fc85_viz_faces.zs"   // viz_models.py が pk3 に書く（音の球の頂点の表）
