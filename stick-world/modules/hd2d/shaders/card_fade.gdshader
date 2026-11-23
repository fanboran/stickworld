shader_type spatial;
// card_fade.gdshader —— 建筑卡"前墙化开"幽灵档（内景接线的淡出面）。
//
// 与 card.gdshader 同一套贴图与光照参数（亮度差分伪法线/夜版混切/base_cut），
// 差异只在渲染模式与 fade：
//   · render_mode 无 depth_prepass_alpha、depth_draw_never —— **整卡零深度**。
//     机制：卡常档走 card.gdshader（alpha 预通道写深度，挡住身后的内景 _back
//     层）；进交互区换装到本材质后深度消失，内景层经深度测试露出，卡本体以
//     fade×albedo alpha 混合为 30% 幽灵叠在内景之上（《建筑室内结构》§2.4
//     来源 1 契约：前墙 alpha 1.0→0.3 Tween 0.2s）。
//   · 不能只调 alpha：card.gdshader 的 scissor discard 吃最终 alpha，
//     0.3 < alpha_cut 0.4 会把整卡 discard 成不可见而非幽灵——淡出必须在
//     "不写深度"的渲染模式下做，故单开本材质（换装由 hd2d_interiors 域驱动）。
//
// 阴影：换装不关 cast_shadow——shadow pass 里本 shader 仍按 alpha 裁剪，
// 幽灵态建筑投影与实体态一致（屋顶影子保留，读感自然）。

render_mode cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D albedo_night_tex : source_color, filter_linear_mipmap;
uniform sampler2D glow_tex : source_color, filter_linear_mipmap;
// 窗玻璃掩码 + 夜窗暖光（与 card.gdshader 同名同义）。幽灵态不做窗格透光
// discard——整面前墙本来就在化开；只有夜光继续透出来（屋里点着灯）。
uniform sampler2D window_mask : filter_linear;
uniform float window_lit : hint_range(0.0, 1.0) = 0.0;
uniform vec2 tex_px = vec2(1024.0, 1024.0);
uniform float relief : hint_range(0.0, 40.0) = 4.5;
uniform float glow_energy : hint_range(0.0, 8.0) = 0.0;
uniform vec3 glow_tint : source_color = vec3(1.0, 0.90, 0.78);
uniform vec3 tint : source_color = vec3(1.0);
uniform float rough : hint_range(0.0, 1.0) = 0.85;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform float night_comp : hint_range(0.0, 1.0) = 0.0;
uniform float base_cut : hint_range(0.0, 0.45) = 0.0;
// 幽灵档透明度：1.0=与 card.gdshader 观感一致（换装瞬间无跳变），0.3=进屋契约档
uniform float fade : hint_range(0.0, 1.0) = 1.0;
// 檐口线（UV.y，0=卡顶）：只让檐口以下的前墙参与淡出，屋顶/山墙/烟囱保持不透明。
// 卡 PNG 是整栋一张（前墙+屋顶未拆），整卡 0.3 会让建筑像浮空盒子；按檐口分带后
// 读作"屋顶留着、前墙化开"的娃娃屋剖视（《建筑室内结构》§2.4 建议的运行时近似）。
uniform float eave_v : hint_range(0.0, 1.0) = 0.48;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
// 只裁近全透明底：幽灵态不再做 0.4 硬剪（软边直接按 fade 混合，轮廓完整）
const float GHOST_CUT = 0.04;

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
	if (UV.y > 1.0 - base_cut) {
		discard;
	}
	vec4 base = _samp_rgba(UV);
	// 檐口以上恒不透明；檐口以下按 fade 混合（软过渡 2% 卡高，避免硬切线）
	float wall_mask = smoothstep(eave_v - 0.02, eave_v + 0.02, UV.y);
	float a = base.a * mix(1.0, fade, wall_mask);
	if (a < GHOST_CUT) {
		discard;
	}
	ALPHA = a;
	ALBEDO = base.rgb * tint;
	float lx = _lum(UV + vec2(d.x, 0.0)) - _lum(UV - vec2(d.x, 0.0));
	float ly = _lum(UV + vec2(0.0, d.y)) - _lum(UV - vec2(0.0, d.y));
	vec3 n = normalize(vec3(-lx * relief, ly * relief, 1.0));
	NORMAL = normalize(TANGENT * n.x + BINORMAL * n.y + NORMAL * n.z);
	ROUGHNESS = rough;
	SPECULAR = 0.15;
	EMISSION = texture(glow_tex, UV).rgb * glow_energy * glow_tint + _samp(UV) * night_comp;
	float wmask = texture(window_mask, UV).r;
	EMISSION += vec3(1.0, 0.78, 0.52) * wmask * window_lit * 0.55;
}
