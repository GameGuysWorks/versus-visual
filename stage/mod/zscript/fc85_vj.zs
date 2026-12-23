// VJ の卓（DR-023。docs/impl/uzdoom-stage.md §10「章の流れと VJ の卓」）。本番は 2 人で操る：音の担当が演者の卓（Launch Control
// XL。崩す・直す・曲・次の章）、VJ が VJ の卓（Launch Control 3。カメラ・大きな画面・fc85 の画の型・効果）。
//
// VJ の卓のチャンネル（台本の vjchan、CVAR fc85_vj_channel）の便りを、台本の vj の割り当てで動作にする（FC85Play.Tick が分ける）：
//   slot 番号        カメラの組（台本の bank）の枠 1〜8 に切る。切るのは刻み（quant）の頭。今映している枠をもう一度押すと
//                    手を離して自動に戻す。切ると、手を離して return 小節たつまで、組の自動の切り替えと流れの cam を止める
//   release          手を離して自動に戻す
//   pick 手順|手順|… つまみの 0〜127 を手順の数で区切り、区切りに入ったとき、その手順を 1 つ行う（例 pick big auto|big 0|big 1）
//   do 手順          手順（ボタン。 & でつなぐといくつも）
//   hold 線          押している間、その線（台本の wire）を入れる（fc85_bends.zs。入れ切りは橋渡しが便りを受けたとき）
//   dial 名前        つまみの線（台本の dial）
//   shift 面         押している間、その面にする（Launch Control 3 の Shift）
//   white・black     画面を白く光らせる（すぐ消える）、押している間だけ黒く落とす
// 番号の後ろに @面 を書いた割り当ては、その面のときだけ（台本の face 名前…。手順 vjface next で替える）。面のない割り当てはいつも。
//   値の名前 下 上 [log]   つまみの 0〜127 を 下〜上 に（log は比で）。章の自動の値の上に重ねる：
//                    fov（画角に掛ける）、speed（カメラの動きの速さに掛ける）、blend（切り替えを混ぜる拍）、comp（画面の崩れ。
//                    章の comp と大きい方）、overlay（大きな画面の画を全面に足して重ねる）、vizsize・wobble（音の球の大きさと
//                    歪みに掛ける）、flash（拍の頭の白い光）、dim（暗く。1 で黒）、light（vjlight の群の明かりに掛ける）、
//                    noise・jitter・tear・roll・hum・chroma（画面の崩れの 6 つを、音によらず直に足す。roll は流れる速さ）
// ボタンはノートの音の強さが 0 でないとき（CC は 64 を越えたとき）、つまみは CC の値が来るたびに。つまみは絶対値で送る
// （Launch Control 3 のカスタムモード）ので、章の値を奪わず上に重ねる（つまみの位置と値がいつも合う）。
// 台本の vjturn 倍（既定 1）を 1 より大きくすると、つまみを相対に読む：来た値の差に倍を掛けて自分の値に積む（Launch Control 3
// のつまみは細かく、1 回しで 0〜127 の 1/3 ほどしか進まないので、少し回して大きく効かせる）。
// 台本の手順 vj 項目 値 でも同じ値を決められる（vj quant now|beat|bar、vj auto chapter|off|小節、vj return 小節|never、
// vj slot 番号、vj release、vj 値の名前 値）。

class FC85Bank play
{
	String name;
	Array<String> shots;
}

class FC85Vj play
{
	// カメラの組と自動の切り替え（時計は聞こえている所の F8。クロックがなければ 120 BPM の時間から）
	FC85Bank bank;
	Array<double> autoSeq;  // 章の bank が決めた自動の切り替え（小節の長さの並び。空は切り替えない）
	int autoPos;            // 並びの今の所
	bool shuffle;           // 枠の順でなく混ぜて切る（同じ枠は、みな使うまで使わない。続けて同じ役の枠にしない）
	int bagUsed;
	int seed;
	int autoVj;             // VJ の上書き（-1 は章のまま、0 は止める、正は小節）
	int slot;               // 今の枠（-1 は組の外）
	double origin;          // 自動の切り替えの格子の頭（bank を選んだ小節の頭）
	double nextAuto;        // 次に自動で切る F8
	double lastT;
	bool clockOk;

