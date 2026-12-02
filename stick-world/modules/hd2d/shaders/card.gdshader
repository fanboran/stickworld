shader_type spatial;
// card.gdshader —— HD-2D 原型：建筑纸片卡材质
//
// 复制自 tests/dev/proto_25d/card.gdshader（只读原目录，本目录独立改造）。
// 与原件一致的两条关键纪律（proto_25d 五条实测发现）：
//   1. albedo 亮度一阶差分伪造切空间法线 —— 平面卡只有靠这个才能吃真 3D 光照；
//   2. depth_prepass_alpha —— 深度/阴影 pass 也吃 ALPHA 裁剪，否则 quad 会投一块矩形黑影。
//
// 本原型新增：`alpha_cut` 可由运行时统一调，用于 A/B 对照"描边融合"式硬边 vs 软边。

// depth_prepass_alpha：深度预通道同样做 alpha 裁剪（消矩形影）。
// depth_draw_opaque：深度写在**不透明通道** —— 这是 HD-2D 遮挡正确性的地基：
//   建筑卡在不透明通道写深度，2D 角色 quad 在透明通道读深度测试 → 建筑挡角色天然成立。
render_mode cull_disabled, depth_draw_opaque, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D albedo_night_tex : source_color, filter_linear_mipmap;
uniform sampler2D glow_tex : source_color, filter_linear_mipmap;
// 窗玻璃掩码（运行时按 albedo 颜色键生成，白=玻璃；无内景卡绑定 1×1 黑图）。
// 用途：① 卡窗透光——把下段窗格 discard 掉，露出卡后的内景 _back 层；
// ② 夜窗发光——上段/无内景卡的玻璃按掩码加暖色自发光（"屋里点着灯"）。
uniform sampler2D window_mask : filter_linear;
uniform float window_reveal : hint_range(0.0, 1.0) = 0.0;
// 只透下段窗（UV.y 大于此值）：内景内容 bbox 只覆盖一层高，二层窗透出去是
// 天空/背景（穿帮），故上层窗保留玻璃 + 夜光。
uniform float window_reveal_v : hint_range(0.0, 1.0) = 0.62;
uniform float window_lit : hint_range(0.0, 1.0) = 0.0;
uniform vec2 tex_px = vec2(1024.0, 1024.0);
uniform float relief : hint_range(0.0, 40.0) = 9.0;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.4;
uniform float glow_energy : hint_range(0.0, 8.0) = 0.0;
uniform vec3 glow_tint : source_color = vec3(1.0, 0.90, 0.78);
uniform vec3 tint : source_color = vec3(1.0);
uniform float rough : hint_range(0.0, 1.0) = 0.85;
// 材质级空气透视（只给背景层/远景层用；前排卡默认全 0 = 零改动）：
//   atmos_color 当前时段的天/地平线色；atmos_mix 向该色混合比例；
//   atmos_desat 降饱和；atmos_contrast 压对比（抬暗部）。四件事按顺序做，
//   不与全局雾/DOF 抢职责——背景层靠它融进天空，horizon 微雾只管最远层。
uniform vec3 atmos_color : source_color = vec3(0.84, 0.89, 0.96);
uniform float atmos_mix : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_desat : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_contrast : hint_range(0.0, 1.0) = 0.0;
// 内景夜版调色（仅内景 _back 材质 =1）：日版内景没有夜版贴图，夜档按亮度/
// 色温就地分色——整体压冷压暗（夜色），暖亮像素保留并加自发光（灯光层次），
// 家具暗部再压一档靠伪法线剪影读形。0 = 常规卡（昼夜贴图混切不变）。
uniform float interior_night : hint_range(0.0, 1.0) = 0.0;
uniform float interior_warm : hint_range(0.0, 3.0) = 1.35;
// 日档内景补光：内景 quad 在卡后吃不到直射光，只靠 ambient 会偏暗；
// 用低强度 EMISSION 把烘进内景的白天亮度补回来（夜档归 0，走 interior_night）。
uniform float interior_comp : hint_range(0.0, 1.0) = 0.0;
// 夜版卡混合（创始人 2026-09-15：月光在 Blender 里烘亮）——night_mix=1 时整卡
// 换用月夜灯位烘的 <卡>_night.png（窗/火自发光已烘进去）。夜版缺失时运行时以
// 日版垫底，混不出差别（安全回退）。
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
// 夜档亮度补偿：夜观感已完整烘在卡里，夜间场景光只按"未烘焙几何"（地面/角色）
// 的需要给暗档冷光；卡侧用 EMISSION 把烘卡亮度补回 ≈1.0（否则烘卡被场景光
// 二次压暗，夜里照样黑）。日档恒 0。
uniform float night_comp : hint_range(0.0, 1.0) = 0.0;
// 底部台基裁剪（创始人 2026-09-15：地基上的浅灰台基整段删除）。0 = 不裁；
// 0.15 = 裁掉贴图底部 15% 高度（卡底贴地落位后，台基带会铺在楼脚前地面上，
// 读作"地基上一圈浅灰方形"，故按卡内容整段裁掉，墙体底缘=可视底=落地线）。
uniform float base_cut : hint_range(0.0, 0.45) = 0.0;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

