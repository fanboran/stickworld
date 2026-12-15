class_name StickOutlineProfile
extends RefCounted
## 火柴人描边宽度的唯一口径。
##
## 2D 画布与 HD-2D 3D 桶的 rig px → 屏幕 px 换算不同，但共享同一套
## 「屏上最小可见宽度 / 特写世界宽下限 / 换档滞回」语义。描边宽不能再由
## 各渲染器各写一份常数，否则缩放变化时同一角色会出现粗细不一致。

## 描边单侧环带的目标屏宽（屏 px，双环视觉宽约为 2×）。
## 战场档角色极小，低于 2px 的环带经 mip 均值会被 alpha cutoff 吃掉。
const SCREEN_PX := 1.0
## 2D 画布设计世界宽（rig px）：zoom≥1 时保持肢体比例，不再按屏宽膨胀。
const WORLD_WIDTH_2D := 2.0
## HD-2D 特写世界宽锚（rig px）：3D 折算另乘 RIG_SCREEN×zoom。
const WORLD_WIDTH_HD2D := 1.5
## 1 rig px 在 zoom=1 时的屏幕像素（proc_stick_host.RIG_SCALE 同源）。
const RIG_SCREEN := 0.35625
## 描边档步（rig px）：关节图集要按像素烘形状，连续值必须量化。
const EFF_STEP := 0.5
## 换档滞回（rig px）：跨越档边界的抖动不得触发图集重烘。
const EFF_HYSTERESIS := 0.15
## 连续缩放时两次换档的最小间隔（ms）：防重烘风暴。
const EFF_MIN_INTERVAL_MS := 120


## 2D 画布：canvas_scale = 相机缩放 × rig 自身缩放。
static func canvas_world_width(canvas_scale: float) -> float:
	return maxf(WORLD_WIDTH_2D, SCREEN_PX / maxf(canvas_scale, 0.0001))


## HD-2D：cam_zoom 为玩家缩放，折算里含 RIG_SCREEN。
static func hd2d_rig_width(cam_zoom: float) -> float:
	return maxf(WORLD_WIDTH_HD2D,
			SCREEN_PX / (RIG_SCREEN * maxf(cam_zoom, 0.05)))


## 带滞回的量化：raw 在当前档的「半步 + 滞回」区间内一律保持现值。
## current <= 0 用于初始化，直接取最近档。
static func quantize_eff(raw: float, current: float,
		step: float = EFF_STEP, hysteresis: float = EFF_HYSTERESIS) -> float:
	var q := roundf(raw / step) * step
	if current <= 0.0:
		return q
	var lower := current - step * 0.5 - hysteresis
	var upper := current + step * 0.5 + hysteresis
	return q if raw < lower or raw > upper else current
