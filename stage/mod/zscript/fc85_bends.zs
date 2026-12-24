// 叩くベンド（DR-030 [P]。docs/impl/uzdoom-stage.md §10「叩くベンド」）：卓のボタンを押している間だけ線をつなぎ替え（wire）、
// つまみで線や音程を選ぶ・回す（dial）。中身は橋渡しの層（src/fc85/fc85_bendmix.h）で、崩れの段やベンドの型（下地）の上に
// 重なり、離すと下地の今の値に戻る。
//
// 台本の行：
//   wire 名前 先 [prio=数] [gate=刻み] [tail=余韻] 命令 | 命令…
//       ボタンの線。卓の割り当ての hold 名前 で、押している間だけ入る（橋渡しが便りを受けたときに入れるので、ゲームの tic を
//       待たない）。台本の手順 lane 名前 拍 でも入る
//   dial 名前 先 [prio=数] [gate=刻み] [tail=余韻] 命令の型 | …
//       つまみの線。命令の型の中の %(下,上[,log]) を、つまみの 0〜1 から決めた値にする。0 の近くでは層を外す
//   dial 名前 先 [prio=…] pick 命令 ; 命令 ; …
//       つまみの 0〜1 を ; の数で区切り、その命令を選ぶ（空なら層を外す）
//   dial 名前 num 値 値 [log]  か  dial 名前 num 値 値 値 …
//       値だけのつまみ（2 つなら 下〜上、3 つからは区切り）。ほかの行の gate=名前・tail=名前・$名前(下,上[,log]) が読む
//   先（どの席か）：pic 動いているどの席も（画の線）、snd 曲げる相手（音の線。手順 target で A・B と演者 → 演者 → A・B）、
//       side 曲げる相手のうち、曲を残す側（演者だけを選んだときのほかは A・B。吠える）、数（0,1 など席の番号）
//   命令は fc85 のベンドの命令と、pitch・video（fc85_bendmix.h の頭）。数の後ろの ~ は席ごとに 1 % ずつずらす（部品のばらつき）
//   gate・tail は F8 の数（24 で 1 拍）か dial … num の名前
//
// 全部を戻す（手順 bends off）は、押している線とつまみの線をみな外す。つまみは回っていた所を 0 とみなし、左へ戻すと一緒に
// 下がり、そこから右へ回すとまた効く（戻した後に触っても、急に元の値に跳ばない）。

class FC85Wire play
{
	String name, to, cmds, gate, tail;
	double prio;
	int line;
}

class FC85Dial play
{
	String name, to, body, gate, tail;
	double prio;
	int kind;               // 0 命令、1 区切り、2 値だけ
	Array<String> zones;    // 区切りの命令
	Array<double> nums;     // 値だけの値
	bool numLog;
	int line;

	double raw, anchor;     // つまみの今（0〜1）と、全部を戻したときの位置
	int vjNum;              // VJ の卓のつまみの番号（−1 はほか。戻すときに積んだ値も 0 にする）
	bool dirty, on;
	int zone;

	double U()
	{
		if (anchor <= 0) return raw;
		return anchor < 0.98 ? clamp((raw - anchor) / (1 - anchor), 0., 1.) : 0;
	}

	// 値だけのつまみの値
	double Value()
	{
		double u = U();
		int n = nums.Size();
		if (n > 2) return nums[min(int(u * n), n - 1)];
		if (n == 2) return FC85Bends.Lerp(nums[0], nums[1], u, numLog);
		return 0;
	}
}

class FC85Bends play
{
	int gen;
	int target;             // 曲げる相手：0 A・B と演者、1 演者、2 A・B
	int maskSnd, maskSide;
	bool wiresDirty;
	String keysSent;
	int lastTouch;          // 最後に線を触った tic（idle の見立て）
	int lastPic;            // 画に出る線（先が pic）が最後に入っていた tic。つまみは回した tic（fc85_vj.zs が、曲げた画を前に出す）
	int lastWire;           // 押した線（表示）
	Array<String> made;     // 決めた層の名前（台本を読み直したら外す）

	// 面（VJ の卓のボタンの役。台本の face 名前…）
	int faceAt;
	String shiftFace;       // 押している間の面（Shift）

	static double Lerp(double lo, double hi, double u, bool lg)
	{
		return lg && lo > 0 && hi > 0 ? lo * (hi / lo) ** u : lo + (hi - lo) * u;
	}

	String Face(FC85Cues cues)
	{
		if (shiftFace.Length()) return shiftFace;
		return cues.faces.Size() ? cues.faces[clamp(faceAt, 0, cues.faces.Size() - 1)] : "";
	}

