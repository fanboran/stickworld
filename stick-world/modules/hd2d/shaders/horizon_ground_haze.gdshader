shader_type spatial;
// horizon_ground_haze.gdshader —— 野外地平线的地面雾带（只给战场/资源图的地面远端用）。
//
// 横铺在地面远端的一条透明面：越靠地平线（far_z）越浓，向镜头方向（z 增大）渐隐。
// 作用是把"亮绿草地 → 天/山"的硬直边换成一条雾化过渡，而不是把整片草洗灰。
// 用世界 z 算 alpha（不依赖 UV 朝向）；不写深度、不投阴影，角色/单位正常叠在上面。
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform vec4 haze_color : source_color = vec4(0.72, 0.80, 0.92, 0.22);
// 雾最浓处的地面 z（战场地平线 = 0）
uniform float far_z = 0.0;
// 向镜头方向的渐隐长度（格）
uniform float fade_len = 16.0;

varying float v_world_z;

void vertex() {
	v_world_z = (MODEL_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	float t = clamp((v_world_z - far_z) / max(fade_len, 0.001), 0.0, 1.0);
	float a = haze_color.a * pow(1.0 - t, 1.8);
	ALBEDO = haze_color.rgb;
	ALPHA = a;
}
