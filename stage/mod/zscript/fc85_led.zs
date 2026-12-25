// 卓の LED（2026-12-20 [P]。docs/impl/uzdoom-stage.md §10「卓の LED」）：つまみとボタンの LED を、役の群で色分けし、
// 舞台と SNN の状態（崩れ、直す頃合い、次の章、ミュート、VJ の枠など）で点ける。卓へは CVAR fc85_ctl_out の装置で
// 出す（FC85.CtlOut。舞台は卓の便りを受けるので、live.py の口の入れ切りも同じ便りから写す）。
//
// 台本の行：
//   leddev 名前 種類 チャンネル [テンプレート]
//       卓（名前は fc85_ctl_out の名前）。種類 xl は Launch Control XL（SysEx で LED。テンプレートは 0〜15、factory 8 は 15。
//       開けたらそのテンプレートに替える）、lc3 は Launch Control 3 の DAW モード（開けたら DAW モードにして面を DAW Control
//       に、終えるとき戻す。LED は CC の値でパレットの色。DAW モードの間、VJ の卓のボタンは 0 を押したとみなさない）。
//       チャンネルは舞台が置き直した後の卓のチャンネル（ctlchan・vjchan）
// 光り方の決まり（DR-034 [P]。どちらの卓も）：消えている＝押しても何も起きない、薄い＝待っている（使える）、明るい＝効いている・
// 鳴っている、点滅＝今が押し時・次の頭を待っている。Launch Control 3 では「今それ」を白で出す（色は役、白は今）。
//
//   led 名前 note|cc|btn 番号 [@面] 色[/色2[/色3]] 動き [引数…]
//       @面 を書いた行は、VJ の卓がその面のときだけ（fc85_bends.zs）
//       色は red・green・amber・yellow（xl）、ほかに orange・lime・teal・cyan・sky・azure・blue・purple・magenta・pink・white
//       （lc3）。色2 は「切れている」とき（toggle の切、cycle の終わり、slot の手で持つ）。btn は CC で送るボタン（来た便りは
//       どれも押した）。動き：
//         fixed            いつも薄く
//         value            つまみの値で明るく（VJ の卓で vjturn なら積んだ値）
//         center           つまみの真ん中から離れるほど明るく（z のように真ん中が 0 のもの）
//         press [CC]       薄く、押すと 0.3 秒明るく。CC を書けば、SNN のそのつまみが上がっている間は中くらいに
//         toggle [on]      押すたびに入れ切り（on は始めが入）。入は明るく色、切は薄く（色2 があれば色2 で明るく）
//         cycle 数         押すたびに 0〜数−1 を回る。0 は薄く、だんだん明るく、最後は色2
//         radio 組 [on]    組の中で最後に押したものを明るく
//         glitch 席        その席が崩れていれば明るく（崩れていなければ薄く）
//         fix 席           その席が崩れていれば、小節の頭の直せる幅（fixwindow）の間だけ明るく（ほかは薄く）
//         restore          どこかの席が崩れているか、ベンドの型・つまみの線が効いていれば明るく（何もなければ消す）
//         next             次の章：章の中は薄く、目安の 8 小節前から小節の頭で光り、目安を越えたら点滅、決まったら明るく
//         cancel           次の章が決まって待っている間だけ明るく（取り消せる）
//         part チャンネル   SNN がその部（MIDI のチャンネル 1〜16）の音を出すたびに光る。押すたびに入れ切り、止めている間は色2
//         genre 番号 [on]  SNN のジャンルの混ざり：つまみの値か、手順 snn note 番号 で選んだもの。いちばん多いものを明るく
//         front CC         粒の区間（live.py の bloom）：押すたびに入れ切り、手順 snn cc CC 値 でも替わる。開いているほど明るく
//         with 線…         その線かつまみの線のどれかが効いている間だけ、つまみの値で明るく（ほかは薄く）
//         gate 名前        値だけのつまみの線（刻み）の速さで点滅。0 なら薄く
//         pat 席|ring 型   その席（ring は輪の動いている席のどれか）でその型が走っていれば明るく
//         hold 線          その線（wire）が入っていれば明るく（色2 があれば色2 で）
//         dial 名前        つまみの線（dial）の今の値で明るく
//         target           曲げる相手：全部は薄く、演者は小節に 1 回、A・B は小節に 2 回光る
//         face 名前        その面なら明るく
//         view 型          fc85 の画がその型なら明るく（色2 があれば色2 で）、小節の頭を待つ間は点滅
//         viewchap         fc85 の画が章のままなら明るく、VJ が替えている間は薄く
//         hand             カメラか場面を手で持っていれば色2、すべて自動なら色 1（どちらも明るく。色で手と自動がわかる）
//         mix              VJ の混ぜ具合のつまみ：今の値で明るく、手で持つ間は色2
//         viz              VJ の音の球のつまみ：球が出ていれば値で明るく、出ていなければ消す（回しても何も起きない）
//         knobs            VJ の卓のつまみのどれかが 0 でなければ明るく、みな 0 なら消す（全部戻すボタン）
//         slot 枠          VJ のカメラの組の枠（1〜8）：組にない枠は消し、今の枠は色2 で明るく（手で持つ間は色3）、待っている
//                          枠は点滅、ほかは薄く
//   ledname 名前 番号 文字…
//       lc3：つまみの画面に出す名前（ASCII）
// 点滅は拍に合わせる（クロックがなければ 0.5 秒）。

