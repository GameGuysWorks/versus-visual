// 対戦の舞台（FC85VS。trials/uzdoom/versus_map.py、docs/story/versus.md）の人物（仮）。
// Freedoom の IWAD のプレイヤーの絵（PLAY）を名前で引き、DOOM の協力プレイの 4 色（緑・赤・藍・茶）に塗り分けて、席ごとに
// 卓の前に立たせる。見た目と名前はユーザーが決める（versus.md §08）ので、それまでの置き物 [P]。
// マップの物の番号は MAPINFO.txt の DoomEdNums（20121＋席の番号）。
// 人物の反応（演者の卓の崩す・直す。FC85Play が入れる）[P]：
//   Panic  崩された：痛がるこま（G）と声のあと、右へ左へと見回して足踏みする（8 方向の絵が替わる）。直るまで続ける
//   Hit    直す：卓に向き直り、撃つこま（E・F）で卓を叩く。叩いた後、まだ崩れていれば慌てに戻り、直っていれば卓を向いて立つ
//   Miss   直すのを外した：叩いたあとに痛がるこまとうめき声、慌てに戻る
// 音は Freedoom の IWAD の音に名前を付けたもの（mod/SNDINFO.txt）。

class FC85VsPlayer : Actor
{
	double homeAngle;  // 卓を向く向き（置いたときの向き）
	bool upset;        // 席が崩れている（FC85Play が入れる）

	Default
	{
		Radius 16;
		Height 56;
		+SOLID
		+NOBLOCKMONST
		+DONTSPLASH
		+NOTONAUTOMAP
	}

	override void PostBeginPlay()
	{
		Super.PostBeginPlay();
		homeAngle = angle;
	}

	// 慌てて見回す（卓の向きから左右に 60° まで）
	void A_LookAround()
	{
		angle = homeAngle + frandom(-60, 60);
	}

	void A_FaceDesk()
	{
		angle = homeAngle;
	}

	// 叩いた後：まだ崩れていれば慌てに、直っていれば立つ
	state A_Settle()
	{
		if (upset) return ResolveState("PanicLoop");
		return ResolveState("Idle");
	}

	States
	{
	Spawn:
	Idle:
		PLAY A -1 A_FaceDesk;
		Stop;
	Panic:
		PLAY G 8 A_StartSound("fc85vs/panic", CHAN_VOICE);
	PanicLoop:
		PLAY B 5 A_LookAround;
		PLAY C 5;
		PLAY G 3;
		PLAY D 5 A_LookAround;
		PLAY A 6;
		PLAY B 4 A_LookAround;
		PLAY G 3;
		Loop;
	Hit:
		PLAY E 3 A_FaceDesk;
		PLAY F 3 A_StartSound("fc85vs/hit", CHAN_WEAPON);
		PLAY E 5;
		PLAY A 2 A_Settle;
		Goto Idle;
	Miss:
		PLAY E 3 A_FaceDesk;
		PLAY F 3 A_StartSound("fc85vs/hit", CHAN_WEAPON);
		PLAY G 12 A_StartSound("fc85vs/miss", CHAN_VOICE);
		Goto PanicLoop;
	}
}

// 演者の卓（docs/story/versus.md §04）：卓のチャンネル（台本の ctlchan、CVAR fc85_ctl_channel）の便りを、台本の ctl の
// 割り当てで動作にする。動作は
//   glitch 席   崩す：その席の崩れを 1 段深くする（台本の glitch の段の命令を送ってから mode bend）
//   fix 席      直す：聞こえている所が小節の頭から fixwindow ms の内なら、その頭で mode normal にして崩れを 0 に（頭がもう
//               仮想機の後ろなら、すぐ）。外れたら崩れを 1 段深くする。どちらでも人物が卓を叩く
//   seat+       台数：まだ動いていない一番小さい席に fc85 を足し、台本に場面 seat<席> があれば流す
//   big 映し方  大きな画面に映す席（席、2 席 席、4、off。卓の fc85big）
//   scene 名前  曲・展開：台本の場面を流す
//   do 手順     台本の手順（例 do clock 140。 & でつなぐといくつも）
//   hold 線     押している間、その線（台本の wire）を入れる（fc85_bends.zs。入れ切りは橋渡しが便りを受けたとき）
//   long 秒 動作   押し続けて 秒 たったら行う（途中で離すと取り消す。ctl note・cc）
//   dial 名前   つまみの線（台本の dial。ctl knob）
// ノートはベロシティが 0 でないとき、CC は値が 64 を越えたときに 1 回。
class FC85Play play
{
	int depth[5];      // 席ごとの崩れの段（0 は崩れていない）。席 4 は演者の fc85
	int ccLast[128];   // CC の前の値（64 を越えたときを見る）
	int hits, misses;
	String lastNote;  // 最後の崩す・直すの知らせ（操る人の手もとの表示。fc85_feed.zs）
	bool fromControl;  // 卓の便りから動いている（直すの判定で、受けてからの分を戻す）

