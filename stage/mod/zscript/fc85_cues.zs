// 上演の台本（fc85cues.txt）を読み、場面の手順を tic ごとに進める（docs/impl/uzdoom-stage.md）。
//
// 台本は文字のファイル。pk3 の fc85cues.txt か、CVAR fc85_cues の道（組み直さずに fc85reload で読み直せる）。
// 書き方は fc85cues.txt の頭の注を見る。

class FC85Step play
{
	String verb;
	Array<String> args;
	String rest;   // 動詞の後ろ全部（bend・say）
	int line;
}

class FC85Scene play
{
	String name, title;
	Array<FC85Step> steps;
}

class FC85Path play
{
	String name;
	Array<double> x, y;
	double speed;
}

// ベンドの型（bendpat 名前 拍の数 [bar] ... end）：拍に合わせて動かすベンド点の命令の並び（拍は型の頭から。小数も）。
// 崩れの段（glitch）の「pat 名前」で、その席に次の拍の頭（bar を付けた型は次の小節の頭）から繰り返し当てる
// （fc85_versus.zs の FC85Play）
class FC85BendPat play
{
	String name;
	double len;             // 繰り返す長さ（拍）
	bool bar;               // 次の小節の頭から始める（ほかは次の拍の頭から）
	Array<double> beat;     // 拍（小さい順）
	Array<String> cmd;      // ベンド点の命令

	void Add(double b, String c)
	{
		int i = beat.Size();
		while (i > 0 && beat[i - 1] > b) i--;
		beat.Insert(i, b);
		cmd.Insert(i, c);
	}

	// 値を命令に書く形（周波数は整数の Hz で）
	static String Val(double v)
	{
		return abs(v) >= 1000 ? String.Format("%.0f", v) : String.Format("%g", v);
	}
}

// 流れ（flow 名前 ... end）：上演の頭からの時刻ごとの手順の表。場面とは別に走るので、演者の卓が場面を始めても止まらない。
// 章（chapter）を書いた流れは、時刻でなく MIDI のクロックの小節で進み、次の章へは卓の next で移る（DR-023。FC85Chapter）
class FC85Flow play
{
	String name, title;
	Array<double> at;       // 頭からの秒（上から順に）
	Array<String> lines;    // 手順（場面の手順の 1 行。wait は使えない）
	Array<int> lineNo;
	Array<FC85Chapter> chapters;
	int quant;              // 次の章へ移る小節の刻み（章の頭から数える。quant 小節。既定 8）
}

// 章（chapter 名前 目安の小節 [auto] [題…]）：中は bar 小節 手順… と every 間 [from=小節] [until=小節] 手順…（小節は
// 章の頭から。小数で拍も：4 拍子なら 0.25 が 1 拍）。章の中身は小節で自ら進み、次の章へは音の担当が卓で next を押した
// 次の quant 小節の頭で移る（auto を付けた章は目安の長さで自ら移る）。音と fc85 への手順（PreVerb）は仮想機の時刻で
// 1 拍前に置く（曲の cut・画の型・崩れの型は次の拍か小節の頭で替わるので、ちょうど頭で替わる）。画の手順（カメラ・
// 明かり・大きな画面・球・場面）は聞こえている所が頭に来たときに行う
class FC85Chapter play
{
	String name, title;
	double bars;            // 目安の長さ（小節）。越えると卓の表示で知らせる
	bool autoNext;
	Array<double> at;       // 小節（every は始め）
	Array<double> every;    // 0 は 1 回（bar）、正は繰り返す間（every）
	Array<double> untilBar;    // every の終わり（負はなし）
	Array<String> lines;
	Array<bool> pre;
	Array<int> lineNo;
}

class FC85Cues play
{
	Array<FC85Shot> shots;
	Array<FC85Path> paths;
	Array<FC85Scene> scenes;
	Array<FC85Switch> switchDefs;
	Array<String> groupNames, groupTags;
	Array<String> onloadMaps, onloadScenes;
	int errors;

	// 演者の卓（fc85_versus.zs の FC85Play）：ctl の割り当て、崩れの段ごとのベンド点の命令、直すときの拍の幅
	Array<int> ctlStatus, ctlNum;       // 便りの種類（0x90 ノート、0xB0 CC）と番号
	Array<String> ctlAction;            // glitch 席 | fix 席 | seat+ | scene 名前 | do 手順
	Array<String> glitchCmds;           // 崩れの段（1 から）ごとの命令（| で区切る。pat 名前 でベンドの型）
	double fixWindowMs, barTicks;
	Array<FC85BendPat> bendPats;
	Array<FC85OscMap> oscMaps;          // oscmap の行（音の特徴を外の機械へ。fc85_viz.zs）
	bool seqElsewhere;                  // シーケンサの流す先が席 4 でない（台本の seq seat。決闘で主に流す間）
	int ctlChan;                        // 演者の卓のチャンネル（ctlchan）
	// 叩くベンド（台本の wire・dial・face。fc85_bends.zs）
	Array<FC85Wire> wires;
	Array<FC85Dial> dials;
	Array<String> faces;

	FC85Wire FindWire(String name)
	{
		for (int i = 0; i < wires.Size(); i++) if (wires[i].name ~== name) return wires[i];
		return null;
	}

	FC85Dial FindDial(String name)
	{
		for (int i = 0; i < dials.Size(); i++) if (dials[i].name ~== name) return dials[i];
		return null;
	}

	// wire・dial の頭（先と prio=・gate=・tail=）を読み、残りの語の始まりを返す（読めなければ −1）
	static int BendHead(out Array<String> t, int k, out String to, out double prio, out String gate, out String tail)
	{
		if (t.Size() <= k) return -1;
		to = t[k].MakeLower();
		prio = 10;
		for (k++; k < t.Size(); k++)
		{
			if (t[k].Left(5) ~== "prio=") prio = t[k].Mid(5).ToDouble();
			else if (t[k].Left(5) ~== "gate=") gate = t[k].Mid(5);
			else if (t[k].Left(5) ~== "tail=") tail = t[k].Mid(5);
			else break;
		}
		return k < t.Size() ? k : -1;
	}

	void ParseWire(out Array<String> t, int no, String s)
	{
		let w = new("FC85Wire");
		w.name = t[1];
		w.line = no;
		int k = BendHead(t, 2, w.to, w.prio, w.gate, w.tail);
		if (k < 0 || FindWire(w.name) || FindDial(w.name)) { Error(no, "wire 名前 pic|snd|side|席 [prio= gate= tail=] 命令 | …（名前は 1 つずつ）：" .. s); return; }
		w.cmds = Join(t, k);
		wires.Push(w);
	}

	void ParseDial(out Array<String> t, int no, String s)
	{
		let d = new("FC85Dial");
		d.name = t[1];
		d.line = no;
		d.vjNum = -1;
		if (FindWire(d.name) || FindDial(d.name)) { Error(no, "その名前はもうある：" .. s); return; }
		if (t[2] ~== "num")
		{
			d.kind = 2;
			for (int i = 3; i < t.Size(); i++)
			{
				if (t[i] ~== "log") d.numLog = true;
				else d.nums.Push(Num(t[i]));
			}
			if (d.nums.Size() < 2) { Error(no, "dial 名前 num 値 値…：" .. s); return; }
			dials.Push(d);
			return;
		}
		int k = BendHead(t, 2, d.to, d.prio, d.gate, d.tail);
		if (k < 0) { Error(no, "dial 名前 pic|snd|side|席 [prio= gate= tail=] 命令の型 か pick 命令 ; …：" .. s); return; }
		if (t[k] ~== "pick")
		{
			d.kind = 1;
			Join(t, k + 1).Split(d.zones, ";");
			for (int i = 0; i < d.zones.Size(); i++) d.zones[i].StripLeftRight();
			if (d.zones.Size() < 2) { Error(no, "pick の区切り（;）は 2 つから：" .. s); return; }
		}
		else d.body = Join(t, k);
		dials.Push(d);
	}

	int FindBendPat(String name)
	{
		for (int i = 0; i < bendPats.Size(); i++)
			if (bendPats[i].name ~== name) return i;
		return -1;
	}

	// 流れ
	Array<FC85Flow> flows;
	FC85Flow flow;      // 走っている流れ
	int flowPc;
	int flowT0;         // 流れの頭の level.maptime
	String flowStatus;
	bool fromFlow;      // 流れから手順を行っている（VJ が手で持っているカメラは、流れの cam で替えない）

	// 章の流れ（FC85Chapter）。時計は聞こえている所の F8 を積んだもの（クロックが止まっている間は最後の速さで時間から）
	const BEAT = 24;
	int chap;               // 今の章（-1 なし）
	double chapAcc;         // 流れの頭からの F8
	double chapLead;        // 仮想機が聞こえている所より先にいる F8
	double chapHead;        // 今の章の頭の chapAcc
	double chapLastHeard, chapLastBpm;
	bool chapHeard;
	int chapTic;
	Array<bool> chapDone;   // bar の行を済ませたか
	Array<double> chapNext; // every の行の次の小節
	int armTo;              // 次に移る章（-1 なし）
	double armBar;          // 今の章の頭から何小節目で移るか
	bool armAuto;           // auto の章が自ら決めた移り
	int chapOscBar, chapOscArm;   // 外へ送った小節と次の章（次の章が決まったらすぐ送り直す）
	double chapBarNow;      // 今の章の頭からの小節（ChapStatus。卓の LED）

	// 次の章のボタンの LED（fc85_led.zs）：0 章の流れが動いていない、1 章の中、2 目安を越えた、3 次の章が決まって
	// 待っている、4 最後の章
	int NextState()
	{
		if (showState == SHOW_STANDBY || showState == SHOW_OVER) return 2;   // 押すのを待っている
		if (!flow || chap < 0 || flow.chapters.Size() == 0 || chap >= flow.chapters.Size()) return 0;
		if (armTo >= 0) return 3;
		if (chap + 1 >= flow.chapters.Size()) return 4;
		return chapBarNow >= flow.chapters[chap].bars ? 2 : 1;
	}

	// VJ の卓（fc85_vj.zs の FC85Vj）：vj の割り当て、カメラの組、部屋の明かりの群
	Array<int> vjStatus, vjNum;
	Array<String> vjAction;
	Array<String> vjFace;   // その割り当てが効く面（空はいつも）
	Array<FC85Bank> banks;
	String vjLight;
	double vjTurn;      // VJ の卓のつまみを相対に読む倍（台本の vjturn。1 は絶対値のまま。fc85_vj.zs）
	double camBeat;     // 止まらないカメラを拍に合わせて進める量（台本の cambeat 0〜1。fc85_camera.zs）

	// 卓の LED（fc85_led.zs の FC85Led）：leddev・led・ledname の行（語を空白でつないだもの）。読むたびに parseGen を進める
	Array<String> ledDevLines, ledLines, ledNameLines;
	Array<int> ledLineNo;
	int parseGen;

	FC85Bank FindBank(String name)
	{
		for (int i = 0; i < banks.Size(); i++) if (banks[i].name ~== name) return banks[i];
		return null;
	}

	// 走っている場面
	FC85Scene scene;
	int pc;
	int waitKind;       // 0 なし、1 時間、2 歩き終わる、3 カメラが落ち着く、4 きっかけ、5 fc85 が動き出す
	int seatBoot;       // 手順 seats で足した席が動き出す時刻（起動に約 2.6 秒。その間の MIDI は聞き逃す）
	int waitUntil;
	int cueCount, cueSeen;
	int sceneStart;
	String status;      // 画面の隅に出す（fc85_cueinfo）
	String subtitle;
	int subtitleUntil;

	// ---- 読む

	static String Clean(String s)
	{
		s.Replace("\r", "");
		s.Replace("\t", " ");
		int c = s.IndexOf("#");
		if (c >= 0) s = s.Left(c);
		s.StripLeftRight();
		return s;
	}

	static double Num(String s)
	{
		return s.ToDouble();
	}

	// 流れの時刻：分:秒（秒に小数も）か秒。読めなければ -1
	static double FlowTime(String s)
	{
		if (s.Length() == 0) return -1;
		int c = s.IndexOf(":");
		if (c < 0) return s.ToDouble();
		return s.Left(c).ToInt() * 60 + s.Mid(c + 1).ToDouble();
	}

