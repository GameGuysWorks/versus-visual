// 上演のカメラ（docs/impl/uzdoom-stage.md）。
//
// カメラの絵（ショット）は台本（fc85cues.txt）の shot で書き、FC85Director が毎 tic カメラの物（FC85Cam）を
// 動かして、プレイヤーの見る物（players[].camera）にする。tic の間は UZDoom が位置・角度・画角を補間する。
//
// ショットの種類：
//   - 鍵の列（key）：位置・向き・画角を鍵で書き、Catmull-Rom でつなぐ。t= は前の鍵からの秒。ease で全体の速さを変える
//   - 回る（orbit）：中心のまわりを回りながら中心を見る
//   - ついていく（follow）：人の後ろについていく
//   - 人の目（person）：人の目そのもの（プレイヤーの視点）
// どの種類にも、look（点か人を見続ける）、sway（手持ちの揺れ）、fov、roll を足せる。
//   - 画面の枠（layer）：カメラでなく、fc85 の画面だけの画（fc85_vj.zs の FC85Vj.Show。Director は使わない）
// 止まらない動き（DR-050。DOOM の文法でも効く）：sweep は鍵の列を行って戻り続け、arc 度 秒 は look の点（回るなら中心）のまわりを
// 左右に振れ続ける。使うたびに逆の側から始める。台本の cambeat 0〜1 で、この 2 つと回るカメラは拍に合わせて進む（拍の頭で速く）。
// 切り替えは、切る（cut）か、blend= の秒で前のショットから混ぜる。

class FC85Cam : Actor
{
	Default
	{
		+NOINTERACTION
		+NOGRAVITY
		+NOBLOCKMAP
		+THRUACTORS
		+NOCLIP
		+DONTSPLASH
		+NOTONAUTOMAP
		Radius 1;
		Height 2;
		CameraHeight 0;
		RenderStyle "None";
	}
	States
	{
	Spawn:
		TNT1 A -1;
		Stop;
	}
}

class FC85Key play
{
	Vector3 pos;
	double angle, pitch, roll, fov, dt;
}

class FC85Shot play
{
	const KIND_KEYS = 0;
	const KIND_ORBIT = 1;
	const KIND_FOLLOW = 2;
	const KIND_PERSON = 3;
	const KIND_LAYER = 4;

	const EASE_LINEAR = 0;
	const EASE_SMOOTH = 1;
	const EASE_IN = 2;
	const EASE_OUT = 3;

	const LOOK_NONE = 0;
	const LOOK_POINT = 1;
	const LOOK_PERSON = 2;

	String name;
	int kind;
	Array<FC85Key> keys;
	double total;   // 鍵の列の長さ（秒）
	int ease;
	bool loop;
	bool sweep;             // 行って戻り続ける
	double arcAmp, arcSec;  // look の点のまわりの振れ（度）と 1 往復の秒
	String layer;           // 画面の枠：映すもの（a、b、both、auto は出すたびに A・B を入れ替える）
	int uses;               // 使った数（偶奇で始める側を替える）
	double sway;
	int look;
	Vector3 lookAt;
	double lookZ;   // 人を見るときの足からの高さ
	Vector3 center;
	double radius, height, speed, start; // 回る（speed は度/秒）
	double back, up, side, lag;          // ついていく（lag は追いつく時定数の秒）
	double fov, roll;
	bool freeMove;    // DOOM の文法（fc85_cam_doom）でも、道は滑らかなまま（画面に寄る・引く段取り。art/doom_routes.py の FREE）
	bool keepPitch;   // DOOM の文法でも、仰角を鍵の値のまま（机の上の物を見る。KEEP_PITCH）

	static FC85Shot Make(String name, int kind)
	{
		let s = new("FC85Shot");
		s.name = name;
		s.kind = kind;
		s.ease = EASE_SMOOTH;
		s.fov = 90;
		s.lookZ = 44;
		s.radius = 256;
		s.speed = 6;
		s.back = 112;
		s.up = 32;
		s.lag = 0.35;
		return s;
	}

