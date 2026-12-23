// 音に応える DOOM の側の見せ物（DR-020 [P]。docs/impl/uzdoom-stage.md §10「音の球と画面の崩れ」）。
//
// FC85Viz：対戦の段の上に浮かぶ、ローポリの音の球（320 面）が音でぐにゃぐにゃ歪む。球は 1 つの物（FC85VizBlob）で、
//   頂点ごとに骨を持つモデル（trials/uzdoom/viz_models.py が pk3 に書く models/viz/blob.iqm。表は zscript/fc85_viz_faces.zs）。
//   毎 tic、頂点を半径の向きに、いくつかの波の重なりの分だけ動かす。波は、軸の向き（ゆっくり回る）に沿った sin で、
//   空間の細かさが違う：大きくうねる波は低い音、細かい波は高い音の立ち上がりで深くなり、音が大きいほど速く流れる。
//   太鼓の頭で全体が膨らむ。見た目の型（look）は金属（doom：鈍い鋼に地獄の照り返し、rust：錆びた青銅、chrome。材質の
//   シェーダ shaders/fc85metal.fp が歪んだ後の面の向きで映り込みを描き、色を DOOM のパレットに落とす）と、陰を絵に焼いた
//   flat。明かりに関わらず明るい。熾火の型（fire・nukage・flesh・tech）は暗い地に映り込みの明るい所だけが光り、光りの
//   強さを音（太鼓と全体の立ち上がり）で決める。その値は物の明るさ（LightLevel、0〜255）に入れてシェーダに渡す（シェーダが
//   明かりとしては打ち消す）。台本の手順 viz で出し入れする。
// FC85OscOut：台本の oscmap の行で、音の特徴（大きさ、帯、拍、崩れ）を外の機械へ OSC で送る（CompositeSim の OBS の
//   フィルタの雑音・ハム・同期など。送り先は CVAR fc85_osc_out）。同じ宛名の行は足して 1 つの値にする。
// FC85Comp：台本の compmap の行で、DOOM の画の後処理 fc85comp（GLDEFS、shaders/fc85comp.fp。コンポジットの映像信号らしい
//   崩れ）の値を音と崩れから決める。台本の手順 comp で出し入れする。

class FC85VizBlob : Actor
{
	Default
	{
		+NOBLOCKMAP
		+NOGRAVITY
		+NOINTERACTION
		+DONTSPLASH
		+NOTONAUTOMAP
		+DECOUPLEDANIMATIONS   // 骨を ZScript から動かす（MODELDEF の BaseFrame）
		Radius 2;
		Height 2;
	}
	States
	{
	Spawn:
		F8VB A -1;   // 明かりはシェーダが打ち消す（LightLevel は音の値の入れ物）。flat だけ Bright にする
		Stop;
	}
}

class FC85Viz play
{
	const BANDS = 16;
	const WAVES = 6;
	bool shown;
	double amt, amtFrom, amtTo;     // 出ている量 0〜1（球の大きさに掛ける）
	int amtT0, amtTics;
	Vector3 center;
	double radius;                  // 球の半径（マップの単位）
	double wobble;                  // 歪みの深さに掛ける数（1 が既定）
	double spin;                    // 波の軸が回る速さ（度/秒）
	double vjSize, vjWobble;        // VJ の卓が大きさと歪みに掛ける数（fc85_vj.zs）
	String look;                    // 見た目の型（FC85VizData.LOOKS のどれか）
	double ang, t;
	double slow[16];                // 帯ごとの遅い平均（約 1 秒）
	double grp[5];                  // 帯の組（低・中低・中高・高・全体）の立ち上がりの、ゆっくり追う値
	double lowSlow, pulse;          // 低い音の遅い平均と、太鼓で膨らむ量
	double phase[6];
	FC85VizBlob blob;

	void Init()
	{
		center = (0, 128, 210);   // 対戦の舞台 FC85VS の段の真ん中の上（台本の viz で替える）
		radius = 40;
		wobble = 1;
		spin = 20;
		vjSize = 1;
		vjWobble = 1;
		look = FC85VizData.DEFAULT_LOOK;
	}