	static String FlowClock(double sec)
	{
		int s = int(max(sec, 0));
		return String.Format("%d:%02d", s / 60, s % 60);
	}

	// 語の列の from 番目から後ろを空白でつなぐ
	static String Join(out Array<String> toks, int from)
	{
		String r = "";
		for (int i = from; i < toks.Size(); i++) r = r .. (i > from ? " " : "") .. toks[i];
		return r;
	}

	// MIDI の byte（10 進か 0x の 16 進。範囲の外は -1）
	static int MidiByte(String s)
	{
		int v = s.Left(2).MakeLower() == "0x" ? s.Mid(2).ToInt(16) : s.ToInt(10);
		return v >= 0 && v <= 255 ? v : -1;
	}

	// key=value の値（なければ def）
	static double Opt(out Array<String> toks, String key, double def)
	{
		String k = key .. "=";
		for (int i = 0; i < toks.Size(); i++)
			if (toks[i].Left(k.Length()) == k) return toks[i].Mid(k.Length()).ToDouble();
		return def;
	}

	static String OptS(out Array<String> toks, String key, String def)
	{
		String k = key .. "=";
		for (int i = 0; i < toks.Size(); i++)
			if (toks[i].Left(k.Length()) == k) return toks[i].Mid(k.Length());
		return def;
	}

	void Error(int line, String msg)
	{
		errors++;
		Console.Printf(TEXTCOLOR_RED .. "fc85 台本 %d 行：%s", line, msg);
	}

	void Parse(String text)
	{
		shots.Clear();
		paths.Clear();
		scenes.Clear();
		flows.Clear();
		switchDefs.Clear();
		groupNames.Clear();
		groupTags.Clear();
		onloadMaps.Clear();
		onloadScenes.Clear();
		ctlStatus.Clear();
		ctlNum.Clear();
		ctlAction.Clear();
		glitchCmds.Clear();
		bendPats.Clear();
		oscMaps.Clear();
		wires.Clear();
		dials.Clear();
		faces.Clear();
		vjFace.Clear();
		vjStatus.Clear();
		vjTurn = 1;
		vjNum.Clear();
		vjAction.Clear();
		banks.Clear();
		vjLight = "";
		ledDevLines.Clear();
		ledLines.Clear();
		ledNameLines.Clear();
		ledLineNo.Clear();
		parseGen++;
		fixWindowMs = 150;
		barTicks = 96;
		errors = 0;

		Array<String> lines;
		text.Split(lines, "\n");
		FC85Shot shot = null;
		FC85Path path = null;
		FC85Scene sc = null;
		FC85Flow fl = null;
		FC85BendPat bp = null;
		for (int ln = 0; ln < lines.Size(); ln++)
		{
			String raw = lines[ln];
			String s = Clean(raw);
			if (s.Length() == 0) continue;
			Array<String> t;
			s.Split(t, " ", TOK_SKIPEMPTY);
			String v = t[0].MakeLower();
			int no = ln + 1;
			// 行の頭の duo・trio：2 台だけの形・演者の fc85 のある形（CVAR fc85_duo。DR-042）のときだけ読む行。
			// board：FPGA の板の 2 台で動いているとき（CVAR fc85_board。OI-027）だけ読む行
			if ((v == "duo" || v == "trio" || v == "board") && t.Size() > 1)
			{
				if (v == "board" ? !OnBoard() : (v == "duo") != Duo()) continue;
				s = Clean(s.Mid(v.Length()));
				t.Clear();
				s.Split(t, " ", TOK_SKIPEMPTY);
				v = t[0].MakeLower();
			}

			if (v == "end")
			{
				if (shot) shot.Finish();
				shot = null;
				path = null;
				sc = null;
				fl = null;
				bp = null;
				continue;
			}
			if (bp)
			{
				// 拍 命令… ／ ramp 拍0 拍1 刻み 命令の頭… 値0 値1（両方が正なら比で、ほかは差で刻む）／
				// sine 拍0 拍1 刻み 命令の頭… 中 幅 回数（拍0 から拍1 の間に、正弦で 回数 だけ揺らす）
				if ((v == "ramp" || v == "sine") && t.Size() >= (v == "ramp" ? 7 : 8))
				{
					double b0 = Num(t[1]), b1 = Num(t[2]);
					int n = max(2, t[3].ToInt());
					int tail = v == "ramp" ? 2 : 3;
					String head = "";
					for (int i = 4; i < t.Size() - tail; i++) head = head .. (i > 4 ? " " : "") .. t[i];
					int z = t.Size() - tail;
					for (int k = 0; k < n; k++)
					{
						double f = double(k) / (n - 1), val;
						if (v == "ramp")
						{
							double a = Num(t[z]), b = Num(t[z + 1]);
							val = (a > 0 && b > 0) ? a * (b / a) ** f : a + (b - a) * f;
						}
						else val = Num(t[z]) + Num(t[z + 1]) * sin(360. * Num(t[z + 2]) * f);
						bp.Add(b0 + (b1 - b0) * f, head .. " " .. FC85BendPat.Val(val));
					}
				}
				else if (t.Size() >= 2 && (t[0].ByteAt(0) == 46 || (t[0].ByteAt(0) >= 48 && t[0].ByteAt(0) <= 57)))
					bp.Add(Num(t[0]), Join(t, 1));
				else Error(no, "bendpat の中は 拍 命令…、ramp …、sine …：" .. s);
				continue;
			}
			if (fl && (v == "quant" || v == "chapter" || v == "bar" || v == "every"))
			{
				if (fl.at.Size()) { Error(no, "at（時刻）の流れに章は混ぜない：" .. s); continue; }
				if (v == "quant")
				{
					fl.quant = t.Size() > 1 ? max(1, t[1].ToInt()) : 8;
					continue;
				}
				if (v == "chapter")
				{
					// chapter 名前 目安の小節 [auto] [題…]
					if (t.Size() < 3 || Num(t[2]) <= 0) { Error(no, "chapter 名前 目安の小節 [auto] [題]：" .. s); continue; }
					let c = new("FC85Chapter");
					c.name = t[1];
					c.bars = Num(t[2]);
					int k = 3;
					if (t.Size() > 3 && t[3] ~== "auto")
					{
						c.autoNext = true;
						k = 4;
					}
					c.title = Join(t, k);
					if (t.Size() > k + 1 && t[t.Size() - 1] ~== "auto") Error(no, "auto は題の前に：" .. s);
					fl.chapters.Push(c);
					continue;
				}
				if (fl.chapters.Size() == 0) { Error(no, "bar・every は chapter の後に：" .. s); continue; }
				let c = fl.chapters[fl.chapters.Size() - 1];
				// bar 小節 手順… ／ every 間 [from=小節] [until=小節] 手順…
				int k = 2;
				double at = 0, ev = 0, un = -1;
				if (v == "bar") at = t.Size() > 2 ? Num(t[1]) : -1;
				else
				{
					ev = t.Size() > 2 ? Num(t[1]) : 0;
					at = ev;
					while (k < t.Size() && (t[k].Left(5) ~== "from=" || t[k].Left(6) ~== "until="))
					{
						if (t[k].Left(5) ~== "from=") at = t[k].Mid(5).ToDouble();
						else un = t[k].Mid(6).ToDouble();
						k++;
					}
					if (ev <= 0) at = -1;
				}
				if (at < 0 || k >= t.Size()) { Error(no, "bar 小節 手順… か every 間 [from=小節] [until=小節] 手順…：" .. s); continue; }
				String sv = t[k].MakeLower();
				if (sv == "wait") { Error(no, "章の中で wait は使えない（小節で書く）：" .. s); continue; }
				c.at.Push(at);
				c.every.Push(ev);
				c.untilBar.Push(un);
				c.lines.Push(Join(t, k));
				c.pre.Push(PreVerb(sv));
				c.lineNo.Push(no);
				continue;
			}
			if (fl)
			{
				if (fl.chapters.Size()) { Error(no, "章の流れの中は quant・chapter・bar・every：" .. s); continue; }
				// at 時刻 手順…（時刻は 分:秒 か 秒。上から順に）
				double sec = t.Size() > 2 ? FlowTime(t[1]) : -1;
				if (v != "at" || sec < 0) { Error(no, "flow の中は at 分:秒 手順…：" .. s); continue; }
				String step = Join(t, 2);
				String sv = t[2].MakeLower();
				if (sv == "wait") { Error(no, "flow の中で wait は使えない（時刻で書く）：" .. s); continue; }
				if (fl.at.Size() && sec < fl.at[fl.at.Size() - 1]) { Error(no, "flow の時刻が前に戻っている：" .. s); continue; }
				fl.at.Push(sec);
				fl.lines.Push(step);
				fl.lineNo.Push(no);
				continue;
			}
			if (shot)
			{
				if (v == "key")
				{
					if (t.Size() < 4) { Error(no, "key x y z [角度 仰角] [fov= t= roll=]"); continue; }
					let k = new("FC85Key");
					k.pos = (Num(t[1]), Num(t[2]), Num(t[3]));
					k.angle = t.Size() > 4 && t[4].IndexOf("=") < 0 ? Num(t[4]) : 0;
					k.pitch = t.Size() > 5 && t[5].IndexOf("=") < 0 ? Num(t[5]) : 0;
					k.fov = Opt(t, "fov", shot.keys.Size() ? shot.keys[shot.keys.Size() - 1].fov : shot.fov);
					k.roll = Opt(t, "roll", 0);
					k.dt = shot.keys.Size() ? Opt(t, "t", 2) : 0;
					shot.keys.Push(k);
				}
				else if (v == "look")
				{
					if (t.Size() >= 2 && t[1].MakeLower() == "person")
					{
						shot.look = FC85Shot.LOOK_PERSON;
						if (t.Size() >= 3) shot.lookZ = Num(t[2]);
					}
					else if (t.Size() >= 4)
					{
						shot.look = FC85Shot.LOOK_POINT;
						shot.lookAt = (Num(t[1]), Num(t[2]), Num(t[3]));
					}
					else Error(no, "look x y z か look person [高さ]");
				}
				else if (v == "orbit")
				{
					if (t.Size() < 7) { Error(no, "orbit 中心x 中心y 中心z 半径 高さ 度/秒 [start=度]"); continue; }
					shot.kind = FC85Shot.KIND_ORBIT;
					shot.center = (Num(t[1]), Num(t[2]), Num(t[3]));
					shot.radius = Num(t[4]);
					shot.height = Num(t[5]);
					shot.speed = Num(t[6]);
					shot.start = Opt(t, "start", 0);
				}
				else if (v == "follow")
				{
					shot.kind = FC85Shot.KIND_FOLLOW;
					if (t.Size() > 1) shot.back = Num(t[1]);
					if (t.Size() > 2) shot.up = Num(t[2]);
					if (t.Size() > 3 && t[3].IndexOf("=") < 0) shot.side = Num(t[3]);
					shot.lag = Opt(t, "lag", shot.lag);
				}
				else if (v == "ease")
				{
					String e = t.Size() > 1 ? t[1].MakeLower() : "smooth";
					shot.ease = e == "linear" ? FC85Shot.EASE_LINEAR : e == "in" ? FC85Shot.EASE_IN : e == "out" ? FC85Shot.EASE_OUT : FC85Shot.EASE_SMOOTH;
				}
				else if (v == "loop") shot.loop = true;
				else if (v == "sweep") shot.sweep = true;
				else if (v == "arc" && t.Size() > 2)
				{
					shot.arcAmp = Num(t[1]);
					shot.arcSec = Num(t[2]);
				}
				else if (v == "layer")
				{
					shot.kind = FC85Shot.KIND_LAYER;
					shot.layer = t.Size() > 1 ? Join(t, 1) : "auto";
				}
				else if (v == "free") shot.freeMove = true;
				else if (v == "keeppitch") shot.keepPitch = true;
				else if (v == "sway" && t.Size() > 1) shot.sway = Num(t[1]);
				else if (v == "fov" && t.Size() > 1) shot.fov = Num(t[1]);
				else if (v == "roll" && t.Size() > 1) shot.roll = Num(t[1]);
				else Error(no, "shot の中で読めない：" .. s);
				continue;
			}
			if (path)
			{
				if (v == "pt" && t.Size() >= 3)
				{
					path.x.Push(Num(t[1]));
					path.y.Push(Num(t[2]));
				}
				else if (v == "speed" && t.Size() > 1) path.speed = Num(t[1]);
				else Error(no, "path の中で読めない：" .. s);
				continue;
			}
			if (sc)
			{
				let st = new("FC85Step");
				st.verb = v;
				for (int i = 1; i < t.Size(); i++) st.args.Push(t[i]);
				st.rest = s.Length() > t[0].Length() ? s.Mid(t[0].Length() + 1) : "";
				st.rest.StripLeftRight();
				st.line = no;
				sc.steps.Push(st);
				continue;
			}

			// 外側
			if (v == "shot" && t.Size() > 1)
			{
				shot = FC85Shot.Make(t[1], FC85Shot.KIND_KEYS);
				shots.Push(shot);
			}
			else if (v == "path" && t.Size() > 1)
			{
				path = new("FC85Path");
				path.name = t[1];
				path.speed = 140;
				paths.Push(path);
			}
			else if (v == "scene" && t.Size() > 1)
			{
				sc = new("FC85Scene");
				sc.name = t[1];
				sc.title = t.Size() > 2 ? s.Mid(s.IndexOf(t[1]) + t[1].Length() + 1) : "";
				scenes.Push(sc);
			}
			else if (v == "flow" && t.Size() > 1)
			{
				fl = new("FC85Flow");
				fl.name = t[1];
				fl.title = t.Size() > 2 ? Join(t, 2) : "";
				fl.quant = 8;
				flows.Push(fl);
			}
			else if (v == "bank" && t.Size() > 2)
			{
				// bank 名前 ショット…（VJ の卓のボタン 1〜8 の枠。章の bank で選ぶ）
				let b = new("FC85Bank");
				b.name = t[1];
				for (int i = 2; i < t.Size(); i++) b.shots.Push(t[i]);
				if (b.shots.Size() > 8) Error(no, "bank のショットは 8 つまで：" .. s);
				banks.Push(b);
			}
			else if (v == "leddev" && t.Size() > 3) ledDevLines.Push(Join(t, 1));   // 卓の LED（fc85_led.zs）
			else if (v == "led" && t.Size() > 5)
			{
				ledLines.Push(Join(t, 1));
				ledLineNo.Push(no);
			}
			else if (v == "ledname" && t.Size() > 3) ledNameLines.Push(Join(t, 1));
			else if (v == "vjchan" && t.Size() > 1) FC85.VjChannel(t[1].ToInt());
			else if (v == "vjlight" && t.Size() > 1) vjLight = Join(t, 1);
			else if (v == "cambeat" && t.Size() > 1) camBeat = clamp(Num(t[1]), 0., 1.);
			else if (v == "vjturn" && t.Size() > 1) vjTurn = max(t[1].ToDouble(), 1.);
			else if (v == "face" && t.Size() > 1) { for (int i = 1; i < t.Size(); i++) faces.Push(t[i]); }
			else if (v == "wire" && t.Size() > 3) ParseWire(t, no, s);
			else if (v == "dial" && t.Size() > 3) ParseDial(t, no, s);
			else if (v == "vj" && t.Size() > 3)
			{
				// vj note|cc|btn 番号 動作…（fc85_vj.zs の FC85Vj.Input）。btn は CC で送るボタン（離しても便りがない、
				// または押すたびに 127 と 0 が替わる卓。来た便りをどれも押したとする。0x100 を立てて覚える）
				String kind = t[1].MakeLower();
				if (kind != "note" && kind != "cc" && kind != "btn") Error(no, "vj の種類は note か cc か btn：" .. s);
				else
				{
					bool fc = t[3].Left(1) == "@" && t.Size() > 4;   // vj btn 番号 @面 動作…
					vjStatus.Push(kind == "note" ? 0x90 : kind == "btn" ? 0x1B0 : 0xB0);
					vjNum.Push(t[2].ToInt());
					vjFace.Push(fc ? t[3].Mid(1) : "");
					vjAction.Push(Join(t, fc ? 4 : 3));
				}
			}
			else if (v == "bendpat" && t.Size() > 2)
			{
				bp = new("FC85BendPat");
				bp.name = t[1];
				bp.len = max(Num(t[2]), 0.25);
				bp.bar = t.Size() > 3 && t[3] ~== "bar";
				bendPats.Push(bp);
			}
			else if (v == "group" && t.Size() > 2)
			{
				groupNames.Push(t[1]);
				groupTags.Push(t[2]);
			}
			else if (v == "onload" && t.Size() > 2)
			{
				onloadMaps.Push(t[1].MakeLower());
				onloadScenes.Push(t[2]);
			}
			else if (v == "ctlchan" && t.Size() > 1)
			{
				ctlChan = t[1].ToInt();
				FC85.ControlChannel(ctlChan);
			}
			else if (v == "ctl" && t.Size() > 3)
			{
				// ctl note|cc|knob 番号 動作…。knob はつまみとフェーダー：値が来るたびに動作を行い、動作の中の $v を値
				// （0〜127）、$u を 0〜1 に置き換える（fc85_versus.zs の FC85Play.Tick。0x100 を立てて覚える）
				String kind = t[1].MakeLower();
				if (kind != "note" && kind != "cc" && kind != "knob") Error(no, "ctl の種類は note か cc か knob：" .. s);
				else
				{
					ctlStatus.Push(kind == "note" ? 0x90 : kind == "knob" ? 0x1B0 : 0xB0);
					ctlNum.Push(t[2].ToInt());
					ctlAction.Push(Join(t, 3));
				}
			}
			else if (v == "glitch" && t.Size() > 2)
			{
				// glitch 段 命令 | 命令 …（段は 1 から順に）
				int lv = t[1].ToInt();
				if (lv < 1 || lv > 16) Error(no, "崩れの段は 1〜16：" .. s);
				else
				{
					while (glitchCmds.Size() < lv) glitchCmds.Push("");
					glitchCmds[lv - 1] = Join(t, 2);
				}
			}
			else if ((v == "oscmap" || v == "compmap") && t.Size() > 4)
		{
			// oscmap /宛名 特徴 [番号|型] 下 上（fc85_viz.zs の FC85OscOut。番号は band の帯、型は pat のベンドの型）
			// compmap 名前 特徴 [番号] 下 上（画面の後処理の値。名前は noise jitter tear roll hum chroma color cable buzz。FC85Comp）
			let m = new("FC85OscMap");
			m.kind = v == "compmap" ? 1 : 0;
			m.addr = t[1];
			m.feature = t[2].MakeLower();
			int at = 3;
			if (m.feature == "band")
			{
				m.index = t[3].ToInt();
				at = 4;
			}
			else if (m.feature == "pat")
			{
				m.arg = t[3];
				at = 4;
				if (FindBendPat(m.arg) < 0) Error(no, "ベンドの型がない（bendpat を先に書く）：" .. m.arg);
			}
			if (t.Size() < at + 2 || (m.kind == 0 && m.addr.Left(1) != "/")) Error(no, v .. " 宛名 特徴 [番号] 下 上：" .. s);
			else
			{
				m.lo = Num(t[at]);
				m.hi = Num(t[at + 1]);
				oscMaps.Push(m);
			}
		}
		else if (v == "fixwindow" && t.Size() > 1) fixWindowMs = t[1].ToDouble();
			else if (v == "meter" && t.Size() > 1) barTicks = t[1].ToDouble() * 24;
			else if (v == "switch" && t.Size() > 1)
			{
				// switch 番号 名前 | 命令 | 命令 ...
				Array<String> parts;
				s.Split(parts, "|");
				Array<String> head;
				parts[0].Split(head, " ", TOK_SKIPEMPTY);
				let sw = new("FC85Switch");
				sw.n = head[1].ToInt();
				sw.label = head.Size() > 2 ? head[2] : "";
				for (int i = 1; i < parts.Size(); i++)
				{
					String c = parts[i];
					c.StripLeftRight();
					if (c.Length()) sw.cmds.Push(c);
				}
				switchDefs.Push(sw);
			}
			else Error(no, "読めない：" .. s);
		}
		if (shot || path || sc || fl || bp) Error(lines.Size(), "end がない");
		// 崩れの段の pat が、ある型を指しているか
		for (int i = 0; i < glitchCmds.Size(); i++)
		{
			Array<String> cs;
			glitchCmds[i].Split(cs, "|");
			for (int k = 0; k < cs.Size(); k++)
			{
				Array<String> w;
				cs[k].Split(w, " ", TOK_SKIPEMPTY);
				if (w.Size() > 1 && w[0] ~== "pat" && FindBendPat(w[1]) < 0) Error(0, "崩れの段 " .. (i + 1) .. " のベンドの型がない：" .. w[1]);
			}
		}
		// 人の目は台本に書かなくても使える
		if (!FindShot("person")) shots.Push(FC85Shot.Make("person", FC85Shot.KIND_PERSON));
		// カメラの組のショットがあるか
		for (int i = 0; i < banks.Size(); i++)
			for (int k = 0; k < banks[i].shots.Size(); k++)
				if (!FindShot(banks[i].shots[k])) Error(0, "bank " .. banks[i].name .. " のショットがない：" .. banks[i].shots[k]);
		int nchap = 0;
		for (int i = 0; i < flows.Size(); i++) nchap += flows[i].chapters.Size();
		Console.Printf("fc85: 台本を読んだ（ショット %d、道 %d、場面 %d、流れ %d（章 %d）、スイッチ %d、ベンドの型 %d、OSC %d、カメラの組 %d、"
			.. "VJ の割り当て %d、線 %d、つまみの線 %d、誤り %d）", shots.Size(), paths.Size(), scenes.Size(), flows.Size(), nchap, switchDefs.Size(),
			bendPats.Size(), oscMaps.Size(), banks.Size(), vjAction.Size(), wires.Size(), dials.Size(), errors);
	}