class FC85LedDev play
{
	String name, kind;
	int chan, template;
	int gen;                // 初めの便りを送った回（FC85.CtlOutGen）
	bool rel;               // lc3：つまみを相対（回した分だけ。CC 77〜92、64 が動かない）にしてある
	String valSent[128];    // lc3：つまみの画面に出した値の文字
	bool daw;               // lc3：DAW モード（DAW Control・Mixer）にしてある。ボタンは押すと 127、離すと 0（FC85Vj.Input）
	int mode, modeAt;       // lc3：今の面の型（2 が DAW Control）と、次に戻す便りを送る tic
	bool stray;             // lc3：ほかの型に入っている（戻ったら、つまみと LED を送り直す）
	int last[256];          // 来た値：0〜127 は CC、128〜255 はノート（−1 は来ていない）
	int sent[128];          // LED の番地ごとに送った値（−1 は送っていない）
	String screen;          // 画面に出した文字（lc3）
	Array<String> names;    // ledname：番号|文字

	void Reset()
	{
		for (int i = 0; i < 128; i++) sent[i] = -1;
		screen = "";
	}
}

class FC85LedDef play
{
	int dev;
	int type;               // 0 ノート、1 CC、2 btn（CC で送るボタン）
	int num;
	String col, alt, alt3;
	double w;               // genre：混ざりの重み
	int hits, flash;        // part：前に見た音の数と、最後に鳴った tic
	String face;            // その面のときだけ（空はいつも）
	String mode;
	Array<String> args;
	int addr;               // LED の番地（xl は SysEx の番地、lc3 は CC の番号）。−1 は LED がない
	int state;              // toggle・cycle・radio の今
	int pressTic;           // 最後に押した tic
	int line;

	int Cc() { return args.Size() ? args[0].ToInt() : -1; }   // front の CC
}

class FC85Led play
{
	Array<FC85LedDev> devs;
	Array<FC85LedDef> defs;
	int cueGen;
	String shownFace;   // 今の面（Saw が見る）

	void Setup(FC85Cues cues)
	{
		cueGen = cues.parseGen;
		devs.Clear();
		defs.Clear();
		for (int i = 0; i < cues.ledDevLines.Size(); i++)
		{
			Array<String> t;
			cues.ledDevLines[i].Split(t, " ", TOK_SKIPEMPTY);
			let d = new("FC85LedDev");
			d.name = t[0];
			d.kind = t[1].MakeLower();
			d.chan = t[2].ToInt();
			d.template = t.Size() > 3 ? clamp(t[3].ToInt(), 0, 15) : 15;
			if (d.kind != "xl" && d.kind != "lc3")
			{
				Console.Printf(TEXTCOLOR_RED .. "fc85: leddev の種類は xl か lc3：%s", cues.ledDevLines[i]);
				continue;
			}
			for (int k = 0; k < 256; k++) d.last[k] = -1;
			d.Reset();
			devs.Push(d);
		}
		for (int i = 0; i < cues.ledNameLines.Size(); i++)
		{
			Array<String> t;
			cues.ledNameLines[i].Split(t, " ", TOK_SKIPEMPTY);
			int k = FindDev(t[0]);
			if (k >= 0) devs[k].names.Push(t[1] .. "|" .. FC85Cues.Join(t, 2));
		}
		for (int i = 0; i < cues.ledLines.Size(); i++)
		{
			Array<String> t;
			cues.ledLines[i].Split(t, " ", TOK_SKIPEMPTY);
			let e = new("FC85LedDef");
			e.line = cues.ledLineNo[i];
			e.dev = FindDev(t[0]);
			String ty = t[1].MakeLower();
			e.type = ty == "note" ? 0 : ty == "cc" ? 1 : ty == "btn" ? 2 : -1;
			e.num = t[2].ToInt();
			if (t[3].Left(1) == "@")
			{
				e.face = t[3].Mid(1);
				t.Delete(3);
				if (t.Size() < 5) { cues.Error(e.line, "led の色と動きがない：" .. cues.ledLines[i]); continue; }
			}
			Array<String> cc;
			t[3].Split(cc, "/");
			e.col = cc[0].MakeLower();
			e.alt = cc.Size() > 1 ? cc[1].MakeLower() : "";
			e.alt3 = cc.Size() > 2 ? cc[2].MakeLower() : "";
			e.mode = t[4].MakeLower();
			for (int k = 5; k < t.Size(); k++) e.args.Push(t[k]);
			if (e.dev < 0 || e.type < 0 || e.num < 0 || e.num > 127)
			{
				Console.Printf(TEXTCOLOR_RED .. "fc85: 台本 %d 行：led 名前 note|cc|btn 番号 色 動き：%s", e.line, cues.ledLines[i]);
				continue;
			}
			e.addr = Addr(devs[e.dev].kind, e.type, e.num);
			if (e.addr < 0)
			{
				Console.Printf(TEXTCOLOR_RED .. "fc85: 台本 %d 行：その口に LED がない：%s", e.line, cues.ledLines[i]);
				continue;
			}
			if ((e.mode == "toggle" || e.mode == "radio") && e.args.Size() && e.args[e.args.Size() - 1] ~== "on") e.state = 1;
			if (e.mode == "part") e.state = 1;
			if (e.mode == "genre" && e.args.Size() > 1) e.w = 1;
			defs.Push(e);
		}
	}