	// VJ の手
	int quant;              // 0 すぐ、1 拍の頭、2 小節の頭
	double returnBars;      // 手を離してから自動に戻るまで（小節。負は戻らない）
	double holdUntil;       // この F8 まで、自動と流れの cam で替えない
	FC85Shot pend;          // 刻みの頭を待っている切り替え
	int pendSlot;
	double pendAt;

	// 重ねる値
	double fov, speed, blendBeats, comp, overlay, vizSize, wobble, flash, dim, light;
	double cDirect[6];      // 画面の崩れの直の値（noise・jitter・tear・roll・hum・chroma）
	double knob[128];       // vjturn で積んだつまみの値（0〜127）
	bool knobSeen[128];
	Array<int> pickNow;     // vj の割り当てごとの、pick の今の区切り
	int ccLast[128];
	String status;
	double white;           // 白く光る（0〜1。すぐ消える）
	bool black;             // 黒く落とす（押している間）
	Array<int> strange;     // 割り当てのない番号（1 度だけ知らせる）

	void Init()
	{
		autoVj = -1;
		slot = -1;
		quant = 1;
		returnBars = 8;
		fov = 1;
		speed = 1;
		vizSize = 1;
		wobble = 1;
		light = 1;
		blendBeats = 0;
		comp = 0;
		overlay = 0;
		flash = 0;
		dim = 0;
		lastT = -1;
	}

	// 聞こえている所の F8（クロックがなければ 120 BPM の時間から）
	double Ticks()
	{
		double h = FC85.ClockHeard();
		clockOk = h >= 0 && FC85.ClockBpm() > 0;
		return clockOk ? h : level.maptime * 48. / TICRATE;
	}

	double AutoLen()
	{
		if (autoVj >= 0) return autoVj;
		return autoSeq.Size() ? autoSeq[autoPos % autoSeq.Size()] : 0;
	}

	// 枠の役（1 引き・2 二人・8 見せ物、3・4 人の側、5〜7 画面）
	static int Role(int k)
	{
		return k == 2 || k == 3 ? 1 : k >= 4 && k <= 6 ? 2 : 0;
	}

	bool Holding()
	{
		return lastT >= 0 && lastT < holdUntil;
	}

	double BlendSec()
	{
		double bpm = FC85.ClockBpm();
		return blendBeats * 60. / (bpm > 0 ? bpm : 120);
	}

	double NextGrid(double t, double unit)
	{
		return origin + (floor((t - origin) / unit) + 1) * unit;
	}

	void SetBank(FC85Bank b, String bars, bool mix, FC85Handler h)
	{
		Array<String> w;
		bars.Split(w, ",", TOK_SKIPEMPTY);
		autoSeq.Clear();
		autoPos = 0;
		for (int i = 0; i < w.Size(); i++) if (w[i].ToDouble() > 0) autoSeq.Push(w[i].ToDouble());
		shuffle = mix;
		bagUsed = 0;
		seed = h.cues.chooseSeed ^ (h.cues.chap + 1) * 7919;
		double t = Ticks();
		double bt = h.cues.barTicks;
		bank = b;
		holdUntil = 0;
		pend = null;
		origin = round(t / bt) * bt;
		double ab = AutoLen();
		nextAuto = ab > 0 ? NextGrid(t, ab * bt) : 0;
		slot = SlotOf(h.director.cur ? h.director.cur.shot : null);
		Console.Printf("fc85: VJ カメラの組 %s（%s）", b.name, ab > 0 ? String.Format("%s 小節ごと%s", autoVj >= 0 ? String.Format("%d", autoVj) : bars, mix ? "、混ぜる" : "") : "自動なし");
	}