	// 手順 vjface next|名前
	void SetFace(String w, FC85Cues cues)
	{
		if (cues.faces.Size() == 0) return;
		if (w ~== "next") faceAt = (faceAt + 1) % cues.faces.Size();
		else
		{
			for (int i = 0; i < cues.faces.Size(); i++) if (cues.faces[i] ~== w) faceAt = i;
		}
	}

	int MaskOf(String to, FC85Cues cues)
	{
		if (to == "pic") return FC85Cues.Duo() ? 3 : 31;
		if (to == "snd") return maskSnd;
		if (to == "side") return maskSide;
		int m = 0;
		Array<String> p;
		to.Split(p, ",", TOK_SKIPEMPTY);
		for (int i = 0; i < p.Size(); i++) m |= 1 << clamp(p[i].ToInt(), 0, 4);
		return m;
	}

	// 曲げる相手の席。決闘の間（台本の seq seat 0。演者の曲を主に流す）は、演者も A・B の側にいる
	void Masks(FC85Cues cues)
	{
		int aux = cues.seqElsewhere ? 3 : 16;
		int snd = target == 1 ? aux : target == 2 ? 15 : 15 | aux;
		int side = target == 1 ? aux : 15;
		if (FC85Cues.Duo())
		{
			// 2 台だけの形：曲も輪の 2 台が鳴らす。A は太鼓・低音・粒、B は旋律・和音。両方のときの側の線（吠える）は B だけにして、
			// A の太鼓と低音を残す
			snd = target == 1 ? 1 : target == 2 ? 2 : 3;
			side = target == 1 ? 1 : 2;
		}
		if (snd == maskSnd && side == maskSide) return;
		maskSnd = snd;
		maskSide = side;
		for (int i = 0; i < cues.dials.Size(); i++)
			if (cues.dials[i].to == "snd" || cues.dials[i].to == "side") cues.dials[i].dirty = true;
	}

	// 手順 target next|all|aux|ring
	void SetTarget(String w, FC85Handler h)
	{
		target = w ~== "all" ? 0 : w ~== "aux" ? 1 : w ~== "ring" ? 2 : (target + 1) % 3;
		h.perf.lastNote = "曲げる相手：" .. TargetName();
		Console.Printf("fc85: %s", h.perf.lastNote);
	}

	String TargetName()
	{
		static const String n[] = { "全部", "演者", "A・B" };
		static const String d[] = { "A と B", "A（太鼓・低音）", "B（旋律・和音）" };
		return FC85Cues.Duo() ? d[target] : n[target];
	}

	double Num(String w, FC85Cues cues)
	{
		if (w.Length() == 0) return 0;
		let d = cues.FindDial(w);
		return d ? d.Value() : w.ToDouble();
	}

	// 命令の型の %(下,上[,log]) と $名前(下,上[,log]) を値にする。後ろに ~ があれば席ごとに 1 % ずつずらす
	String Expand(String s, double u, FC85Cues cues)
	{
		for (int guard = 0; guard < 16; guard++)
		{
			int a = s.IndexOf("%("), b = s.IndexOf("$");
			bool ref = b >= 0 && (a < 0 || b < a);
			int at = ref ? b : a;
			if (at < 0) break;
			int p = s.IndexOf("(", at), q = s.IndexOf(")", at);
			if (p < 0 || q < p) break;
			double v = u;
			if (ref)
			{
				let d = cues.FindDial(s.Mid(at + 1, p - at - 1));
				v = d ? d.U() : 0;
			}
			Array<String> w;
			s.Mid(p + 1, q - p - 1).Split(w, ",");
			double val = w.Size() >= 2 ? Lerp(w[0].ToDouble(), w[1].ToDouble(), v, w.Size() > 2 && w[2] ~== "log") : 0;
			String r = String.Format("%.6g", val);
			int z = q + 1;
			if (s.Mid(z, 1) == "~")
			{
				z++;
				r = "{" .. r;
				static const double dev[] = { 0.99, 0.98, 1.01, 1.02 };
				for (int k = 0; k < 4; k++) r = r .. "/" .. String.Format("%.6g", val * dev[k]);
				r = r .. "}";
			}
			s = s.Left(at) .. r .. s.Mid(z);
		}
		return s;
	}

	void DefineWire(FC85Wire w, FC85Cues cues)
	{
		if (!FC85.Lane(31, w.name, w.prio, Expand(w.cmds, 1, cues), Num(w.gate, cues), Num(w.tail, cues), -1))
			cues.Error(w.line, "wire の命令が読めない：" .. w.cmds);
		if (made.Find(w.name) == made.Size()) made.Push(w.name);
	}