	// ベンドの型（台本の bendpat）：席ごとに走っている型（番号＋1。0 はなし）と、次に置く回の頭の F8 の番号。
	// 型は次の拍の頭から始め、PAT_AHEAD より先の回は置かない（直す・替えるときに BendClear で先の分を捨てる）
	int patOn[5];
	double patNext[5];
	const PAT_AHEAD = 48;

	void StartPattern(int seat, String name, FC85Handler h)
	{
		StopPattern(seat, -1);
		if (name ~== "off" || name ~== "stop")
		{
			// 止める：ベンド点を工場出荷に戻して普通の動きに（崩れの段は glitch・fix・restore の側）
			if (seat == 0 || FC85.SeatActive(seat))
			{
				FC85.Seat(seat .. " bend mode normal");
				FC85.Seat(seat .. " bend factory");
			}
			return;
		}
		int k = h.cues.FindBendPat(name);
		if (k < 0)
		{
			Console.Printf(TEXTCOLOR_RED .. "fc85: ベンドの型がない：%s", name);
			return;
		}
		double now = FC85.ClockNow();
		if (now < 0 || FC85.ClockBpm() <= 0) return;    // クロックがなければ型は流さない（止まった設定だけ）
		patOn[seat] = k + 1;
		patNext[seat] = PatHead(h.cues.bendPats[k], now);
		// 色副搬送波を元の値の外の発振器に（映像のクロックを動かしても色が残る。2026-12-21 [P]）。つまみの色を回す線は
		// この上に重なる（fc85_bends.zs）
		FC85.Seat(seat .. " bend clock sc 3579545");
		FC85.Seat(seat .. " bend mode bend");
		SchedulePatterns(h);
	}

	// 型の始まり：bar を付けた型は次の小節の頭から、ほかは次の拍の頭から（崩すとすぐ効くように）
	static double PatHead(FC85BendPat p, double now)
	{
		double unit = p.bar ? 96 : 24;
		return ceil(now / unit) * unit;
	}

	void StopPattern(int seat, double fromTick)
	{
		patOn[seat] = 0;
		FC85.BendClear(seat, fromTick);
	}

	void SchedulePatterns(FC85Handler h)
	{
		double now = FC85.ClockNow();
		if (now < 0) return;
		for (int s = 0; s < 5; s++)
		{
			int k = patOn[s] - 1;
			if (k < 0) continue;
			if (k >= h.cues.bendPats.Size() || (s > 0 && !FC85.SeatActive(s)))
			{
				patOn[s] = 0;
				continue;
			}
			let p = h.cues.bendPats[k];
			// 時計が飛んだ（クロックの始め直しで F8 の番号が 0 に戻ったときも）
			if (patNext[s] < now - p.len * 24 || patNext[s] > now + PAT_AHEAD + p.len * 24) patNext[s] = PatHead(p, now);
			for (int guard = 0; guard < 8 && patNext[s] < now + PAT_AHEAD; guard++)
			{
				for (int i = 0; i < p.beat.Size(); i++)
					if (p.beat[i] < p.len) FC85.BendAt(s, patNext[s] + p.beat[i] * 24, p.cmd[i]);
				patNext[s] += p.len * 24;
			}
		}
	}

