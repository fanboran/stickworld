shader_type spatial;
// wall_contact.gdshader —— 墙脚接触阴影（贴地窄面，沿墙线向外渐隐）。
//
// 与 kerb_contact 同一读法，但梯度沿世界 x（墙线→街心/墙外），不依赖 UV 朝向；
// 只画在墙脚地面，不写深度、不投阴影。墙线在 x=wall_x，方向 side：
//   side = -1 → 阴影铺向 -x（+x 墙的内侧/街心）
//   side = +1 → 阴影铺向 +x（-x 墙的内侧，或 +x 墙的外侧）
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform vec4 contact_color : source_color = vec4(0.02, 0.02, 0.03, 0.22);
uniform float wall_x = 95.0;
uniform float side = -1.0;
uniform float fade = 2.2;

varying float v_world_x;

void vertex() {
	v_world_x = (MODEL_MATRIX * vec4(VERTEX, 1.0)).x;
}

void fragment() {
	float d = (v_world_x - wall_x) * side;
	float t = clamp(d / max(fade, 0.001), 0.0, 1.0);
	float a = contact_color.a * (1.0 - t) * (1.0 - t);
	ALBEDO = contact_color.rgb;
	ALPHA = a;
}
