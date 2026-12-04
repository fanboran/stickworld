shader_type spatial;
// wall_stone.gdshader —— 城墙族材质：砌石（三平面）/ 石板瓦 / 尖拱窗贴花，共用一份。
//
// 城墙不吃场景直射光：日光方向烘进"按面着色"（顶面最亮、朝阳面次之、侧面再次、
// 背面最暗），外观只由贴图 × tint × 面着色决定。旧实现是 StandardMaterial 吃场景光：
// 浅灰贴图 × 暖光 × 深色 tint 出来是一面橄榄墙，昼夜档一换又换一种颜色。
//
// 色彩空间：本管线里带 source_color 的采样器**不会**把贴图解码成线性（采样值按原值
// 进运算、输出时才转 sRGB），所以贴图在这里手工解码——画出来的颜色就是屏上看到的
// 颜色，暗部（树皮/砂浆/夜窗）保有浮点精度；tint / atmos_color / night_tint 则按
// 线性值直接给（hd2d_walls 里的常量已按屏上目标色反推）。
//
// 大气透视按**世界 z 连续渐变**（haze_z_near → haze_z_far 之间从 0 升到 haze_far）：
// 正交相机里没有透视缩小，"远"靠细节变细 + 露出的空地 + 这层按深度递增的压色；
// 同一份材质贴在后墙/沿线塔/门楼上，各自按所在的 z 自动拿到对应的 haze。
// 昼夜由 hd2d_walls.apply_light 写 night_mix / atmos_color / window_glow。
//
// finish：
//   0 砌石——中性灰错缝块料按世界坐标三平面投射（tile_units = 一张贴图铺几格），
//     垛口/压顶/墙身共用同一套世界网格，砌石行在墙身与垛口之间对缝续接；
//     顶面（走道）的砌石行顺着墙的走向铺，不横切走道；
//   1 石板瓦——按模型局部 y 分行的叠瓦（塔尖顶用）；
//   2 尖拱窗贴花——按 UV 采样、alpha 裁切露出墙身；蓝主导像素视为玻璃，夜档转暖光。

render_mode unshaded, shadows_disabled, fog_disabled;

uniform int finish : hint_range(0, 2) = 0;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform float tile_units : hint_range(1.0, 64.0) = 8.0;
uniform vec3 tint = vec3(1.0);
uniform float top_shade : hint_range(0.0, 2.0) = 1.3;
uniform float front_shade : hint_range(0.0, 2.0) = 0.84;
uniform float side_shade : hint_range(0.0, 2.0) = 0.70;
uniform float back_shade : hint_range(0.0, 2.0) = 0.58;
// 墙脚接地暗：世界 y 在 0..ao_height 内压暗 ao_strength
uniform float ao_height : hint_range(0.0, 16.0) = 0.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.0;
// finish 1：瓦行高（格）
uniform float row_height : hint_range(0.05, 2.0) = 0.3;
// finish 2：玻璃暖光强度（夜档写 1）
uniform float window_glow : hint_range(0.0, 2.0) = 0.0;
// 大气透视（按世界 z 渐变；atmos_color 为线性值）
uniform vec3 atmos_color = vec3(0.48, 0.59, 0.79);
uniform float haze_far : hint_range(0.0, 1.0) = 0.0;
uniform float haze_z_near : hint_range(-200.0, 200.0) = 30.0;
uniform float haze_z_far : hint_range(-200.0, 200.0) = -40.0;
uniform float atmos_desat : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_contrast : hint_range(0.0, 1.0) = 0.0;
// 昼夜：day=0 / night=1；night_tint 是夜色乘色（线性值）
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night_tint = vec3(0.30, 0.38, 0.60);

varying vec3 v_world_pos;
varying vec3 v_world_nrm;
varying vec3 v_local_pos;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 nrm = normalize(v_world_nrm);
	vec3 an = abs(nrm);
	vec3 col;
	float glass = 0.0;
	if (finish == 0) {
		vec3 p = v_world_pos / tile_units;
		vec3 w = pow(an, vec3(6.0));
		w /= max(w.x + w.y + w.z, 1e-4);
		vec3 tex = texture(albedo_tex, p.zy).rgb * w.x
				+ texture(albedo_tex, p.zx).rgb * w.y
				+ texture(albedo_tex, p.xy).rgb * w.z;
		float shade = an.y * top_shade + max(nrm.z, 0.0) * front_shade
				+ an.x * side_shade + max(-nrm.z, 0.0) * back_shade;
		col = srgb_to_linear(tex) * tint * shade;
	} else if (finish == 1) {
		float row = fract(v_local_pos.y / max(row_height, 0.001));
		// 每行底缘一道叠瓦阴影，往上提亮
		float seam = smoothstep(0.0, 0.22, row);
		float shade = 0.58 + 0.42 * (an.y * 0.85 + max(nrm.z, 0.0) * 0.45 + an.x * 0.35);
		// 朝左的坡面受光、朝右的背光：不然正交视角下尖顶两个可见坡面同色，读成一块平面三角
		shade *= mix(0.82, 1.08, step(nrm.x, 0.0));
		col = tint * shade * (0.80 + 0.20 * seam);
	} else {
		vec4 t = texture(albedo_tex, UV);
		ALPHA = t.a;
		ALPHA_SCISSOR_THRESHOLD = 0.5;
		// 玻璃 = 蓝主导像素（石框是奶白暖色）
		glass = step(t.r * 1.3 + 0.02, t.b);
		col = srgb_to_linear(t.rgb) * tint;
	}
	// 墙脚接地暗
	col *= 1.0 - ao_strength * (1.0 - smoothstep(0.0, max(ao_height, 0.001), v_world_pos.y));
	// 大气透视：降饱和 → 压对比抬暗部 → 向天际色混合；强度按世界 z 连续渐变。
	// 抬暗部的系数给得很小：深暖灰墙身的线性亮度只有 ~0.1，向 0.5 每混 0.1 就亮一倍
	float k = pow(clamp((haze_z_near - v_world_pos.z) / max(haze_z_near - haze_z_far, 0.001), 0.0, 1.0), 0.8);
	float lum0 = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(col, vec3(lum0), atmos_desat * k);
	col = mix(col, vec3(0.5), (0.5 - lum0) * atmos_contrast * k);
	col = mix(col, atmos_color, haze_far * k);
	// 夜压：整体向 night_tint 压暗偏冷；玻璃转暖光（HDR 过辉光阈值，夜里窗是亮的）
	col = mix(col, col * night_tint, night_mix);
	col = mix(col, vec3(1.0, 0.76, 0.44) * 1.35, glass * window_glow * night_mix);
	ALBEDO = col;
}
