shader_type spatial;
// char3d_proc_capsule.gdshader —— 程序化 3D 火柴人解析 SDF 胶囊 / 圆形着色器。
//
// 1:1 复刻网页示例火柴人（stickman_3d_proto.html）的视觉语义，同时实现千人级
// 单 DrawCall MultiMesh 实例化性能（零贴图烘焙、零隐藏 SubViewport、零 Skeleton2D）：
// - INSTANCE_CUSTOM.x = half_len_ratio = half_len / (half_len + radius)（0 = 圆形头）
// - INSTANCE_CUSTOM.y = radius_ratio   = radius / (half_len + radius)（1 = 圆形头）
// - INSTANCE_CUSTOM.z = shade_strength（0 = 描边白边无高光；>0 = 左上冷灰蓝高光带）
// - INSTANCE_CUSTOM.w = inner_cap_mask（Bit0: 起点根部柔化高光；Bit1: 终点柔化高光）
//
// 抗锯齿：基于屏幕空间导数 fwidth(dist) 解析平滑，任意缩放倍率下白边与肢体均连续锐利。
render_mode blend_mix, cull_disabled, depth_draw_always, unshaded;

// 网页同款左上受光高光色：rgba(155, 168, 200, 0.58 * shadeStrength)（转线性域近似）
const vec3 HIGHLIGHT_COLOR = vec3(0.328, 0.391, 0.578);
// 屏幕左上受光方向（对应网页向右下偏移 ox=0.42*r, oy=0.34*r 的反方向）
const vec2 LIGHT_DIR_2D = vec2(-0.777, 0.629);

varying vec4 v_custom;
varying vec2 v_axis_x;
varying vec2 v_axis_y;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	// 提取该胶囊在世界 XY 平面上的朝向基，用于将局部 2D 法线转回世界 2D 计算统一左上高光
	vec3 wx = (MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz;
	vec3 wy = (MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	float lx = max(length(wx.xy), 1e-5);
	float ly = max(length(wy.xy), 1e-5);
	v_axis_x = wx.xy / lx;
	v_axis_y = wy.xy / ly;
}

void fragment() {
	float half_len = v_custom.x;
	float rad = max(v_custom.y, 1e-4);
	float shade = v_custom.z;

	// 将 UV [0,1]x[0,1] 映射到以胶囊中心为原点的等比局部坐标：
	// Quad 宽 = 2*(half_len + rad) 对应 X ∈ [-1, 1]；
	// Quad 高 = 2*rad 对应 Y ∈ [-rad, +rad]。
	vec2 p = vec2((UV.x - 0.5) * 2.0, (UV.y - 0.5) * 2.0 * rad);
	float clamped_x = clamp(p.x, -half_len, half_len);
	vec2 q = vec2(p.x - clamped_x, p.y);
	float dist = length(q) - rad;

	// 屏幕空间解析抗锯齿（远近缩放恒定 ~1px 柔边，不虚线、不锯齿）
	float aa = max(fwidth(dist), 0.0025);
	float mask = 1.0 - smoothstep(-aa, aa, dist);
	if (mask <= 0.004) {
		discard;
	}

	vec3 col = COLOR.rgb;
	if (shade > 0.01) {
		// 局部 2D 单位法线 -> 世界 2D 法线
		vec2 n_local = q / max(length(q), 1e-5);
		vec2 n_world = normalize(v_axis_x * n_local.x + v_axis_y * n_local.y);
		float ndl = dot(n_world, LIGHT_DIR_2D);
		// 仅在左上外缘形成平滑高光带（对应网页剪影右下偏移 0.42*r 抠除后的宽度）
		float radial_t = clamp(length(q) / rad, 0.0, 1.0);
		float rim = smoothstep(0.46, 0.72, radial_t) * smoothstep(0.18, 0.52, ndl);
		// 关节连接端柔化高光，避免肢体根部交叠处出现双高光割裂
		float cap_fade = 1.0;
		int cap_bits = int(v_custom.w + 0.5);
		if ((cap_bits & 1) != 0 && half_len > 0.01) {
			cap_fade *= smoothstep(-half_len - rad * 0.2, -half_len + rad * 0.65, p.x);
		}
		if ((cap_bits & 2) != 0 && half_len > 0.01) {
			cap_fade *= smoothstep(half_len + rad * 0.2, half_len - rad * 0.65, p.x);
		}
		float hl_alpha = clamp(0.58 * shade * rim * cap_fade, 0.0, 0.75);
		col = mix(col, HIGHLIGHT_COLOR, hl_alpha);
	}

	ALBEDO = col;
	ALPHA = mask * COLOR.a;
}
