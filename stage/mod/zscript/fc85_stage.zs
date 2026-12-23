// 舞台の仕掛け（docs/impl/uzdoom-stage.md）：画面、卓、試験盤のスイッチ、明かり、扉、人を歩かせること。
// マップの番号（物の id、線の id、区画のタグ）は trials/uzdoom/stage.py と合わせる。
//
//   - 仮想機 → 世界：画面（FC85SCRN を貼った壁）ごとに、画面の平均の色の明かりを前に置く。音の大きさで明かりを揺らせる（react）。
//   - 世界 → 仮想機：画面で「使う」と卓につく（動けなくなる）。卓にいる間は、前後左右が PAD の十字、
//     撃つ・別の撃ち方・跳ぶ・屈むが A・B・C・START。もう一度「使う」で離れる。
//   - 世界 → 仮想機：試験盤のスイッチ（線の id 101〜108）で「使う」と、台本の switch の命令の列を 1 つ進める。
//     id のないスイッチ（試しの部屋 FC85TEST）は Bend モードと通常モードを切り替える。

// 人（武器を持たない。始めの持ち物は印だけにして、DoomPlayer の拳銃・拳・弾を外す）
class FC85Person : DoomPlayer
{
	Default
	{
		Player.StartItem "FC85Badge";
		Player.DisplayName "FC85Person";
	}
}

class FC85Badge : Inventory
{
	Default
	{
		+INVENTORY.UNDROPPABLE
		+INVENTORY.UNTOSSABLE
	}
}

class FC85Screen play
{
	int line;
	int seat;   // どの仮想機の画面か（FC85SCRN は 0、FC85SCR1〜3 は席 1〜3、大きな画面 FC85BIG は 4。FC85VS）
	Actor glow;
	double radius;
	Vector3 center;
}

class FC85Switch play
{
	int n;
	String label;
	Array<String> cmds;
	int pos;
	int line;   // 線の番号（-1 ならマップにない）
	Actor led;
	TextureID offTex, onTex;
}

// 明かりの区画のタグごとの状態（light・flicker・react）
class FC85Light play
{
	int tag;
	Array<int> secs;
	double base, from, to;
	int t0, dur;
	double flicker, react;
	double dip;
	double gain;   // VJ の卓が掛ける数（台本の vjlight の群。fc85_vj.zs）
	Vector3 col, colFrom, colTo;   // 光の色（0〜1。台本の tint。はじめは白）
	int colT0, colDur;
	int colSent;
	bool turn;             // 光の色が番の席を追う（tint 群 turn 色 色）
	Vector3 turnCol[2];
	FC85OscMap pulse;      // 音・拍に合わせて明るくする（台本の pulse 群 特徴 量。特徴は fc85_viz.zs の Feature）
	double pulseAmt, pulseNow;
}

class FC85Stage play
{
	const LINE_SWITCH = 100;
	const TID_LAMP_HALL = 50;
	const TID_LAMP_LAB = 51;
	const TID_LED = 60;

	Array<FC85Screen> screens;
	Array<FC85Switch> switches;
	Array<FC85Light> lights;
	Array<Actor> lamps;
	TextureID screenTex, legacySwitchTex;
	double glowGain;

	// 卓
	bool atConsole;
	int prevButtons, lastPad;
	bool control; // 人を操作できるか（false なら止める）

	// 歩かせる
	bool walking;
	bool hold;      // 人を止めておく（飛ぶカメラの間。入力はカメラに行く）
	double wbest;   // 今の点までの、これまでで最も近かった距離
	int wstuck;     // 近づかなかった tic の数（壁に詰まったら次の点へ）
	Array<double> wx, wy;
	int widx;
	double wspeed;