	FC85Shot FindShot(String name)
	{
		for (int i = 0; i < shots.Size(); i++) if (shots[i].name == name) return shots[i];
		return null;
	}

	FC85Path FindPath(String name)
	{
		for (int i = 0; i < paths.Size(); i++) if (paths[i].name == name) return paths[i];
		return null;
	}

	int FindScene(String name)
	{
		for (int i = 0; i < scenes.Size(); i++) if (scenes[i].name == name) return i;
		return -1;
	}

	// 「hall」や「1,11,12」を区画のタグの列に
	void Tags(String s, out Array<int> tags)
	{
		tags.Clear();
		for (int i = 0; i < groupNames.Size(); i++)
		{
			if (groupNames[i] == s)
			{
				s = groupTags[i];
				break;
			}
		}
		Array<String> p;
		s.Split(p, ",", TOK_SKIPEMPTY);
		for (int i = 0; i < p.Size(); i++) tags.Push(p[i].ToInt());
	}

	// ---- 進める

	void Start(String name, FC85Handler h)
	{
		int i = FindScene(name);
		if (i < 0)
		{
			Console.Printf(TEXTCOLOR_RED .. "fc85: 場面 %s がない", name);
			return;
		}
		StartAt(i, h);
	}

	void StartAt(int i, FC85Handler h, bool run = true)
	{
		scene = scenes[i];
		pc = 0;
		waitKind = 0;
		cueSeen = cueCount;
		sceneStart = level.maptime;
		Console.Printf("fc85: 場面 %s %s", scene.name, scene.title);
		if (run) Run(h);
	}

	void Halt()
	{
		scene = null;
		waitKind = 0;
	}

	// ---- 流れ

	FC85Flow FindFlow(String name)
	{
		for (int i = 0; i < flows.Size(); i++)
			if (flows[i].name ~== name) return flows[i];
		return null;
	}