	void StopAuto()
	{
		autoSeq.Clear();
	}

	int SlotOf(FC85Shot s)
	{
		if (!bank || !s) return -1;
		for (int i = 0; i < bank.shots.Size(); i++) if (bank.shots[i] == s.name) return i;
		return -1;
	}

	// 流れの cam・cut で切った：自動の次は格子の次の頭から
	void Cutted(FC85Shot s, FC85Handler h)
	{
		int k = SlotOf(s);
		if (k >= 0) slot = k;
		double ab = AutoLen();
		if (ab > 0) nextAuto = NextGrid(Ticks(), ab * h.cues.barTicks);
	}

	// 卓の fc85cam（人が手で切った）：VJ の手と同じ
	void Manual(FC85Shot s, FC85Handler h)
	{
		Cutted(s, h);
		Hold(Ticks(), h);
	}

	void Hold(double t, FC85Handler h)
	{
		holdUntil = returnBars < 0 ? 1e15 : t + returnBars * h.cues.barTicks;
	}

	void PressSlot(int k, FC85Handler h)
	{
		if (!bank || k < 0 || k >= bank.shots.Size()) return;
		let s = h.cues.FindShot(bank.shots[k]);
		if (!s) return;
		double t = Ticks();
		if (!pend && k == slot && h.director.cur && h.director.cur.shot == s)
		{
			holdUntil = 0;
			Console.Printf("fc85: VJ 手を離した（自動に戻る）");
			return;
		}
		double bt = h.cues.barTicks;
		double at = !clockOk || quant == 0 ? t : quant == 1 ? ceil(t / 24) * 24 : ceil(t / bt) * bt;
		pend = s;
		pendSlot = k;
		pendAt = at;
		Hold(at, h);
		if (at <= t) DoPending(h);
	}

	void DoPending(FC85Handler h)
	{
		h.director.cycle.Clear();
		h.director.Cut(pend, BlendSec());
		slot = pendSlot;
		pend = null;
	}

	void Tick(FC85Handler h)
	{
		double t = Ticks();
		// 時計が飛んだ（クロックの始め直しで F8 の番号が 0 に戻った、クロックと時間の時計の入れ替わり）：先の時刻を一緒にずらす
		if (lastT >= 0)
		{
			double d = t - lastT;
			if (d < -1 || d > 96)
			{
				origin += d;
				nextAuto += d;
				if (holdUntil < 1e14) holdUntil += d;
				pendAt += d;
			}
		}
		lastT = t;
		double bt = h.cues.barTicks;
		if (pend && t >= pendAt) DoPending(h);
		double ab = AutoLen();
		if (bank && ab > 0 && !h.director.flying && !pend)
		{
			double unit = ab * bt;
			if (nextAuto <= 0 || nextAuto > t + max(unit, bt) * 4) nextAuto = NextGrid(t, unit);
			if (t >= nextAuto)
			{
				if (t >= holdUntil) AutoCut(h);
				autoPos++;
				unit = AutoLen() * bt;
				nextAuto += unit;
				if (nextAuto <= t) nextAuto = NextGrid(t, unit);
			}
		}
		Apply(h);
		MakeStatus(h, t);
	}

	bool Fits(int k, int pass, FC85Handler h)
	{
		return k != slot && !(bagUsed >> k & 1) && (pass > 0 || slot < 0 || Role(k) != Role(slot)) && h.cues.FindShot(bank.shots[k]);
	}