	int FindDev(String name)
	{
		for (int i = 0; i < devs.Size(); i++) if (devs[i].name ~== name) return i;
		return -1;
	}

	// そのチャンネルの卓のボタンが、押すと 127・離すと 0 を送るか（lc3 を DAW モードにしてある）。ほかは押すたびに 1 つ
	// （Launch Control 3 のカスタムモード。2026-12-19 に確かめた）
	bool Momentary(int ch)
	{
		for (int i = 0; i < devs.Size(); i++)
		{
			let d = devs[i];
			if (d.chan == ch && d.kind == "lc3" && d.daw && FC85.CtlOutGen(d.name) > 0) return true;
		}
		return false;
	}

	// そのチャンネルの卓のつまみが相対の便りを送るか（lc3 の DAW モード。CC は 13〜28 に 64 を足した 77〜92、値は 64 から
	// 右回りに上、左回りに下。端で止まらないので、舞台が値を 0 に戻した後もそのまま回せる）
	bool Relative(int ch)
	{
		if (fc85_vj_daw && ch == FC85.VjChannel()) return true;
		for (int i = 0; i < devs.Size(); i++)
			if (devs[i].chan == ch && devs[i].rel) return true;
		return false;
	}

	// つまみの画面に出す値：線のつまみは効き目（区切りの番号、刻みの長さ）、ほかは %
	static String KnobText(int num, FC85Handler h)
	{
		let cues = h.cues;
		for (int i = 0; i < cues.vjAction.Size(); i++)
		{
			if (cues.vjNum[i] != num || (cues.vjStatus[i] & 0xFF) != 0xB0) continue;
			Array<String> w;
			cues.vjAction[i].Split(w, " ", TOK_SKIPEMPTY);
			if (w.Size() > 0 && (w[0] ~== "vizsize" || w[0] ~== "wobble") && !h.viz.shown) return "NO SPHERE";
			if (w.Size() < 2 || !(w[0] ~== "dial")) break;
			let dl = cues.FindDial(w[1]);
			if (!dl) break;
			if (dl.kind == 1) return dl.zone > 0 && dl.on ? String.Format("%d / %d", dl.zone, dl.zones.Size() - 1) : "OFF";
			if (dl.kind == 2 && dl.nums.Size() > 2)
			{
				double v = dl.Value();
				return v <= 0 ? "OFF" : v >= 24 ? String.Format("%g BEAT", v / 24) : String.Format("1/%d", int(96 / v + 0.5));
			}
			break;
		}
		return String.Format("%d %%", int(h.vj.knob[num] / 1.27 + 0.5));
	}

