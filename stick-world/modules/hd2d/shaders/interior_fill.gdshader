shader_type spatial;
// interior_fill.gdshader —— 内景补缝衬底（宽檐窄墙卡的室内暗墙）
//
// 用途：内景 _back PNG 按卡格宽缩入后，两侧/顶部会露出卡口缝隙。衬一块
// 自上而下的室内墙渐变（上暗 → 中段暖 → 下暗），缝里读作"房间深处"而不是
// 天空/背景。只在卡前墙化开或窗格透光时可见（卡实体态写深度整片遮挡）。
//
// 不参与光照（unshaded）：衬底是"烘焙房间的延续"，吃场景光会在夜里变成
// 发亮平板。夜档经 interior_night 压冷压暗（与内景 _back 同一夜版口径），
// 灯照效果由前方内景 PNG 的暖光负责。
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform vec3 top_color : source_color = vec3(0.145, 0.125, 0.115);
uniform vec3 mid_color : source_color = vec3(0.235, 0.185, 0.140);
uniform vec3 bottom_color : source_color = vec3(0.105, 0.092, 0.085);
uniform float interior_night : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// UV.y：0=顶 1=底；三段线性渐变（中段暖 = 火光/窗光在墙上的漫反射）
	float v = UV.y;
	vec3 c = v < 0.55
			? mix(top_color, mid_color, smoothstep(0.0, 0.55, v))
			: mix(mid_color, bottom_color, smoothstep(0.55, 1.0, v));
	// 左右收边压暗：平面补缝件最容易穿帮的是"一张平板"，压出侧墙阴影后
	// 读作有进深的房间内壁。
	float edge = smoothstep(0.0, 0.16, UV.x) * smoothstep(1.0, 0.84, UV.x);
	c *= mix(0.72, 1.0, edge);
	// 夜色：整体压冷压暗（约 0.55 亮度），中间暖段保留一点暖（室内灯）
	vec3 night_c = c * vec3(0.48, 0.52, 0.70) * 1.05;
	c = mix(c, night_c, interior_night);
	ALBEDO = c;
}
