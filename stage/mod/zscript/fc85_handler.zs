// 上演の仕掛けをまとめるイベントの受け口（docs/impl/uzdoom-stage.md）。
//
// 卓の命令（KEYCONF の alias。中身は netevent）：
//   fc85go               きっかけ。wait cue を放す。場面が終わっていれば次の場面へ
//   fc85scene <名前>     場面を頭から始める
//   fc85flow <名前> [分:秒]   流れ（台本の flow）をその時刻から始める（頭出し）。fc85flow stop で止める
//   fc85cam <ショット> [始め]   ショットに切る（person で人の目）。始めは道の時間の 0〜1（既定 0。上演の台本で、
//                        道の途中から始める）
//   fc85stop             場面を止める（カメラはそのまま）
//   fc85reload           台本を読み直す（CVAR fc85_cues の道か、pk3 の fc85cues.txt）
//   fc85campos           今の視点を key の行の形で出す（台本に写す）
//   fc85fly              飛ぶカメラを入れる・切る（人の入力でカメラを動かす。ショットを作るとき）
//   fc85where            人の位置を pt の行の形で出す
//   fc85sw <番号>        試験盤のスイッチを次へ。fc85swset <番号> <状態> で決めた状態に
//   fc85list             ショット・道・場面の名前を出す
//   fc85do <手順>        場面の手順を 1 つ、その場で行う（例 fc85do light hall 96。語は 16 まで）

class FC85Handler : EventHandler
{
	FC85Stage stage;
	FC85Director director;
	FC85Cues cues;
	FC85Play perf;   // 演者の卓（崩す・直す・台数。fc85_versus.zs）
	FC85Viz viz;     // 音の球（fc85_viz.zs。台本の viz）
	FC85OscOut osc;  // 音の特徴を OSC で外へ（台本の oscmap・osc）
	FC85Comp comp;   // 画面の後処理 fc85comp（台本の compmap・comp）
	FC85Vj vj;       // VJ の卓（fc85_vj.zs。台本の vj・bank）
	FC85Bends bends; // 叩くベンド（fc85_bends.zs。台本の wire・dial・face）
	FC85Feed feed;   // 上演の状態を操る人の手もとの表示へ（fc85_feed.zs。CVAR fc85_osc_out）
	FC85Led led;     // 卓の LED（fc85_led.zs。台本の leddev・led・ledname、CVAR fc85_ctl_out）
	// VJ の卓の画面の値（ui が読む）：DOOM と fc85 の画の混ぜ具合（fc85_vj.zs の Mix）、混ぜる fc85 の画（0 A、1 B、2 並べて）、拍の頭の白い光
	double vjMix, vjFlash;
	int vjSrc;

	// 画面の暗転と、上下の黒い帯（ui が読む）
	double fadeFrom, fadeTo, boxFrom, boxTo;
	int fadeT0, fadeTics, boxT0, boxTics;
	// fc85 の画面を全面に重ねる濃さ（overlay）。add なら足して重ねる
	double overFrom, overTo;
	int overT0, overTics;
	bool overAdd;

	void Overlay(double to, double sec, bool add)
	{
		overFrom = OverlayAt(level.maptime);
		overTo = to;
		overT0 = level.maptime;
		overTics = int(sec * TICRATE + 0.5);
		if (to > 0) overAdd = add;
	}

	clearscope double OverlayAt(double t) const
	{
		if (overTics <= 0 || t >= overT0 + overTics) return overTo;
		return overFrom + (overTo - overFrom) * clamp((t - overT0) / overTics, 0., 1.);
	}

	void Fade(double to, double sec)
	{
		fadeFrom = FadeAt(level.maptime);
		fadeTo = to;
		fadeT0 = level.maptime;
		fadeTics = int(sec * TICRATE + 0.5);
	}

	// 終わりのロゴ（DR-038）：ふだんは終わりの部屋（Godot）が出す。部屋が出ていないときだけ、DOOM の画の上に同じに出す
	double logoFrom, logoTo, logoT0;
	int logoTics;

	void Logo(double to, double sec)
	{
		logoFrom = LogoAt(level.maptime);
		logoTo = to;
		logoT0 = level.maptime;
		logoTics = int(sec * TICRATE + 0.5);
	}

	clearscope double LogoAt(double t) const
	{
		if (logoTics <= 0 || t >= logoT0 + logoTics) return logoTo;
		return logoFrom + (logoTo - logoFrom) * clamp((t - logoT0) / logoTics, 0., 1.);
	}

	void Letterbox(bool on, double sec)
	{
		boxFrom = BoxAt(level.maptime);
		boxTo = on ? 1 : 0;
		boxT0 = level.maptime;
		boxTics = int(sec * TICRATE + 0.5);
	}

	clearscope double FadeAt(double t) const
	{
		if (fadeTics <= 0 || t >= fadeT0 + fadeTics) return fadeTo;
		return fadeFrom + (fadeTo - fadeFrom) * clamp((t - fadeT0) / fadeTics, 0., 1.);
	}