	// LED の番地：xl は SysEx の番地（Launch Control XL Programmer's Reference：つまみ 0〜23、上のボタン 24〜31、下の
	// ボタン 32〜39、Device・Mute・Solo・Record Arm 40〜43、上・下・左・右 44〜47。factory テンプレートの番号から）、
	// lc3 は DAW モードの CC の番号（つまみ 13〜28、ボタン 37〜44）
	static int Addr(String kind, int type, int num)
	{
		if (kind == "lc3") return type == 0 ? -1 : num;
		if (type == 0)
		{
			if (num >= 41 && num <= 44) return 24 + num - 41;
			if (num >= 57 && num <= 60) return 28 + num - 57;
			if (num >= 73 && num <= 76) return 32 + num - 73;
			if (num >= 89 && num <= 92) return 36 + num - 89;
			if (num >= 105 && num <= 108) return 40 + num - 105;
			return -1;
		}
		if (num >= 13 && num <= 20) return num - 13;
		if (num >= 29 && num <= 36) return 8 + num - 29;
		if (num >= 49 && num <= 56) return 16 + num - 49;
		if (num >= 104 && num <= 107) return 44 + num - 104;
		return -1;
	}

	// 卓の便り（FC85Play.Tick がすべての便りを渡す。ch は 1〜16）
	void Saw(int ch, int st, int d1, int d2)
	{
		if (st == 0xB0 && d1 >= 77 && d1 <= 92 && Relative(ch)) d1 -= 64;   // 相対のつまみは、絶対の番号の口として
		for (int i = 0; i < devs.Size(); i++)
		{
			let d = devs[i];
			if (d.chan != ch) continue;
			int prev = -1;
			if (st == 0xB0)
			{
				prev = d.last[d1];
				d.last[d1] = d2;
				// lc3 の面の型の知らせ（チャンネル 7 の CC 30。舞台が卓のチャンネルに置き直す）：1・2 は DAW、ほかはカスタム。
				// 卓の Mode のボタンで替わる。上演では使わないので、DAW Control に戻す（Tick。2026-12-24）
				if (d.kind == "lc3" && d1 == 30)
				{
					d.daw = d2 == 1 || d2 == 2;
					d.mode = d2;
				}
			}
			else if (st == 0x90 || st == 0x80) d.last[128 + d1] = st == 0x80 ? 0 : d2;
			else continue;
			if (st == 0x90 && d2 > 0) SnnNote(d1);   // ジャンルの番号を卓から直に受けたときも（卓の代わり desksim.py）
			for (int k = 0; k < defs.Size(); k++)
			{
				let e = defs[k];
				if (e.dev != i || e.num != d1) continue;
				if (e.face.Length() && !(e.face ~== shownFace)) continue;
				if (e.mode == "genre" && st == 0xB0)
				{
					e.w = d2 / 127.;
					let hh = FC85Handler(EventHandler.Find("FC85Handler"));
					if (hh && hh.cues) hh.cues.MorphTouch(d1);
				}
				bool press;
				if (e.type == 0) press = st == 0x90 && d2 > 0;
				else if (e.type == 1) press = st == 0xB0 && d2 >= 64 && prev < 64;
				else press = st == 0xB0 && (!d.daw || d2 > 0);   // btn：来た便りはどれも押した（DAW モードなら 0 でないもの）
				if (press) Pressed(e);
			}
		}
	}

	// SNN のつまみの今の値（0〜127）。ジャンルのつまみは混ざりの重み（ボタンで替えた分も入る）
	double SnnValue(int cc)
	{
		for (int k = 0; k < defs.Size(); k++) if (defs[k].mode == "genre" && defs[k].num == cc) return defs[k].w * 127;
		for (int i = 0; i < devs.Size(); i++) if (devs[i].kind == "xl") return max(devs[i].last[cc], 0);
		return 0;
	}

	void SnnCc(int cc, int v)
	{
		for (int k = 0; k < defs.Size(); k++)
			if (defs[k].mode == "genre" ? defs[k].num == cc : defs[k].mode == "front" && defs[k].Cc() == cc) defs[k].w = v / 127.;
		for (int i = 0; i < devs.Size(); i++) if (devs[i].kind == "xl") devs[i].last[cc] = v;   // 流れが動かしたつまみも、その値の明るさに
	}

	// 台本の手順 snn note 番号：その番号の genre だけにする
	void SnnNote(int num)
	{
		bool any = false;
		for (int k = 0; k < defs.Size(); k++) if (defs[k].mode == "genre" && defs[k].args.Size() && defs[k].args[0].ToInt() == num) any = true;
		if (!any) return;
		for (int k = 0; k < defs.Size(); k++) if (defs[k].mode == "genre") defs[k].w = defs[k].args.Size() && defs[k].args[0].ToInt() == num ? 1 : 0;
	}

