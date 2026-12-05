extends RefCounted
## hd2d_atmosphere.gd —— HD-2D 大气单一真相源（纯静态，零场景依赖）。
##
## 职责：按时段（现行 day/night；dusk 预留）给出一份完整的大气剖面——
##   天空色 / 环境光 / 雾 / 主光 / 补光 / 街灯 / 卡窗光参数 / 色彩分级 post / DOF 常量。
## 光照域 hd2d_light_rig 只消费本文件，不再在 _apply_light 里写色彩与能量字面量；
## 摆街域的背景距离染色 BG_TINTS 也在这里（P1 维持现状，P2 换材质空气透视参数后退役）。
##
## 行为等价纪律（P1）：本文件现有 day/night 剖面的每个数值与 hd2d_light_rig 旧实现
## 逐项相同，且“哪档写哪些键”也相同——例如夜档不重置 fog_density / fill 颜色、
## 不重置 Environment.glow_intensity/bloom（旧实现如此），剖面里就用“缺键=不写”
## 表达，避免重构顺手改掉跨档残留行为。P2 起才允许按新契约重排。
##
## 单一真相源边界：这里只管“是什么颜色/能量/参数”，不管怎么应用到节点——
## 应用顺序仍在 hd2d_light_rig._apply_light；Stage 级的材质空气透视参数在
## hd2d_stage_model + card.gdshader（P2 接）。

## 天幕色（HD-2D 贴图天幕；门面 SKY_BLUE/SKY_NIGHT 是这里的别名）
const DAY_SKY := Color(0.31, 0.47, 0.78)
const NIGHT_SKY := Color(0.03, 0.05, 0.12)

## 卡窗光染色（去黄暖白；P1 维持）
const CARD_GLOW_TINT := Color(1.0, 0.90, 0.78)
## 后景卡窗光相对前排倍率（后景窗火只做点缀）
const BG_GLOW_RATIO := 0.45

## 背景层距离染色（P1 现状；P2 改为每层材质空气透视参数）
const BG_TINTS: Array = [
	Color(0.80, 0.84, 0.93), Color(0.85, 0.885, 0.945), Color(0.90, 0.925, 0.96),
]

## 建世界时的 Environment 基线（开深雾 / 辉光基线；随后 _apply_light 按档覆盖）。
## 注意 fog_enabled=true 只是建世界初值——现行昼/夜两档都会把它置 false；
## 是否保留雾由剖面决定，P2 的 horizon 微雾不从这里重新开全局雾。
const BASE_ENV := {
	"background_color": DAY_SKY,
	"glow_intensity": 0.85,
	"glow_bloom": 0.10,
	"glow_hdr_threshold": 1.05,
	"fog_enabled": true,
	"fog_depth_begin": 36.0,
	"fog_depth_end": 92.0,
	"fog_density": 0.72,
}

## DOF 档常量（远焦起点按相机世界线逐帧算，不在这里）
const DOF_NEAR_ENABLED := false
const DOF_NEAR_DISTANCE := 24.0
const DOF_NEAR_TRANSITION := 10.0
const DOF_FAR_TRANSITION := 20.0
const DOF_BLUR_AMOUNT := 0.08


## 远景卡空气透视色（cards/hd2d_far_cards.apply_light 写进 card.gdshader 的大气色）：昼档向天际的
## 淡蓝灰靠、夜档向月夜的暗蓝灰靠——与天幕色同族，远处墙体读作退到天边
const FAR_HAZE_DAY := Color(0.72, 0.79, 0.90)
const FAR_HAZE_NIGHT := Color(0.16, 0.20, 0.30)


static func far_haze(mode: String) -> Color:
	return FAR_HAZE_NIGHT if mode == "night" else FAR_HAZE_DAY


static func base_env() -> Dictionary:
	return BASE_ENV.duplicate(true)


## 该时段的大气剖面。未知 mode 回落到 day（与旧 _apply_light 的 match 默认分支一致）。
## 键缺省语义：
##   · fog 只有 enabled 必有；density/light_color/depth_begin/depth_end 缺 = 不写
##   · fill 只有 energy 必有；color/rotation 缺 = 不写
##   · glow_intensity/bloom 只在夜档出现（旧实现昼档不重置）
static func profile(mode: String) -> Dictionary:
	if mode == "night":
		return _night_profile()
	return _day_profile()