	// 卓の fc85flow・台本の flow：名前と、時刻（分:秒）か、章のある流れなら章（名前か 1 からの番号）
	void FlowStartArg(String name, String at, FC85Handler h)
	{
		let f = FindFlow(name);
		if (f && f.chapters.Size())
		{
			int k = at.Length() ? FindChapter(f, at) : 0;
			if (k < 0)
			{
				Console.Printf(TEXTCOLOR_RED .. "fc85: 流れ %s に章 %s がない", name, at);
				return;
			}
			ChapFlowStart(f, k, h);
			return;
		}
		FlowStart(name, at.Length() ? max(FlowTime(at), 0) : 0, h);
	}

	static int FindChapter(FC85Flow f, String w)
	{
		for (int i = 0; i < f.chapters.Size(); i++)
			if (f.chapters[i].name ~== w) return i;
		int n = w.ToInt();
		if (n >= 1 && n <= f.chapters.Size() && String.Format("%d", n) == w) return n - 1;
		return -1;
	}

	// 流れを from 秒から始める。途中から始めるとき（頭出し）は、その時刻より前の最後の場面をやり直して状態をそろえ、
	// その時刻からの手順を続ける（場面の間の手順は飛ばす。章の頭の場面で台数・展開・テンポを決めておく）
	void FlowStart(String name, double from, FC85Handler h)
	{
		let f = FindFlow(name);
		if (!f)
		{
			Console.Printf(TEXTCOLOR_RED .. "fc85: 流れ %s がない", name);
			return;
		}
		if (f.chapters.Size())
		{
			ChapFlowStart(f, 0, h);
			return;
		}
		h.vj.Reset(h);
		chap = -1;
		armTo = -1;
		flow = f;
		flowT0 = level.maptime - int(from * TICRATE + 0.5);
		flowPc = 0;
		while (flowPc < f.at.Size() && f.at[flowPc] < from) flowPc++;
		Console.Printf("fc85: 流れ %s を %s から", f.name, FlowClock(from));
		// ちょうどその時刻に場面があれば（章の頭への頭出し）、前の場面はやり直さない
		bool sceneNow = false;
		for (int i = flowPc; i < f.at.Size() && f.at[i] <= from; i++)
		{
			Array<String> t;
			f.lines[i].Split(t, " ", TOK_SKIPEMPTY);
			if (t.Size() > 1 && t[0] ~== "scene") sceneNow = true;
		}
		if (from > 0 && !sceneNow)
		{
			for (int i = flowPc - 1; i >= 0; i--)
			{
				Array<String> t;
				f.lines[i].Split(t, " ", TOK_SKIPEMPTY);
				if (t.Size() > 1 && t[0] ~== "scene")
				{
					Console.Printf("fc85: 頭出し：%s の場面 %s をやり直す", FlowClock(f.at[i]), t[1]);
					Start(t[1], h);
					// 画の型は章の中でも替わるので、その場面からその時刻までの view を順に送り直す
					for (int j = i + 1; j < flowPc; j++)
					{
						Array<String> u;
						f.lines[j].Split(u, " ", TOK_SKIPEMPTY);
						// 演者の fc85 の曲と出入り、速さ、伴奏（seq・seat・clock・light・midi）も同じく送り直す
						// 音の球と OSC と画面の後処理（viz・osc・comp）も
						if (u.Size() > 1 && (u[0] ~== "view" || u[0] ~== "seq" || u[0] ~== "seat" || u[0] ~== "clock"
							|| u[0] ~== "light" || u[0] ~== "midi" || u[0] ~== "viz" || u[0] ~== "osc" || u[0] ~== "comp"))
							DoStep(f.lines[j], h);
					}
					break;
				}
			}
		}
		RunFlow(h);
	}

	void FlowStop()
	{
		if (flow) Console.Printf("fc85: 流れ %s を止めた", flow.name);
		flow = null;
		chap = -1;
		armTo = -1;
	}

	// ---- 章の流れ（DR-023）

	// 音と fc85 への手順：仮想機の時刻で 1 拍前に置く（曲の cut・画の型・崩れの型は、受けた次の拍か小節の頭で替わる）
	static bool PreVerb(String v)
	{
		static const String pre[] = { "seq", "midi", "seat", "seats", "pat", "glitch", "fix", "restore", "ring", "view", "cart",
			"act", "bend", "audioin", "power", "choose", "lane", "snn", "handover", "prog" };
		for (int i = 0; i < pre.Size(); i++) if (v == pre[i]) return true;
		return false;
	}

	// 決闘（場面 duel）の途中から別の章へ頭出しすると、2 台が決闘のプログラムのままになる。対戦のプログラムと曲の流し先
	// （席 4）に戻す。場面 duel・duelback を持つ章は自分で切り替えるので、戻さない
	// （CC 90 は、2 台目にも CC 118 が届くように、決闘のプログラムに線を次へ流させる分）
	bool away;          // 手順 prog で決闘のプログラムへ移った

	bool GoHome(FC85Chapter c, FC85Handler h)
	{
		if (!away) return false;
		for (int i = 0; i < c.lines.Size(); i++) if (c.lines[i].Left(10) ~== "scene duel") return false;
		Console.Printf("fc85: 決闘のプログラムから戻す（章の頭を 1 小節遅らせる）");
		String steps = "handover home & seat 0 gain 1 1 & seat 1 gain 1 1 & seq stop now & seq seat 4 & midi 0xBF 90 127 & prog main & ring on 5-8";
		if (Duo()) steps = steps .. " & seat 4 replay 900";
		DoSteps(steps, h);
		return true;
	}

	void ChapFlowStart(FC85Flow f, int k, FC85Handler h)
	{
		h.vj.Reset(h);
		bool home = GoHome(f.chapters[k], h);
		flow = f;
		flowPc = 0;
		flowT0 = level.maptime;
		chap = -1;
		armTo = -1;
		armAuto = false;
		chapAcc = 0;
		chapLead = 0;
		chapTic = level.maptime;
		double hh = FC85.ClockHeard(), bpm = FC85.ClockBpm();
		chapLastBpm = bpm > 0 ? bpm : 120;
		chapHeard = hh >= 0 && bpm > 0;
		chapLastHeard = hh;
		// 章の頭は、1 拍の余裕をとって次の小節の頭（クロックがなければ今）
		double head = 0;
		if (chapHeard)
		{
			chapLead = max(FC85.ClockNow() - hh, 0.);
			head = ceil((hh + chapLead + BEAT) / barTicks) * barTicks - hh;
		}
		if (home) head += barTicks;
		chooseSeed = 20261227;
		choKey.Clear();
		choUsed.Clear();
		choLast.Clear();
		Console.Printf("fc85: 流れ %s を章 %s から（次へは卓の next、%d 小節の頭で移る）", f.name, f.chapters[k].name, f.quant);
		ChapStart(k, head, h);
	}

	// 聞こえている所の F8 を積む（1 tic に 1 回）。クロックが頭から始め直したら（FA。止めてから始めたときも）、章の小節の
	// 数えを近い小節の頭にそろえる（カートリッジも FA から小節を数え直す）
	void ChapClock()
	{
		if (chapTic == level.maptime) return;
		chapTic = level.maptime;
		double hh = FC85.ClockHeard(), bpm = FC85.ClockBpm();
		double d;
		if (hh >= 0 && bpm > 0)
		{
			if (!chapHeard || hh < chapLastHeard - 1)
			{
				double rel = chapAcc - chapHead;
				double frac = rel - floor(rel / barTicks) * barTicks;
				chapHead += frac < barTicks / 2 ? frac : frac - barTicks;
				d = max(hh, 0.);
			}
			else d = hh - chapLastHeard;
			chapHeard = true;
			chapLastHeard = hh;
			chapLastBpm = bpm;
			chapLead = max(FC85.ClockNow() - hh, 0.);
		}
		else
		{
			d = chapLastBpm * 24 / (60. * TICRATE);
			chapHeard = false;
			chapLead = 0;
		}
		chapAcc += clamp(d, 0., barTicks);
	}

	void ChapStart(int k, double head, FC85Handler h)
	{
		let c = flow.chapters[k];
		chap = k;
		chapHead = head;
		armTo = -1;
		armAuto = false;
		chapOscBar = -1;
		chapDone.Clear();
		chapNext.Clear();
		for (int i = 0; i < c.lines.Size(); i++)
		{
			chapDone.Push(false);
			chapNext.Push(c.at[i]);
		}
		bool autoAll = CVar.FindCVar("fc85_chap_auto") && CVar.FindCVar("fc85_chap_auto").GetBool();
		if ((c.autoNext || autoAll) && k + 1 < flow.chapters.Size())
		{
			armTo = k + 1;
			armBar = c.bars;
			armAuto = true;
		}
		// 頭の F8（聞こえている所の番号。小節の頭なら barTicks で割り切れる）
		double hh = FC85.ClockHeard();
		String at = chapHeard && hh >= 0 ? String.Format("、頭の F8 %.0f（%.2f 小節）", hh + head - chapAcc, (hh + head - chapAcc) / barTicks) : "";
		Console.Printf("fc85: 章 %d/%d %s %s（目安 %d 小節%s、全体 %s%s）", k + 1, flow.chapters.Size(), c.name, c.title, int(c.bars),
			c.autoNext || autoAll ? "、自動で次へ" : "", FlowClock(FlowNow()), at);
		RunChapter(h);
	}

	void RunChapter(FC85Handler h)
	{
		let f = flow;
		ChapClock();
		if (chap < 0 || chap >= f.chapters.Size()) return;
		let c = f.chapters[chap];
		double bt = barTicks;
		double heard = chapAcc - chapHead, now = heard + chapLead;
		// 次の章へ：音と fc85 への手順を仮想機の時刻で 1 拍前に置くので、そこで移る
		if (armTo >= 0 && now >= armBar * bt - BEAT)
		{
			ChapStart(armTo, chapHead + armBar * bt, h);
			return;
		}
		int ci = chap;
		fromFlow = true;
		for (int k = 0; k < c.lines.Size(); k++)
		{
			double pos = c.pre[k] ? now + BEAT : heard;
			if (c.every[k] <= 0)
			{
				if (chapDone[k] || pos < c.at[k] * bt) continue;
				chapDone[k] = true;
				ChapLine(c.lines[k], h);
			}
			else
			{
				for (int guard = 0; guard < 4; guard++)
				{
					double nb = chapNext[k];
					if ((c.untilBar[k] >= 0 && nb >= c.untilBar[k]) || pos < nb * bt) break;
					chapNext[k] = nb + c.every[k];
					ChapLine(c.lines[k], h);
					if (flow != f || chap != ci) break;
				}
			}
			if (flow != f || chap != ci) break;
		}
		fromFlow = false;
		if (flow != f || chap != ci) return;
		ChapStatus(c, heard / bt);
	}

	void ChapLine(String line, FC85Handler h)
	{
		Array<String> t;
		line.Split(t, " ", TOK_SKIPEMPTY);
		// 場面はすぐ始める（DoStep は走っている場面の待ちを戻すので通さない）
		if (t.Size() > 1 && t[0] ~== "scene") Start(t[1], h);
		else DoStep(line, h);
	}

	// 卓に出す行（fc85_cueinfo）と、小節ごとに OSC で外へ（fc85_osc_out。演者の手もとの表示など）
	void ChapStatus(FC85Chapter c, double bar)
	{
		chapBarNow = bar;
		WarmRoom(bar);
		int n = flow.chapters.Size();
		String s = String.Format("章 %d/%d %s %s  %d/%d 小節  全体 %s", chap + 1, n, c.name, c.title, int(floor(bar)) + 1, int(c.bars),
			FlowClock(FlowNow()));
		if (armTo >= 0)
			s = s .. String.Format("  → %s まで %.1f 小節%s", flow.chapters[armTo].name, armBar - bar, armAuto ? "（自動）" : "");
		else if (chap + 1 >= n) s = s .. "  最後の章";
		else if (bar >= c.bars) s = s .. TEXTCOLOR_RED .. String.Format("  目安を %d 小節越えた（next で次の章へ）", int(bar - c.bars) + 1);
		flowStatus = s;
		int b = int(floor(bar));
		if (b != chapOscBar || armTo != chapOscArm)
		{
			chapOscBar = b;
			chapOscArm = armTo;
			FC85.OscOut("/fc85/chapter", chap + 1);
			FC85.OscOut("/fc85/bar", b + 1);
			FC85.OscOut("/fc85/left", c.bars - bar);
			FC85.OscOut("/fc85/armed", armTo >= 0 ? armBar - bar : -1);
		}
	}

