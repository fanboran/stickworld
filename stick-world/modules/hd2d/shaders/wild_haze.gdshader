shader_type spatial;
// wild_haze.gdshader —— 野外地平线雾幕（天幕替代层）。
//
// 野外是密林，参考图的“天空”其实是暖色雾墙：上褐、中粉、近地平线米黄。
// 这张 quad 放在所有 matte 层之后（z 最远），不透光地盖住天空，保证：
//   · 白桦/远林永远衬在暖雾上，不衬在蓝色天幕上；
//   · 拉远到最小缩放档时上方仍是雾，不会露出天幕蓝条；
//   · 昼/夜两档色由 hd2d_atmosphere 的 wild 剖面给，shader 只做插值与极慢漂移。
//
// 噪声用两层 value noise 的 fbm，横向平铺、随时间极慢漂移——远雾几乎不动，
// 只作为“空气在呼吸”的低频变化，不做云。
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform vec3 top_color : source_color = vec3(0.49, 0.37, 0.31);
uniform vec3 mid_color : source_color = vec3(0.73, 0.54, 0.42);
uniform vec3 low_color : source_color = vec3(0.88, 0.72, 0.56);
uniform vec3 night_top : source_color = vec3(0.045, 0.065, 0.11);
uniform vec3 night_mid : source_color = vec3(0.09, 0.12, 0.19);
uniform vec3 night_low : source_color = vec3(0.16, 0.18, 0.25);
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float drift : hint_range(0.0, 0.2) = 0.012;
uniform float noise_amt : hint_range(0.0, 0.2) = 0.045;


float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 3; i++) {
		v += vnoise(p) * a;
		p = p * 2.03 + vec2(17.1, 9.7);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	// 天幕 quad 是相机子节点：UV.y=1 底（地面远端附近）、0 顶。
	// 低处米黄 → 中段粉 → 顶部褐；地面会盖住下半屏，可见的只有地平线以上。
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	vec3 day_col = h < 0.45
			? mix(low_color, mid_color, smoothstep(0.0, 0.45, h))
			: mix(mid_color, top_color, smoothstep(0.45, 1.0, h));
	vec3 night_col = h < 0.45
			? mix(night_low, night_mid, smoothstep(0.0, 0.45, h))
			: mix(night_mid, night_top, smoothstep(0.45, 1.0, h));
	vec3 col = mix(day_col, night_col, night_mix);
	// 低频雾纹：横向平铺（UV.x 取 fract），随时间极慢漂移
	float n = fbm(vec2(UV.x * 6.0 + TIME * drift, h * 3.0));
	col *= 1.0 + (n - 0.5) * noise_amt * 2.0;
	ALBEDO = col;
}