	void SendDial(FC85Dial d, FC85Cues cues)
	{
		double u = d.U();
		String c = "";
		if (d.kind == 1)
		{
			d.zone = min(int(u * d.zones.Size()), d.zones.Size() - 1);
			c = Expand(d.zones[d.zone], u, cues);
		}
		else if (u > 0.01) c = Expand(d.body, u, cues);
		if (c.Length() == 0)
		{
			if (d.on) FC85.Lane(31, d.name, d.prio, "", 0, 0, 0);
			d.on = false;
			return;
		}
		int m = MaskOf(d.to, cues);
		if (!FC85.Lane(m, d.name, d.prio, c, Num(d.gate, cues), Num(d.tail, cues), 1)) cues.Error(d.line, "dial の命令が読めない：" .. c);
		if (31 & ~m) FC85.Lane(31 & ~m, d.name, d.prio, "", 0, 0, 0);
		if (made.Find(d.name) == made.Size()) made.Push(d.name);
		d.on = true;
	}

	// つまみの便り（u は 0〜1、vjNum は VJ の卓のつまみの番号）。手順 dial 名前 0〜1 も
	void Turn(String name, double u, FC85Handler h, int vjNum = -1)
	{
		let d = h.cues.FindDial(name);
		if (!d)
		{
			Console.Printf(TEXTCOLOR_RED .. "fc85: つまみのベンドがない：%s", name);
			return;
		}
		d.raw = clamp(u, 0., 1.);
		if (d.raw < d.anchor) d.anchor = d.raw;
		d.vjNum = vjNum;
		d.dirty = true;
		if (d.kind != 2) lastTouch = level.maptime;
		if (d.kind != 2 && d.to == "pic") lastPic = level.maptime;
	}

	// 全部を戻す（手順 bends off）
	void Off(FC85Handler h)
	{
		let cues = h.cues;
		FC85.LanesOff();
		for (int i = 0; i < cues.dials.Size(); i++)
		{
			let d = cues.dials[i];
			if (d.kind == 2) continue;
			if (d.vjNum >= 0)
			{
				d.raw = 0;
				h.vj.knob[d.vjNum] = 0;
			}
			else d.anchor = d.raw;
			d.dirty = true;
		}
	}

	bool AnyDial(FC85Cues cues)
	{
		for (int i = 0; i < cues.dials.Size(); i++) if (cues.dials[i].kind != 2 && cues.dials[i].on) return true;
		return false;
	}

	// 最後に線を触ってからの小節（クロックがなければ 120 BPM で）
	double IdleBars(FC85Cues cues)
	{
		double bpm = FC85.ClockBpm();
		return (level.maptime - lastTouch) * (bpm > 0 ? bpm : 120.) * 24 / (60. * TICRATE * cues.barTicks);
	}

	// 手順 lane 名前 拍 [now]：その線を、次の拍の頭から 拍 の数だけ入れる（仮想機の時刻で）。クロックがなければすぐ入れて、時間で切る
	Array<String> pulseName;
	Array<int> pulseOff, pulseMask;

	void Pulse(String name, double beats, FC85Handler h)
	{
		let w = h.cues.FindWire(name);
		if (!w)
		{
			Console.Printf(TEXTCOLOR_RED .. "fc85: 線（wire）がない：%s", name);
			return;
		}
		int m = MaskOf(w.to, h.cues);
		double now = FC85.ClockNow(), bpm = FC85.ClockBpm();
		if (now >= 0 && bpm > 0)
		{
			double t0 = ceil((now + 1) / 24) * 24;   // 章の bar 7.5 lane … は、1 拍前の内に来るので、ちょうど 7.5 小節目から
			for (int s = 0; s < 5; s++)
			{
				if (!(m >> s & 1) || (s > 0 && !FC85.SeatActive(s))) continue;
				FC85.BendAt(s, t0, "lane " .. name .. " on");
				FC85.BendAt(s, t0 + beats * 24, "lane " .. name .. " off");
			}
			return;
		}
		FC85.LaneOn(m, name, true);
		pulseName.Push(name);
		pulseMask.Push(m);
		pulseOff.Push(level.maptime + max(1, int(beats * TICRATE / 2)));
	}

