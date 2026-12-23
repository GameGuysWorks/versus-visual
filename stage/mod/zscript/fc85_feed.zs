// 上演の状態を、操る 2 人の手もとの表示（tools/cuemon.py）へ OSC で送る（DR-023、OI-032 [P]）。
// 舞台の画に重ねる卓の表示（fc85_cueinfo）は客に見えるので、本番はこちらを手もとの別の画面に出す。
// 送り先は CVAR fc85_osc_out（host:port。カンマで区切って何か所にも。空なら何も組まない）。
//   文字（,s）：/fc85/text/scene    場面の行（卓の表示の 1 行目）
//              /fc85/text/flow     章の流れの行（2 行目。目安を越えると赤の印 \cG が入る）
//              /fc85/text/vj       VJ の卓の行（3 行目。組・枠・ショット・手で持つ・自動・刻み）
//              /fc85/text/play     演者の卓の行（席ごとの崩れの段とベンドの型、直すの当たり外れ）
//              /fc85/text/bend     叩くベンドの行（曲げる相手、効いている線とつまみ。fc85_bends.zs）
//              /fc85/text/note     最後の崩す・直すの知らせ（直すのずれの ms）
//              /fc85/text/chapter  今の章の名前と題、/fc85/text/next 次に移る章（決まっていれば決まった章）
//   数（,f）：  /fc85/bpm、/fc85/beat（小節の中の拍。1 から。クロックがなければ 0）、/fc85/beats（小節の拍の数）、
//              /fc85/chapters（章の数）、/fc85/show（0 稽古、1 開演を待つ、2 起動の画面、3 上演中、4 終わった。DR-037）
//              小節ごとの /fc85/chapter・/fc85/bar・/fc85/left・/fc85/armed は fc85_cues.zs の ChapStatus
// 替わったときに送り、2 秒ごとにすべてを送り直す（後から開いた表示も追いつく）。
class FC85Feed play
{
	Array<String> lastText;
	Array<double> lastNum;
	int lastFull;
	bool started;

	void Tick(FC85Handler h)
	{
		if (!FC85.OscOutOn()) return;
		bool full = !started || level.maptime - lastFull >= 2 * TICRATE;
		if (full)
		{
			started = true;
			lastFull = level.maptime;
		}
		let c = h.cues;
		Text(0, "/fc85/text/scene", c.scene ? c.status : "", full);
		Text(1, "/fc85/text/flow", c.flowStatus, full);
		Text(2, "/fc85/text/vj", h.vj.bank ? h.vj.status : "", full);
		Text(3, "/fc85/text/play", h.perf.Status(h), full);
		Text(4, "/fc85/text/note", h.perf.lastNote, full);
		String cur = "", nxt = "";
		int nch = 0;
		if (c.flow && c.chap >= 0 && c.chap < c.flow.chapters.Size())
		{
			nch = c.flow.chapters.Size();
			let ch = c.flow.chapters[c.chap];
			cur = ch.name .. " " .. ch.title;
			int to = c.armTo >= 0 ? c.armTo : c.chap + 1;
			if (to < nch) nxt = c.flow.chapters[to].name .. " " .. c.flow.chapters[to].title;
		}
		// 上演の始めと終わり（DR-037）
		else if (c.showState == FC85Cues.SHOW_STANDBY)
		{
			cur = "開演を待つ";
			static const String rooms[] = {"いない", "読み込み中", "画を映している", "部屋へ引いている"};
			nxt = "起動の画面（▶ の長押し）";
			if (CVar.FindCVar("fc85_room").GetString() != "") nxt = nxt .. "　Godot の部屋：" .. rooms[clamp(FC85.RoomState(), 0, 3)];
		}
		else if (c.showState == FC85Cues.SHOW_OPENING)
		{
			cur = "起動の画面";
			nxt = "1 章（自動）";
		}
		else if (c.showState == FC85Cues.SHOW_OVER)
		{
			cur = "終わった";
			nxt = "開演を待つ所へ（▶ の長押し）";
		}
		Text(5, "/fc85/text/chapter", cur, full);
		Text(6, "/fc85/text/next", nxt, full);
		Text(7, "/fc85/text/bend", h.bends.Status(c), full);
		double bpm = FC85.ClockBpm(), heard = FC85.ClockHeard();
		int per = max(1, int(c.barTicks / 24 + 0.5));
		int beat = heard >= 0 && bpm > 0 ? int(floor(heard / 24)) % per + 1 : 0;
		Num(0, "/fc85/bpm", round(bpm * 10) / 10, full);
		Num(1, "/fc85/beat", beat, full);
		Num(2, "/fc85/chapters", nch, full);
		Num(3, "/fc85/beats", per, full);
		Num(4, "/fc85/show", c.showState, full);
	}

	void Text(int i, String addr, String s, bool full)
	{
		while (lastText.Size() <= i) lastText.Push("");
		if (!full && lastText[i] == s) return;
		lastText[i] = s;
		FC85.OscOutText(addr, s);
	}

	void Num(int i, String addr, double v, bool full)
	{
		while (lastNum.Size() <= i) lastNum.Push(0);
		if (!full && lastNum[i] == v) return;
		lastNum[i] = v;
		FC85.OscOut(addr, v);
	}
}