	// その型が走っていれば止め、ほかなら走らせる（演者の卓のボタン。台本の pattoggle 席 型）
	void TogglePattern(int seat, String name, FC85Handler h)
	{
		bool on = RunningPattern(seat, name, h.cues);
		StartPattern(seat, on ? "off" : name, h);
		lastNote = String.Format("席 %d の型 %s を%s", seat, name, on ? "止めた" : "入れた");
	}

	bool RunningPattern(int seat, String name, FC85Cues cues)
	{
		int k = patOn[seat] - 1;
		return k >= 0 && k < cues.bendPats.Size() && cues.bendPats[k].name ~== name;
	}

	// 輪の席（0〜3 の動いている席）でその型を一緒に入れ切り（台本の pattoggle ring 型。演者の卓の上の矢印で字化け。
	// 2026-12-21 [P]）。どこかの席で走っていれば止め、ほかなら崩れていない席で走らせる（崩れている席は段の型が先。
	// 段を上げると型は段のものに替わり、直すと工場出荷に戻る）
	void ToggleRing(String name, FC85Handler h)
	{
		bool on = RingPattern(name, h.cues);
		int n = 0;
		for (int s = 0; s < 4; s++)
		{
			if (s > 0 && !FC85.SeatActive(s)) continue;
			if (on)
			{
				if (!RunningPattern(s, name, h.cues)) continue;
				StartPattern(s, "off", h);
			}
			else
			{
				if (depth[s] > 0) continue;
				StartPattern(s, name, h);
			}
			n++;
		}
		lastNote = String.Format("輪の %d 台の型 %s を%s", n, name, on ? "止めた" : "入れた");
	}

	// 輪の動いている席のどれかでその型が走っている（卓の LED の pat ring 型も）
	bool RingPattern(String name, FC85Cues cues)
	{
		for (int s = 0; s < 4; s++)
			if ((s == 0 || FC85.SeatActive(s)) && RunningPattern(s, name, cues)) return true;
		return false;
	}

	// 外のシーケンサ（SNN）が鳴らす間の演者の fc85（台本の seat 4 start・stop。fc85_cues.zs）：止めずに音を上げる・絞る。
	// 舞台の仮想機が起きる前（マップを読んだときの場面 setup）なら、起きてから動かす。0 は済み、1 は絞る、2 は上げる
	int auxWant;

	void AuxLevel(bool up)
	{
		auxWant = up ? 2 : 1;
		ApplyAux();
	}

	void ApplyAux()
	{
		if (!auxWant || !FC85.SeatActive(0)) return;
		if (!FC85.SeatActive(4)) FC85.Seat("4 start");
		if (!FC85.SeatActive(4)) return;
		FC85.Seat(auxWant == 2 ? "4 fader 1" : "4 fader 0");
		auxWant = 0;
	}

	// 長押し（台本の ctl … long 秒 動作）：押した口（ノートは番号、CC は 128＋番号）と、動作を行う tic。離すと取り消す
	Array<int> longKey, longAt;
	Array<String> longAct;

	void LongRelease(int key)
	{
		for (int i = longKey.Size() - 1; i >= 0; i--)
		{
			if (longKey[i] != key) continue;
			longKey.Delete(i);
			longAt.Delete(i);
			longAct.Delete(i);
		}
	}