	void Init()
	{
		screenTex = TexMan.CheckForTexture("FC85SCRN", TexMan.Type_Any);
		legacySwitchTex = TexMan.CheckForTexture("SW1COMP", TexMan.Type_Any);
		glowGain = 3;
		control = true;
		// 画面：FC85SCRN（と席の FC85SCR1〜3）を貼った線の前に、その仮想機の画面の平均の色の明かりを置く
		TextureID seatTex[5];
		seatTex[0] = screenTex;
		for (int k = 1; k < 4; k++) seatTex[k] = TexMan.CheckForTexture("FC85SCR" .. k, TexMan.Type_Any);
		seatTex[4] = TexMan.CheckForTexture("FC85BIG", TexMan.Type_Any);
		for (int i = 0; i < level.Lines.Size(); i++)
		{
			Line l = level.Lines[i];
			if (!l.sidedef[0]) continue;
			TextureID t = l.sidedef[0].GetTexture(Side.mid);
			int seat = -1;
			for (int k = 0; k < 5; k++) if (t.IsValid() && t == seatTex[k]) seat = k;
			if (seat < 0) continue;
			Vector2 mid = l.v1.p + l.delta / 2;
			double len = l.delta.Length();
			Vector2 nrm = (l.delta.y, -l.delta.x) / len; // 表の側
			Sector s = l.frontsector;
			double z0 = s.floorplane.ZatPoint(mid), z1 = s.ceilingplane.ZatPoint(mid);
			let sc = new("FC85Screen");
			sc.line = i;
			sc.seat = seat;
			sc.center = (mid.x, mid.y, (z0 + z1) / 2);
			double off = min(104, len / 3 + 8);
			sc.glow = Actor.Spawn("MapSpot", (mid + nrm * off, (z0 + z1) / 2));
			sc.radius = max(96, len * 1.4);
			screens.Push(sc);
		}
		// 天井の明かり（区画の明るさに合わせて、動的な明かりの強さを変える）
		for (int tid = TID_LAMP_HALL; tid <= TID_LAMP_LAB; tid++)
		{
			let it = level.CreateActorIterator(tid);
			for (Actor a = it.Next(); a; a = it.Next()) lamps.Push(a);
		}
	}

	// 台本の switch の定義から、マップのスイッチを探して並べる
	void SetupSwitches(out Array<FC85Switch> defs)
	{
		switches.Clear();
		for (int i = 0; i < defs.Size(); i++)
		{
			let sw = defs[i];
			sw.line = -1;
			sw.pos = 0;
			let it = level.CreateLineIdIterator(LINE_SWITCH + sw.n);
			int ln = it.Next();
			if (ln < 0) continue;
			sw.line = ln;
			sw.offTex = level.Lines[ln].sidedef[0].GetTexture(Side.mid);
			String nm = TexMan.GetName(sw.offTex);
			if (nm.Left(3) == "SW1") sw.onTex = TexMan.CheckForTexture("SW2" .. nm.Mid(3), TexMan.Type_Any);
			else sw.onTex = sw.offTex;
			let lit = level.CreateActorIterator(TID_LED + sw.n);
			sw.led = lit.Next();
			switches.Push(sw);
		}
	}

	FC85Switch FindSwitch(int n)
	{
		for (int i = 0; i < switches.Size(); i++) if (switches[i].n == n) return switches[i];
		return null;
	}

	// スイッチを pos にして、その命令を仮想機に送る（pos < 0 なら次へ）
	void SetSwitch(int n, int pos, bool sound = true)
	{
		let sw = FindSwitch(n);
		if (!sw || sw.cmds.Size() == 0) return;
		if (pos < 0) pos = (sw.pos + 1) % sw.cmds.Size();
		sw.pos = clamp(pos, 0, sw.cmds.Size() - 1);
		FC85.Bend(sw.cmds[sw.pos]);
		if (sw.line >= 0)
			level.Lines[sw.line].sidedef[0].SetTexture(Side.mid, sw.pos ? sw.onTex : sw.offTex);
		if (sound && sw.led) sw.led.A_StartSound("switches/normbutn", CHAN_AUTO);
		Console.Printf("fc85: スイッチ %d %s → %s", sw.n, sw.label, sw.cmds[sw.pos]);
	}