	// 組の次の枠へ（ない ショットは飛ばす）
	void AutoCut(FC85Handler h)
	{
		int n = bank.shots.Size();
		if (shuffle && n > 2)
		{
			int all = (1 << n) - 1;
			if ((bagUsed & all) == all) bagUsed = slot >= 0 ? 1 << slot : 0;
			for (int pass = 0; pass < 2; pass++)
			{
				// 初めは、今と違う役の枠から。なければどれでも
				int left = 0;
				for (int k = 0; k < n; k++) if (Fits(k, pass, h)) left++;
				if (left == 0) continue;
				seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
				int z = (seed >> 12) % left;
				for (int k = 0; k < n; k++)
				{
					if (!Fits(k, pass, h) || z-- > 0) continue;
					bagUsed |= 1 << k;
					h.director.cycle.Clear();
					h.director.Cut(h.cues.FindShot(bank.shots[k]), BlendSec());
					slot = k;
					return;
				}
			}
		}
		for (int i = 1; i <= n; i++)
		{
			int k = (max(slot, -1) + i) % n;
			let s = h.cues.FindShot(bank.shots[k]);
			if (!s) continue;
			if (h.director.cur && h.director.cur.shot == s && n > 1) continue;
			h.director.cycle.Clear();
			h.director.Cut(s, BlendSec());
			slot = k;
			return;
		}
	}

	// 重ねる値を、カメラ・画面の崩れ・音の球・明かり・画面に渡す
	void Apply(FC85Handler h)
	{
		h.director.vjFov = fov;
		h.director.vjSpeed = speed;
		h.comp.vjAmt = comp;
		for (int k = 0; k < 6; k++) h.comp.vjDirect[k] = cDirect[k];
		h.viz.vjSize = vizSize;
		h.viz.vjWobble = wobble;
		h.vjOverlay = overlay;
		h.vjDim = black ? 1 : dim;
		double env = 0;
		if (flash > 0)
		{
			double c = FC85.ClockHeard();
			if (c >= 0 && FC85.ClockBpm() > 0)
			{
				double ph = c / 24 - floor(c / 24);
				env = (1 - ph) ** 3;
			}
		}
		h.vjFlash = max(flash * env, white * white);
		white = max(white - 5. / TICRATE, 0.);
		if (h.cues.vjLight.Length())
		{
			Array<String> groups;
			h.cues.vjLight.Split(groups, " ", TOK_SKIPEMPTY);
			for (int g = 0; g < groups.Size(); g++)
			{
				Array<int> tags;
				h.cues.Tags(groups[g], tags);
				for (int i = 0; i < tags.Size(); i++) h.stage.GetLight(tags[i]).gain = light;
			}
		}
	}

	void MakeStatus(FC85Handler h, double t)
	{
		double bt = h.cues.barTicks;
		String shot = h.director.cur ? h.director.cur.shot.name : "-";
		static const String qn[] = { "すぐ", "拍", "小節" };
		double ab = AutoLen();
		// 手で持っているか・待ちを前に（640 幅の画では行の後ろが切れる）
		String s = String.Format("VJ 面 %s  組 %s  枠 %s %s", h.bends.Face(h.cues), bank ? bank.name : "-", slot >= 0 ? String.Format("%d", slot + 1) : "-", shot);
		if (pend) s = s .. String.Format("  待ち %s", pend.name);
		if (Holding()) s = s .. (holdUntil >= 1e14 ? "  手で持つ" : String.Format("  手 あと %.1f", (holdUntil - t) / bt));
		s = s .. String.Format("  自動 %s  刻み %s", ab > 0 ? String.Format("%g 小節%s", ab, autoVj >= 0 ? "（VJ）" : shuffle ? "（混ぜる）" : "") : "なし", qn[clamp(quant, 0, 2)]);
		// 章のままでない効果（手もとの表示で、つまみが効いているかを見る）
		String fx = "";
		if (abs(fov - 1) > 0.01) fx = fx .. String.Format(" 寄る×%.2f", 1 / max(fov, 0.01));
		if (abs(speed - 1) > 0.01) fx = fx .. String.Format(" 速さ×%.1f", speed);
		if (overlay > 0.01) fx = fx .. String.Format(" 重ね %.2f", overlay);
		if (flash > 0.01) fx = fx .. String.Format(" 光 %.2f", flash);
		if (dim > 0.01) fx = fx .. String.Format(" 暗く %.2f", dim);
		if (abs(vizSize - 1) > 0.01) fx = fx .. String.Format(" 球×%.1f", vizSize);
		if (abs(wobble - 1) > 0.01) fx = fx .. String.Format(" 歪み×%.1f", wobble);
		static const String cj[] = { "ノイズ", "揺れ", "裂け", "流れ", "うなり", "色ずれ" };
		for (int k = 0; k < 6; k++) if (cDirect[k] > 0.005) fx = fx .. String.Format(" %s %.2f", cj[k], cDirect[k]);
		if (fx.Length()) s = s .. "  効果" .. fx;
		status = s;
	}