	// 見た目の型を替える（物を出し直す）。知らない型なら false
	bool SetLook(String which)
	{
		which = which.MakeLower();
		Array<String> names;
		String all = FC85VizData.LOOKS;
		all.Split(names, " ");
		if (names.Find(which) == names.Size()) return false;
		if (which != look && blob) blob.Destroy();
		look = which;
		return true;
	}

	void Show(bool on, double sec)
	{
		amtFrom = AmtAt(level.maptime);
		amtTo = on ? 1 : 0;
		amtT0 = level.maptime;
		amtTics = max(int(sec * TICRATE + 0.5), 0);
		if (on) shown = true;
	}

	double AmtAt(int tic)
	{
		if (amtTics <= 0 || tic >= amtT0 + amtTics) return amtTo;
		double u = clamp(double(tic - amtT0) / amtTics, 0., 1.);
		u = u * u * (3 - 2 * u);
		return amtFrom + (amtTo - amtFrom) * u;
	}

	void Hide()
	{
		if (blob) blob.bInvisible = true;
	}

	// 波 k：組、空間の細かさ（直径に半波がいくつ）、流れる速さ（ラジアン/秒）、いつもの深さ、音での深さ
	static int WaveGroup(int k) { static const int g[] = { 0, 0, 1, 2, 3, 4 }; return g[k]; }
	static double WaveFreq(int k) { static const double f[] = { 1.0, 1.7, 2.5, 3.4, 4.6, 1.3 }; return f[k]; }
	static double WaveSpeed(int k) { static const double s[] = { 0.7, 1.1, 1.5, 2.1, 2.9, 0.5 }; return s[k]; }
	static double WaveBase(int k) { static const double b[] = { 0.07, 0.05, 0.035, 0.025, 0.015, 0.04 }; return b[k]; }
	static double WaveGain(int k) { static const double g[] = { 0.42, 0.32, 0.22, 0.16, 0.11, 0.14 }; return g[k]; }

	// 波 k の軸（時刻とともにゆっくり回る。軸ごとに傾きと回る速さが違う）
	Vector3 WaveAxis(int k)
	{
		double az = ang * (0.6 + 0.23 * k) + 61.0 * k;
		double el = 35.0 * sin(t * (9.0 + 5.0 * k) + 47.0 * k) + (k % 2 == 0 ? 20 : -15);
		return (cos(el) * cos(az), cos(el) * sin(az), sin(el));
	}