	clearscope double BoxAt(double t) const
	{
		if (boxTics <= 0 || t >= boxT0 + boxTics) return boxTo;
		double u = clamp((t - boxT0) / boxTics, 0., 1.);
		u = u * u * (3 - 2 * u);
		return boxFrom + (boxTo - boxFrom) * u;
	}

	void LoadCues()
	{
		String text;
		let cv = CVar.FindCVar("fc85_cues");
		String path = cv ? cv.GetString() : "";
		if (path.Length()) text = FC85.ReadText(path);
		if (text.Length() == 0)
		{
			int lump = Wads.CheckNumForFullName("fc85cues.txt");
			if (lump >= 0) text = Wads.ReadLump(lump);
		}
		cues.Parse(text);
		stage.SetupSwitches(cues.switchDefs);
	}

	override void WorldLoaded(WorldEvent e)
	{
		stage = new("FC85Stage");
		director = new("FC85Director");
		cues = new("FC85Cues");
		perf = new("FC85Play");
		viz = new("FC85Viz");
		viz.Init();
		osc = new("FC85OscOut");
		comp = new("FC85Comp");
		comp.Init();
		vj = new("FC85Vj");
		vj.Init();
		bends = new("FC85Bends");
		feed = new("FC85Feed");
		led = new("FC85Led");
		stage.Init();
		LoadCues();
		stage.ResendSwitches();
		let mo = players[consoleplayer].mo;
		if (mo) director.Init(mo.pos + (0, 0, 41));
		String map = level.MapName.MakeLower();
		for (int i = 0; i < cues.onloadMaps.Size(); i++)
			if (cues.onloadMaps[i] == map) cues.Start(cues.onloadScenes[i], self);
	}

	override void WorldTick()
	{
		if (!stage) return;
		perf.Tick(self);
		cues.RunFlow(self);
		cues.Run(self);
		vj.Tick(self);
		bends.Tick(self);
		stage.hold = director.flying;
		stage.React(self);
		stage.Tick();
		director.Tick();
		viz.Tick();
		osc.Tick(cues, perf);
		comp.Tick(cues, osc, perf);
		feed.Tick(self);
		led.Tick(self);
	}

	override void NetworkProcess(ConsoleEvent e)
	{
		if (!stage || e.Player != consoleplayer) return;
		Array<String> p;
		e.Name.Split(p, ":");
		String cmd = p[0].MakeLower();
		String arg = p.Size() > 1 ? p[1] : "";
		if (cmd == "fc85go") cues.Go(self);
		else if (cmd == "fc85scene") cues.Start(arg, self);
		else if (cmd == "fc85flow")
		{
			// fc85flow 名前 [分:秒|章] | fc85flow stop（alias が fc85flow:名前:分:秒 で渡す。分:秒 の : で 2 つに割れる）
			if (arg ~== "stop" || arg.Length() == 0) cues.FlowStop();
			else
			{
				String at = p.Size() > 2 ? p[2] : "";
				if (p.Size() > 3 && p[3].Length()) at = at .. ":" .. p[3];
				cues.FlowStartArg(arg, at, self);
			}
		}
		else if (cmd == "fc85stop") cues.Halt();
		else if (cmd == "fc85reload")
		{
			cues.Halt();
			director.cycle.Clear();
			vj.bank = null;
			LoadCues();
			stage.ResendSwitches();
		}
		else if (cmd == "fc85cam")
		{
			let s = cues.FindShot(arg);
			if (s)
			{
				vj.Manual(s, p.Size() > 2 ? p[2].ToDouble() : 0., self);
			}
			else Console.Printf(TEXTCOLOR_RED .. "fc85: ショット %s がない", arg);
		}
		else if (cmd == "fc85fly") director.Fly(!director.flying);
		else if (cmd == "fc85campos") Console.Printf("%s", director.PoseLine());
		else if (cmd == "fc85where")
		{
			let mo = players[consoleplayer].mo;
			if (mo) Console.Printf("pt %.0f %.0f    # 向き %.0f", mo.pos.x, mo.pos.y, Actor.Normalize180(mo.angle));
		}
		else if (cmd == "fc85sw") stage.SetSwitch(e.Args[0], -1);
		else if (cmd == "fc85swset") stage.SetSwitch(e.Args[0], e.Args[1]);
		else if (cmd == "fc85do")
		{
			// alias が語を : でつないで渡す（fc85do:light:hall:96:::）
			String line = "";
			for (int i = 1; i < p.Size(); i++) if (p[i].Length()) line = line .. (line.Length() ? " " : "") .. p[i];
			cues.DoStep(line, self);
		}
		else if (cmd == "fc85list")
		{
			String s = "ショット：";
			for (int i = 0; i < cues.shots.Size(); i++) s = s .. " " .. cues.shots[i].name;
			s = s .. "\n道：";
			for (int i = 0; i < cues.paths.Size(); i++) s = s .. " " .. cues.paths[i].name;
			s = s .. "\n場面：";
			for (int i = 0; i < cues.scenes.Size(); i++) s = s .. " " .. cues.scenes[i].name;
			Console.Printf("%s", s);
		}
	}

