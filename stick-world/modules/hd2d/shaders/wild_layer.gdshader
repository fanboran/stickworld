shader_type spatial;
// wild_layer.gdshader —— 野外多层 matte 层材质（树线/远林/山脊/花坡共用）。
//
// 与卡材质（card.gdshader）的区别：野外背景是**已烘好光**的整幅绘制层，不再吃
// 场景直射光/法线/阴影，只做四件事：
//   1. 横向重复采样（一层 quad 覆盖整张地图，纹理按 world 周期平铺，接缝由绘制
//      管线做环面复制）；
//   2. 材质级空气透视（atmos_color/mix/desat/contrast，与卡材质同义）；
//   3. 昼夜压色：night_mix 时向 night_tint 压暗偏冷；暖色像素（灯笼/透光叶）
//      按 warm_glow 提亮，夜里灯还亮着；
//   4. alpha 由绘制图直接给出（树冠/坡沿是软边，不做 alpha_cut 硬裁）。
//
// 不做 depth_draw：所有层都是透明面片，深度只读不写，避免后层把前层裁掉。
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform float uv_repeat : hint_range(1.0, 16.0) = 1.0;
uniform float uv_offset : hint_range(0.0, 1.0) = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_mul : hint_range(0.0, 1.0) = 1.0;
// 左右边缘渐隐（UV 单位，0 = 关）：墙外实心林带是单侧铺的窄条，靠墙一侧
// 需要淡出，避免在墙线上留一道垂直硬切。
uniform float edge_fade_left : hint_range(0.0, 0.5) = 0.0;
uniform float edge_fade_right : hint_range(0.0, 0.5) = 0.0;
// 材质级空气透视（与 card.gdshader 同参数名/同顺序）
uniform vec3 atmos_color : source_color = vec3(0.88, 0.73, 0.58);
uniform float atmos_mix : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_desat : hint_range(0.0, 1.0) = 0.0;
uniform float atmos_contrast : hint_range(0.0, 1.0) = 0.0;
// 昼夜：day=0 / night=1；night_tint 是夜色乘色；warm_glow 提亮暖色像素
uniform float night_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night_tint : source_color = vec3(0.32, 0.40, 0.62);
uniform float warm_glow : hint_range(0.0, 3.0) = 0.0;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

void fragment() {
	vec4 base = texture(albedo_tex, vec2(UV.x * uv_repeat + uv_offset, UV.y));
	if (base.a < 0.004) {
		discard;
	}
	vec3 col = base.rgb;
	// 材质空气透视：降饱和 → 压对比抬暗部 → 向天/地平线色混合
	float lum0 = dot(col, LUMA);
	col = mix(col, vec3(lum0), atmos_desat);
	col = mix(col, vec3(0.5), (0.5 - lum0) * atmos_contrast);
	col = mix(col, atmos_color, atmos_mix);
	// 夜压：整体偏冷压暗；暖色像素保留并微提亮（灯笼/透光叶）
	float warm = clamp((col.r - col.b) * 2.2, 0.0, 1.0)
			* smoothstep(0.35, 0.85, lum0);
	vec3 night_c = col * night_tint;
	night_c += col * warm * (0.55 + warm_glow * 0.45);
	col = mix(col, night_c, night_mix);
	col += vec3(1.0, 0.72, 0.42) * warm * warm_glow * night_mix * 0.35;
	ALBEDO = col * tint;
	// edge_fade 为 0 时不能进 smoothstep（edge0==edge1 未定义），显式走 1
	float edge = 1.0;
	if (edge_fade_left > 0.0001) {
		edge *= smoothstep(0.0, edge_fade_left, UV.x);
	}
	if (edge_fade_right > 0.0001) {
		edge *= smoothstep(0.0, edge_fade_right, 1.0 - UV.x);
	}
	ALPHA = base.a * alpha_mul * edge;
}