	// 電源を入れ直すとベンド点は工場出荷に戻るので、盤の今の状態を送り直す
	void ResendSwitches()
	{
		for (int i = 0; i < switches.Size(); i++)
		{
			let sw = switches[i];
			if (sw.cmds.Size() > 0) FC85.Bend(sw.cmds[sw.pos]);
		}
		// 試しの部屋：映像のクロックのジャンパの先を 18 MHz に。ほかの舞台（スイッチのない対戦の舞台 FC85VS も）では
		// 送らない（送ると、つまみのベンドや型で Bend モードに入れたとたんに席 0 が 18 MHz で同期を外した。2026-12-21）
		if (switches.Size() == 0 && level.MapName ~== "FC85TEST")
		{
			FC85.Bend("clock video 18000000");
			FC85.Bend("mode normal");
		}
	}

	FC85Light GetLight(int tag)
	{
		for (int i = 0; i < lights.Size(); i++) if (lights[i].tag == tag) return lights[i];
		let l = new("FC85Light");
		l.tag = tag;
		l.gain = 1;
		l.col = l.colFrom = l.colTo = (1, 1, 1);
		l.colSent = 0xFFFFFF;
		let it = level.CreateSectorTagIterator(tag);
		int s;
		while ((s = it.Next()) >= 0) l.secs.Push(s);
		l.base = l.from = l.to = l.secs.Size() > 0 ? level.Sectors[l.secs[0]].lightlevel : 160;
		lights.Push(l);
		return l;
	}

	static Vector3 Rgb(int rgb)
	{
		return ((rgb >> 16 & 255) / 255., (rgb >> 8 & 255) / 255., (rgb & 255) / 255.);
	}

	// 区画の光の色を替える（台本の tint 群 RRGGBB [t=秒]。DR-031）
	void Tint(int tag, int rgb, double sec)
	{
		let l = GetLight(tag);
		l.turn = false;
		l.colFrom = l.col;
		l.colTo = Rgb(rgb);
		l.colT0 = level.maptime;
		l.colDur = max(1, int(sec * TICRATE + 0.5));
	}

	// 番の席（carts/versus の回し方：2 小節で 1 組。呼ぶ席の次の小節は、返す席）。クロックがなければ −1
	static int TurnSeat(double barTicks)
	{
		double t = FC85.ClockHeard();
		if (t < 0 || FC85.ClockBpm() <= 0) return -1;
		int bar = int(floor(t / barTicks)), k = bar >> 1;
		return (bar & 1 ? k + 1 : k) % 2;
	}

	// 暗く落とす（台本の blackout 拍 [群]）：その群の明かりを、拍 の間だけ消す（画面の光だけが残る）
	Array<int> blackTags;
	int blackTil;

	void Blackout(double beats, out Array<int> tags)
	{
		double bpm = FC85.ClockBpm();
		blackTags.Copy(tags);
		for (int i = 0; i < tags.Size(); i++) GetLight(tags[i]);
		blackTil = level.maptime + max(1, int(beats * 60 * TICRATE / (bpm > 0 ? bpm : 120.) + 0.5));
	}

	// 音と番に応える明かり（Tick の前に。handler が呼ぶ）
	void React(FC85Handler h)
	{
		int seat = TurnSeat(h.cues.barTicks);
		for (int i = 0; i < lights.Size(); i++)
		{
			let l = lights[i];
			if (l.pulseAmt != 0 && l.pulse) l.pulseNow = max(clamp(h.osc.Feature(l.pulse, h.cues, h.perf), 0., 1.), l.pulseNow * 0.7);
			else l.pulseNow = 0;
			if (!l.turn || seat < 0) continue;
			// 番が替わったら、3 tic ほどでその席の色に
			l.colFrom = l.col;
			l.colTo = l.turnCol[seat];
			l.colT0 = level.maptime - 1;
			l.colDur = 3;
		}
	}

	void FadeLight(int tag, double to, double sec)
	{
		let l = GetLight(tag);
		l.from = l.base;
		l.to = to;
		l.t0 = level.maptime;
		l.dur = int(sec * TICRATE + 0.5);
		if (l.dur <= 0) l.base = to;
	}

	// 人を道に沿って歩かせる（入力は止める）。速さは単位/秒
	void Walk(out Array<double> xs, out Array<double> ys, double speed)
	{
		wx.Clear();
		wy.Clear();
		for (int i = 0; i < xs.Size(); i++)
		{
			wx.Push(xs[i]);
			wy.Push(ys[i]);
		}
		widx = 0;
		wbest = 1e9;
		wstuck = 0;
		wspeed = speed;
		walking = wx.Size() > 0;
	}