	// 次の章（to が負なら次）を、次の quant 小節の頭（1 拍前までに決まる所）に決める。音の担当の卓の next
	void Next(FC85Handler h, int to = -1)
	{
		if (!flow || flow.chapters.Size() == 0 || chap < 0)
		{
			Console.Printf(TEXTCOLOR_RED .. "fc85: 章の流れが動いていない（next）");
			return;
		}
		int n = flow.chapters.Size();
		if (to < 0) to = chap + 1;
		if (to >= n)
		{
			Console.Printf("fc85: 最後の章（next）");
			return;
		}
		ChapClock();
		double bt = barTicks, q = max(flow.quant, 1) * bt;
		double now = chapAcc + chapLead - chapHead;
		double ab = (floor((now + BEAT) / q) + 1) * q / bt;
		if (armTo == to && armBar <= ab)
		{
			Console.Printf("fc85: 次の章 %s はもう決まっている（%d 小節目から）", flow.chapters[to].name, int(armBar));
			return;
		}
		armTo = to;
		armBar = ab;
		armAuto = false;
		Console.Printf("fc85: 次の章 %s は %d 小節目から（あと %.1f 小節）", flow.chapters[to].name, int(ab),
			ab - (chapAcc - chapHead) / bt);
	}

	// 次の章の取り消し（手順 next cancel。自動で次へ移る章の予約は残す）
	void NextCancel()
	{
		if (armTo < 0 || armAuto) return;
		Console.Printf("fc85: 次の章 %s を取り消した", flow ? flow.chapters[armTo].name : "");
		armTo = -1;
	}

	// ---- 待たせた手順（手順 atbar 手順…）：次の小節の頭で替わるように、その 1 拍前の内（仮想機の時刻）に行う。画の型は受けた
	// 次の拍の頭で替わる
	Array<String> qLine;
	Array<double> qAt;

	// ---- 上演の始めと終わり（DR-037 [P]）：開演を待つ → 起動の画面 → 章の流れ → 終わりの部屋 → 終わった → （押すと）開演を待つ
	enum EShow { SHOW_FREE, SHOW_STANDBY, SHOW_OPENING, SHOW_LIVE, SHOW_OVER };
	int showState;      // 0 は稽古（待たずに 2 台が動いている。今までの動き方）

	// 手順 show standby|open|live|over：場面から、今どこかを書く
	void ShowSet(String w)
	{
		static const String names[] = { "free", "standby", "open", "live", "over" };
		for (int i = 0; i < names.Size(); i++) if (w ~== names[i]) showState = i;
		if (showState == SHOW_STANDBY) away = false;        // 2 台ともカートリッジを差し直すので、決闘のプログラムではない
		flowStatus = showState == SHOW_STANDBY ? "開演を待っている（▶ の長押しで始まる）" : showState == SHOW_OPENING ? "起動の画面" :
			showState == SHOW_OVER ? "終わった（▶ の長押しで、開演を待つ所に戻る）" : flowStatus;
		Console.Printf("fc85: 上演：%s", names[showState]);
	}

	// 手順 go：始まりのボタン。待っていれば始め、上演中は次の章へ、終わっていれば待つ所へ戻す
	void ShowGo(FC85Handler h)
	{
		if (showState == SHOW_STANDBY) Start("opening", h);
		else if (showState == SHOW_OVER || (showState == SHOW_FREE && !flow)) Start("standby", h);   // 稽古で流れが動いていなければ、待つ所へ
		else if (showState != SHOW_OPENING) Next(h);
	}

	// 部屋へ引く章（bar 0 room show）か。その章へ移ると決まったら、3 小節前から、映している画の裏で部屋を描き始めておく
	bool roomWarm;

	static bool HasRoom(FC85Chapter c)
	{
		for (int i = 0; i < c.lines.Size(); i++) if (c.lines[i] ~== "room show") return true;
		return false;
	}

	void WarmRoom(double bar)
	{
		bool want = armTo >= 0 && armBar - bar <= 3 && HasRoom(flow.chapters[armTo]);
		if (want == roomWarm) return;
		roomWarm = want;
		if (want) FC85.Room("warm");
		else if (chap < 0 || !HasRoom(flow.chapters[chap])) FC85.Room("hide");    // 取り消した
	}

	// 手順 finish：終わりのボタン。どの章からでも、次の quant 小節の頭で最後の章（終わりの部屋）へ。取り消しは next cancel
	void Finish(FC85Handler h)
	{
		if (!flow || chap < 0 || chap + 1 >= flow.chapters.Size()) return;
		Next(h, flow.chapters.Size() - 1);
	}

	bool Queued(String line)
	{
		return qLine.Find(line) < qLine.Size();
	}

	void AtBar(String line, FC85Handler h)
	{
		double now = FC85.ClockNow();
		if (now < 0 || FC85.ClockBpm() <= 0)
		{
			DoSteps(line, h);
			return;
		}
		// 同じ頭の手順の待ちは、後のもので替える（場面を続けて押したら最後のもの）
		Array<String> w, o;
		line.Split(w, " ", TOK_SKIPEMPTY);
		for (int i = qLine.Size() - 1; i >= 0; i--)
		{
			o.Clear();
			qLine[i].Split(o, " ", TOK_SKIPEMPTY);
			if (o.Size() && w.Size() && o[0] ~== w[0]) { qLine.Delete(i); qAt.Delete(i); }
		}
		qLine.Push(line);
		qAt.Push(ceil((now + 1) / barTicks) * barTicks - BEAT + 1);
	}

	void RunQueue(FC85Handler h)
	{
		if (qLine.Size() == 0) return;
		double now = FC85.ClockNow();
		for (int i = 0; i < qLine.Size(); i++)
		{
			if (now >= 0 && now < qAt[i] && qAt[i] < now + barTicks * 2) continue;
			String l = qLine[i];
			qLine.Delete(i);
			qAt.Delete(i);
			i--;
			DoSteps(l, h);
		}
	}

	// 手順を & でつないだもの
	void DoSteps(String line, FC85Handler h)
	{
		Array<String> p;
		line.Split(p, "&");
		for (int i = 0; i < p.Size(); i++) DoStep(p[i], h);
	}

	// ---- 選ぶ（飽きが来ないように。DR-031 [P]）：choose 鍵 [idle=小節] 手順 | 手順 | …（vchoose は、画の手順を聞こえている所で）。
	// 並びから 1 つ選んで行う。同じ鍵では、みな使うまで同じものを選ばない（袋から引く）。選び方は流れの始めにそろえるので、
	// 稽古と本番で同じ順になる。idle を付けると、操る人が最後に線を触ってからその小節の間がないときは何もしない（人の手が先）
	int chooseSeed;
	Array<String> choKey;
	Array<int> choUsed, choLast;

	void Choose(FC85Step st, FC85Handler h)
	{
		String key = st.args[0];
		int k = 1;
		double idle = -1;
		if (k < st.args.Size() && st.args[k].Left(5) ~== "idle=") idle = st.args[k++].Mid(5).ToDouble();
		Array<String> p;
		Join(st.args, k).Split(p, "|");
		int n = min(p.Size(), 30);
		if (n == 0 || (idle >= 0 && h.bends.IdleBars(self) < idle)) return;
		int c = choKey.Find(key);
		if (c == choKey.Size())
		{
			choKey.Push(key);
			choUsed.Push(0);
			choLast.Push(-1);
		}
		int all = (1 << n) - 1;
		if ((choUsed[c] & all) == all) choUsed[c] = n > 1 && choLast[c] >= 0 ? 1 << choLast[c] : 0;
		int left = 0;
		for (int i = 0; i < n; i++) if (!(choUsed[c] >> i & 1)) left++;
		chooseSeed = (chooseSeed * 1103515245 + 12345) & 0x7FFFFFFF;
		int z = (chooseSeed >> 12) % max(left, 1);
		for (int i = 0; i < n; i++)
		{
			if (choUsed[c] >> i & 1) continue;
			if (z-- > 0) continue;
			choUsed[c] |= 1 << i;
			choLast[c] = i;
			Console.Printf("fc85: 選ぶ %s：%s", key, p[i]);
			DoSteps(p[i], h);
			return;
		}
	}

	// turn 鍵 next|prev 手順 | 手順 | …：押すたびに並びの次（前）を行う
	Array<String> turnKey;
	Array<int> turnAt;

	void TurnStep(FC85Step st, FC85Handler h)
	{
		Array<String> p;
		Join(st.args, 2).Split(p, "|");
		int k = turnKey.Find(st.args[0]);
		if (k == turnKey.Size())
		{
			turnKey.Push(st.args[0]);
			turnAt.Push(0);
		}
		if (st.args[1] ~== "at")          // turn 鍵 at 番号：流れが替えたので、次に押したらその番号（0 から）の次へ
		{
			turnAt[k] = max(st.args[2].ToInt(), 0);
			return;
		}
		turnAt[k] = (turnAt[k] + (st.args[1] ~== "prev" ? p.Size() - 1 : 1)) % p.Size();
		DoSteps(p[turnAt[k]], h);
	}

	double FlowNow()
	{
		return (level.maptime - flowT0) / double(TICRATE);
	}

	// ---- なめらかなつなぎ（DR-035）：テンポ、SNN のつまみ（ジャンルの混ざり）、曲の受け渡しを、時間をかけて動かす
	double glFrom, glTo, glT0, glLen;        // テンポ（glLen が 0 なら動いていない。F8 の数で）
	Array<int> moCc, moSent;                 // SNN のつまみ：CC の番号、最後に送った値
	Array<double> moFrom, moTo, moT0, moLen;
	int handTo, handAt;                      // 曲の受け渡し：移し終える tic（0 はしていない）に、行き先を handTo だけにする

	// 今の F8（聞こえている所）。クロックがなければ 120 BPM で数える
	static double GlideNow()
	{
		double c = FC85.ClockHeard();
		return c >= 0 && FC85.ClockBpm() > 0 ? c : level.maptime * 48. / TICRATE;
	}

	void ClockGlide(double bpm, double bars)
	{
		glFrom = FC85.ClockBpm();
		glTo = bpm;
		glT0 = GlideNow();
		glLen = bars * barTicks;
		if (glFrom > 0 && glLen > 0 && abs(glFrom - bpm) > 0.05) return;
		glLen = 0;
		FC85.Clock(String.Format("%g", bpm));
	}

	// snn morph CC=値,CC=値… 小節：live.py のつまみを、今の値からその小節の数をかけて
	void SnnMorph(String list, double bars, FC85Handler h)
	{
		Array<String> p, kv;
		list.Split(p, ",");
		for (int i = 0; i < p.Size(); i++)
		{
			kv.Clear();
			p[i].Split(kv, "=");
			if (kv.Size() < 2) continue;
			int cc = clamp(kv[0].ToInt(), 0, 127);
			MorphTouch(cc);
			moCc.Push(cc);
			moFrom.Push(h.led.SnnValue(cc));
			moSent.Push(-1);
			moTo.Push(clamp(Num(kv[1]), 0., 127.));
			moT0.Push(GlideNow());
			moLen.Push(max(bars * barTicks, 1.));
		}
	}

	// 手でつまみを回したら、そのつまみは手に任せる
	void MorphTouch(int cc)
	{
		for (int i = moCc.Size() - 1; i >= 0; i--) if (moCc[i] == cc) MorphDrop(i);
	}

	void MorphDrop(int i)
	{
		moCc.Delete(i);
		moSent.Delete(i);
		moFrom.Delete(i);
		moTo.Delete(i);
		moT0.Delete(i);
		moLen.Delete(i);
	}