// 日/夜版按 night_mix 混色采样（亮度差分法线必须吃同一份混色——否则夜档
// 法线还停在日版明暗上，烘进卡里的月光方向感就全丢了）
vec3 _samp(vec2 uv) {
	return mix(texture(albedo_tex, uv).rgb, texture(albedo_night_tex, uv).rgb, night_mix);
}

vec4 _samp_rgba(vec2 uv) {
	return mix(texture(albedo_tex, uv), texture(albedo_night_tex, uv), night_mix);
}

float _lum(vec2 uv) {
	return dot(_samp(uv), LUMA);
}

void fragment() {
	vec2 d = 1.0 / max(tex_px, vec2(2.0));
	// 底部台基整段删除（含其下的透明留白）：先于一切光照处理
	if (UV.y > 1.0 - base_cut) {
		discard;
	}
	vec4 base = _samp_rgba(UV);
	ALPHA = base.a;
	if (base.a < alpha_cut) {
		discard;
	}
	// 窗玻璃掩码：白 = 玻璃。掩码为 0 时下面两个分支全不生效（无内景卡安全）。
	float wmask = texture(window_mask, UV).r;
	// ① 下段窗格透光：discard 掉 = 不写深度，卡后内景 _back 层经深度测试露出。
	//    上段窗（二层）保留玻璃，避免透出天空/背景穿帮。
	if (window_reveal > 0.5 && wmask > 0.5 && UV.y > window_reveal_v) {
		discard;
	}
	vec3 col = base.rgb;
	if (interior_night > 0.001) {
		// 内景夜版：冷色环境压暗 + **只有亮暖像素**（炉火/灯池）保留并提亮，
		// 墙面/家具整体压到 1/3 左右的暗调——不做整块提亮，否则米色内墙会被
		// 推成一片发白的板（实测夜档整间屋子过曝）。暗部再压一档读家具剪影。
		float lum = dot(col, LUMA);
		float warm = clamp((col.r - col.b) * 3.0, 0.0, 1.0)
				* smoothstep(0.42, 0.85, lum);
		vec3 night_c = col * vec3(0.20, 0.24, 0.38);
		night_c += col * warm * interior_warm;
		night_c *= mix(0.68, 1.0, smoothstep(0.02, 0.42, lum));
		col = mix(col, night_c, interior_night);
		ALBEDO = col * tint;
	} else {
		// 材质级空气透视（背景/远景层；默认参数 0 → 与旧行为逐像素相同）：
		// ① 降饱和 ② 压对比抬暗部 ③ 向当前时段天/地平线色混合
		float lum0 = dot(col, LUMA);
		col = mix(col, vec3(lum0), atmos_desat);
		col = mix(col, vec3(0.5), (0.5 - lum0) * atmos_contrast);
		col = mix(col, atmos_color, atmos_mix);
		ALBEDO = col * tint;
	}
	// albedo 亮度差分 -> 切空间法线（TANGENT/BINORMAL 由 quad 的 UV 给出）
	float lx = _lum(UV + vec2(d.x, 0.0)) - _lum(UV - vec2(d.x, 0.0));
	float ly = _lum(UV + vec2(0.0, d.y)) - _lum(UV - vec2(0.0, d.y));
	vec3 n = normalize(vec3(-lx * relief, ly * relief, 1.0));
	NORMAL = normalize(TANGENT * n.x + BINORMAL * n.y + NORMAL * n.z);
	ROUGHNESS = rough;
	SPECULAR = 0.15;
	vec3 emis = texture(glow_tex, UV).rgb * glow_energy * glow_tint + _samp(UV) * night_comp;
	// ② 夜窗发光：玻璃掩码内的暖光（旧夜版卡窗是平涂色块，这里再叠一层
	//    暖白自发光让"屋里点着灯"读得出来）。日档 window_lit=0 不发光。
	emis += vec3(1.0, 0.78, 0.52) * wmask * window_lit * 0.55;
	emis += base.rgb * interior_comp;
	if (interior_night > 0.001) {
		float lum2 = dot(base.rgb, LUMA);
		float warm2 = clamp((base.rgb.r - base.rgb.b) * 3.0, 0.0, 1.0)
				* smoothstep(0.42, 0.85, lum2);
		emis += base.rgb * warm2 * 0.55 * interior_night;
	}
	EMISSION = emis;
}
