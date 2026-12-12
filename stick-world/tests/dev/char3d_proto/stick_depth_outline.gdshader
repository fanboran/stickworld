shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled;

// 屏幕空间深度跳变轮廓 Shader（挂于正交 Camera3D 前的全屏 Quad）
// 原理：
// - 肩/胯/颈/头/肘/膝等连续相连部位的相邻像素深度差极小（< depth_threshold） -> 零描边、100% 无缝融合！
// - 角色外剪影（角色 vs 背景）以及前后肢交叉遮挡（如前臂摆过躯干前方，深度跳变 > depth_threshold） -> 清晰锐利白描边！
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform vec3 outline_color : source_color = vec3(0.96, 0.97, 0.99);
uniform float outline_px : hint_range(0.5, 3.5) = 1.6;
uniform float depth_threshold : hint_range(0.001, 0.05) = 0.006;

float sample_linear_z(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 view_pos = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -view_pos.z / view_pos.w;
}

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	vec2 px = outline_px / VIEWPORT_SIZE;
	float zc = sample_linear_z(SCREEN_UV, INV_PROJECTION_MATRIX);
	float zl = sample_linear_z(SCREEN_UV + vec2(-px.x, 0.0), INV_PROJECTION_MATRIX);
	float zr = sample_linear_z(SCREEN_UV + vec2( px.x, 0.0), INV_PROJECTION_MATRIX);
	float zu = sample_linear_z(SCREEN_UV + vec2(0.0, -px.y), INV_PROJECTION_MATRIX);
	float zd = sample_linear_z(SCREEN_UV + vec2(0.0,  px.y), INV_PROJECTION_MATRIX);

	// 仅在前景向后景发生明显深度跳变处出白边（连续表面 Δz ≈ 0 不出边，彻底消除肩/胯/头/肘/膝接缝）
	float max_jump = max(max(zl - zc, zr - zc), max(zu - zc, zd - zc));
	float edge = smoothstep(depth_threshold * 0.6, depth_threshold * 1.4, max_jump);

	// 仅作用于角色所在前景深度带（避免给远景背景画白边）
	float fg_mask = step(zc, 25.0);
	vec3 base = texture(screen_tex, SCREEN_UV).rgb;
	ALBEDO = mix(base, outline_color, edge * fg_mask);
}