	// 卓の便り（FC85Play.Tick が VJ のチャンネルの便りを渡す）
	void Input(int st, int d1, int d2, FC85Handler h)
	{
		let cues = h.cues;
		while (pickNow.Size() < cues.vjAction.Size()) pickNow.Push(-1);
		bool press = false;
		int dv = d2; // つまみの値（vjturn なら積んだ値）
		bool first = false; // vjturn で、そのつまみの初めの便り（pick はまだ選ばない）
		if (st == 0x90) press = d2 > 0;
		else if (st == 0xB0)
		{
			press = d2 >= 64 && ccLast[d1] < 64;
			if (d1 >= 77 && d1 <= 92 && h.led.Relative(FC85.VjChannel()))
			{
				// 相対のつまみ（Launch Control 3 の DAW モード。fc85_led.zs）：回した分に倍を掛けて積む
				d1 -= 64;
				press = false;
				first = !knobSeen[d1];
				knob[d1] = clamp(knob[d1] + (d2 - 64) * max(cues.vjTurn, 1.), 0., 127.);
				knobSeen[d1] = true;
				dv = int(knob[d1] + 0.5);
			}
			else if (cues.vjTurn > 1)
			{
				// 初めの便りは差がわからないので積まない（電源を入れたときの卓は 0 から）
				first = !knobSeen[d1];
				double delta = knobSeen[d1] ? d2 - ccLast[d1] : 0;
				knob[d1] = clamp(knob[d1] + delta * cues.vjTurn, 0., 127.);
				knobSeen[d1] = true;
				dv = int(knob[d1] + 0.5);
			}
			ccLast[d1] = d2;
		}
		bool ccPress = press;
		// 卓の LED を点けるために Launch Control 3 を DAW モードにしたとき（fc85_led.zs）、ボタンは押すと 127、離すと 0
		bool mom = fc85_vj_daw || (h.led && h.led.Momentary(FC85.VjChannel()));
		String nowFace = h.bends.Face(cues);
		bool known = false;
		for (int i = 0; i < cues.vjStatus.Size(); i++)
		{
			if ((cues.vjStatus[i] & 0xFF) != st || cues.vjNum[i] != d1) continue;
			known = true;
			if (cues.vjFace[i].Length() && !(cues.vjFace[i] ~== nowFace)) continue;
			// vj btn：来た便りはどれも押した（DAW モードなら 0 でないもの）
			if ((cues.vjStatus[i] & 0x100) != 0) press = mom ? d2 > 0 : true;
			else press = ccPress;
			Array<String> t;
			cues.vjAction[i].Split(t, " ", TOK_SKIPEMPTY);
			if (t.Size() == 0) continue;
			String v = t[0].MakeLower();
			if (v == "slot") { if (press && t.Size() > 1) PressSlot(t[1].ToInt() - 1, h); }
			else if (v == "release") { if (press) holdUntil = 0; }
			else if (v == "do") { if (press) cues.DoSteps(FC85Cues.Join(t, 1), h); }
			else if (v == "hold") { if (press) h.bends.lastTouch = level.maptime; }
			else if (v == "dial") { if (t.Size() > 1) h.bends.Turn(t[1], dv / 127., h, d1); }
			else if (v == "shift") h.bends.shiftFace = press && t.Size() > 1 ? t[1] : "";
			else if (v == "white") { if (press) white = 1; }
			else if (v == "black") black = mom ? d2 > 0 : press ? !black : black;
			else if (v == "pick")
			{
				if (st != 0xB0) continue;
				Array<String> steps;
				String rest = FC85Cues.Join(t, 1);
				rest.Split(steps, "|");
				if (steps.Size() == 0) continue;
				int z = min(dv * steps.Size() / 128, steps.Size() - 1);
				if (z == pickNow[i]) continue;
				bool was = pickNow[i] >= 0;
				pickNow[i] = z;
				if (first && !was) continue; // 初めて触ったときは今の区切りを覚えるだけ（触っただけで替えない）
				String step = steps[z];
				step.StripLeftRight();
				if (step.Length()) cues.DoStep(step, h);
			}
			else if (t.Size() >= 3)
			{
				double lo = t[1].ToDouble(), hi = t[2].ToDouble();
				double u = dv / 127.;
				double val = t.Size() > 3 && t[3] ~== "log" && lo > 0 && hi > 0 ? lo * (hi / lo) ** u : lo + (hi - lo) * u;
				if (!SetValue(v, val)) Console.Printf(TEXTCOLOR_RED .. "fc85: VJ の値の名前が読めない：%s", v);
			}
			else Console.Printf(TEXTCOLOR_RED .. "fc85: VJ の卓の動作が読めない：%s", cues.vjAction[i]);
		}
		// 割り当てのない口：番号を 1 度だけ知らせる（Page・Track などの番号を本物の卓で確かめる）。CC 30 は面の型の知らせ
		int key = st << 8 | d1;
		if (!known && d2 > 0 && !(st == 0xB0 && d1 == 30) && (st == 0xB0 || st == 0x90) && strange.Find(key) == strange.Size())
		{
			strange.Push(key);
			h.perf.lastNote = String.Format("VJ の卓：割り当てのない %s %d", st == 0x90 ? "ノート" : "CC", d1);
			Console.Printf("fc85: %s（値 %d）", h.perf.lastNote, d2);
		}
	}