	void Tick(FC85Handler h)
	{
		for (int i = longKey.Size() - 1; i >= 0; i--)
		{
			if (level.maptime < longAt[i]) continue;
			String act = longAct[i];
			longKey.Delete(i);
			longAt.Delete(i);
			longAct.Delete(i);
			Act(act, h);
		}
		ApplyAux();
		SchedulePatterns(h);
		let cues = h.cues;
		int vjch = FC85.VjChannel();
		for (int guard = 0; guard < 64; guard++)
		{
			int m = FC85.TakeControl();
			if (m < 0) break;
			int st = (m >> 16) & 0xF0, d1 = (m >> 8) & 0x7F, d2 = m & 0x7F;
			// 卓の LED（fc85_led.zs）は、どの便りも見る（live.py の口の入れ切りも写す）
			if (h.led) h.led.Saw(((m >> 16) & 15) + 1, st, d1, d2);
			// VJ の卓のチャンネル（台本の vjchan）の便りは VJ の卓へ（fc85_vj.zs。つまみは値が来るたびに）
			if (vjch > 0 && ((m >> 16) & 15) + 1 == vjch)
			{
				h.vj.Input(st, d1, d2, h);
				continue;
			}
			bool fire = false;
			int key = st == 0xB0 ? 128 + d1 : d1;
			if (st == 0x80 || (st == 0x90 && d2 == 0) || (st == 0xB0 && d2 < 64)) LongRelease(key);
			if (st == 0x90 && d2 > 0) fire = true;
			else if (st == 0xB0)
			{
				fire = d2 >= 64 && ccLast[d1] < 64;
				ccLast[d1] = d2;
				// つまみとフェーダー（ctl knob）：値が来るたびに、$v・$u を置き換えて行う
				for (int i = 0; i < cues.ctlStatus.Size(); i++)
				{
					if (cues.ctlStatus[i] != 0x1B0 || cues.ctlNum[i] != d1) continue;
					String act = cues.ctlAction[i];
					// 動いていない席への動作（do seat 席 …）は黙って飛ばす（演者の fc85 は章の途中から動く。つまみを回すたびに
					// 「動いていない」と書かない）
					Array<String> w;
					act.Split(w, " ", TOK_SKIPEMPTY);
					if (w.Size() > 2 && w[0] ~== "do" && w[1] ~== "seat" && !FC85.SeatActive(w[2].ToInt())) continue;
					if (w.Size() > 1 && w[0] ~== "dial")    // つまみの線（fc85_bends.zs）
					{
						h.bends.Turn(w[1], d2 / 127., h);
						continue;
					}
					act.Replace("$v", String.Format("%d", d2));
					act.Replace("$u", String.Format("%.3f", d2 / 127.));
					fromControl = true;
					Act(act, h);
					fromControl = false;
				}
			}
			if (!fire) continue;
			fromControl = true;
			for (int i = 0; i < cues.ctlStatus.Size(); i++)
			{
				if (cues.ctlStatus[i] != st || cues.ctlNum[i] != d1) continue;
				Array<String> w;
				cues.ctlAction[i].Split(w, " ", TOK_SKIPEMPTY);
				if (w.Size() > 2 && w[0] ~== "long")
				{
					longKey.Push(key);
					longAt.Push(level.maptime + max(1, int(w[1].ToDouble() * TICRATE)));
					longAct.Push(FC85Cues.Join(w, 2));
				}
				else Act(cues.ctlAction[i], h);
			}
			fromControl = false;
		}
		ShowSeats();
	}

	// 動いていない席の卓（小物と人物。物の番号 80＋席）とモニタの画面（線の id 90＋席）を隠し、席が動き出したら
	// テレポートの霧と音と一緒に出す（DOOM の協力プレイで仲間が入ってくるように）[P]。FC85VS だけ
	const TID_SEAT = 80;
	const LINE_SEAT = 90;
	bool seatShown[5];
	bool seatsInit;

	void ShowSeats()
	{
		if (!(level.MapName ~== "FC85VS")) return;
		for (int i = 0; i < 5; i++)    // 席 4 は演者の fc85（大きな画面の下の卓）
		{
			bool on = FC85.SeatActive(i);
			if (seatsInit && on == seatShown[i]) continue;
			let it = level.CreateActorIterator(TID_SEAT + i);
			Actor person;
			for (Actor a = it.Next(); a; a = it.Next())
			{
				a.bInvisible = !on;
				if (a is "FC85VsPlayer") person = a;
			}
			let li = level.CreateLineIdIterator(LINE_SEAT + i);
			TextureID tex;
			if (on) tex = TexMan.CheckForTexture(i == 0 ? "FC85SCRN" : "FC85SCR" .. i, TexMan.Type_Any);
			else tex.SetNull();
			for (int ln = li.Next(); ln >= 0; ln = li.Next()) level.Lines[ln].sidedef[0].SetTexture(Side.mid, tex);
			if (on && seatsInit && person)
			{
				let fog = Actor.Spawn("TeleportFog", person.pos);
				if (fog) fog.A_StartSound("misc/teleport", CHAN_BODY);
			}
			seatShown[i] = on;
		}
		seatsInit = true;
	}