	void Tick()
	{
		amt = AmtAt(level.maptime);
		// 帯は混ぜた音の帯通過なので、ふつうの曲ではどの帯もだいたい同じ大きさになる。帯ごとの遅い平均からの立ち上がり
		// を見せる。静かなときは小さく
		double rise[5];
		for (int g = 0; g < 5; g++) rise[g] = 0;
		double low = 0;
		for (int b = 0; b < BANDS; b++)
		{
			double v = FC85.AudioBand(b);
			slow[b] += (v - slow[b]) * 0.03;
			double r = clamp(0.06 + (v - slow[b]) * 5, 0., 1.) * clamp(v * 4, 0., 1.);
			rise[min(b / 4, 3)] += r / 4;
			rise[4] += r / BANDS;
			if (b < 4) low += v / 4;
		}
		for (int g = 0; g < 5; g++)
		{
			double k = rise[g] > grp[g] ? 0.45 : 0.08;   // 速く上がり、ゆっくり戻る（ぐにゃりと）
			grp[g] += (rise[g] - grp[g]) * k;
		}
		lowSlow += (low - lowSlow) * 0.05;
		pulse = max(pulse * 0.85, clamp((low - lowSlow) * 6, 0., 1.));
		double dt = 1. / TICRATE;
		t += dt;
		ang += spin * dt;
		for (int k = 0; k < WAVES; k++)
			phase[k] += WaveSpeed(k) * dt * (1 + 2.5 * grp[WaveGroup(k)]) * 57.2958;   // 度

		if (amt <= 0.001)
		{
			if (amtTo <= 0) shown = false;
			Hide();
			return;
		}
		if (!blob) blob = FC85VizBlob(Actor.Spawn("FC85VizBlob_" .. look, center));
		if (!blob) return;
		double r = radius * vjSize * amt * (1 + 0.12 * pulse);
		blob.SetOrigin(center, true);
		blob.scale = (r, r);
		blob.bInvisible = false;
		blob.bBright = look == "flat";
		blob.LightLevel = int(255 * clamp(0.15 + 1.2 * grp[4] + 0.85 * pulse, 0., 1.));   // 熾火の光りの強さ

		Vector3 axis[6];
		double depth[6], freq[6];
		for (int k = 0; k < WAVES; k++)
		{
			axis[k] = WaveAxis(k);
			depth[k] = (WaveBase(k) + WaveGain(k) * grp[WaveGroup(k)]) * wobble * vjWobble;
			freq[k] = WaveFreq(k) * 180;   // 度（sin は度で取る）
		}
		for (int i = 0; i < FC85VizData.VERTS; i++)
		{
			Vector3 p = FC85VizData.Vert(i);
			double d = 0;
			for (int k = 0; k < WAVES; k++) d += depth[k] * sin(freq[k] * (p dot axis[k]) + phase[k]);
			d = clamp(d, -0.5, 0.9);
			blob.SetBoneTranslation(i, p * d, SB_REPLACE, 1.0);
		}
	}
}
// 台本の oscmap 宛名 特徴 [番号] 下 上：特徴（0〜1）を 下〜上 に直して、同じ宛名の行どうし足して送る
class FC85OscMap play
{
	int kind;          // 0 は OSC（oscmap）、1 は画面の後処理の値（compmap）
	String addr;       // OSC の宛名か、後処理の値の名前
	String feature;
	int index;         // band の帯
	String arg;        // pat の型の名前
	double lo, hi;
}

class FC85OscOut play
{
	bool off;                        // 台本の osc off（初めは on。oscmap の行がなければ何も送らない）
	double lowSlow;                  // kick の物差し（低い音の遅い平均）
	Array<String> sentAddr;
	Array<double> sentVal;
	int sentAt;

	// 特徴：level（全体の大きさ）、band N、low・mid・high（帯 0〜4・5〜10・11〜15 の平均）、kick（低い音の立ち上がり）、
	// beat・bar（拍・小節の頭で 1、次の頭へ向けて 0 に。MIDI のクロック）、glitch（輪の席の崩れのいちばん深い段 ÷ 3）、
	// aux（演者の fc85 の崩れ ÷ 3）、deep（輪の席のどれかが 3 段まで崩れていれば 1）、pat 名前（どれかの席でそのベンドの型が
	// 動いていれば 1）、one（いつも 1。決まった値を足す）
	double Feature(FC85OscMap m, FC85Cues cues, FC85Play perf)
	{
		String f = m.feature;
		if (f == "level") return FC85.MixLevel();
		if (f == "band") return FC85.AudioBand(clamp(m.index, 0, 15));
		if (f == "low") return Avg(0, 4);
		if (f == "mid") return Avg(5, 10);
		if (f == "high") return Avg(11, 15);
		if (f == "kick") return clamp((Avg(0, 3) - lowSlow) * 4, 0., 1.);
		if (f == "beat" || f == "bar")
		{
			double t = FC85.ClockHeard();
			if (t < 0 || FC85.ClockBpm() <= 0) return 0;
			double u = f == "beat" ? 24 : 96;
			double ph = t / u - floor(t / u);
			return (1 - ph) * (1 - ph);
		}
		if (f == "glitch")
		{
			int d = 0;
			for (int i = 0; i < 4; i++) d = max(d, perf.depth[i]);
			return d / 3.;
		}
		if (f == "aux") return perf.depth[FC85Cues.Duo() ? 0 : 4] / 3.;   // 2 台だけの形では、曲の太鼓と低音を鳴らす A
		if (f == "deep")
		{
			for (int i = 0; i < 4; i++) if (perf.depth[i] >= 3) return 1;
			return 0;
		}
		if (f == "pat")
		{
			for (int i = 0; i < 5; i++)
			{
				int k = perf.patOn[i] - 1;
				if (k >= 0 && k < cues.bendPats.Size() && cues.bendPats[k].name ~== m.arg) return 1;
			}
			return 0;
		}
		if (f == "one") return 1;
		return 0;
	}