	// handover 0|4 秒：SNN の曲を、輪の 2 台（0）か演者の fc85（4）へ、両方を鳴らしながら秒をかけて移す
	// handover home：移すのをやめて、演者の fc85 が鳴らす、どの席もふだんの大きさ
	void Handover(String to, double sec, FC85Handler h)
	{
		bool ext = SeqExternal();
		if (to ~== "home")
		{
			handAt = 0;
			if (ext) FC85.Seat("4 feed 4");
			for (int s = 0; s < 5; s++) FC85.Seat(String.Format("%d fade 1 0.5", s));
			return;
		}
		bool aux = to.ToInt() == 4;
		handTo = aux ? 4 : 0;
		handAt = 0;
		sec = max(sec, 0.1);
		if (ext)
		{
			FC85.Seat("4 feed 0,4");
			handAt = level.maptime + int(sec * TICRATE + 0.5);
		}
		else FC85.Seq(aux ? "seat 4" : "seat 0");   // 曲の表は 1 つの席にだけ流せる
		for (int s = 0; s < 4; s++) FC85.Seat(String.Format("%d fade %d %.2f", s, aux ? 0 : 1, sec));
		FC85.Seat(String.Format("4 fade %d %.2f", aux ? 1 : 0, sec));
	}

	void Glide(FC85Handler h)
	{
		if (glLen > 0)
		{
			double u = (GlideNow() - glT0) / glLen;
			if (u >= 1 || u < -0.5)   // クロックが始め直して数えが戻ったら、すぐ行き先へ
			{
				glLen = 0;
				u = 1;
			}
			FC85.Clock(String.Format("%.3f", glFrom + (glTo - glFrom) * clamp(u, 0., 1.)));
		}
		for (int i = moCc.Size() - 1; i >= 0; i--)
		{
			double u = (GlideNow() - moT0[i]) / moLen[i];
			if (u < -0.5) u = 1;
			int v = int(moFrom[i] + (moTo[i] - moFrom[i]) * clamp(u, 0., 1.) + 0.5);
			if (v != moSent[i])
			{
				moSent[i] = v;
				FC85.DeskThru(String.Format("BF %02X %02X", moCc[i], v));
				h.led.SnnCc(moCc[i], v);
			}
			if (u >= 1) MorphDrop(i);
		}
		if (handAt && level.maptime >= handAt)
		{
			handAt = 0;
			FC85.Seat(String.Format("4 feed %d", handTo));
		}
	}

	void RunFlow(FC85Handler h)
	{
		Glide(h);
		if (!flow)
		{
			flowStatus = "";
			return;
		}
		if (flow.chapters.Size())
		{
			RunChapter(h);
			return;
		}
		let f = flow;
		double now = FlowNow();
		fromFlow = true;
		while (flow == f && flowPc < f.at.Size() && f.at[flowPc] <= now)
		{
			String line = f.lines[flowPc++];
			Array<String> t;
			line.Split(t, " ", TOK_SKIPEMPTY);
			// 場面はすぐ始める（DoStep は走っている場面の待ちを戻すので通さない）
			if (t.Size() > 1 && t[0] ~== "scene") Start(t[1], h);
			else DoStep(line, h);
		}
		fromFlow = false;
		if (flow != f) return;
		String next = flowPc < f.at.Size() ? FlowClock(f.at[flowPc]) .. " " .. f.lines[flowPc] : "end";
		flowStatus = String.Format("flow %s  %s  next %s", f.name, FlowClock(now), next);
	}

	// 画の型（carts/versus の README §06「画の型」）：16 チャンネル目の CC 109（全部の席）か 114＋席（その席だけ）。
	// 型は番号か名前、next・prev は今の型から回す。again は最後に送った型を送り直す（途中で足した席は卓の画面で
	// 起きるので、数え直したあとに）。カートリッジは拍の頭で替える
	// VJ が選んだ型（手順 vjview 型|next|prev|chapter）は、手放す（vjview chapter か、卓の自動に戻すボタン）まで、流れの view で
	// 替えない（流れの型は覚えておき、手放すと戻る。カメラの手と同じ。DR-050）。決闘のプログラムの型（roll）だけは流れに従う
	const VIEW_COUNT = 18;     // next・prev で回る型（carts/versus の型。roll は決闘のカートリッジだけ）
	int viewNow[5];     // 席 0〜3 と全部（4）の、最後に送った型
	int viewFlow;       // 流れが選んだ型（全部の席）
	bool viewHand;      // VJ が手で持っている

	static int ViewIndex(String w)
	{
		Array<String> names;
		String all = "desk bars ring stripe scope grid type wire echo zoom road duel rally dive drive clash range tape roll";     // carts/versus の vs.h の VIEW_*。roll は carts/perform の決闘の場面
		all.Split(names, " ");
		for (int i = 0; i < names.Size(); i++)
			if (w ~== names[i]) return i;
		return clamp(w.ToInt(), 0, names.Size() - 1);
	}

	void SetView(int want, int seat)
	{
		if (seat < 0)
		{
			for (int i = 0; i < 5; i++) viewNow[i] = want;
			FC85.Midi(0xBF, 109, want);
		}
		else
		{
			viewNow[seat] = want;
			FC85.Midi(0xBF, 114 + seat, want);
		}
	}

	static int ViewStep(String w, int cur)
	{
		if (w ~== "next") return (cur + 1) % VIEW_COUNT;
		if (w ~== "prev") return (cur + VIEW_COUNT - 1) % VIEW_COUNT;
		if (w.IndexOf(",") < 0) return ViewIndex(w);
		// 型,型,…：並びの中で今の型の次（今の型が並びになければ頭）
		Array<String> list;
		w.Split(list, ",", TOK_SKIPEMPTY);
		int k = -1;
		for (int i = 0; i < list.Size(); i++) if (ViewIndex(list[i]) == cur) k = i;
		return ViewIndex(list[(k + 1) % list.Size()]);
	}

	void View(String w, String seatArg)
	{
		if (w ~== "again")
		{
			FC85.Midi(0xBF, 109, viewNow[4]);
			for (int i = 0; i < 4; i++)
				if (viewNow[i] != viewNow[4]) FC85.Midi(0xBF, 114 + i, viewNow[i]);
			return;
		}
		int seat = seatArg.Length() ? clamp(seatArg.ToInt(), 0, 3) : -1;
		bool mine = fromFlow && viewHand;
		int want = ViewStep(w, seat >= 0 ? viewNow[seat] : mine ? viewFlow : viewNow[4]);
		bool held = mine && want < VIEW_COUNT && viewNow[4] < VIEW_COUNT;
		if (seat < 0) viewFlow = want;
		if (!held) SetView(want, seat);
	}

	void VjView(String w)
	{
		if (w ~== "chapter")
		{
			viewHand = false;
			if (viewNow[4] != viewFlow) SetView(viewFlow, -1);
			return;
		}
		viewHand = true;
		SetView(ViewStep(w, viewNow[4]), -1);
	}

	// VJ が手放した：次の小節の頭で、流れの型に戻す
	void ViewRelease(FC85Handler h)
	{
		if (viewHand && viewNow[4] != viewFlow) AtBar("vjview chapter", h);
		else viewHand = false;
	}

	// 外のシーケンサ（midi-seqgen の live.py の SNN）が演者の fc85 を鳴らすか（CVAR fc85_seq_ext。DR-025）
	static bool SeqExternal()
	{
		let ext = CVar.FindCVar("fc85_seq_ext");
		return ext && ext.GetBool();
	}

	// 席 1〜n−1 を動かし、それより後ろの席を止める（席 0 はいつも動いている）
	static void Seats(int n)
	{
		n = clamp(n, 1, 4);
		for (int i = 1; i < 4; i++)
		{
			bool on = FC85.SeatActive(i);
			if (i < n && !on) FC85.Seat(i .. " start");
			else if (i >= n && on) FC85.Seat(i .. " stop");
		}
	}

	// きっかけ（fc85go）：待っていれば放す。場面が終わっていれば次の場面へ
	void Go(FC85Handler h)
	{
		cueCount++;
		if (scene && pc >= scene.steps.Size())
		{
			int i = scenes.Find(scene);
			if (i + 1 < scenes.Size()) StartAt(i + 1, h);
			return;
		}
		if (!scene && scenes.Size() > 0) StartAt(0, h);
	}

	bool Waiting(FC85Handler h)
	{
		switch (waitKind)
		{
		case 5: return level.maptime < waitUntil || level.maptime < seatBoot || (FC85.Active() && FC85.Frame() < 150 && level.maptime < waitUntil + 4 * TICRATE);
		case 1: return level.maptime < waitUntil;
		case 2: return h.stage.walking;
		case 3: return !h.director.Settled();
		case 4: return cueCount <= cueSeen;
		}
		return false;
	}

	void Run(FC85Handler h)
	{
		MusicTick();
		RunQueue(h);
		if (!scene) return;
		int guard = 0;
		while (pc < scene.steps.Size() && guard++ < 1000)
		{
			if (waitKind)
			{
				if (Waiting(h)) break;
				waitKind = 0;
			}
			let st = scene.steps[pc++];
			Exec(st, h);
		}
		double sec = (level.maptime - sceneStart) / double(TICRATE);
		String w = waitKind == 1 ? String.Format("wait %.1fs", (waitUntil - level.maptime) / double(TICRATE))
			: waitKind == 2 ? "wait walk" : waitKind == 3 ? "wait cam" : waitKind == 4 ? "wait cue (fc85go)" : "";
		String shot = h.director.cur ? h.director.cur.shot.name : "-";
		if (pc >= scene.steps.Size() && !waitKind) w = "end (fc85go: next scene)";
		status = String.Format("%s  %.1fs  step %d/%d  cam %s  %s", scene.name, sec, pc, scene.steps.Size(), shot, w);
	}

	// viz on|off [秒] [鍵=値…] ／ viz set 鍵=値…：音の球を出す・消す（秒をかけて）、形を変える。鍵は x y z（中心）、
	// radius（球の半径）、wobble（歪みの深さに掛ける数。0 で歪まない）、spin（波の軸が回る速さ、度/秒）、look（見た目の型。
	// fire・rust・doom・nukage・flesh・tech・chrome・flat。既定 fire）
	void Viz(FC85Step st, FC85Handler h)
	{
		let z = h.viz;
		String k = st.args[0].MakeLower();
		z.center = (Opt(st.args, "x", z.center.x), Opt(st.args, "y", z.center.y), Opt(st.args, "z", z.center.z));
		z.radius = Opt(st.args, "radius", z.radius);
		z.wobble = Opt(st.args, "wobble", z.wobble);
		z.spin = Opt(st.args, "spin", z.spin);
		String lk = OptS(st.args, "look", "");
		if (lk != "" && !z.SetLook(lk)) Error(st.line, "viz の look は " .. FC85VizData.LOOKS .. " のどれか：" .. lk);
		double sec = st.args.Size() > 1 && st.args[1].IndexOf("=") < 0 ? Num(st.args[1]) : 0;
		if (k == "on") z.Show(true, sec);
		else if (k == "off") z.Show(false, sec);
		else if (k != "set") Error(st.line, "viz on|off [秒] [鍵=値…] か viz set 鍵=値…：" .. st.rest);
	}

	// 手順を 1 つ、その場で行う（卓の fc85do）。wait は意味がない
	void DoStep(String line, FC85Handler h)
	{
		line = Clean(line);
		if (line.Length() == 0) return;
		Array<String> t;
		line.Split(t, " ", TOK_SKIPEMPTY);
		let st = new("FC85Step");
		st.verb = t[0].MakeLower();
		for (int i = 1; i < t.Size(); i++) st.args.Push(t[i]);
		st.rest = line.Length() > t[0].Length() ? line.Mid(t[0].Length() + 1) : "";
		st.line = 0;
		int keep = waitKind;
		Exec(st, h);
		waitKind = keep;
	}

	// ---- 2 台だけの形（CVAR fc85_duo。DR-042）：曲は A・B が自分で鳴らす。台本の、演者の fc85（席 4）への手順を読み替える
	static bool OnBoard()
	{
		let b = CVar.FindCVar("fc85_board");
		return b && b.GetBool();
	}

	static bool Duo()
	{
		let d = CVar.FindCVar("fc85_duo");
		return d && d.GetBool();
	}