	// 鍵の角度をつなぎ目で巻き戻さないように開き、長さを足す（台本を読み終えたときに呼ぶ）
	void Finish()
	{
		total = 0;
		for (int i = 1; i < keys.Size(); i++)
		{
			keys[i].angle = keys[i - 1].angle + Actor.deltaangle(keys[i - 1].angle, keys[i].angle);
			total += keys[i].dt;
		}
	}
}

// カメラの姿勢（out の Vector3 を渡すと UZDoom の JIT が組めないので、物で渡す）
class FC85Pose play
{
	Vector3 pos;
	double ang, pit, roll, fov;
}

// 走っているショット（同じショットを何度使ってもよいように、動きの状態はこちらに持つ）
class FC85ShotRun play
{
	FC85Shot shot;
	int startTic;
	double clock;  // ショットの時刻（秒）。VJ の速さ（FC85Director.vjSpeed）を掛けて進める
	int side;      // 0 か 1。止まらない動きの始める側
	Vector3 fpos;  // ついていくときの今の位置
	bool finit;
	// DOOM の文法（fc85_cam_doom）：前の tic の向きと位置（回る速さの上限と、歩く上下の振れに使う）
	bool dInit;
	int dTic;
	double dAng;
	Vector2 dXY;
	Vector3 dPos;
}

class FC85Director play
{
	FC85Cam cam;
	FC85ShotRun cur, prev;
	FC85Pose pa, pb;
	int blendStart, blendTics;
	bool usingCam;
	// 自動で切り替える列（cycle）
	Array<FC85Shot> cycle;
	int cycleTics, cycleNext, cycleIdx;
	// VJ の卓（fc85_vj.zs）が掛ける画角とカメラの動きの速さ（0 は 1 とみなす）
	double vjFov, vjSpeed;
	double camBeat;   // 止まらない動きを拍に合わせて進める量（台本の cambeat）
	// 飛ぶカメラ（fc85fly）：人の入力でカメラを動かし、fc85campos で key の行に写す
	bool flying;
	Vector3 flyPos;
	double flyAng, flyPit, flyFov;

	static double Ease(int e, double u)
	{
		u = clamp(u, 0., 1.);
		switch (e)
		{
		case FC85Shot.EASE_LINEAR: return u;
		case FC85Shot.EASE_IN: return u * u;
		case FC85Shot.EASE_OUT: return 1 - (1 - u) * (1 - u);
		}
		return u * u * (3 - 2 * u);
	}