	bool SetValue(String v, double val)
	{
		if (v == "fov") fov = val;
		else if (v == "speed") speed = val;
		else if (v == "blend") blendBeats = max(val, 0.);
		else if (v == "comp") comp = clamp(val, 0., 1.);
		else if (v == "overlay") overlay = clamp(val, 0., 1.);
		else if (v == "vizsize") vizSize = max(val, 0.);
		else if (v == "wobble") wobble = max(val, 0.);
		else if (v == "flash") flash = clamp(val, 0., 1.);
		else if (v == "dim") dim = clamp(val, 0., 1.);
		else if (v == "light") light = max(val, 0.);
		else
		{
			static const String cn[] = { "noise", "jitter", "tear", "roll", "hum", "chroma" };
			for (int k = 0; k < 6; k++)
				if (v == cn[k])
				{
					cDirect[k] = max(val, 0.);
					return true;
				}
			return false;
		}
		return true;
	}

	// 台本の手順 vj 項目 値
	void Step(out Array<String> a, FC85Handler h)
	{
		String k = a[0].MakeLower();
		String w = a.Size() > 1 ? a[1].MakeLower() : "";
		if (k == "quant") quant = w == "now" ? 0 : w == "bar" ? 2 : 1;
		else if (k == "auto")
		{
			autoVj = w == "chapter" || w == "" ? -1 : w == "off" ? 0 : max(w.ToInt(), 0);
			double ab = AutoLen();
			if (ab > 0) nextAuto = NextGrid(Ticks(), ab * h.cues.barTicks);
		}
		else if (k == "return") returnBars = w == "never" ? -1 : max(w.ToDouble(), 0.);
		else if (k == "slot" && a.Size() > 1) PressSlot(a[1].ToInt() - 1, h);
		else if (k == "release") holdUntil = 0;
		else if (a.Size() < 2 || !SetValue(k, a[1].ToDouble())) Console.Printf(TEXTCOLOR_RED .. "fc85: vj の手順が読めない：%s", k);
	}
}