	// 曲の大きさ（台本の seat 4 start・stop・fade・gain）を、曲の音源の大きさ（16 チャンネル目の CC 7。両方のプログラムに同じ番号）
	// で動かす。掛け合いの音の大きさは変わらない
	double musFrom, musTo, musGain;
	int musT0, musLen, musSent, musAgain;
	bool musOff;

	double MusicLevel()
	{
		double u = musLen > 0 ? clamp((level.maptime - musT0) / double(musLen), 0., 1.) : 1;
		return musFrom + (musTo - musFrom) * u;
	}

	void MusicFade(double to, double sec)
	{
		musFrom = MusicLevel();
		musTo = clamp(to, 0., 1.);
		musT0 = level.maptime;
		musLen = int(sec * TICRATE);
	}

	// 初めて：曲は台本が始めるまで黙っている
	void MusicInit()
	{
		if (musGain > 0) return;
		musGain = 1.2;
		musFrom = musTo = 1;
		musOff = true;
		musSent = -1;
	}

	void MusicTick()
	{
		if (!Duo() || !FC85.SeatActive(0)) return;
		MusicInit();
		if (musAgain && level.maptime >= musAgain)
		{
			musAgain = 0;
			musSent = -1;
		}
		int v = musOff ? 0 : clamp(int(110 * MusicLevel() * musGain / 1.2 + 0.5), 0, 127);
		if (v == musSent) return;
		if (musSent < 0)
		{
			FC85.Seat("4 feed 0");          // SNN も曲の表も、輪の頭（A）へ
			FC85.Seq("seat 0");
		}
		musSent = v;
		FC85.Midi(0xBF, 7, v);
	}

	// 本体を差し直した・プログラムを移した ms の後に、SNN の今の音色とつまみと、曲の大きさを送り直す
	void MusicReplay(double ms)
	{
		if (SeqExternal()) FC85.Seat(String.Format("4 replay %g", ms));
		musAgain = level.maptime + int(ms * TICRATE / 1000) + 1;
	}

	// 読み替えて済ませたら真
	bool DuoExec(FC85Step st, FC85Handler h)
	{
		int n = st.args.Size();
		String v = st.verb, a = n ? st.args[0].MakeLower() : "";
		MusicInit();
		if (v == "seat" && n >= 2 && a == "4")
		{
			String k = st.args[1].MakeLower();
			if (k == "start") musOff = false;
			else if (k == "stop") musOff = true;
			else if (k == "fade" && n >= 3) MusicFade(Num(st.args[2]), n >= 4 ? Num(st.args[3]) : 0);
			else if (k == "gain" && n >= 3) musGain = max(Num(st.args[2]), 0.01);
			else if (k == "replay") MusicReplay(n >= 3 ? Num(st.args[2]) : 0);
			return true;            // 電源・limit・fader などは、もうない席なので何もしない
		}
		if (v == "handover")
		{
			// 曲を移す先がないので、大きさを戻すだけ（home）
			if (a == "home")
			{
				for (int s = 0; s < 2; s++) FC85.Seat(String.Format("%d fade 1 0.5", s));
				MusicFade(1, 0.5);
			}
			return true;
		}
		if (v == "seq" && a == "seat")
		{
			if (!SeqExternal()) FC85.Seq("seat 0");
			return true;
		}
		if ((v == "pat" || v == "pattoggle") && n >= 2 && a == "4")
		{
			// 曲の側のベンドの型：ゆっくりずれるものは B（旋律・和音）、刻むものは A（太鼓・低音）、ほかは両方
			String w = st.args[1].MakeLower();
			for (int s = 0; s < 2; s++)
			{
				if ((w == "drift" && s == 0) || (w == "stutter" && s == 1)) continue;
				if (v == "pat") h.perf.StartPattern(s, w, h);
				else h.perf.TogglePattern(s, w, h);
			}
			return true;
		}
		if ((v == "glitch" || v == "fix") && a == "4")
		{
			for (int s = 0; s < 2; s++)
			{
				if (v == "glitch") h.perf.Glitch(s, h);
				else h.perf.Fix(s, h);
			}
			return true;
		}
		if (v == "big" && a == "aux")
		{
			FC85.Big("auto");
			return true;
		}
		return false;
	}