	static double Avg(int b0, int b1)
	{
		double s = 0;
		for (int b = b0; b <= b1; b++) s += FC85.AudioBand(b);
		return s / (b1 - b0 + 1);
	}

	void Tick(FC85Cues cues, FC85Play perf)
	{
		lowSlow += (Avg(0, 3) - lowSlow) * 0.08;
		if (off) return;
		Array<String> addrs;
		Array<double> vals;
		for (int i = 0; i < cues.oscMaps.Size(); i++)
		{
			let m = cues.oscMaps[i];
			if (m.kind != 0) continue;
			double v = m.lo + (m.hi - m.lo) * clamp(Feature(m, cues, perf), 0., 1.);
			int k = addrs.Find(m.addr);
			if (k == addrs.Size())
			{
				addrs.Push(m.addr);
				vals.Push(v);
			}
			else vals[k] += v;
		}
		// 変わった値だけ送り、1 秒ごとには全部を送り直す（受け手が後から始めたときのため）
		bool all = level.maptime - sentAt >= TICRATE;
		if (all) sentAt = level.maptime;
		for (int i = 0; i < addrs.Size(); i++)
		{
			int k = sentAddr.Find(addrs[i]);
			if (k == sentAddr.Size())
			{
				sentAddr.Push(addrs[i]);
				sentVal.Push(vals[i] + 1);
			}
			if (all || abs(sentVal[k] - vals[i]) > 1e-4)
			{
				FC85.OscOut(addrs[i], vals[i]);
				sentVal[k] = vals[i];
			}
		}
	}

	// osc off のとき：送っていた宛名を下の値（足したもの）に戻す
	void Rest(FC85Cues cues)
	{
		Array<String> addrs;
		Array<double> vals;
		for (int i = 0; i < cues.oscMaps.Size(); i++)
		{
			let m = cues.oscMaps[i];
			if (m.kind != 0) continue;
			int k = addrs.Find(m.addr);
			if (k == addrs.Size())
			{
				addrs.Push(m.addr);
				vals.Push(m.lo);
			}
			else vals[k] += m.lo;
		}
		for (int i = 0; i < addrs.Size(); i++) FC85.OscOut(addrs[i], vals[i]);
		sentAddr.Clear();
		sentVal.Clear();
	}
}

// 画面の後処理 fc85comp（GLDEFS、shaders/fc85comp.fp）：台本の compmap 名前 特徴 [番号] 下 上 の行で、コンポジットの
// 崩れの値（noise・jitter・tear・roll・hum・chroma）を音と崩れから決める（同じ名前の行は足す）。roll は流れる速さ
// （1 秒に何画面）で、ここで積む。速さが落ちると、画は次の画面の頭へ寄って止まる（垂直の同期が戻る）。
// 台本の手順 comp on|off [秒] で出し入れする（掛かり amount を秒をかけて変える）。comp base 掛かり [名前=値 …] は、いつも薄く
// 乗せておく分（DR-032）：off の間もこの掛かりと値は残り、on の間は、名前ごとに音と崩れの値と大きい方を使う（崩れの強さは
// 変わらない）
class FC85Comp play
{
	const SHADER = "fc85comp";
	bool enabled;
	double amtFrom, amtTo;
	int amtT0, amtTics;
	double rollPos;
	double baseAmt, baseDots;   // いつも乗せておく分
	double baseVals[6];
	double vjAmt;      // VJ の卓の崩れ（台本の comp と大きい方。fc85_vj.zs）
	double vjDirect[6]; // VJ の卓が音によらず直に足す崩れ（noise・jitter・tear・roll・hum・chroma。fc85_vj.zs）

	void Init()
	{
		PPShader.SetEnabled(SHADER, false);
		enabled = false;
	}

	void Show(bool on, double sec)
	{
		amtFrom = AmtAt(level.maptime);
		amtTo = on ? 1 : 0;
		amtT0 = level.maptime;
		amtTics = max(int(sec * TICRATE + 0.5), 0);
	}