	// 席の画面を、x から幅 bw の帯の真ん中に、枠（画のない縁）の外を切って足す。size は 320×240 の画の全体の高さ。中身のある所は
	// 横 42〜298、縦 26〜218 ほどなので、その真ん中 (170, 122) を帯の真ん中に合わせる
	ui void Machine(int seat, double x, double bw, double size, double a)
	{
		TextureID tex = TexMan.CheckForTexture(seat ? "FC85SCR1" : "FC85SCRN", TexMan.Type_Any);
		if (!tex.IsValid()) return;
		double k = size / 240, h = Screen.GetHeight();
		Screen.DrawTexture(tex, false, x + bw / 2 - 170 * k, h / 2 - 122 * k, DTA_DestWidthF, 320 * k, DTA_DestHeightF, size,
			DTA_ClipLeft, int(x), DTA_ClipRight, int(x + bw), DTA_Alpha, a, DTA_LegacyRenderStyle, STYLE_Add);
	}

	override void RenderOverlay(RenderEvent e)
	{
		if (!stage) return;
		int w = Screen.GetWidth(), h = Screen.GetHeight();
		double t = level.maptime + e.FracTic;
		double box = BoxAt(t);
		double ov = OverlayAt(t);
		if (ov > 0)
		{
			// 4:3 の画面を、上下の黒い帯の内側の高さいっぱいに。重ねない（add でない）ときは、まわりも暗くする
			TextureID tex = TexMan.CheckForTexture("FC85SCRN", TexMan.Type_Any);
			int bh = int(h * 0.128 * box + 0.5);
			int dh = h - 2 * bh, dw = dh * 4 / 3;
			if (!overAdd) Screen.Dim(0, ov, 0, 0, w, h);
			if (tex.IsValid())
				Screen.DrawTexture(tex, false, (w - dw) / 2, bh, DTA_DestWidth, dw, DTA_DestHeight, dh, DTA_Alpha, ov,
					DTA_LegacyRenderStyle, overAdd ? STYLE_Add : STYLE_Translucent);
		}
		if (vjMix > 0.002)
		{
			// DOOM のカメラと fc85 の画を混ぜる（DR-050）。真ん中では両方がそのままの明るさで重なり、上げると DOOM が、下げると
			// fc85 が退く
			double doom = min(1., 2 * (1 - vjMix)), mach = min(1., 2 * vjMix);
			if (doom < 0.998) Screen.Dim(0, 1 - doom, 0, 0, w, h);
			if (vjSrc < 2) Machine(vjSrc, 0, w, h * 1.2, mach);
			else
			{
				Machine(0, 0, w / 2, w * 0.5 / 0.84 * 0.75, mach);
				Machine(1, w / 2, w - w / 2, w * 0.5 / 0.84 * 0.75, mach);
			}
		}
		if (vjFlash > 0.002) Screen.Dim(0xFFFFFF, vjFlash * 0.6, 0, 0, w, h);   // VJ：拍の頭の白い光
		if (box > 0)
		{
			// 16:9 の画面を 2.39:1 にする帯
			int bh = int(h * 0.128 * box + 0.5);
			Screen.Dim(0, 1, 0, 0, w, bh);
			Screen.Dim(0, 1, 0, h - bh, w, bh);
		}
		double f = FadeAt(t);
		if (f > 0) Screen.Dim(0, f, 0, 0, w, h);
		double lg = LogoAt(t);
		if (lg > 0.002)
		{
			TextureID tex = TexMan.CheckForTexture("FC85LOGO", TexMan.Type_Any);
			if (tex.IsValid())
			{
				Vector2 sz = TexMan.GetScaledSize(tex);
				double dh = h * 0.18, dw = dh * sz.x / sz.y;
				Screen.DrawTexture(tex, false, (w - dw) / 2, (h - dh) / 2, DTA_DestWidthF, dw, DTA_DestHeightF, dh, DTA_Alpha, lg);
			}
		}

		let cv = CVar.GetCVar("fc85_cueinfo", players[consoleplayer]);
		if (cv && cv.GetBool())
		{
			Screen.DrawText(NewSmallFont, Font.CR_GRAY, 8, 8, cues.scene ? cues.status : "fc85: 場面なし（fc85scene <名前>、fc85go）",
				DTA_VirtualWidth, w / 2, DTA_VirtualHeight, h / 2);
			if (cues.flowStatus.Length())
				Screen.DrawText(NewSmallFont, Font.CR_GOLD, 8, 8 + NewSmallFont.GetHeight(), cues.flowStatus,
					DTA_VirtualWidth, w / 2, DTA_VirtualHeight, h / 2);
			if (vj.bank)
				Screen.DrawText(NewSmallFont, Font.CR_CYAN, 8, 8 + 2 * NewSmallFont.GetHeight(), vj.status,
					DTA_VirtualWidth, w / 2, DTA_VirtualHeight, h / 2);
			if (cues.subtitle.Length() && level.maptime < cues.subtitleUntil)
				Screen.DrawText(NewSmallFont, Font.CR_WHITE, 8, h / 2 - 24, cues.subtitle,
					DTA_VirtualWidth, w / 2, DTA_VirtualHeight, h / 2);
		}
	}
}