	static double CR(double p0, double p1, double p2, double p3, double t)
	{
		return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t * t * t);
	}

	void Init(Vector3 at)
	{
		if (!cam) cam = FC85Cam(Actor.Spawn("FC85Cam", at));
	}

	static double Arc(FC85ShotRun run)
	{
		let s = run.shot;
		return s.arcAmp * sin(360 * run.clock / s.arcSec + 180 * run.side);
	}

	// ショットの t 秒の姿勢を o に
	void Eval(FC85ShotRun run, FC85Pose o)
	{
		let s = run.shot;
		double t = run.clock;
		int dm = s.freeMove ? 0 : fc85_cam_doom;
		PlayerInfo pl = players[consoleplayer];
		let mo = pl.mo;
		Vector3 pos = (0, 0, 0);
		double ang = 0, pit = 0, roll = s.roll, fov = s.fov;
		if (s.kind == FC85Shot.KIND_PERSON)
		{
			o.pos = (mo.pos.x, mo.pos.y, pl.viewz);
			o.ang = mo.angle;
			o.pit = mo.pitch;
			o.roll = 0;
			o.fov = pl.FOV;
			return;
		}
		if (s.kind == FC85Shot.KIND_KEYS && s.keys.Size() > 0)
		{
			int n = s.keys.Size();
			double u = 0;
			if (s.total > 0)
			{
				u = t / s.total;
				if (s.sweep) u = 0.5 - 0.5 * cos(180 * (u + 0.2 + run.side));   // 動いている所から始める
				else if (s.loop) u -= floor(u);
				else u = dm > 0 ? clamp(u, 0., 1.) : Ease(s.ease, u);   // DOOM の文法では緩めない
			}
			double at = u * s.total;
			int i = 0;
			double f = 0;
			for (i = 0; i < n - 1; i++)
			{
				double d = s.keys[i + 1].dt;
				if (at <= d || i == n - 2)
				{
					f = d > 0 ? clamp(at / d, 0., 1.) : 1.;
					break;
				}
				at -= d;
			}
			if (n == 1) i = 0;
			let k1 = s.keys[i];
			let k2 = s.keys[min(i + 1, n - 1)];
			let k0 = s.keys[max(i - 1, 0)];
			let k3 = s.keys[min(i + 2, n - 1)];
			if (dm > 0)
			{
				// DOOM の文法：鍵の間をまっすぐ。高さは始めの鍵で一定
				pos = k1.pos + (k2.pos - k1.pos) * f;
				pos.z = s.keys[0].pos.z;
				ang = k1.angle + (k2.angle - k1.angle) * f;
				pit = s.keys[0].pitch;
				fov = k1.fov + (k2.fov - k1.fov) * f;
			}
			else
			{
				pos = (CR(k0.pos.x, k1.pos.x, k2.pos.x, k3.pos.x, f), CR(k0.pos.y, k1.pos.y, k2.pos.y, k3.pos.y, f),
					CR(k0.pos.z, k1.pos.z, k2.pos.z, k3.pos.z, f));
				ang = CR(k0.angle, k1.angle, k2.angle, k3.angle, f);
				pit = CR(k0.pitch, k1.pitch, k2.pitch, k3.pitch, f);
				roll = CR(k0.roll, k1.roll, k2.roll, k3.roll, f);
				fov = CR(k0.fov, k1.fov, k2.fov, k3.fov, f);
			}
		}
		else if (s.kind == FC85Shot.KIND_ORBIT)
		{
			double a = s.start + (s.sweep && run.side ? -s.speed : s.speed) * t;
			if (s.arcSec > 0) a += Arc(run);
			pos = s.center + (s.radius * cos(a), s.radius * sin(a), s.height);
			Vector3 d = s.center - pos;
			ang = atan2(d.y, d.x);
			pit = -atan2(d.z, d.xy.Length());
		}
		else if (s.kind == FC85Shot.KIND_FOLLOW && mo)
		{
			Vector2 fw = (cos(mo.angle), sin(mo.angle));
			Vector2 rt = (fw.y, -fw.x);
			Vector2 xy = mo.pos.xy - fw * s.back + rt * s.side;
			Vector3 want = (xy.x, xy.y, mo.pos.z + s.up + s.lookZ);
			if (!run.finit)
			{
				run.fpos = want;
				run.finit = true;
			}
			double k = s.lag > 0 ? 1 - exp(-1. / (TICRATE * s.lag)) : 1.;
			run.fpos += (want - run.fpos) * k;
			pos = run.fpos;
		}

		if (s.arcSec > 0 && s.look == FC85Shot.LOOK_POINT && s.kind == FC85Shot.KIND_KEYS)
			pos.xy = s.lookAt.xy + Actor.RotateVector(pos.xy - s.lookAt.xy, Arc(run));
		if (s.look == FC85Shot.LOOK_POINT || (s.look == FC85Shot.LOOK_PERSON && mo) || s.kind == FC85Shot.KIND_FOLLOW)
		{
			Vector3 tgt = s.lookAt;
			if (s.look != FC85Shot.LOOK_POINT && mo) tgt = mo.pos + (0, 0, s.lookZ);
			Vector3 d = tgt - pos;
			if (d.xy.Length() > 0.01 || abs(d.z) > 0.01)
			{
				ang = atan2(d.y, d.x);
				pit = -atan2(d.z, d.xy.Length());
			}
		}
		if (dm > 0 && (s.kind == FC85Shot.KIND_KEYS || s.kind == FC85Shot.KIND_ORBIT))
		{
			DoomGrammar(run, dm, pos, ang, pit, o);
			o.fov = fov;
			return;
		}
		if (s.sway > 0 && fc85_cam_doom == 0)   // DOOM の文法では、FREE の段取りも揺らさない
		{
			// 手持ちの揺れ：周期のそろわない正弦の和（決まった動きなので、毎回同じに揺れる）
			double g = level.maptime / double(TICRATE) * 57.2958;
			double w = s.sway;
			ang += w * (1.2 * sin(g * 0.9 + 75) + 0.5 * sin(g * 2.3 + 20));
			pit += w * (0.8 * sin(g * 1.1 + 120) + 0.35 * sin(g * 2.9));
			roll += w * 0.6 * sin(g * 0.7 + 30);
			pos += (w * 1.5 * sin(g * 0.6), w * 1.5 * sin(g * 0.8 + 57), w * 1.0 * sin(g * 1.3 + 115));
		}
		o.pos = pos;
		o.ang = ang;
		o.pit = pit;
		o.roll = roll;
		o.fov = fov;
	}

	// DOOM の文法（fc85_cam_doom）の仕上げ：仰角と傾きを止め、1 tic に回る角度に上限を付け、歩く上下を足す。
	// 同じ tic に 2 度呼ばれたら（切った tic など）、前の答えを返す
	void DoomGrammar(FC85ShotRun run, int dm, Vector3 pos, double ang, double pit, FC85Pose o)
	{
		o.pit = dm == 2 || run.shot.keepPitch ? pit : 0;
		o.roll = 0;
		if (run.dInit && run.dTic == level.maptime)
		{
			o.pos = run.dPos;
			o.ang = run.dAng;
			return;
		}
		double spd = 0;
		if (run.dInit)
		{
			double lim = max(fc85_cam_turn, 0.1) * (level.maptime - run.dTic);
			ang = run.dAng + clamp(Actor.deltaangle(run.dAng, ang), -lim, lim);
			spd = (pos.xy - run.dXY).Length() / max(1, level.maptime - run.dTic);
		}
		run.dXY = pos.xy;
		// 歩く上下：DOOM の bob と同じく 20 tic で 1 往復。振れは速さに比べる（1.46 単位／tic ≒ 1.3 m/s で fc85_cam_bob）
		pos.z += fc85_cam_bob * clamp(spd / 1.46, 0., 1.) * sin(level.maptime * 18.0);
		run.dInit = true;
		run.dTic = level.maptime;
		run.dAng = ang;
		run.dPos = pos;
		o.pos = pos;
		o.ang = ang;
	}

	// ショットに切り替える。blend が 0 なら切る
	// from：道の時間の 0〜1 のどこから始めるか（卓の fc85cam の 2 つ目の語）
	void Cut(FC85Shot s, double blend = 0, double from = 0)
	{
		if (!s || s.kind == FC85Shot.KIND_LAYER) return;
		flying = false;
		let r = new("FC85ShotRun");
		r.shot = s;
		r.side = s.uses++ & 1;
		r.startTic = level.maptime - int(clamp(from, 0., 1.) * s.total * TICRATE + 0.5);
		r.clock = (level.maptime - r.startTic) / double(TICRATE);
		if (blend > 0 && cur)
		{
			prev = cur;
			blendStart = level.maptime;
			blendTics = max(1, int(blend * TICRATE + 0.5));
		}
		else
		{
			prev = null;
			blendTics = 0;
		}
		cur = r;
		Apply(blendTics == 0);
	}

	// 鍵の列のショットが終わったか、混ぜ終えたか（台本の wait cam）
	bool Settled()
	{
		if (!cur) return true;
		if (prev && level.maptime - blendStart < blendTics) return false;
		let s = cur.shot;
		if (s.kind == FC85Shot.KIND_KEYS && !s.loop)
			return cur.clock >= s.total;
		return true;
	}

	void SetCycle(out Array<FC85Shot> shots, double sec)
	{
		cycle.Clear();
		for (int i = 0; i < shots.Size(); i++) cycle.Push(shots[i]);
		cycleTics = max(1, int(sec * TICRATE + 0.5));
		cycleIdx = 0;
		cycleNext = level.maptime;
	}

	// 飛ぶカメラを入れる・切る。入れるときは今の視点から始める。切ると今のショットに戻る
	void Fly(bool on)
	{
		PlayerInfo p = players[consoleplayer];
		if (!p.mo || on == flying) return;
		if (on)
		{
			cycle.Clear();
			Actor v = usingCam && cam ? Actor(cam) : Actor(p.mo);
			flyPos = v == p.mo ? (v.pos.x, v.pos.y, p.viewz) : v.pos;
			flyAng = v.angle;
			flyPit = v.pitch;
			flyFov = v == p.mo ? p.FOV : v.CameraFOV;
			if (!cam) Init(flyPos);
			cam.TeleportMove(flyPos, false);
			cam.A_SetAngle(flyAng);
			cam.A_SetPitch(flyPit);
			cam.A_SetRoll(0);
			flying = true;
			Console.Printf("fc85: 飛ぶカメラ（前後左右と向きで動かす、跳ぶ・屈むで上下、撃つ・別の撃ち方で画角を狭く・広く、"
				.. "fc85campos で key の行、もう一度 fc85fly で戻る）");
		}
		else
		{
			flying = false;
			if (cur) Cut(cur.shot);
			Console.Printf("fc85: 飛ぶカメラを切った");
		}
	}

	void FlyTick()
	{
		PlayerInfo p = players[consoleplayer];
		let mo = p.mo;
		flyAng += mo.GetPlayerInput(INPUT_YAW) * (360. / 65536);
		flyPit = clamp(flyPit - mo.GetPlayerInput(INPUT_PITCH) * (360. / 65536), -89., 89.);
		// 前後は走る速さ（0x32 << 8）で 1、横は 0x28 << 8 で 1
		double fwd = clamp(mo.GetPlayerInput(INPUT_FORWARDMOVE) / 12800., -1., 1.);
		double side = clamp(mo.GetPlayerInput(INPUT_SIDEMOVE) / 10240., -1., 1.);
		int b = mo.GetPlayerInput(INPUT_BUTTONS);
		double up = ((b & BT_JUMP) ? 1 : 0) - ((b & BT_CROUCH) ? 1 : 0);
		if (b & BT_ATTACK) flyFov = max(10., flyFov - 0.5);
		if (b & BT_ALTATTACK) flyFov = min(140., flyFov + 0.5);
		Vector2 f = Actor.AngleToVector(flyAng, 8);
		Vector2 r = Actor.AngleToVector(flyAng - 90, 8);
		flyPos += (f.x * fwd + r.x * side, f.y * fwd + r.y * side, up * 6);
		// 高さは、いる区画の床と天井の間に止める
		Sector sec = level.PointInSector(flyPos.xy);
		flyPos.z = clamp(flyPos.z, sec.floorplane.ZAtPoint(flyPos.xy) + 4, max(sec.floorplane.ZAtPoint(flyPos.xy) + 4, sec.ceilingplane.ZAtPoint(flyPos.xy) - 4));
		cam.SetOrigin(flyPos, true);
		cam.A_SetAngle(flyAng, SPF_INTERPOLATE);
		cam.A_SetPitch(flyPit, SPF_INTERPOLATE);
		cam.A_SetRoll(0, SPF_INTERPOLATE);
		cam.CameraFOV = flyFov;
		Vector3 rel = flyPos - mo.pos;
		mo.bInvisible = rel.xy.Length() < mo.radius + 24 && rel.z > -8 && rel.z < mo.height + 16;
		p.camera = cam;
		usingCam = true;
	}

	// 止まらない動きの、拍の中の速さ（ならすと 1。拍の頭で 1 ＋ camBeat、次の拍の前で 1 − camBeat）
	double Beat(FC85Shot s)
	{
		if (camBeat <= 0 || !(s.sweep || s.arcSec > 0 || s.kind == FC85Shot.KIND_ORBIT)) return 1;
		double c = FC85.ClockHeard();
		if (c < 0 || FC85.ClockBpm() <= 0) return 1;
		return 1 + camBeat * (1 - 2 * (c / 24 - floor(c / 24)));
	}

	void Tick()
	{
		if (flying)
		{
			FlyTick();
			return;
		}
		if (cycle.Size() > 0 && level.maptime >= cycleNext)
		{
			Cut(cycle[cycleIdx % cycle.Size()]);
			cycleIdx++;
			cycleNext = level.maptime + cycleTics;
		}
		double sp = vjSpeed > 0 ? vjSpeed : 1.;
		if (cur) cur.clock += sp * Beat(cur.shot) / TICRATE;
		if (prev) prev.clock += sp * Beat(prev.shot) / TICRATE;
		if (cur) Apply(false);
	}

	void Apply(bool snap)
	{
		PlayerInfo p = players[consoleplayer];
		if (!p.mo || !cur) return;
		if (!pa) pa = new("FC85Pose");
		if (!pb) pb = new("FC85Pose");
		Eval(cur, pa);
		Vector3 pos = pa.pos;
		double ang = pa.ang, pit = pa.pit, roll = pa.roll, fov = pa.fov;
		bool blending = prev && level.maptime - blendStart < blendTics;
		if (blending)
		{
			Eval(prev, pb);
			double u = Ease(FC85Shot.EASE_SMOOTH, (level.maptime - blendStart) / double(blendTics));
			pos = pb.pos + (pos - pb.pos) * u;
			ang = pb.ang + Actor.deltaangle(pb.ang, ang) * u;
			pit = pb.pit + (pit - pb.pit) * u;
			roll = pb.roll + Actor.deltaangle(pb.roll, roll) * u;
			fov = pb.fov + (fov - pb.fov) * u;
		}
		else prev = null;

		// カメラが人に重なる間は、人を描かない（人の目へ混ぜる終わりに、人の絵の中を通る）
		let mo = p.mo;
		Vector3 rel = pos - mo.pos;
		mo.bInvisible = rel.xy.Length() < mo.radius + 24 && rel.z > -8 && rel.z < mo.height + 16;

		// 人の目で混ぜ終えたら、プレイヤーの視点そのものにする
		if (cur.shot.kind == FC85Shot.KIND_PERSON && !blending)
		{
			mo.bInvisible = false;
			if (usingCam || p.camera != p.mo)
			{
				p.camera = p.mo;
				usingCam = false;
			}
			return;
		}
		if (!cam) Init(pos);
		if (snap || !usingCam || fc85_cam_doom > 0)   // DOOM の文法では tic の間を補間しない
		{
			cam.TeleportMove(pos, false);
			cam.A_SetAngle(ang);
			cam.A_SetPitch(pit);
			cam.A_SetRoll(roll);
		}
		else
		{
			cam.SetOrigin(pos, true);
			cam.A_SetAngle(ang, SPF_INTERPOLATE);
			cam.A_SetPitch(pit, SPF_INTERPOLATE);
			cam.A_SetRoll(roll, SPF_INTERPOLATE);
		}
		double fs = fc85_fov_scale * (vjFov > 0 ? vjFov : 1.);   // VJ の画角は、画の幅（tan）に掛ける
		cam.CameraFOV = fs == 1.0 ? fov : clamp(2.0 * atan(tan(fov / 2.0) * fs), 5., 170.);   // ZScript の三角関数は度
		p.camera = cam;
		usingCam = true;
	}

	// 今の視点を、台本の key の行の形で返す（fc85campos）
	String PoseLine()
	{
		PlayerInfo p = players[consoleplayer];
		Actor v = usingCam && cam ? Actor(cam) : Actor(p.mo);
		if (!v) return "";
		double z = v == p.mo ? p.viewz : v.pos.z;
		double fov = v == p.mo ? p.FOV : v.CameraFOV;
		String s = String.Format("key %.0f %.0f %.0f %.1f %.1f fov=%.0f", v.pos.x, v.pos.y, z, Actor.Normalize180(v.angle), v.pitch, fov);
		if (abs(v.roll) > 0.05) s = s .. String.Format(" roll=%.1f", v.roll);
		return s;
	}
}