static func _day_profile() -> Dictionary:
	return {
		"sky": DAY_SKY,
		"ambient_color": Color(0.64, 0.71, 0.86),
		"ambient_energy": 0.58,
		"fog": {
			"enabled": false,
			"density": 0.06,
			"light_color": Color(0.84, 0.89, 0.96),
			"depth_begin": 55.0,
			"depth_end": 160.0,
		},
		"sun": {
			"color": Color(1.0, 0.95, 0.83),
			"energy": 1.10,
			"rotation": Vector3(deg_to_rad(-46.0), deg_to_rad(-62.0), 0.0),
		},
		"fill": {
			"color": Color(0.70, 0.80, 1.0),
			"energy": 0.12,
			"rotation": Vector3(deg_to_rad(-16.0), deg_to_rad(118.0), 0.0),
		},
		"glow": 0.0,
		"lamp": 0.0,
		"night_mix": 0.0,
		"night_comp": 0.0,
		"glow_tint": CARD_GLOW_TINT,
		"bg_glow_ratio": BG_GLOW_RATIO,
		# 野外雾幕/背景层色（wild_haze / wild_layer 共用；城市不消费）
		"wild": {
			"haze_top": Color(0.400, 0.320, 0.270),
			"haze_mid": Color(0.680, 0.540, 0.420),
			"haze_low": Color(0.820, 0.680, 0.540),
			"night_haze_top": Color(0.043, 0.067, 0.125),
			"night_haze_mid": Color(0.090, 0.140, 0.230),
			"night_haze_low": Color(0.165, 0.200, 0.275),
			"atmos": Color(0.820, 0.680, 0.540),
			"night_tint": Color(0.30, 0.38, 0.60),
			"ridge_tint": Color(1.0, 0.97, 0.93),
			"ridge_far_tint": Color(1.0, 0.93, 0.88),
			"warm_glow": 0.0,
			"post": {
				"exposure": 1.02, "contrast": 1.04, "saturation": 1.05,
				"vig_strength": 0.34, "vig_inner": 0.52, "vig_outer": 1.08,
				"lift": Color(0.012, 0.010, 0.012),
				"gain": Color(1.0, 0.996, 0.988),
				"tilt_level": 0.0,
			},
		},
		"post": {
			"tilt_level": 0.0, "tilt_radius": 7.0, "tilt_center": 0.72,
			"tilt_band": 0.17, "tilt_feather": 0.24,
			"vig_strength": 0.28, "vig_inner": 0.55, "vig_outer": 1.10,
			"exposure": 1.14, "contrast": 1.02, "saturation": 1.18,
			"lift": Color(0.024, 0.022, 0.024), "gain": Color(1.0, 0.996, 0.986),
			"split": 1.0,
		},
	}


static func _night_profile() -> Dictionary:
	return {
		"sky": NIGHT_SKY,
		"ambient_color": Color(0.60, 0.68, 0.90),
		"ambient_energy": 0.42,
		# 夜档只关雾、不重置密度/颜色/距离（旧实现如此；跨档残留由昼档复位）
		"fog": {"enabled": false},
		# 夜档 Environment 辉光档（昼档不写这两个键）
		"glow_intensity": 0.9,
		"glow_bloom": 0.08,
		"sun": {
			"color": Color(0.62, 0.72, 1.0),
			"energy": 0.15,
			"rotation": Vector3(deg_to_rad(-62.0), deg_to_rad(140.0), 0.0),
		},
		# 夜档只调补光能量，不改颜色/方向
		"fill": {"energy": 0.03},
		"glow": 0.7,
		"lamp": 1.3,
		"night_mix": 1.0,
		"night_comp": 0.6,
		"glow_tint": CARD_GLOW_TINT,
		"bg_glow_ratio": BG_GLOW_RATIO,
		"wild": {
			"haze_top": Color(0.043, 0.067, 0.125),
			"haze_mid": Color(0.090, 0.140, 0.230),
			"haze_low": Color(0.165, 0.200, 0.275),
			"night_haze_top": Color(0.043, 0.067, 0.125),
			"night_haze_mid": Color(0.090, 0.140, 0.230),
			"night_haze_low": Color(0.165, 0.200, 0.275),
			"atmos": Color(0.135, 0.165, 0.235),
			"night_tint": Color(0.30, 0.38, 0.60),
			"ridge_tint": Color(0.55, 0.62, 0.78),
			"ridge_far_tint": Color(0.62, 0.68, 0.84),
			"warm_glow": 1.10,
			"post": {
				"exposure": 1.0, "contrast": 1.04, "saturation": 1.0,
				"vig_strength": 0.50, "vig_inner": 0.52, "vig_outer": 1.08,
				"tilt_level": 0.0,
			},
		},
		"post": {
			"tilt_level": 0.0, "tilt_radius": 7.0, "tilt_center": 0.72,
			"tilt_band": 0.17, "tilt_feather": 0.24,
			"vig_strength": 0.50, "vig_inner": 0.55, "vig_outer": 1.10,
			"exposure": 1.08, "contrast": 1.02, "saturation": 1.02,
			"lift": Color(0.008, 0.010, 0.022), "gain": Color(1.0, 0.996, 0.986),
			"split": 1.0,
		},
	}