	// comp base 掛かり [noise= jitter= tear= roll= hum= chroma= dots=]（名前を省くと、前の値のまま掛かりだけ）
	void Base(Array<String> a)
	{
		static const String names[] = { "noise", "jitter", "tear", "roll", "hum", "chroma" };
		baseAmt = a.Size() > 1 ? clamp(a[1].ToDouble(), 0., 1.) : 0;
		for (int i = 2; i < a.Size(); i++)
		{
			int e = a[i].IndexOf("=");
			if (e < 0) continue;
			String k = a[i].Left(e);
			double v = a[i].Mid(e + 1).ToDouble();
			if (k ~== "dots") baseDots = v;
			for (int j = 0; j < 6; j++) if (k ~== names[j]) baseVals[j] = v;
		}
	}

	double AmtAt(int t)
	{
		if (amtTics <= 0 || t >= amtT0 + amtTics) return amtTo;
		double u = clamp(double(t - amtT0) / amtTics, 0., 1.);
		return amtFrom + (amtTo - amtFrom) * u;
	}

	void Tick(FC85Cues cues, FC85OscOut feat, FC85Play perf)
	{
		double hit = max(AmtAt(level.maptime), vjAmt);     // 音と崩れの分の掛かり
		double amt = max(hit, baseAmt);
		for (int k = 0; k < 6; k++) amt = max(amt, min(vjDirect[k], 1.)); // VJ が直に足したら、その分は掛かる
		if (amt <= 0.001)
		{
			FC85.RoomComp(0, 0, 0, 0, 0, 0, 0, 0);
			Enable(false);
			rollPos = 0;
			return;
		}
		static const String names[] = { "noise", "jitter", "tear", "roll", "hum", "chroma" };
		double vals[6];
		for (int k = 0; k < 6; k++) vals[k] = 0;
		for (int i = 0; i < cues.oscMaps.Size(); i++)
		{
			let m = cues.oscMaps[i];
			if (m.kind != 1) continue;
			for (int k = 0; k < 6; k++)
				if (m.addr ~== names[k]) vals[k] += m.lo + (m.hi - m.lo) * clamp(feat.Feature(m, cues, perf), 0., 1.);
		}
		for (int k = 0; k < 6; k++) vals[k] = max(vals[k] * hit / amt, baseVals[k]) + vjDirect[k];
		// 流れ：速さを積む。遅くなったら近い画面の頭へ寄せる
		double speed = vals[3];
		if (abs(speed) > 0.05) rollPos += speed / TICRATE;
		else
		{
			double f = rollPos - floor(rollPos);
			if (f < 0.5) rollPos -= min(f, 0.06);
			else rollPos += min(1 - f, 0.06);
		}
		rollPos -= floor(rollPos);
		for (int k = 0; k < 6; k++) vals[k] = clamp(vals[k], 0., k == 1 ? 2. : 1.);
		double dots = clamp(baseDots, 0., 1.);
		// 部屋（Godot）が画面を出していれば、後処理は部屋の側が画面の全部に掛ける（DR-040）。DOOM の側では掛けない
		bool there = FC85.RoomComp(amt, vals[0], vals[1], vals[2], rollPos, vals[4], vals[5], dots);
		Enable(!there);
		if (there) return;
		PPShader.SetUniform1f(SHADER, "amount", amt);
		PPShader.SetUniform1f(SHADER, "noise", vals[0]);
		PPShader.SetUniform1f(SHADER, "jitter", vals[1]);
		PPShader.SetUniform1f(SHADER, "tear", vals[2]);
		PPShader.SetUniform1f(SHADER, "roll", rollPos);
		PPShader.SetUniform1f(SHADER, "hum", vals[4]);
		PPShader.SetUniform1f(SHADER, "chroma", vals[5]);
		PPShader.SetUniform1f(SHADER, "dots", dots);
	}

	private void Enable(bool on)
	{
		if (on != enabled) PPShader.SetEnabled(SHADER, on);
		enabled = on;
	}
}