	void Exec(FC85Step st, FC85Handler h)
	{
		int n = st.args.Size();
		String v = st.verb;
		let stage = h.stage;
		if (Duo() && DuoExec(st, h)) return;
		if (v == "wait")
		{
			String k = n ? st.args[0].MakeLower() : "";
			if (k == "walk") waitKind = 2;
			else if (k == "cam") waitKind = 3;
			else if (k == "cue") { waitKind = 4; cueSeen = cueCount; }
			else if (k == "boot") { waitKind = 5; waitUntil = level.maptime + TICRATE / 4; }   // カートリッジと足した席が動き出すまで（動いていればすぐ）
			else
			{
				waitKind = 1;
				waitUntil = level.maptime + int(Num(k) * TICRATE + 0.5);
			}
		}
		else if (v == "cam" || v == "cut")
		{
			let s = n ? FindShot(st.args[0]) : null;
			if (!s) { Error(st.line, "ショットがない：" .. (n ? st.args[0] : "")); return; }
			// VJ が手で持っている間は、流れのカメラで替えない（fc85_vj.zs）
			h.vj.FlowCut(s, v == "cut", v == "cut" ? 0 : Opt(st.args, "blend", 0), h);
		}
		else if (v == "bank" && n >= 1)
		{
			// bank 名前 [小節]：VJ の卓の枠をその組にし、小節ごとに組の中で自動で切り替える（0 か省くと切り替えない）
			// 小節は 4,4,2,2 のように並べると、その長さの順に切る。後ろに shuffle を付けると、枠の順でなく、みな使うまで同じ枠を
			// 使わずに、違う役の枠へ混ぜて切る（DR-031）
			let b = FindBank(st.args[0]);
			if (!b) { Error(st.line, "カメラの組がない：" .. st.args[0]); return; }
			h.director.cycle.Clear();
			h.vj.SetBank(b, n >= 2 ? st.args[1] : "0", n >= 3 && st.args[2] ~== "shuffle", h);
		}
		else if (v == "mix" && n >= 1) h.vj.MixFlow(Num(st.args[0]), n >= 2 ? Num(st.args[1]) : 0, h);   // DOOM のカメラと fc85 の画の混ぜ具合：mix 0〜1 [拍]（fc85_vj.zs）
		else if (v == "vj" && n >= 1) h.vj.Step(st.args, h);   // VJ の値（vj quant beat、vj auto 4、vj comp 0.5 など。fc85_vj.zs）
		else if (v == "next" && n >= 1 && st.args[0] ~== "cancel") NextCancel();
		else if (v == "next") Next(h);                          // 次の章（音の担当の卓）
		else if (v == "go") ShowGo(h);                              // 始まりのボタン（待っていれば始め、上演中は次の章）
		else if (v == "start") { if (showState == SHOW_STANDBY || showState == SHOW_OVER) ShowGo(h); }   // キーボードの始まりの鍵（上演中は何もしない）
		else if (v == "finish") Finish(h);                      // 終わりのボタン（最後の章へ）
		else if (v == "sound" && n >= 1)                        // 舞台の物の音（SNDINFO の名前 [大きさ]）。場所を持たない
			S_StartSound(st.args[0], CHAN_AUTO, CHANF_UI, n >= 2 ? Num(st.args[1]) : 1.0, ATTN_NONE);
		else if (v == "show" && n >= 1) ShowSet(st.args[0]);
		else if (v == "setupend" && n >= 2)                     // 準備の終わり：CVAR fc85_standby なら開演を待つ場面へ、なければ稽古の場面へ
			Start(CVar.FindCVar("fc85_standby") && CVar.FindCVar("fc85_standby").GetBool() ? st.args[0] : st.args[1], h);
		else if (v == "room" && n >= 1)                         // 部屋（Godot の別のプロセス）への言葉
		{
			if (st.args[0] ~== "show" && FC85.RoomState() < 2)
				Console.Printf("fc85: 部屋がいないので、DOOM の画のまま終わる");
			FC85.Room(st.rest);
		}
		else if (v == "goto" && n >= 1)
		{
			int k = flow ? FindChapter(flow, st.args[0]) : -1;
			if (k < 0) Console.Printf(TEXTCOLOR_RED .. "fc85: 章 %s がない（goto）", st.args[0]);
			else Next(h, k);
		}
		else if (v == "cycle")
		{
			h.vj.StopAuto();
			if (n && st.args[0].MakeLower() == "off") { h.director.cycle.Clear(); return; }
			Array<FC85Shot> list;
			for (int i = 1; i < n; i++)
			{
				let s = FindShot(st.args[i]);
				if (s) list.Push(s);
				else Error(st.line, "ショットがない：" .. st.args[i]);
			}
			if (n >= 2) h.director.SetCycle(list, Num(st.args[0]));
		}
		else if (v == "walk")
		{
			let p = n ? FindPath(st.args[0]) : null;
			if (!p) { Error(st.line, "道がない：" .. (n ? st.args[0] : "")); return; }
			stage.Walk(p.x, p.y, Opt(st.args, "speed", p.speed));
		}
		else if (v == "stop") stage.StopWalk();
		else if (v == "place" && n >= 2)
		{
			let mo = players[consoleplayer].mo;
			if (!mo) return;
			stage.StopWalk();
			mo.TeleportMove((Num(st.args[0]), Num(st.args[1]), mo.floorz), false);
			mo.SetZ(mo.floorz);
			if (n >= 3) mo.A_SetAngle(Num(st.args[2]));
			mo.A_SetPitch(n >= 4 ? Num(st.args[3]) : 0);
			mo.vel = (0, 0, 0);
		}
		else if (v == "face" && n >= 1)
		{
			let mo = players[consoleplayer].mo;
			if (mo) mo.A_SetAngle(Num(st.args[0]), SPF_INTERPOLATE);
			if (mo && n >= 2) mo.A_SetPitch(Num(st.args[1]), SPF_INTERPOLATE);
		}
		else if (v == "control") stage.control = !n || st.args[0].MakeLower() != "off";
		else if (v == "console") stage.SitAtConsole(!n || st.args[0].MakeLower() != "off");
		else if (v == "fov" && n >= 1) players[consoleplayer].SetFOV(Num(st.args[0]));
		else if (v == "bend") FC85.Bend(st.rest);
		else if (v == "switch" && n >= 1)
		{
			int pos = n >= 2 && st.args[1].MakeLower() != "next" ? st.args[1].ToInt() : -1;
			stage.SetSwitch(st.args[0].ToInt(), pos);
		}
		else if (v == "cart" && n >= 1)
		{
			if (FC85.Cart(st.args[0])) stage.ResendSwitches();
		}
		else if (v == "prog" && n >= 1)   // 対戦のカートリッジの中で、決闘のプログラムへ（duel）・対戦へ（main）。carts/prog.h
		{
			away = st.args[0] ~== "duel";
			FC85.Midi(0xBF, 118, away ? 127 : 0);
		}
		else if (v == "save" && n >= 1) FC85.SaveState(st.args[0]);
		else if (v == "load" && n >= 1) FC85.LoadState(st.args[0]);
		else if (v == "host" && n >= 1) FC85.Host(st.rest);
		else if (v == "seat" && n >= 2)   // 席の命令（卓の fc85seat と同じ。例 seat 1 bend mode bend）
		{
			// 外のシーケンサが鳴らす間は、演者の fc85 を止めずに音を絞る（止めると、SNN が始めに送った音色の設定が消える）。
			// 動いていなければ動かす（場面 setup の seat 4 stop で、始めから動かしておく）
			String verb = st.args[1].MakeLower();
			if (st.args[0].ToInt() == 4 && (verb == "start" || verb == "stop") && SeqExternal())
				h.perf.AuxLevel(verb == "start");
			else FC85.Seat(st.rest);
		}
		else if (v == "clock" && n >= 2) ClockGlide(Num(st.args[0]), Num(st.args[1]));   // clock BPM 小節：その小節の数をかけて
		else if (v == "clock" && n >= 1)   // MIDI のクロック（卓の fc85clock と同じ）
		{
			if (!(st.args[0] ~== "sync")) glLen = 0;
			FC85.Clock(st.args[0]);
		}
		else if (v == "handover" && n >= 1) Handover(st.args[0], n >= 2 ? Num(st.args[1]) : 2, h);
		else if (v == "ring" && n >= 1) FC85.Ring(st.rest);        // MIDI の輪を閉じる・開く（卓の fc85ring と同じ。ring on 5-8）
		else if (v == "seq" && n >= 1)   // 演者の fc85 のシーケンサ（卓の fc85seq と同じ）
		{
			// 外のシーケンサ（SNN。CVAR fc85_seq_ext）が演者の fc85 を鳴らすときは、曲の表を席 4 に流す命令を飛ばす
			// （曲の表を読む seq load は残す）。seq seat 席 は、SNN の行き先も同じ席に替える：決闘（場面 duel）では、固定の曲の
			// 代わりに SNN のベース・太鼓・重ねる層を 2 台が分けて鳴らし、SNN のリードが「呼び」になる（DR-033）
			if (st.args[0] ~== "seat" && n >= 2 && SeqExternal()) FC85.Seat("4 feed " .. st.args[1]);
			if (st.args[0] ~== "seat" || st.args[0] ~== "load" || !SeqExternal()) FC85.Seq(st.rest);
		}
		else if (v == "pat" && n >= 2) h.perf.StartPattern(clamp(st.args[0].ToInt(), 0, 4), st.args[1], h);   // ベンドの型（pat 席 名前|off）
		else if (v == "pattoggle" && n >= 2)   // その型を入れ切り（pattoggle 席|ring 型。ring は輪の動いている席みな）
		{
			if (st.args[0] ~== "ring") h.perf.ToggleRing(st.args[1], h);
			else h.perf.TogglePattern(clamp(st.args[0].ToInt(), 0, 4), st.args[1], h);
		}
		else if (v == "dial" && n >= 2) h.bends.Turn(st.args[0], Num(st.args[1]), h);   // つまみの線（dial 名前 0〜1。fc85_bends.zs）
		else if (v == "bends" && n >= 1 && st.args[0] ~== "off") h.bends.Off(h);         // 押している線とつまみの線をみな外す
		else if (v == "lane" && n >= 2) h.bends.Pulse(st.args[0], Num(st.args[1]), h);   // 線を次の拍の頭から 拍 の数だけ（lane 名前 拍）
		else if (v == "target") h.bends.SetTarget(n ? st.args[0] : "next", h);           // 曲げる相手（target next|all|aux|ring）
		else if (v == "vjface" && n >= 1) h.bends.SetFace(st.args[0], self);             // VJ の卓の面（vjface next|名前）
		else if (v == "atbar" && n >= 1) AtBar(st.rest, h);                              // 次の小節の頭で
		else if ((v == "choose" || v == "vchoose") && n >= 2) Choose(st, h);
		else if (v == "turn" && n >= 3) TurnStep(st, h);
		else if (v == "vjview" && n >= 1) VjView(st.args[0]);                            // VJ が選ぶ画の型（vjview 型|next|prev|chapter）
		else if (v == "white") h.vj.white = 1;                                           // 画面を白く光らせる
		else if (v == "snn" && n >= 2)
		{
			// 外のシーケンサ（SNN）へ、卓の便りの形で（snn note 番号、snn cc 番号 値、snn morph CC=値,… 小節。live.py の割り当ての
			// チャンネル 16）
			if (st.args[0] ~== "morph") SnnMorph(st.args[1], n >= 3 ? Num(st.args[2]) : 8, h);
			else if (st.args[0] ~== "note")
			{
				FC85.DeskThru(String.Format("9F %02X 7F", clamp(st.args[1].ToInt(), 0, 127)));
				FC85.DeskThru(String.Format("8F %02X 00", clamp(st.args[1].ToInt(), 0, 127)));
				h.led.SnnNote(st.args[1].ToInt());
			}
			else if (n >= 3)
			{
				int cc = clamp(st.args[1].ToInt(), 0, 127), val = clamp(st.args[2].ToInt(), 0, 127);
				MorphTouch(cc);
				FC85.DeskThru(String.Format("BF %02X %02X", cc, val));
				h.led.SnnCc(cc, val);
			}
		}
		else if (v == "tint" && n >= 2)
		{
			// tint 群 RRGGBB [t=秒]：区画の光の色。tint 群 turn 色 色：番の席を追う（席 0 の番の色、席 1 の番の色）
			Array<int> tags;
			Tags(st.args[0], tags);
			for (int i = 0; i < tags.Size(); i++)
			{
				if (!(st.args[1] ~== "turn")) stage.Tint(tags[i], st.args[1].ToInt(16), Opt(st.args, "t", 0));
				else if (n >= 4)
				{
					let l = stage.GetLight(tags[i]);
					l.turn = true;
					l.turnCol[0] = FC85Stage.Rgb(st.args[2].ToInt(16));
					l.turnCol[1] = FC85Stage.Rgb(st.args[3].ToInt(16));
				}
			}
		}
		else if (v == "blackout" && n >= 1)
		{
			// blackout 拍 [群]：群（省くと dark）の明かりを、その間だけ消す
			Array<int> tags;
			Tags(n >= 2 ? st.args[1] : "dark", tags);
			stage.Blackout(Num(st.args[0]), tags);
		}
		else if (v == "pulse" && n >= 2)
		{
			// pulse 群 特徴 量 | pulse 群 off：音・拍に合わせて明るく（特徴は oscmap と同じ。例 pulse hall kick 0.5、pulse stage beat 0.3）
			Array<int> tags;
			Tags(st.args[0], tags);
			for (int i = 0; i < tags.Size(); i++)
			{
				let l = stage.GetLight(tags[i]);
				l.pulseAmt = n >= 3 ? Num(st.args[2]) : 0;
				l.pulse = new("FC85OscMap");
				l.pulse.feature = st.args[1].MakeLower();
			}
		}
		else if (v == "hit" && n >= 1) FC85Play.Hit(st.args[0].ToInt());   // 席の人物に卓を叩かせる（fc85_versus.zs）
		else if (v == "glitch" && n >= 1) h.perf.Glitch(clamp(st.args[0].ToInt(), 0, 4), h);   // 演者の崩す・直すと同じ（席 4 は演者の fc85）
		else if (v == "fix" && n >= 1) h.perf.Fix(clamp(st.args[0].ToInt(), 0, 4), h);
		else if (v == "big" && n >= 1) FC85.Big(Join(st.args, 0));   // 大きな画面に映す席（卓の fc85big と同じ）
		else if (v == "seats" && n >= 1)  // 席 0〜n−1 を動かし、後ろの席を止める
		{
			int count = clamp(st.args[0].ToInt(), 1, 4);
			for (int i = 1; i < count; i++) if (!FC85.SeatActive(i)) seatBoot = level.maptime + 3 * TICRATE;
			Seats(count);
		}
		else if (v == "act" && n >= 1) h.perf.Act(st.rest, h);       // 演者の卓の動作（例 act seat+）
		else if (v == "restore") h.perf.Restore(n && !(st.args[0] ~== "all") ? clamp(st.args[0].ToInt(), 0, 4) : -1);   // 崩れを判定なしで戻す
		else if (v == "view" && n >= 1) View(st.args[0], n >= 2 ? st.args[1] : "");   // 画の型（view 型 [席]）
		else if (v == "viz" && n >= 1) Viz(st, h);   // 音の球（fc85_viz.zs。viz on|off [秒] [鍵=値…]、viz set 鍵=値…）
		else if (v == "osc" && n >= 1)
		{
			// osc on|off：oscmap の行を外の機械へ送るのを始める・止める（止めると下の値に戻す）
			bool on = !(st.args[0] ~== "off");
			if (!on && !h.osc.off) h.osc.Rest(self);
			h.osc.off = !on;
		}
		else if (v == "comp" && n >= 1 && st.args[0] ~== "base") h.comp.Base(st.args);   // いつも薄く乗せる分
		else if (v == "comp" && n >= 1)   // 画面の後処理（comp on|off [秒]。値は compmap の行）
			h.comp.Show(!(st.args[0] ~== "off"), n >= 2 ? Num(st.args[1]) : 0);
		else if (v == "flow" && n >= 1)
		{
			// flow 名前 [分:秒|章] | flow stop
			if (st.args[0] ~== "stop") FlowStop();
			else FlowStartArg(st.args[0], n >= 2 ? st.args[1] : "", h);
		}
		else if (v == "audioin" && n >= 1) FC85.AudioIn(st.args[0], n >= 2 && st.args[1].MakeLower() == "loop");
		else if (v == "midi" && n >= 1)
		{
			// 3 byte ずつ置く（10 進か 0x の 16 進）
			for (int i = 0; i < n; i += 3)
				FC85.Midi(MidiByte(st.args[i]), i + 1 < n ? MidiByte(st.args[i + 1]) : -1, i + 2 < n ? MidiByte(st.args[i + 2]) : -1);
		}
		else if (v == "power" && n >= 1)
		{
			bool on = st.args[0].MakeLower() != "off";
			FC85.Power(on);
			if (on) stage.ResendSwitches();
		}
		else if (v == "light" && n >= 2)
		{
			Array<int> tags;
			Tags(st.args[0], tags);
			for (int i = 0; i < tags.Size(); i++) stage.FadeLight(tags[i], Num(st.args[1]), Opt(st.args, "t", 0));
		}
		else if ((v == "flicker" || v == "react") && n >= 2)
		{
			Array<int> tags;
			Tags(st.args[0], tags);
			for (int i = 0; i < tags.Size(); i++)
			{
				let l = stage.GetLight(tags[i]);
				if (v == "flicker") l.flicker = Num(st.args[1]);
				else l.react = Num(st.args[1]);
			}
		}
		else if (v == "glow" && n >= 1) stage.glowGain = Num(st.args[0]);
		else if (v == "door" && n >= 2)
		{
			// Door_Open（11）・Door_Close（10）：タグ、速さ
			bool open = st.args[1].MakeLower() == "open";
			level.ExecuteSpecial(open ? 11 : 10, null, null, false, st.args[0].ToInt(), int(Opt(st.args, "speed", 16)));
		}
		else if (v == "fade" && n >= 1)
		{
			bool toBlack = st.args[0].MakeLower() == "out";
			h.Fade(toBlack ? 1 : 0, n >= 2 ? Num(st.args[1]) : 1);
		}
		else if (v == "logo")                                    // 終わりのロゴ：logo [秒]、logo off [秒]。部屋が出ていれば部屋が出す
		{
			bool off = n >= 1 && st.args[0] ~== "off";
			double sec = off ? (n >= 2 ? Num(st.args[1]) : 1.5) : (n >= 1 ? Num(st.args[0]) : 1.5);
			FC85.Room("logo " .. st.rest);
			h.Logo(off || FC85.RoomState() >= 3 ? 0 : 1, sec);
		}
		else if (v == "letterbox" && n >= 1) h.Letterbox(st.args[0].MakeLower() != "off", Opt(st.args, "t", 1));
		else if (v == "overlay" && n >= 1)
		{
			// overlay 濃さ|on|off [t=秒] [add]：fc85 の画面を全面に重ねる（add は足して重ねる）
			String a0 = st.args[0].MakeLower();
			double to = a0 == "on" ? 1 : a0 == "off" ? 0 : Num(st.args[0]);
			bool add = false;
			for (int i = 1; i < n; i++) if (st.args[i].MakeLower() == "add") add = true;
			h.Overlay(clamp(to, 0., 1.), Opt(st.args, "t", 0), add);
		}
		else if (v == "say")
		{
			subtitle = st.rest;
			subtitleUntil = level.maptime + 5 * TICRATE;
			Console.Printf("fc85 say: %s", st.rest);
		}
		else if (v == "scene" && n >= 1)
		{
			int i = FindScene(st.args[0]);
			if (i >= 0) StartAt(i, h, false);
			else Error(st.line, "場面がない：" .. st.args[0]);
		}
		else Error(st.line, "読めない手順：" .. v);
	}
}
