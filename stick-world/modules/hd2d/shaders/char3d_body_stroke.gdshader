shader_type spatial;
// char3d_body_stroke.gdshader —— HD-2D 角色白描边桶的连续覆盖率着色。
//
// 为什么独立成桶材质：身体填充可以用 alpha hard-cutoff，白描边不能。
// 战场档把角色缩到约 38px 高时，1px 级白环经 mip 均值后 alpha 常低于
// 0.5；旧两桶共用 `if (t.a <= edge_cutoff) discard`，环在缩小时逐像素
// 被丢弃，表现就是「白边断成虚线」，放大回原生分辨率又恢复。
//
// 本桶保留 mip 采样，但不硬切 alpha：把 mip 覆盖率直接当透明度，并给
// 低覆盖像素一点增益，缩小时是连续、较淡的线，而不是有/无二值的点串。
// 描边桶不写深度；身体填充桶随后按 ZB_STROKE 覆盖环内部分，跨角色遮挡
// 仍由身体桶的真深度负责。
render_mode blend_mix, cull_disabled, depth_draw_never, unshaded;

uniform sampler2D atlas_tex : filter_linear_mipmap, repeat_disable;
uniform float coverage_gain = 1.35;

varying vec4 slot_uv;

void vertex() {
	slot_uv = INSTANCE_CUSTOM;
}

void fragment() {
	vec4 t = texture(atlas_tex, slot_uv.xy + UV * slot_uv.zw);
	// t.a 已经是 mip 后的形状覆盖率；保留连续值，不做二值裁切。
	float coverage = clamp(t.a * coverage_gain, 0.0, 1.0);
	ALBEDO = t.rgb * COLOR.rgb;
	ALPHA = coverage * COLOR.a;
}