	void Pressed(FC85LedDef e)
	{
		e.pressTic = level.maptime;
		if (e.mode == "toggle" || e.mode == "part") e.state = e.state ? 0 : 1;
		else if (e.mode == "front")
		{
			let hh = FC85Handler(EventHandler.Find("FC85Handler"));
			if (hh && hh.cues) hh.cues.MorphTouch(e.Cc());
			SnnCc(e.Cc(), e.w >= 0.5 ? 0 : 127);
		}
		else if (e.mode == "cycle") e.state = (e.state + 1) % max(1, e.args.Size() ? e.args[0].ToInt() : 2);
		else if (e.mode == "radio")
		{
			String grp = e.args.Size() ? e.args[0] : "";
			for (int k = 0; k < defs.Size(); k++)
			{
				let o = defs[k];
				if (o.mode == "radio" && o.dev == e.dev && (o.args.Size() ? o.args[0] : "") ~== grp) o.state = 0;
			}
			e.state = 1;
		}
	}

	// 拍の点滅（前の半拍で点く）。クロックがなければ 0.5 秒ごと
	static bool Blink()
	{
		double c = FC85.ClockHeard();
		if (c >= 0 && FC85.ClockBpm() > 0) return c / 24 - floor(c / 24) < 0.5;
		return (level.maptime / (TICRATE / 4)) % 2 == 0;
	}

	// 小節の頭から n 拍、拍ごとに短く光る（回数で読む）。クロックがなければ 0.5 秒の点滅
	static bool Flashes(int n, double barTicks)
	{
		double c = FC85.ClockHeard();
		if (c < 0 || FC85.ClockBpm() <= 0) return Blink();
		double b = (c / barTicks - floor(c / barTicks)) * barTicks / 24;
		return b < n && b - floor(b) < 0.4;
	}

	// 値 0〜127 を明るさ 1〜3 に
	static int ValueLevel(int v)
	{
		return v < 0 ? 1 : v < 10 ? 1 : v < 70 ? 2 : 3;
	}

