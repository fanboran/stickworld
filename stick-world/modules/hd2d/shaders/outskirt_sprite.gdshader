shader_type spatial;
// outskirt_sprite.gdshader —— 城郊孤树立面（alpha 裁切的不透明面片）。
//
// 与 wild_layer.gdshader 同一套"已烘光的绘制色 + 大气透视 + 夜色"参数，区别有两处：
//   1. 走不透明通道并写深度：树有正确的视深，景深模糊按树自己的远近算，而不是按它
//      身后地面的远近算（透明不写深度的面片会被身后的远景深度连带糊掉）；
//   2. 贴图在这里手工解码 sRGB→线性（本管线里 source_color 采样器不解码；wild 层的
//      matte 是按"原值即线性"的口径调出来的，孤树贴图按"画什么显什么"画，所以解码）。
// 夜档只有整体压色——孤树没有烘夜版贴图，靠 wild 层的灯笼与城里窗光给暖点。

render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform vec3 tint = vec3(1.0);
uniform vec3 atmos_color = vec3(0.48, 0.59, 0.79);   // 线性值
uniform float atmos_mix : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_desat : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_contrast : hint_range(0.0, 1.0) = 0.0;
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night_tint = vec3(0.30, 0.38, 0.60);

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	vec4 base = texture(albedo_tex, UV);
	ALPHA = base.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	vec3 col = srgb_to_linear(base.rgb);
	float lum0 = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(col, vec3(lum0), atmos_desat);
	col = mix(col, vec3(0.5), (0.5 - lum0) * atmos_contrast);
	col = mix(col, atmos_color, atmos_mix);
	col = mix(col, col * night_tint, night_mix);
	ALBEDO = col * tint;
}
