// VJ の卓（DR-023、混ぜ方と手・自動は DR-050。docs/impl/uzdoom-stage.md §10「章の流れと VJ の卓」）。本番は 2 人で操る：音の担当が
// 演者の卓（Launch Control XL。崩す・直す・曲・次の章）、VJ が VJ の卓（Launch Control 3。カメラ・混ぜ具合・fc85 の画の型・効果）。
//
// 画は 2 つを混ぜたもの（DR-050）：DOOM のカメラと、fc85 の画面だけの画（モニタのアップ。A か B か、2 台並び）。
//   混ぜ具合 0    DOOM だけ
//            0.5  両方がそのままの明るさで重なる（DOOM の上に fc85 の画を足す）
//            1    fc85 の画だけ
// ふだんは流れ（台本の手順 mix）が決め、画面の枠（台本の shot … layer）を出すと LAYER_MIX まで上がる。画に出る線（wire・dial の pic）を
// 曲げている間は、BEND_MIX まで上げて、自動のカメラも待たせる（曲げたのに、その画が映っていないことがないように）。
//
// 手と自動（DR-050）：カメラの枠を押すか混ぜ具合を回すと「手」になり、手放す（hand・release）まで、自動も流れもカメラと混ぜ具合を
// 替えない（混ぜる fc85 の画も）。小節がたっても、章が変わっても戻らない。画の型（場面）を選んだら、画の型も同じ（fc85_cues.zs の viewHand）。
//
// VJ の卓のチャンネル（台本の vjchan、CVAR fc85_vj_channel）の便りを、台本の vj の割り当てで動作にする（FC85Play.Tick が分ける）：
//   slot 番号        カメラの組（台本の bank）の枠 1〜8 を出す（手になる）。替えるのは刻み（quant。既定はすぐ）。next・prev は今の枠の隣
//   hand             手と自動を行き来する。自動から手へは、今の画のまま止めて持つ。手から自動へは、次の小節の頭から自動が切る
//   release          自動に戻す
//   mix 0 1          つまみ：混ぜ具合（手になる）。相対のつまみなら、今の混ぜ具合から動く（跳ばない）
//   pick 手順|手順|… つまみの 0〜127 を手順の数で区切り、区切りに入ったとき、その手順を 1 つ行う（例 pick vj src a|vj src b）
//   do 手順          手順（ボタン。 & でつなぐといくつも）
//   hold 線          押している間、その線（台本の wire）を入れる（fc85_bends.zs。入れ切りは橋渡しが便りを受けたとき）
//   dial 名前        つまみの線（台本の dial）
//   shift 面         押している間、その面にする（Launch Control 3 の Shift）
//   white            画面を白く光らせる（すぐ消える）
//   zero             この卓のつまみを全部 0 に戻す（混ぜ具合のほか。相対のつまみだけ。DR-053）
// 番号の後ろに @面 を書いた割り当ては、その面のときだけ（台本の face 名前…。手順 vjface next で替える）。面のない割り当てはいつも。
//   値の名前 下 上 [log|sq]   つまみの 0〜127 を 下〜上 に（log は比で、sq は 2 乗で：始めを細かく）。章の自動の値の上に重ねる：
//                    fov（画角に掛ける。寄りの微調整）、speed（カメラの動きの速さに掛ける）、blend（カメラの間を飛ぶ拍）、
//                    beatmix（混ぜ具合を拍で振る。拍の頭で fc85、次の拍までに DOOM へ）、comp（画面の崩れ。章の comp と大きい方）、
//                    vizsize・wobble（音の球の大きさと歪みに掛ける）、flash（拍の頭の白い光）、light（vjlight の群の明かりに
//                    掛ける）、画面の崩れの名前（noise・jitter・tear・roll・hum・chroma・color・cable・buzz。
//                    音によらず直に足す。roll は 1 秒に流れる画面の数）
// ボタンはノートの音の強さが 0 でないとき（CC は 64 を越えたとき）、つまみは CC の値が来るたびに。つまみは絶対値で送る
// （Launch Control 3 のカスタムモード）ので、章の値を奪わず上に重ねる（つまみの位置と値がいつも合う）。
// 台本の vjturn 倍（既定 1）を 1 より大きくすると、つまみを相対に読む：来た値の差に倍を掛けて自分の値に積む（Launch Control 3
// のつまみは細かく、1 回しで 0〜127 の 1/3 ほどしか進まないので、少し回して大きく効かせる）。
// 台本の手順 vj 項目 値 でも同じ値を決められる（vj quant now|beat|bar、vj auto chapter|off|小節、vj return 小節|never、
// vj slot 番号|next|prev、vj zero、vj src a|b|both|next|prev（混ぜる fc85 の画）、vj hand on|off、vj release、vj mix 値、vj 値の名前 値）。流れが混ぜ具合を決めるのは手順 mix 値 [拍]。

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

	// 手と自動
	bool hand;              // カメラと混ぜ具合を手で持っている
	int quant;              // 枠を押したとき替えるのは：0 すぐ、1 拍の頭、2 小節の頭
	double returnBars;      // 手で持ってから自動に戻るまで（小節。負は、手放すまで戻らない。既定）
	double returnAt;        // その F8（0 はなし）
	FC85Shot pend;          // 刻みの頭を待っている切り替え
	int pendSlot;
	double pendAt;
	FC85Shot flowShot;      // 流れが最後に出したショット（手の間も覚えておき、自動の切り替えのない所で手放したら出す）

	// 混ぜる（DOOM のカメラ ⇄ fc85 の画）
	const FADE_HAND = 0.12;     // 手で替えたときの混ぜる秒
	const FADE_AUTO = 2;        // 自動・流れで替えたときの混ぜる拍
	const LAYER_MIX = 0.88;     // 画面の枠の混ぜ具合（DOOM を 1/4 ほど残し、まわりを真っ黒にしない）
	const BEND_MIX = 0.7;       // 曲げている間の混ぜ具合の下（fc85 はそのまま、DOOM は 6 割）
	FC85Shot now;           // 今出しているショット（画面の枠も）
	bool layerUp;           // 画面の枠：fc85 の画だけ
	double mixBase, mixPlan, mixNow, mixStep, bendLift, beatMix;
	int mixKnob;            // 混ぜ具合のつまみの番号（今の値を卓に出し、そこから動かす。-1 はない）
	int cueGen;
	// 混ぜる fc85 の画：0 A（席 0）、1 B（席 1）、2 2 台並び。自動の間は、カメラを切るたびに A と B を入れ替える
	int src;

	// 重ねる値
	double fov, speed, blendBeats, comp, vizSize, wobble, flash, light;
	double cDirect[FC85Comp.NVALS]; // 画面の崩れの直の値（並びは FC85Comp.Find）
	double knob[128];       // vjturn で積んだつまみの値（0〜127）
	bool knobSeen[128];
	Array<int> pickNow;     // vj の割り当てごとの、pick の今の区切り
	int ccLast[128];
	String status;
	double white;           // 白く光る（0〜1。すぐ消える）
	Array<int> strange;     // 割り当てのない番号（1 度だけ知らせる）

	void Init()
	{
		autoVj = -1;
		slot = -1;
		quant = 0;
		returnBars = -1;
		fov = 1;
		speed = 1;
		vizSize = 1;
		wobble = 1;
		light = 1;
		mixStep = 1;
		mixKnob = -1;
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
		pend = null;
		origin = round(t / bt) * bt;
		double ab = AutoLen();
		nextAuto = ab > 0 ? NextGrid(t, ab * bt) : 0;
		slot = SlotOf(Current(h));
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

	// 今出しているショット（画面の枠なら、それ）
	FC85Shot Current(FC85Handler h)
	{
		if (layerUp && now) return now;
		return h.director.cur ? h.director.cur.shot : null;
	}

	double BeatSec()
	{
		double bpm = FC85.ClockBpm();
		return 60. / (bpm > 0 ? bpm : 120);
	}

	// 混ぜ具合を、今の行き先へ sec 秒で
	void Ramp(double sec)
	{
		double d = abs((layerUp ? LAYER_MIX : mixBase) - mixNow);
		mixStep = sec > 0 ? max(d / (sec * TICRATE), 0.002) : 1;
	}

	static int SrcOf(String w)
	{
		return w ~== "a" || w == "0" ? 0 : w ~== "b" || w == "1" ? 1 : 2;
	}

	// ショットを出す：カメラなら DOOM のカメラを切り、混ぜ具合を枠の外の値へ。画面の枠なら、カメラはそのままで fc85 の画だけに
	void Show(FC85Shot s, double blend, double sec, FC85Handler h, double from = 0)
	{
		h.director.cycle.Clear();
		if (s.kind == FC85Shot.KIND_LAYER)
		{
			if (!(s.layer ~== "auto")) src = SrcOf(s.layer);
			else if (!layerUp && !hand) NextSeat();
			layerUp = true;
		}
		else
		{
			h.director.Cut(s, blend, from);
			// 画面の枠から降りるときは、fc85 の画はそのまま（混ざりながら画が替わらないように）
			if (!layerUp && !hand) NextSeat();
			layerUp = false;
		}
		now = s;
		Ramp(sec);
	}

	void NextSeat()
	{
		src = src == 0 ? 1 : 0;
	}

	// 流れの cam・cut（cut はすぐ、cam は混ぜて）。自動の次は、格子の次の頭から
	void FlowCut(FC85Shot s, bool snap, double blend, FC85Handler h)
	{
		flowShot = s;
		if (h.cues.fromFlow && hand) return;
		Show(s, blend, snap ? 0 : FADE_AUTO * BeatSec(), h);
		int k = SlotOf(s);
		if (k >= 0) slot = k;
		double ab = AutoLen();
		if (ab > 0) nextAuto = NextGrid(Ticks(), ab * h.cues.barTicks);
	}

	// 手順 mix 値 [拍]（流れ）
	void MixFlow(double v, double beats, FC85Handler h)
	{
		mixPlan = clamp(v, 0., 1.);
		if (h.cues.fromFlow && hand) return;
		mixBase = mixPlan;
		if (!layerUp) Ramp(beats * BeatSec());
	}

	// 混ぜ具合を手で：画面の枠を出していたら、そこから降りる
	void MixHand(double v, FC85Handler h)
	{
		Take(h);
		layerUp = false;
		slot = SlotOf(Current(h));
		mixBase = mixNow = clamp(v, 0., 1.);
	}

	// 卓の fc85cam（人が手で切った）：VJ の手と同じ
	void Manual(FC85Shot s, double from, FC85Handler h)
	{
		if (bank) Take(h);
		Show(s, 0, 0, h, from);
		int k = SlotOf(s);
		if (k >= 0) slot = k;
	}

	// 手で持つ
	void Take(FC85Handler h)
	{
		if (!hand) Console.Printf("fc85: VJ 手（カメラと混ぜ具合は、手放すまで自動で替わらない）");
		hand = true;
		returnAt = returnBars < 0 ? 0 : Ticks() + returnBars * h.cues.barTicks;
	}

	// 自動に戻す（カメラ・混ぜ具合・画の型）。次の小節の頭で自動が切るので、戻ったことが画でもわかる
	void Release(FC85Handler h)
	{
		h.cues.ViewRelease(h);
		if (!hand) return;
		hand = false;
		pend = null;
		returnAt = 0;
		mixBase = mixPlan;
		Ramp(FADE_AUTO * BeatSec());
		if (AutoLen() > 0) nextAuto = NextGrid(Ticks(), h.cues.barTicks);
		else if (flowShot && flowShot != Current(h)) FlowCut(flowShot, false, 0, h);
		Console.Printf("fc85: VJ 自動");
	}

	// 流れの始め：手と混ぜ具合を始めの形に
	void Reset(FC85Handler h)
	{
		hand = false;
		pend = null;
		returnAt = 0;
		flowShot = null;
		h.cues.viewHand = false;
	}

	void Toggle(FC85Handler h)
	{
		if (hand || h.cues.viewHand) Release(h);
		else
		{
			Take(h);
			h.cues.viewHand = true;
		}
	}

	void PressSlot(int k, FC85Handler h)
	{
		if (!bank || k < 0 || k >= bank.shots.Size()) return;
		let s = h.cues.FindShot(bank.shots[k]);
		if (!s) return;
		double t = Ticks();
		double bt = h.cues.barTicks;
		double at = !clockOk || quant == 0 ? t : quant == 1 ? ceil(t / 24) * 24 : ceil(t / bt) * bt;
		Take(h);
		if (!pend && Current(h) == s)   // 今の枠：そのまま手で持つ（撮り直さない）
		{
			slot = k;
			return;
		}
		pend = s;
		pendSlot = k;
		pendAt = at;
		if (at <= t) DoPending(h);
	}

	// 組の隣の枠へ（手順 vj slot next|prev、卓の Track ◀ ▶。DR-053）。ないショットは飛ばす
	void StepSlot(int dir, FC85Handler h)
	{
		if (!bank) return;
		int n = bank.shots.Size();
		int k = pend ? pendSlot : slot;
		if (k < 0) k = dir > 0 ? -1 : 0;
		for (int i = 0; i < n; i++)
		{
			k = (k + dir + n) % n;
			if (!h.cues.FindShot(bank.shots[k])) continue;
			PressSlot(k, h);
			return;
		}
	}

	// この卓のつまみか（混ぜ具合のほか。混ぜ具合は手と自動のボタンで戻る）
	static bool IsKnob(int i, FC85Cues cues)
	{
		return (cues.vjStatus[i] & 0xFFF) == 0xB0 && !(cues.vjAction[i].Left(4) ~== "mix ");
	}

	// つまみのどれかが 0 でない（卓の LED が、戻す物があるかを見せる）
	bool AnyKnob(FC85Cues cues)
	{
		for (int i = 0; i < cues.vjAction.Size(); i++) if (IsKnob(i, cues) && knob[cues.vjNum[i]] >= 0.5) return true;
		return false;
	}

	// 手順 vj zero：この卓のつまみを全部 0 に戻す（DR-053）。つまみは相対なので、戻した所からそのまま回せる
	void Zero(FC85Handler h)
	{
		let cues = h.cues;
		for (int i = 0; i < cues.vjAction.Size(); i++)
		{
			if (!IsKnob(i, cues)) continue;
			Array<String> t;
			cues.vjAction[i].Split(t, " ", TOK_SKIPEMPTY);
			knob[cues.vjNum[i]] = 0;
			if (t.Size() > 1 && t[0] ~== "dial")
			{
				// 画に出る線を戻すだけでは、fc85 の画を前に出さない（FC85Bends.Turn を通さない）
				let d = cues.FindDial(t[1]);
				if (!d) continue;
				d.raw = d.anchor = 0;
				d.dirty = true;
			}
			else if (t.Size() > 2) SetValue(t[0].MakeLower(), t[1].ToDouble());
		}
		Console.Printf("fc85: VJ つまみを全部戻した");
	}

	void DoPending(FC85Handler h)
	{
		Show(pend, BlendSec(), FADE_HAND, h);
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
				if (returnAt > 0) returnAt += d;
				pendAt += d;
			}
		}
		lastT = t;
		double bt = h.cues.barTicks;
		if (cueGen != h.cues.parseGen)
		{
			cueGen = h.cues.parseGen;
			mixKnob = -1;
			for (int i = 0; i < h.cues.vjAction.Size(); i++)
				if ((h.cues.vjStatus[i] & 0xFF) == 0xB0 && h.cues.vjAction[i].Left(4) ~== "mix ") mixKnob = h.cues.vjNum[i];
		}
		if (pend && t >= pendAt) DoPending(h);
		if (hand && returnAt > 0 && t >= returnAt) Release(h);
		double ab = AutoLen();
		if (bank && ab > 0 && !h.director.flying && !pend)
		{
			double unit = ab * bt;
			if (nextAuto <= 0 || nextAuto > t + max(unit, bt) * 4) nextAuto = NextGrid(t, unit);
			if (t >= nextAuto)
			{
				if (hand) nextAuto = NextGrid(t, bt);
				else if (level.maptime - h.bends.lastPic < bt / 24 * BeatSec() * TICRATE) nextAuto = NextGrid(t, bt);   // 曲げている間と、離して 1 小節は待つ
				else
				{
					AutoCut(h);
					autoPos++;
					unit = AutoLen() * bt;
					nextAuto += unit;
					if (nextAuto <= t) nextAuto = NextGrid(t, unit);
				}
			}
		}
		Mix(h);
		Apply(h);
		MakeStatus(h, t);
	}

	// 混ぜ具合を進めて、画面（fc85_handler.zs の RenderOverlay）に渡す
	void Mix(FC85Handler h)
	{
		mixNow += clamp((layerUp ? LAYER_MIX : mixBase) - mixNow, -mixStep, mixStep);
		double beat = BeatSec() * TICRATE;   // 1 拍の tic
		if (level.maptime - h.bends.lastPic <= beat * 0.5) bendLift = min(bendLift + 1. / 3, 1.);
		else bendLift = max(bendLift - 1 / beat, 0.);
		double m = mixNow;
		if (beatMix > 0.01)
		{
			double c = FC85.ClockHeard();
			if (c >= 0 && FC85.ClockBpm() > 0) m = m * (1 - beatMix) + beatMix * (1 - (c / 24 - floor(c / 24))) ** 1.5;
		}
		h.vjMix = max(m, bendLift * BEND_MIX);
		h.vjSrc = src;
		if (mixKnob >= 0)
		{
			knob[mixKnob] = mixNow * 127;
			knobSeen[mixKnob] = true;
		}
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
					Show(h.cues.FindShot(bank.shots[k]), BlendSec(), FADE_AUTO * BeatSec(), h);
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
			if (Current(h) == s && n > 1) continue;
			Show(s, BlendSec(), FADE_AUTO * BeatSec(), h);
			slot = k;
			return;
		}
	}

	// 重ねる値を、カメラ・画面の崩れ・音の球・明かり・画面に渡す
	void Apply(FC85Handler h)
	{
		h.director.vjFov = fov;
		h.director.vjSpeed = speed;
		h.director.camBeat = h.cues.camBeat;
		h.comp.vjAmt = comp;
		for (int k = 0; k < FC85Comp.NVALS; k++) h.comp.vjDirect[k] = cDirect[k];
		h.viz.vjSize = vizSize;
		h.viz.vjWobble = wobble;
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
		let cs = Current(h);
		double ab = AutoLen();
		// 手か自動かを前に（640 幅の画では行の後ろが切れる）
		String s = "VJ " .. (hand ? (h.cues.viewHand ? "手（カメラと場面）" : "手（カメラ）") : h.cues.viewHand ? "手（場面）" : "自動");
		if (hand && returnAt > 0) s = s .. String.Format(" あと %.1f", (returnAt - t) / bt);
		if (pend) s = s .. String.Format("  待ち %s", pend.name);
		else if (!hand) s = s .. (ab > 0 && bank ? String.Format("  次 %.1f 小節", max(nextAuto - t, 0.) / bt) : "  切り替えなし");
		s = s .. String.Format("  混ぜ fc85 %s %d %%  面 %s  組 %s  枠 %s %s", src == 0 ? "A" : src == 1 ? "B" : "A+B", int(h.vjMix * 100 + 0.5), h.bends.Face(h.cues), bank ? bank.name : "-",
			slot >= 0 ? String.Format("%d", slot + 1) : "-", cs ? cs.name : "-");
		// 章のままでない効果（手もとの表示で、つまみが効いているかを見る）
		String fx = "";
		if (abs(fov - 1) > 0.01) fx = fx .. String.Format(" 寄る×%.2f", 1 / max(fov, 0.01));
		if (abs(speed - 1) > 0.01) fx = fx .. String.Format(" 速さ×%.1f", speed);
		if (beatMix > 0.01) fx = fx .. String.Format(" 拍で混ぜる %.2f", beatMix);
		if (flash > 0.01) fx = fx .. String.Format(" 光 %.2f", flash);
		if (abs(vizSize - 1) > 0.01) fx = fx .. String.Format(" 球×%.1f", vizSize);
		if (abs(wobble - 1) > 0.01) fx = fx .. String.Format(" 歪み×%.1f", wobble);
		static const String cj[] = { "ノイズ", "揺れ", "裂け", "縦流れ", "ハム", "色相", "色ずれ", "反射", "うなり" };
		for (int k = 0; k < FC85Comp.NVALS; k++) if (cDirect[k] > 0.005) fx = fx .. String.Format(" %s %.2f", cj[k], cDirect[k]);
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
			else if (v == "release") { if (press) Release(h); }
			else if (v == "hand") { if (press) Toggle(h); }
			else if (v == "mix") MixHand(dv / 127., h);
			else if (v == "do") { if (press) cues.DoSteps(FC85Cues.Join(t, 1), h); }
			else if (v == "hold") { if (press) h.bends.lastTouch = level.maptime; }
			else if (v == "dial") { if (t.Size() > 1) h.bends.Turn(t[1], dv / 127., h, d1); }
			else if (v == "shift") h.bends.shiftFace = press && t.Size() > 1 ? t[1] : "";
			else if (v == "white") { if (press) white = 1; }
			else if (v == "zero") { if (press) Zero(h); }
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
				if (t.Size() > 3 && t[3] ~== "sq") u *= u;
				double val = t.Size() > 3 && t[3] ~== "log" && lo > 0 && hi > 0 ? lo * (hi / lo) ** u : lo + (hi - lo) * u;
				if (!SetValue(v, val)) Console.Printf(TEXTCOLOR_RED .. "fc85: VJ の値の名前が読めない：%s", v);
			}
			else Console.Printf(TEXTCOLOR_RED .. "fc85: VJ の卓の動作が読めない：%s", cues.vjAction[i]);
		}
		// 割り当てのない口：番号を 1 度だけ知らせる（Page・Track などの番号を本物の卓で確かめる）。CC 30・31 は面の型の知らせ
		int key = st << 8 | d1;
		if (!known && d2 > 0 && !(st == 0xB0 && (d1 == 30 || d1 == 31)) && (st == 0xB0 || st == 0x90) && strange.Find(key) == strange.Size())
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
		else if (v == "beatmix") beatMix = clamp(val, 0., 1.);
		else if (v == "vizsize") vizSize = max(val, 0.);
		else if (v == "wobble") wobble = max(val, 0.);
		else if (v == "flash") flash = clamp(val, 0., 1.);
		else if (v == "light") light = max(val, 0.);
		else
		{
			int k = FC85Comp.Find(v);
			if (k < 0) return false;
			cDirect[k] = max(val, 0.);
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
		else if (k == "slot" && a.Size() > 1)
		{
			if (w == "next" || w == "prev") StepSlot(w == "next" ? 1 : -1, h);
			else PressSlot(w.ToInt() - 1, h);
		}
		else if (k == "zero") Zero(h);
		else if (k == "release") Release(h);
		else if (k == "hand") { if (w == "off") Release(h); else if (w == "on") Take(h); else Toggle(h); }
		else if (k == "src" && a.Size() > 1)
		{
			Take(h);
			src = w == "next" ? (src + 1) % 3 : w == "prev" ? (src + 2) % 3 : SrcOf(w);
		}
		else if (k == "mix" && a.Size() > 1) MixHand(a[1].ToDouble(), h);
		else if (a.Size() < 2 || !SetValue(k, a[1].ToDouble())) Console.Printf(TEXTCOLOR_RED .. "fc85: vj の手順が読めない：%s", k);
	}
}
