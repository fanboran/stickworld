shader_type spatial;
// kerb_contact.gdshader —— 路缘/台肩脚下的接触阴影带（只给城市街沿用）。
//
// 一条贴地窄面：靠路缘（z0）最浓，向路面（z1）渐隐。作用是给台面—路缘—路面
// 的转折补 AO，读作"台阶脚下有影"，而不是一条亮线直接切到石板路面上。
// 世界 z 计算 alpha，不依赖 UV 朝向；不写深度、不投阴影。
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform vec4 contact_color : source_color = vec4(0.02, 0.02, 0.03, 0.20);
uniform float z0 = 1.95;
uniform float z1 = 3.4;

varying float v_world_z;

void vertex() {
	v_world_z = (MODEL_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	float t = clamp((v_world_z - z0) / max(z1 - z0, 0.001), 0.0, 1.0);
	float a = contact_color.a * (1.0 - t) * (1.0 - t);
	ALBEDO = contact_color.rgb;
	ALPHA = a;
}