	void Act(String act, FC85Handler h)
	{
		Array<String> t;
		act.Split(t, " ", TOK_SKIPEMPTY);
		if (t.Size() == 0) return;
		String v = t[0].MakeLower();
		int seat = t.Size() > 1 ? clamp(t[1].ToInt(), 0, 4) : 0;
		if (v == "glitch") Glitch(seat, h);
		else if (v == "fix") Fix(seat, h);
		else if (v == "seat+") AddSeat(h);
		else if (v == "big") FC85.Big(FC85Cues.Join(t, 1));
		else if (v == "scene" && t.Size() > 1) h.cues.Start(t[1], h);
		else if (v == "do" && t.Size() > 1) h.cues.DoSteps(FC85Cues.Join(t, 1), h);
		else if (v == "hold" && t.Size() > 1)
		{
			// 線を入れ切りするのは橋渡し（FC85.HoldKeys）。ここでは触ったことだけを覚える
			h.bends.lastTouch = level.maptime;
			lastNote = "線 " .. t[1];
		}
		else Console.Printf(TEXTCOLOR_RED .. "fc85: 卓の動作が読めない：%s", act);
	}

	// 演者の卓の行（操る人の手もとの表示。fc85_feed.zs）：動いている席ごとの崩れの段とベンドの型、直すの当たり外れ
	String Status(FC85Handler h)
	{
		String s = "";
		for (int i = 0; i < 5; i++)
		{
			if (i > 0 && !FC85.SeatActive(i)) continue;
			String pat = patOn[i] > 0 && patOn[i] <= h.cues.bendPats.Size() ? " " .. h.cues.bendPats[patOn[i] - 1].name : "";
			s = s .. String.Format("%s席 %d %s%s", s.Length() ? "  " : "", i, depth[i] > 0 ? String.Format("崩れ %d", depth[i]) : "-", pat);
		}
		return s .. String.Format("  直す 当たり %d 外れ %d", hits, misses);
	}

	void Glitch(int seat, FC85Handler h, bool react = true)
	{
		let cues = h.cues;
		if (cues.glitchCmds.Size() == 0) return;
		int lv = min(depth[seat] + 1, cues.glitchCmds.Size());
		depth[seat] = lv;
		if (react) Person(seat, "Panic", true);
		Array<String> cmds;
		cues.glitchCmds[lv - 1].Split(cmds, "|");
		String pat = "";
		StopPattern(seat, -1);              // 前の段の型の、まだ当てていない分を捨てる
		for (int i = 0; i < cmds.Size(); i++)
		{
			String c = cmds[i];
			c.StripLeftRight();
			if (c.Left(4) ~== "pat ") pat = c.Mid(4);
			else if (c.Length()) FC85.Seat(seat .. " bend " .. c);
		}
		FC85.Seat(seat .. " bend mode bend");
		pat.StripLeftRight();
		if (pat.Length()) StartPattern(seat, pat, h);
		lastNote = String.Format("崩す 席 %d → 段 %d%s", seat, lv, pat.Length() ? "（型 " .. pat .. "）" : "");
		Console.Printf("fc85: %s", lastNote);
	}