	// 動きから、明るさ（0 消す、1 薄く、2 中、3 明るく）と色（返す 1 の位が明るさ、10 の位が 1 なら色2、2 なら色3）
	int Look(FC85LedDef e, FC85LedDev d, FC85Handler h)
	{
		let p = h.perf;
		let m = e.mode;
		int seat = e.args.Size() ? clamp(e.args[0].ToInt(), 0, 4) : 0;
		if (m == "fixed") return 1;
		if (m == "value")
		{
			int v = e.type == 0 ? d.last[128 + e.num] : d.last[e.num];
			if (d.chan == FC85.VjChannel() && h.cues.vjTurn > 1 && h.vj.knobSeen[e.num]) v = int(h.vj.knob[e.num]);
			return ValueLevel(v);
		}
		if (m == "center")
		{
			int v = d.last[e.num];
			if (v < 0) return 1;
			int dv = abs(v - 64);
			return dv < 8 ? 1 : dv < 40 ? 2 : 3;
		}
		if (m == "press")
		{
			if (level.maptime - e.pressTic < TICRATE * 3 / 10 && e.pressTic > 0) return 3;
			return e.args.Size() && SnnValue(e.args[0].ToInt()) >= 64 ? 2 : 1;
		}
		if (m == "toggle")
		{
			if (e.state) return 3;
			return e.alt.Length() ? 13 : 1;
		}
		if (m == "cycle")
		{
			int n = max(2, e.args.Size() ? e.args[0].ToInt() : 2);
			if (e.state == 0) return 1;
			if (e.state == n - 1 && e.alt.Length()) return 13;
			return e.state * 3 >= (n - 1) * 2 ? 3 : 2;
		}
		if (m == "radio") return e.state ? 3 : 1;
		if (m == "glitch")
		{
			int dep = p.depth[seat];
			return dep > 0 ? 3 : 1;
		}
		if (m == "fix")
		{
			if (p.depth[seat] <= 0) return 0;
			double heard = FC85.ClockHeard(), bpm = FC85.ClockBpm();
			if (heard < 0 || bpm <= 0) return 3;    // クロックがない：いつでも直せる
			double bar = h.cues.barTicks;
			double ms = (heard - round(heard / bar) * bar) * 60000. / (bpm * 24);
			return abs(ms) <= h.cues.fixWindowMs ? 3 : 1;
		}
		if (m == "restore")
		{
			for (int s = 0; s < 5; s++) if (p.depth[s] > 0 || p.patOn[s] > 0) return 3;
			return h.bends.AnyDial(h.cues) ? 3 : 0;
		}
		if (m == "next")
		{
			int ns = h.cues.NextState();
			if (ns == 0 || ns == 4) return 0;
			if (ns == 3) return 3;
			if (ns == 2) return Blink() ? 3 : 0;
			if (!h.cues.flow || h.cues.chap < 0) return 0;
			return h.cues.flow.chapters[h.cues.chap].bars - h.cues.chapBarNow <= 8 && Flashes(1, h.cues.barTicks) ? 3 : 1;
		}
		// 取り消し：次の章が決まっている間、強く光る。ふだんは弱く光る（長押しで終わりへ）
		if (m == "cancel") return h.cues.NextState() == 3 && !h.cues.armAuto ? 3 : h.cues.flow && h.cues.chap >= 0 && h.cues.NextState() != 4 ? 1 : 0;
		if (m == "part")
		{
			int n = FC85.SeatMidiHits(4, e.args.Size() ? e.args[0].ToInt() : 0);
			if (n != e.hits)
			{
				e.hits = n;
				e.flash = level.maptime;
			}
			if (!e.state) return e.alt.Length() ? 13 : 0;
			return e.flash > 0 && level.maptime - e.flash < 4 ? 3 : 1;
		}
		if (m == "genre")
		{
			double sum = 0;
			for (int k = 0; k < defs.Size(); k++) if (defs[k].mode == "genre") sum += defs[k].w;
			double u = sum > 0 ? e.w / sum : 0;
			return u < 0.05 ? 1 : u < 0.45 ? 2 : 3;
		}
		if (m == "front") return e.w < 0.05 ? 1 : e.w < 0.75 ? 2 : 3;
		if (m == "with")
		{
			bool act = false;
			for (int k = 0; k < e.args.Size(); k++)
			{
				let dl = h.cues.FindDial(e.args[k]);
				if (dl ? dl.U() > 0.01 : FC85.LaneSeats(e.args[k]) != 0) act = true;
			}
			return act ? max(2, ValueLevel(d.last[e.num])) : 1;
		}
		if (m == "gate")
		{
			let dl = e.args.Size() ? h.cues.FindDial(e.args[0]) : null;
			double v = dl ? dl.Value() : 0, c = FC85.ClockHeard();
			if (v <= 0) return 1;
			v = max(v, 6);   // 32 分は tic（1/35 秒）では追えないので 16 分で
			return c < 0 || c / v - floor(c / v) < 0.5 ? 3 : 1;
		}
		if (m == "pat")
		{
			String name = e.args.Size() > 1 ? e.args[1] : "";
			if (e.args.Size() && e.args[0] ~== "ring") return p.RingPattern(name, h.cues) ? 3 : 1;
			return p.RunningPattern(seat, name, h.cues) ? 3 : 1;
		}
		if (m == "hold") return e.args.Size() && FC85.LaneSeats(e.args[0]) ? (e.alt.Length() ? 13 : 3) : 1;
		if (m == "dial")
		{
			let dl = e.args.Size() ? h.cues.FindDial(e.args[0]) : null;
			if (!dl) return 1;
			double u = dl.U();
			return u <= 0.01 || (dl.kind == 1 && dl.zone == 0) ? 1 : u < 0.5 ? 2 : 3;
		}
		if (m == "target") return h.bends.target == 0 ? 1 : Flashes(h.bends.target, h.cues.barTicks) ? 3 : 0;
		if (m == "face") return e.args.Size() && h.bends.Face(h.cues) ~== e.args[0] ? 3 : 1;
		if (m == "view")
		{
			String w = e.args.Size() ? e.args[0] : "";
			if (h.cues.Queued("vjview " .. w)) return Blink() ? 3 : 1;
			return h.cues.viewNow[4] == FC85Cues.ViewIndex(w) ? (e.alt.Length() ? 13 : 3) : 1;
		}
		if (m == "viewchap") return h.cues.viewHand ? 1 : e.alt.Length() ? 13 : 3;
		if (m == "hand") return h.vj.hand || h.cues.viewHand ? 13 : 3;
		if (m == "mix") return ValueLevel(int(h.vj.knob[e.num])) + (h.vj.hand ? 10 : 0);
		if (m == "viz") return h.viz.shown ? ValueLevel(int(h.vj.knob[e.num])) : 0;
		if (m == "knobs") return h.vj.AnyKnob(h.cues) ? 3 : 0;
		if (m == "slot")
		{
			let vj = h.vj;
			int k = (e.args.Size() ? e.args[0].ToInt() : 0) - 1;
			if (!vj.bank || k < 0 || k >= vj.bank.shots.Size() || !h.cues.FindShot(vj.bank.shots[k])) return 0;
			if (vj.pend && vj.pendSlot == k) return Blink() ? 3 : 0;
			if (vj.slot == k) return vj.hand && !vj.pend && e.alt3.Length() ? 23 : e.alt.Length() ? 13 : 3;
			return 1;
		}
		return 1;
	}