	// 卓のボタンと線の対の表（台本の hold の行から。今の面と曲げる相手で替わる）を橋渡しに渡す
	void SendKeys(FC85Handler h)
	{
		let cues = h.cues;
		String t = "", f = Face(cues);
		int xl = cues.ctlChan - 1, vj = FC85.VjChannel() - 1;
		Array<String> w;
		for (int i = 0; i < cues.ctlStatus.Size() && xl >= 0; i++)
		{
			w.Clear();
			cues.ctlAction[i].Split(w, " ", TOK_SKIPEMPTY);
			if (w.Size() < 2 || !(w[0] ~== "hold")) continue;
			let wi = cues.FindWire(w[1]);
			if (wi) t = t .. String.Format("%d %d %d %s\n", (cues.ctlStatus[i] & 0xF0) | xl, cues.ctlNum[i], MaskOf(wi.to, cues), wi.name);
		}
		for (int i = 0; i < cues.vjStatus.Size() && vj >= 0; i++)
		{
			if (cues.vjFace[i].Length() && !(cues.vjFace[i] ~== f)) continue;
			w.Clear();
			cues.vjAction[i].Split(w, " ", TOK_SKIPEMPTY);
			if (w.Size() < 2 || !(w[0] ~== "hold")) continue;
			let wi = cues.FindWire(w[1]);
			if (wi) t = t .. String.Format("%d %d %d %s\n", (cues.vjStatus[i] & 0xF0) | vj, cues.vjNum[i], MaskOf(wi.to, cues), wi.name);
		}
		if (t == keysSent) return;
		keysSent = t;
		FC85.HoldKeys(t);
	}

	void Tick(FC85Handler h)
	{
		let cues = h.cues;
		if (gen != cues.parseGen)
		{
			// 台本を読んだ（読み直した）：前の層を外し、線をみな決める
			gen = cues.parseGen;
			for (int i = 0; i < made.Size(); i++) FC85.Lane(31, made[i], 0, "", 0, 0, 0);
			made.Clear();
			keysSent = "";
			maskSnd = maskSide = 0;
			wiresDirty = true;
			// hold・dial の名前が台本にあるか
			for (int k = 0; k < 2; k++)
				for (int i = 0; i < (k ? cues.vjAction.Size() : cues.ctlAction.Size()); i++)
				{
					Array<String> w;
					String act = k ? cues.vjAction[i] : cues.ctlAction[i];
					act.Split(w, " ", TOK_SKIPEMPTY);
					if (w.Size() > 1 && w[0] ~== "hold" && !cues.FindWire(w[1])) cues.Error(0, "卓の hold の線（wire）がない：" .. w[1]);
					if (w.Size() > 1 && w[0] ~== "dial" && !cues.FindDial(w[1])) cues.Error(0, "卓の dial がない：" .. w[1]);
				}
		}
		Masks(cues);
		// 値だけのつまみが動いたら、それを読む線とつまみも決め直す
		for (int i = 0; i < cues.dials.Size(); i++)
		{
			let d = cues.dials[i];
			if (d.kind != 2 || !d.dirty) continue;
			d.dirty = false;
			wiresDirty = true;
			for (int k = 0; k < cues.dials.Size(); k++)
			{
				let o = cues.dials[k];
				if (o.gate ~== d.name || o.tail ~== d.name || o.body.IndexOf("$" .. d.name .. "(") >= 0) o.dirty = o.dirty || o.on;
			}
		}
		if (wiresDirty)
		{
			wiresDirty = false;
			for (int i = 0; i < cues.wires.Size(); i++) DefineWire(cues.wires[i], cues);
		}
		for (int i = 0; i < cues.dials.Size(); i++)
		{
			let d = cues.dials[i];
			if (d.kind == 2 || !d.dirty) continue;
			d.dirty = false;
			SendDial(d, cues);
		}
		for (int i = pulseName.Size() - 1; i >= 0; i--)
		{
			if (level.maptime < pulseOff[i]) continue;
			FC85.LaneOn(pulseMask[i], pulseName[i], false);
			pulseName.Delete(i);
			pulseMask.Delete(i);
			pulseOff.Delete(i);
		}
		SendKeys(h);
		for (int i = 0; i < cues.wires.Size(); i++)
			if (cues.wires[i].to == "pic" && FC85.LaneSeats(cues.wires[i].name)) lastPic = level.maptime;
	}

	// 操る人の手もとの表示（fc85_feed.zs）：曲げる相手と、効いている線・つまみ
	String Status(FC85Cues cues)
	{
		String s = "曲げる相手 " .. TargetName();
		for (int i = 0; i < cues.wires.Size(); i++)
			if (FC85.LaneSeats(cues.wires[i].name)) s = s .. "  ■" .. cues.wires[i].name;
		for (int i = 0; i < cues.dials.Size(); i++)
		{
			let d = cues.dials[i];
			if (d.kind == 2 || !d.on) continue;
			s = s .. (d.kind == 1 ? String.Format("  %s %d/%d", d.name, d.zone, d.zones.Size() - 1) : String.Format("  %s %.2f", d.name, d.U()));
		}
		return s;
	}
}
