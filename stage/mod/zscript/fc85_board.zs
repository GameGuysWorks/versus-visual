// fc85 の盤の 3D の形（部品込み。7 枚をばらして卓に並べる）の小物。盤ごとのモデルは art/fc85board.py が fc85 の
// build/3d から作り、uzdoom.py pk3 が pk3 に入れる（models/fc85board、MODELDEF.fc85board.txt）。絵の駒 A〜G が盤
// （a, b, doc, dsp, temporal, input, audio）で、マップの物の引数 0（0〜6）で選ぶ（versus_map.py の BOARD_LAYOUT）。
// まだ作っていなければ、1×1 の透明な絵（sprites/F8KBA0.png）なので見えない。モデルで描くので、駒 B〜G の絵はなくてよい。
// docs/impl/stage-art.md §09、uzdoom-stage.md §10
class FC85BoardProp : FC85Prop
{
	override void PostBeginPlay()
	{
		Super.PostBeginPlay();
		frame = clamp(args[0], 0, 6);
	}

	States
	{
	Spawn:
		F8KB A -1;
		Stop;
	}
}
