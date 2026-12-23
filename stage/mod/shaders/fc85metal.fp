// fc85 の音の球の金属の面（DR-020 [P]。trials/uzdoom/viz_models.py が書く models/viz/gldefs.txt が絵 F8VB<型> に掛ける）。
//
// 面の向きは、画素の世界の位置の微分から取る。骨で歪んだ後の面ごとの平らな向きになるので、球が歪むと面ごとの映り込みが
// 替わる（ローポリの金属）。見る向きをその面で返した向きに映る作り物の景色を、絵の色（金属の色と汚れ）で掛ける。縁ほど
// よく映る（フレネル）。
//   ENV_HELL  地獄の照り返し：上は灰色、横は暗い煤の色、真下だけ溶岩の赤橙（ゆらぐ）、地平に細い橙の帯、回る赤い灯
//             （舞台の天井の赤い輪の灯に合わせて）
//   （なし）  明るいスタジオ：上が白く下が暗い、地平の明かりの帯、回る四角い明かり
//   EMBER     熾火（グラデーションの型）：暗い地に、映り込みの明るい所（真下の溶岩、地平の帯、上と下の輪の回る灯）だけが
//             その面の色で光る。光りの強さは音で、ZScript が物の明るさ（LightLevel）に入れて渡す（ソフトウェアの明かりの
//             型なら uLightLevel、ほかは vColor）
//   LIFT      熾火の地と光りを少し明るく（fire）
// どの型も明かりを打ち消して、いつも明るく描く（material.Bright）。
//   PALETTE   最後に色を DOOM の 256 色のパレットに落とす（paletteLut。viz_models.py が Freedoom の PLAYPAL から書く。
//             RGB 各 32 段、x = 青 × 32 + 赤、y = 緑）
// 世界の座標は GL の向き（y が上）。timer は秒。

vec3 FC85Env(vec3 r)
{
	float up = r.y;
	float az = atan(r.z, r.x);
	float a = az + timer * 0.35;
#ifdef ENV_HELL
	float flick = 0.85 + 0.1 * sin(timer * 7.3) + 0.05 * sin(timer * 17.9 + az * 3.0);
	vec3 top = vec3(0.62, 0.60, 0.57), mid = vec3(0.30, 0.28, 0.26), low = vec3(0.12, 0.10, 0.09);
	vec3 lava = vec3(1.0, 0.40, 0.08) * flick;
	vec3 c = up > 0.0 ? mix(mid, top, smoothstep(0.0, 0.7, up)) : mix(mid, low, smoothstep(0.0, -0.3, up));
	c = mix(c, lava, smoothstep(-0.45, -0.8, up));
	c += vec3(0.95, 0.5, 0.2) * 0.35 * exp(-pow((up - 0.03) / 0.035, 2.0));
	float lamps = smoothstep(0.84, 0.93, cos(a * 3.0)) * (1.0 - smoothstep(0.08, 0.16, abs(up - 0.55)));
	c += vec3(1.0, 0.12, 0.05) * lamps * 1.6;
#else
	vec3 top = vec3(0.78, 0.80, 0.86), mid = vec3(0.30, 0.31, 0.33), bot = vec3(0.05, 0.045, 0.04);
	vec3 c = up > 0.0 ? mix(mid, top, smoothstep(0.0, 0.8, up)) : mix(mid, bot, smoothstep(0.0, -0.35, up));
	c += vec3(1.0, 0.97, 0.92) * 1.1 * exp(-pow((up - 0.08) / 0.045, 2.0));
	float boxes = smoothstep(0.72, 0.86, cos(a * 2.0)) * (1.0 - smoothstep(0.18, 0.3, abs(up - 0.38)));
	c += vec3(1.0) * boxes * 1.4;
#endif
	return c;
}

#ifdef EMBER
float FC85Glow(vec3 r)
{
	float up = r.y;
	float az = atan(r.z, r.x);
	float a = az + timer * 0.35;
	float flick = 0.85 + 0.1 * sin(timer * 7.3) + 0.05 * sin(timer * 17.9 + az * 3.0);
	float g = smoothstep(-0.6, -0.92, up) * flick;
	g += 0.6 * exp(-pow((up - 0.03) / 0.03, 2.0));
	g += 1.2 * smoothstep(0.88, 0.95, cos(a * 3.0)) * (1.0 - smoothstep(0.06, 0.12, abs(up - 0.55)));
	g += 0.9 * smoothstep(0.9, 0.97, cos(az * 5.0 - timer * 0.9)) * (1.0 - smoothstep(0.05, 0.1, abs(up + 0.25)));
	return g;
}
#endif

#ifdef PALETTE
vec3 FC85Palette(vec3 c)
{
	vec3 i = floor(clamp(c, 0.0, 1.0) * 31.0 + 0.5);
	vec2 uv = vec2((i.b * 32.0 + i.r + 0.5) / 1024.0, (i.g + 0.5) / 32.0);
	return textureLod(paletteLut, uv, 0.0).rgb;
}
#endif

void SetupMaterial(inout Material material)
{
	vec4 tint = getTexel(vTexCoord.st);
	vec3 p = pixelpos.xyz;
	vec3 n = normalize(cross(dFdx(p), dFdy(p)));
	vec3 v = normalize(uCameraPos.xyz - p);
	if (dot(n, v) < 0.0) n = -n;
	vec3 r = reflect(-v, n);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	vec3 f = tint.rgb + (1.0 - tint.rgb) * pow(1.0 - ndv, 5.0) * 0.8;
	vec3 env = FC85Env(r);
	vec3 c = env * f;
#ifdef EMBER
	float heat = uLightLevel >= 0.0 ? uLightLevel : max(vColor.r, max(vColor.g, vColor.b));
	float lum = dot(env, vec3(0.30, 0.59, 0.11));
	vec3 hue = tint.rgb / max(max(tint.r, tint.g), max(tint.b, 0.04));
#ifdef LIFT
	const float BASE0 = 0.14, BASE1 = 0.4, GLOW0 = 0.25, GLOWK = 0.85;
#else
	const float BASE0 = 0.06, BASE1 = 0.22, GLOW0 = 0.1, GLOWK = 0.75;
#endif
	float g = min(FC85Glow(r) * (GLOW0 + 1.3 * heat), 1.3);
	c = tint.rgb * (BASE0 + BASE1 * lum) + hue * g * GLOWK;
#endif
#ifdef PALETTE
	c = FC85Palette(c);
#endif
	material.Base = vec4(c, tint.a);
	material.Bright = vec4(1.0);
}
