shader_type spatial;
// char3d_body_opaque.gdshader —— 关节烘焙身体部件桶（几何两遍·裁决#24）。
//
// 是什么：预烘关节贴图图集（char_joint_atlas——rig 同款 Line2D 圆头线段/
// 40 边圆由引擎画布光栅化器烘出）采样出身体填充形状。每部件配一条描边行
// （加宽胶囊格位、白色实例色、沿法线垫后）；描边桶先画且不写深度，本桶
// 随后以 ZB_STROKE 覆盖环内区域，只在剪影外轮廓留下白线。跨角色/建筑
// 遮挡由本桶写入的真深度负责。
//
// 身体填充桶专用。描边桶走 char3d_body_stroke.gdshader 的连续覆盖率，
// 不再共用这里的 alpha 硬切：
//   · 填充桶 0.5——硬切边。填充边缘即描边的内边界：直通 alpha 的 mip
//     软坡（图集对屏幕 ~5× 过采样，minification 恒吃 2~3 级 mip）叠在
//     白描边上会显 2~3px 灰白镶边，切在 0.5 等覆盖率线上：内边界 crisp，
//     存活像素的残余坡宽 ~1 屏幕像素＝恰到好处的 AA。
// 实例色 = 真色（填充身体色，宿主已转线性域）× 光照 tint ×
// 渐隐 alpha。cutoff 只作用于贴图 ramp（t.a）——尸体淡出压 COLOR.a 时
// 形状不提前蒸发。
// blend_mix + depth_draw_always（部件写深度，跨角色/建筑遮挡交深度缓冲
// 判）+ cull_disabled 容纳朝向镜像的绕序翻转。INSTANCE_CUSTOM = 格位
// UV 子矩形（off.xy + size.zw，vertex 内建经 varying 带入 fragment——
// spatial 的 INSTANCE_CUSTOM 仅 vertex 可用，见交接档 §二b-5）。
render_mode blend_mix, cull_disabled, depth_draw_always, unshaded;

uniform sampler2D atlas_tex : filter_linear_mipmap, repeat_disable;
uniform float edge_cutoff = 0.004;

varying vec4 slot_uv;

void vertex() {
	slot_uv = INSTANCE_CUSTOM;
}

void fragment() {
	vec4 t = texture(atlas_tex, slot_uv.xy + UV * slot_uv.zw);
	if (t.a <= edge_cutoff) {
		discard;
	}
	ALBEDO = t.rgb * COLOR.rgb;
	ALPHA = t.a * COLOR.a;
}
