// fc85comp.fp : DOOM の側の画に、コンポジットの映像信号らしい崩れを重ねる（DR-020 [P]。docs/impl/uzdoom-stage.md §10）。
// CompositeSim（回路の段で映像信号を計算する。ユーザーのリポジトリ）を写したものではなく、見た目の手がかり（色の帯の
// 狭さとにじみ、雪の雑音、同期の揺れ、行の裂け、垂直の流れ、ハムの帯）だけを安く描く近似。値はゲームの側
// （fc85_viz.zs の FC85Comp）が音と崩れから決めて tic ごとに渡す（GLDEFS の Uniform）。
//   amount  全体の掛かり（0〜1。0 で元の画）
//   noise   雪の雑音（0〜1）
//   jitter  水平の同期の揺れ（行ごとのずれと、ゆっくりした波。0〜1）
//   tear    行の裂け（上から下へ流れる帯の中の行を大きくずらす。0〜1）
//   roll    垂直の流れの位置（1 で 1 画面。ゲームの側が積む）
//   hum     ハムの帯（0〜1）
//   chroma  色のにじみ・ずれ・色相の揺れ（0〜1）
//   dots    輝度と色の混ざり（色の境目に並んで這う点と、細かい模様に付く偽の色。0〜1。いつも薄く乗せる分。DR-032）

float Hash(vec2 p)
{
	p = fract(p * vec2(443.897, 441.423));
	p += dot(p, p.yx + 19.19);
	return fract((p.x + p.y) * p.x);
}

vec3 ToYiq(vec3 c)
{
	return vec3(dot(c, vec3(0.299, 0.587, 0.114)), dot(c, vec3(0.596, -0.274, -0.322)), dot(c, vec3(0.211, -0.523, 0.312)));
}

vec3 ToRgb(vec3 y)
{
	return vec3(y.x + 0.956 * y.y + 0.621 * y.z, y.x - 0.272 * y.y - 0.647 * y.z, y.x - 1.106 * y.y + 1.703 * y.z);
}

// 横の帰線（画の外）は黒
vec3 Tex(float x, float y)
{
	if (x < 0.0 || x > 1.0) return vec3(0.0);
	return texture(InputTexture, vec2(x, y)).rgb;
}

void main()
{
	vec3 orig = texture(InputTexture, TexCoord).rgb;
	if (amount <= 0.001)
	{
		FragColor = vec4(orig, 1.0);
		return;
	}
	vec2 res = vec2(textureSize(InputTexture, 0));
	float t = InputTime;
	// 雑音の種は小さな数に保つ（大きな数を Hash に入れると float の桁が足りず、縦の縞になる）
	float frame = mod(floor(t * 59.94), 251.0);

	// 垂直の流れ：画が縦にずれ、つなぎ目に垂直の帰線の黒い帯が見える（流れが止まっていれば帯は出ない）
	float rf = fract(roll);
	float vy = fract(TexCoord.y + rf);
	float rolling = smoothstep(0.0, 0.01, min(rf, 1.0 - rf));
	float blank = rolling * (1.0 - smoothstep(0.06, 0.075, vy));
	float line = floor(vy * res.y);

	// 水平の同期の揺れ：行ごとの小さなずれ、ゆっくりした曲がり（ハムに引かれる）、流れる帯の中の大きな裂け
	float lj = Hash(vec2(line, frame)) - 0.5;
	float wob = sin(vy * 17.0 + t * 7.1) * 0.5 + sin(vy * 2.7 - t * 2.3);
	float dx = jitter * (lj * 0.006 + wob * 0.006) + hum * sin(vy * 6.2832 + t * 1.3) * 0.004;
	float band = 1.0 - fract(t * 0.41);
	float inBand = 1.0 - smoothstep(0.0, 0.07, abs(vy - band));
	dx += tear * inBand * (0.015 + Hash(vec2(line * 0.25, mod(floor(t * 15.0), 97.0))) * 0.09);
	float x = TexCoord.x + dx;

	// 帯の狭さ：輝度は少し、色は広くにじませ、右へずらす
	float px = 1.0 / res.x;
	float yv = ToYiq(Tex(x - px, vy)).x * 0.25 + ToYiq(Tex(x, vy)).x * 0.5 + ToYiq(Tex(x + px, vy)).x * 0.25;
	vec2 iq = vec2(0.0);
	float cw = (1.5 + 5.0 * chroma) * px;
	float shift = (0.5 + 3.5 * chroma) * px;
	for (int k = -3; k <= 3; k++) iq += ToYiq(Tex(x + shift + float(k) * cw, vy)).yz;
	iq /= 7.0;

	// 輝度と色は 1 本の線に混ざっている：色の境目が輝度に漏れて点が並び（ゆっくり這う）、細かい輝度は色に化ける。
	// 色副搬送波は 1 行に約 188 回（640 画素の画で約 3.4 画素ごと）、行ごとに半周ずれる
	if (dots > 0.0)
	{
		vec3 here = ToYiq(Tex(x, vy));
		float ph = x * 188.0 * 6.2832 + line * 3.14159 + floor(t * 15.0) * 1.5708;
		vec2 sc = vec2(cos(ph), sin(ph));
		float fine = here.x - yv;
		yv += dot(here.yz - iq, sc) * 0.55 * dots;
		iq += fine * sc * 1.8 * dots;
	}
	float hue = chroma * 0.7 * sin(t * 0.9 + vy * 1.5);
	iq = vec2(iq.x * cos(hue) - iq.y * sin(hue), iq.x * sin(hue) + iq.y * cos(hue));

	// 雪の雑音（横に長い粒）、色の雑音、ときどき走る明るい筋。雑音が強いと色が薄れる
	float n = Hash(vec2(floor(x * res.x * 0.5) + frame * 3.7, line + frame * 1.3)) - 0.5;
	yv += n * noise * 0.7;
	iq += (vec2(Hash(vec2(floor(x * res.x * 0.25) + frame * 5.1, line * 1.3 + frame)), Hash(vec2(line * 2.1 + 7.0 + frame, frame * 2.9 + floor(x * res.x * 0.125)))) - 0.5) * noise * 0.4;
	iq *= 1.0 - 0.6 * noise * noise;
	float streak = step(1.0 - 0.03 * noise, Hash(vec2(line, frame * 0.5 + 9.0)));
	yv += streak * Hash(vec2(floor(x * res.x / 6.0), frame)) * 0.7 * noise;

	// ハムの帯：ゆっくり上へ流れる明暗
	yv *= 1.0 - hum * 0.35 * (0.5 + 0.5 * sin((vy - t * 0.21) * 6.2832));

	yv *= 1.0 - blank;
	iq *= 1.0 - blank;
	vec3 c = clamp(ToRgb(vec3(yv, iq)), 0.0, 1.0);
	FragColor = vec4(mix(orig, c, clamp(amount, 0.0, 1.0)), 1.0);
}