	void Fix(int seat, FC85Handler h)
	{
		if (depth[seat] == 0)
		{
			Person(seat, "Hit", false);
			return;
		}
		let cues = h.cues;
		double heard = FC85.ClockHeard(), bpm = FC85.ClockBpm();
		// 押したときに聞こえていた所（卓の便りを受けてから、この tic で取り出すまでの分を戻す）
		if (heard >= 0 && bpm > 0 && fromControl) heard -= FC85.ControlAge() * bpm * 24 / 60000.;
		if (heard < 0 || bpm <= 0)
		{
			// クロックがない：すぐ直す
			StopPattern(seat, -1);
			FC85.Seat(seat .. " bend mode normal");
			FC85.Seat(seat .. " bend factory");
			depth[seat] = 0;
			Person(seat, "Hit", false);
			lastNote = String.Format("直す 席 %d（クロックなし）", seat);
			Console.Printf("fc85: %s", lastNote);
			return;
		}
		double bar = cues.barTicks;
		double head = round(heard / bar) * bar;
		double ms = (heard - head) * 60000. / (bpm * 24);
		if (abs(ms) <= cues.fixWindowMs)
		{
			// 小節の頭で直す（仮想機がまだそこまで進んでいなければ、その時刻に当てる）。ベンドの型は頭まで続け、
			// 頭から後に置いた分を捨てる。直したら設定も工場出荷に戻す（次の崩れに前の型の線を残さない）
			bool timed = FC85.ClockNow() < head;
			StopPattern(seat, timed ? head : -1);
			timed = timed && FC85.BendAt(seat, head, "mode normal");
			if (timed) FC85.BendAt(seat, head, "factory");
			else
			{
				FC85.Seat(seat .. " bend mode normal");
				FC85.Seat(seat .. " bend factory");
			}
			depth[seat] = 0;
			hits++;
			Person(seat, "Hit", false);
			lastNote = String.Format("直す 席 %d、ずれ %+.0f ms → 直った（%s）", seat, ms, timed ? "頭で" : "すぐ");
			Console.Printf("fc85: %s", lastNote);
		}
		else
		{
			misses++;
			lastNote = String.Format("直す 席 %d、ずれ %+.0f ms → 外れ", seat, ms);
			Console.Printf("fc85: %s", lastNote);
			Glitch(seat, h, false);
			Person(seat, "Miss", true);
		}
	}

	// 席の人物（FC85VsPlayer<席>）の反応のこま（"Panic"・"Hit"・"Miss"）と、崩れているかを入れる
	static void Person(int seat, String st, bool upset)
	{
		let it = ThinkerIterator.Create("FC85VsPlayer");
		FC85VsPlayer a;
		while ((a = FC85VsPlayer(it.Next())))
		{
			if (a.GetClassName() != "FC85VsPlayer" .. seat) continue;
			a.upset = upset;
			if (st == "Panic") a.SetStateLabel("Panic");
			else if (st == "Miss") a.SetStateLabel("Miss");
			else if (st == "Idle") a.SetStateLabel("Idle");
			else a.SetStateLabel("Hit");
		}
	}

	// 崩れを判定なしで戻す（台本の restore。章の頭や頭出しで状態をそろえる）。席 −1 はすべて
	void Restore(int seat)
	{
		for (int i = 0; i < 5; i++)
		{
			if (seat >= 0 && i != seat) continue;
			bool was = depth[i] > 0 || patOn[i] > 0;
			depth[i] = 0;
			StopPattern(i, -1);
			if (i == 0 || FC85.SeatActive(i))
			{
				FC85.Seat(i .. " bend mode normal");
				FC85.Seat(i .. " bend factory");
			}
			if (was && i < 4) Person(i, "Idle", false);
		}
	}

	void AddSeat(FC85Handler h)
	{
		for (int i = 1; i < 4; i++)
		{
			if (FC85.SeatActive(i)) continue;
			FC85.Seat(i .. " start");
			if (h.cues.FindScene("seat" .. i) >= 0) h.cues.Start("seat" .. i, h);
			Console.Printf("fc85: 席 %d を足した", i);
			return;
		}
	}

	// 席の人物（FC85VsPlayer<席>）に卓を叩かせる（台本の hit。崩れているかは変えない）
	static void Hit(int seat)
	{
		let it = ThinkerIterator.Create("FC85VsPlayer");
		FC85VsPlayer a;
		while ((a = FC85VsPlayer(it.Next())))
			if (a.GetClassName() == "FC85VsPlayer" .. seat) a.SetStateLabel("Hit");
	}
}

// 席 0：緑（DOOM のプレイヤーの絵そのまま）
class FC85VsPlayer0 : FC85VsPlayer {}

// 席 1：赤
class FC85VsPlayer1 : FC85VsPlayer
{
	Default { Translation "112:127=176:191"; }
}

// 席 2：藍
class FC85VsPlayer2 : FC85VsPlayer
{
	Default { Translation "112:127=192:207"; }
}

// 席 3：茶
class FC85VsPlayer3 : FC85VsPlayer
{
	Default { Translation "112:127=64:79"; }
}