	// 色と明るさを卓の値に。xl は赤と緑の明るさ（Programmer's Reference：16×緑＋赤＋12）、lc3 はパレットの番号
	// （Launch Control 3 programmer's reference のパレット。明るい色の 2 つ後が暗い色）
	static int Color(String kind, String col, int lv)
	{
		if (lv <= 0 || col == "off") return kind == "xl" ? 12 : 0;
		if (kind == "xl")
		{
			int r = 0, g = 0;
			if (col == "red") r = lv;
			else if (col == "green") g = lv;
			else if (col == "yellow") { g = lv; r = max(lv - 1, 1); }
			else { r = lv; g = lv; }   // amber、ほかの色も
			return 16 * g + r + 12;
		}
		int base;
		if (col == "white") return lv;  // 1 薄い灰、2 灰、3 白
		else if (col == "red") base = 5;
		else if (col == "orange" || col == "amber") base = 9;
		else if (col == "yellow") base = 13;
		else if (col == "lime") base = 17;
		else if (col == "green") base = 21;
		else if (col == "teal") base = 29;
		else if (col == "cyan") base = 33;
		else if (col == "sky") base = 37;
		else if (col == "azure") base = 41;
		else if (col == "blue") base = 45;
		else if (col == "purple") base = 49;
		else if (col == "magenta") base = 53;
		else if (col == "pink") base = 57;
		else base = 3;
		return lv >= 3 ? base : lv == 2 ? base + 1 : base + 2;
	}

	static String Hex(int v)
	{
		return String.Format("%02X", clamp(v, 0, 127));
	}

	// lc3：つまみは 2 段とも相対に（同じ手引きの「Absolute and relative encoder modes」）、つまみの名前
	void SetupSurface(FC85LedDev d)
	{
		FC85.CtlOut(d.name, "B6 45 7F");
		FC85.CtlOut(d.name, "B6 48 7F");
		d.rel = true;
		for (int k = 0; k < d.names.Size(); k++)
		{
			Array<String> nv;
			d.names[k].Split(nv, "|");
			if (nv.Size() < 2) continue;
			FC85.CtlOut(d.name, "F0 00 20 29 02 16 04 " .. Hex(nv[0].ToInt()) .. " 61 F7");   // 名前と文字の値の 2 行
			FC85.CtlOut(d.name, "F0 00 20 29 02 16 06 " .. Hex(nv[0].ToInt()) .. " 00 " .. Ascii(nv[1]) .. " F7");
			d.valSent[clamp(nv[0].ToInt(), 0, 127)] = "";
		}
	}

