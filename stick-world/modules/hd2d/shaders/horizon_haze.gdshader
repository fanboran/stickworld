shader_type spatial;
// horizon_haze.gdshader —— 野外地平线微雾带（只给 horizon 层用）。
//
// 竖直 quad 的 alpha 按**世界 y** 从基线向上渐隐：基线（地平线）最浓，越往上
// 越透明。用世界 y 而不是 UV，避免 QuadMesh UV 朝向差异把雾带做成一条硬边白墙。
// 纯视觉、不写深度、不投阴影；颜色由脚本按 hd2d_atmosphere 的时段剖面写入。
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

uniform vec4 haze_color : source_color = vec4(0.72, 0.80, 0.92, 0.10);
// 雾带基线的世界 y（脚本写入 = tan(俯角) × 层 z，与地平线同线）
uniform float base_y = 0.0;
// 渐隐高度（格）：基线以上该高度处完全透明
uniform float fade_height = 13.0;

varying float v_world_y;

void vertex() {
	v_world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
}

void fragment() {
	float t = clamp((v_world_y - base_y) / max(fade_height, 0.001), 0.0, 1.0);
	// 底部留一点"贴地最浓、很快抬升"的曲线，读作地平线上的湿气而不是色块
	float a = haze_color.a * pow(1.0 - t, 1.7);
	ALBEDO = haze_color.rgb;
	ALPHA = a;
}