	void StopWalk()
	{
		walking = false;
		let mo = players[consoleplayer].mo;
		if (mo)
		{
			mo.vel.xy = (0, 0);
			mo.PlayIdle();
		}
	}

	void SitAtConsole(bool on)
	{
		PlayerInfo p = players[consoleplayer];
		atConsole = on;
		lastPad = 0;
		FC85.SetInput(0);
		Console.Printf(on ? "fc85: 卓についた（前後左右＝十字、撃つ＝A、別の撃ち方＝B、跳ぶ＝C、屈む＝START、使う＝離れる）" : "fc85: 卓を離れた");
	}

	void Tick()
	{
		PlayerInfo p = players[consoleplayer];
		let mo = p.mo;

		// 画面の明かり：平均の色は暗い（黒い縁を含む）ので glowGain 倍にして 255 で止める
		double lv = FC85.AudioLevel();
		for (int i = 0; i < screens.Size(); i++)
		{
			let sc = screens[i];
			if (!sc.glow) continue;
			Color c = sc.seat == 0 ? FC85.ScreenColor() : sc.seat == 4 ? FC85.BigColor() : FC85.SeatColor(sc.seat);
			double g = glowGain;
			Color lc = Color(int(min(255, c.r * g)), int(min(255, c.g * g)), int(min(255, c.b * g)));
			sc.glow.A_AttachLight('fc85', DynamicLight.PointLight, lc, int(sc.radius), 0);
		}

		// 区画の明るさ：フェード、ちらつき、音の大きさ
		for (int i = 0; i < lights.Size(); i++)
		{
			let l = lights[i];
			if (l.dur > 0)
			{
				double u = (level.maptime - l.t0) / double(l.dur);
				if (u >= 1)
				{
					l.base = l.to;
					l.dur = 0;
				}
				else l.base = l.from + (l.to - l.from) * u;
			}
			if (l.colDur > 0)
			{
				double u = min((level.maptime - l.colT0) / double(l.colDur), 1.);
				l.col = l.colFrom + (l.colTo - l.colFrom) * u;
				if (u >= 1) l.colDur = 0;
				Color c = Color(int(l.col.x * 255 + 0.5), int(l.col.y * 255 + 0.5), int(l.col.z * 255 + 0.5));
				int v32 = c.r << 16 | c.g << 8 | c.b;
				if (v32 != l.colSent)
				{
					l.colSent = v32;
					for (int k = 0; k < l.secs.Size(); k++) level.Sectors[l.secs[k]].SetColor(c);
				}
			}
			double v = l.base;
			if (l.flicker > 0)
			{
				// たまに暗くなり、数 tic で戻る
				if (frandom[fc85](0, 1) < l.flicker * 0.08) l.dip = frandom[fc85](0.3, 0.9);
				v *= 1 - l.dip;
				l.dip *= 0.6;
			}
			if (l.react > 0) v += min(1., lv * 4) * l.react * 160;
			v += l.pulseNow * l.pulseAmt * 160;
			v *= l.gain;
			if (level.maptime < blackTil && blackTags.Find(l.tag) < blackTags.Size()) v = 8;
			int iv = clamp(int(v), 0, 255);
			for (int k = 0; k < l.secs.Size(); k++) level.Sectors[l.secs[k]].SetLightLevel(iv);
		}

		// 天井の明かりの動的な明かりは、いる区画の明るさに合わせる
		for (int i = 0; i < lamps.Size(); i++)
		{
			let a = lamps[i];
			if (!a) continue;
			double k = clamp((a.CurSector.lightlevel - 64) / 112., 0., 1.4);
			Color sc = a.CurSector.ColorMap.LightColor;   // 区画の光の色（tint）を灯りにも
			int r = int(min(255, sc.r * k)), g = int(min(255, 236 * k * sc.g / 255)), b = int(min(255, 200 * k * sc.b / 255));
			a.A_AttachLight('lamp', DynamicLight.PointLight, Color(r, g, b), 320, 0, DynamicLight.LF_ATTENUATE);
		}

		// スイッチの表示の明かり（通常は緑、ベンドしていれば赤）
		for (int i = 0; i < switches.Size(); i++)
		{
			let sw = switches[i];
			if (!sw.led) continue;
			Color col = sw.pos ? Color(255, 40, 0) : Color(0, 120, 30);
			sw.led.A_AttachLight('led', DynamicLight.PointLight, col, 28, 0);
		}

		if (!mo) return;

		// 歩かせる
		if (walking)
		{
			Vector2 tgt = (wx[widx], wy[widx]);
			Vector2 d = tgt - mo.pos.xy;
			double step = wspeed / TICRATE;
			if (d.Length() < wbest - 1)
			{
				wbest = d.Length();
				wstuck = 0;
			}
			else if (++wstuck > TICRATE * 3 / 2)
				Console.Printf(TEXTCOLOR_ORANGE .. "fc85: 道の点 %d (%.0f, %.0f) に届かない。次へ", widx + 1, tgt.x, tgt.y);
			if (d.Length() <= max(step, 4.) || wstuck > TICRATE * 3 / 2)
			{
				widx++;
				wbest = 1e9;
				wstuck = 0;
				if (widx >= wx.Size()) StopWalk();
			}
			if (walking)
			{
				tgt = (wx[widx], wy[widx]);
				d = tgt - mo.pos.xy;
				Vector2 dir = d.Length() > 0 ? d.Unit() : (0, 0);
				mo.vel.xy = dir * step;
				p.vel = mo.vel.xy; // 歩く揺れ（人の目）
				double want = atan2(dir.y, dir.x);
				double da = Actor.deltaangle(mo.angle, want);
				mo.A_SetAngle(mo.angle + clamp(da, -5., 5.), SPF_INTERPOLATE);
				mo.A_SetPitch(mo.pitch * 0.9, SPF_INTERPOLATE);
				if (mo.InStateSequence(mo.CurState, mo.SpawnState)) mo.PlayRunning();
			}
		}

		bool frozen = walking || atConsole || !control || hold;
		if (frozen) p.cheats |= CF_TOTALLYFROZEN;
		else p.cheats &= ~CF_TOTALLYFROZEN;

		int buttons = mo.GetPlayerInput(INPUT_BUTTONS);
		bool use = (buttons & BT_USE) && !(prevButtons & BT_USE);
		prevButtons = buttons;

		if (atConsole)
		{
			int pad = 0;
			int fwd = mo.GetPlayerInput(INPUT_FORWARDMOVE);
			int side = mo.GetPlayerInput(INPUT_SIDEMOVE);
			if (fwd > 0) pad |= 1;
			if (fwd < 0) pad |= 2;
			if (side < 0) pad |= 4;
			if (side > 0) pad |= 8;
			if (buttons & BT_ATTACK) pad |= 16;
			if (buttons & BT_ALTATTACK) pad |= 32;
			if (buttons & BT_JUMP) pad |= 64;
			if (buttons & BT_CROUCH) pad |= 128;
			if (pad != lastPad)
			{
				FC85.SetInput(pad);
				lastPad = pad;
			}
			if (use) SitAtConsole(false);
			return;
		}

		if (!use || walking || !control) return;
		FLineTraceData t;
		if (!mo.LineTrace(mo.angle, 160, mo.pitch, TRF_THRUACTORS, p.viewz - mo.pos.z, 0, 0, t)) return;
		if (t.HitType != FLineTraceData.TRACE_HitWall || !t.HitLine) return;
		if (t.HitTexture == screenTex)
		{
			SitAtConsole(true);
			return;
		}
		int ln = t.HitLine.Index();
		for (int i = 0; i < switches.Size(); i++)
		{
			if (switches[i].line == ln)
			{
				SetSwitch(switches[i].n, -1);
				return;
			}
		}
		if (switches.Size() == 0 && t.HitTexture == legacySwitchTex)
		{
			FC85.Bend("mode toggle");
			Console.Printf("fc85: スイッチ → mode toggle");
		}
	}
}