	void Tick(FC85Handler h)
	{
		if (cueGen != h.cues.parseGen) Setup(h.cues);
		String nowFace = h.bends.Face(h.cues);
		shownFace = nowFace;
		for (int i = 0; i < devs.Size(); i++)
		{
			let d = devs[i];
			int gen = FC85.CtlOutGen(d.name);
			if (gen == 0) continue;
			if (gen != d.gen)
			{
				// 開けた（開け直した）：卓のモードを決め、LED と画面をみな送り直す
				d.gen = gen;
				d.Reset();
				if (d.kind == "xl")
				{
					FC85.CtlOut(d.name, "F0 00 20 29 02 11 77 " .. Hex(d.template) .. " F7");
					FC85.CtlOutBye(d.name, String.Format("%02X 00 00", 0xB0 + d.template));   // その テンプレートの LED を消す
				}
				else
				{
					// DAW モードにし、面を DAW Control に（カスタムモードの面のままだと、つまみと下のボタンはカスタムモードの
					// 割り当てで MIDI の口に出る。Launch Control 3 programmer's reference の「The surface in DAW mode」）
					FC85.CtlOut(d.name, "9F 0C 7F");
					FC85.CtlOut(d.name, "B6 1E 02");
					FC85.CtlOutBye(d.name, "9F 0C 00");   // 舞台を終えるとき戻す
					d.daw = true;
					d.mode = 2;
					d.stray = false;
					SetupSurface(d);
				}
			}
			if (d.kind == "lc3" && d.mode != 2)
			{
				// 卓の Mode のボタンでほかの型に入った：戻ったと知らせが来るまで、0.5 秒ごとに DAW Control に戻す
				if (!d.stray) Console.Printf("fc85: VJ の卓が別のモード（%d）に入ったので、戻す", d.mode);
				if (!d.stray || level.maptime >= d.modeAt)
				{
					FC85.CtlOut(d.name, "B6 1E 02");
					d.modeAt = level.maptime + 18;
				}
				d.stray = true;
				continue;
			}
			if (d.stray)
			{
				d.stray = false;
				d.Reset();
				SetupSurface(d);
			}
			String batch = "";
			for (int k = 0; k < defs.Size(); k++)
			{
				let e = defs[k];
				if (e.dev != i) continue;
				if (e.face.Length() && !(e.face ~== nowFace)) continue;
				int lk = Look(e, d, h);
				int lv = lk % 10;
				if (lv == 1 && e.type == 2) lv = 2;     // Launch Control 3 のボタンは、いちばん暗い段だと色が見分けにくい
				int v = Color(d.kind, lk >= 20 && e.alt3.Length() ? e.alt3 : lk >= 10 && e.alt.Length() ? e.alt : e.col, lv);
				if (d.sent[e.addr] == v) continue;
				d.sent[e.addr] = v;
				if (d.kind == "xl") batch = batch .. " " .. Hex(e.addr) .. " " .. Hex(v);
				else FC85.CtlOut(d.name, "B0 " .. Hex(e.addr) .. " " .. Hex(v));
			}
			if (batch.Length()) FC85.CtlOut(d.name, "F0 00 20 29 02 11 78 " .. Hex(d.template) .. batch .. " F7");
			if (d.kind != "lc3") continue;
			Screen(d, h);
			for (int k = 0; k < d.names.Size(); k++)
			{
				int cc = clamp(d.names[k].ToInt(), 0, 127);
				String s = KnobText(cc, h);
				if (s == d.valSent[cc]) continue;
				d.valSent[cc] = s;
				FC85.CtlOut(d.name, "F0 00 20 29 02 16 06 " .. Hex(cc) .. " 01 " .. Ascii(s) .. " F7");
			}
		}
	}

	// lc3 の画面（ずっと出す画面）：VJ の組・枠・ショット
	void Screen(FC85LedDev d, FC85Handler h)
	{
		let vj = h.vj;
		// 1 行目：今の面と、章の小節（今/目安）。2 行目：カメラの枠の役。3 行目：ショットと、手で持っているか
		static const String roles[] = { "WIDE", "TWO", "SIDE A", "SIDE B", "FC85 A", "FC85 B", "FC85 A+B", "SPECIAL" };
		String a = h.bends.Face(h.cues).MakeUpper();
		if (!a.Length()) a = "FC85 VJ";
		int ns = h.cues.chap;
		if (h.cues.flow && ns >= 0 && ns < h.cues.flow.chapters.Size())
		{
			let ch = h.cues.flow.chapters[ns];
			a = a .. " " .. ch.name.MakeUpper() .. (h.cues.NextState() == 3 ? " NEXT" : String.Format(" %d/%d", int(max(h.cues.chapBarNow, 0)) + 1, ch.bars));
		}
		String b = vj.slot >= 0 && vj.slot < 8 ? String.Format("CAM %d %s", vj.slot + 1, roles[vj.slot]) : "CAM -";
		let cs = vj.Current(h);
		String c = (vj.hand ? "HAND " : h.cues.viewHand ? "SCN HAND " : "AUTO ") .. (cs ? cs.name : "-");   // SCN HAND は場面だけ手で持っている
		String s = a .. "|" .. b .. "|" .. c;
		if (s == d.screen) return;
		d.screen = s;
		FC85.CtlOut(d.name, "F0 00 20 29 02 16 04 35 02 F7");
		FC85.CtlOut(d.name, "F0 00 20 29 02 16 06 35 00 " .. Ascii(a) .. " F7");
		FC85.CtlOut(d.name, "F0 00 20 29 02 16 06 35 01 " .. Ascii(b) .. " F7");
		FC85.CtlOut(d.name, "F0 00 20 29 02 16 06 35 02 " .. Ascii(c) .. " F7");
		FC85.CtlOut(d.name, "F0 00 20 29 02 16 04 35 7F F7");
	}

	// 文字を 16 進に（ASCII の 20〜7E だけ。ほかは ?。16 字まで）
	static String Ascii(String s)
	{
		String hex = "";
		int n = min(s.Length(), 16);
		for (int i = 0; i < n; i++)
		{
			int c = s.ByteAt(i);
			if (c < 32 || c > 126) c = 63;
			hex = hex .. (i ? " " : "") .. String.Format("%02X", c);
		}
		return hex;
	}
}
