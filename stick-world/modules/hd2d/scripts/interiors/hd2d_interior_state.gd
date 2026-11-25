extends RefCounted
## hd2d_interior_state.gd —— 内景透明化状态机（纯逻辑，验收项：层序/alpha 状态机）。
##
## 数值契约沿《建筑室内结构》§2.4 来源 1（`modules/building_gen/scripts/building.gd`
## `_transparent_alpha=0.3 / _fade_duration=0.2`）：玩家进建筑交互区 → 前墙层
## alpha 1.0→0.3（Tween 0.2s），出区 → 回 1.0。HD-2D 组合里"前墙层"= 建筑卡本体
## （卡即前墙+屋顶一张图，fade 走 card_fade.gdshader），内景 _back 层常驻可见。
##
## 四态：OUT(1.0) → ENTERING(1→0.3) → INSIDE(0.3) → LEAVING(0.3→1) → OUT。
## 中途反向（进到一半就出）从当前 alpha 折返，不跳变。

const ALPHA_OUTSIDE := 1.0
const ALPHA_INSIDE := 0.3
const FADE_SEC := 0.2

enum S { OUT, ENTERING, INSIDE, LEAVING }

var _state: S = S.OUT
var _alpha := ALPHA_OUTSIDE


## 当前 alpha（1.0=前墙实体 / 0.3=化开透内景；中间值=渐变中）
func alpha() -> float:
	return _alpha


## 语义"在交互区内"（ENTERING/INSIDE 都算；驱动材质换装，非视觉量）
func inside() -> bool:
	return _state == S.ENTERING or _state == S.INSIDE


func state_id() -> int:
	return _state


## 进区（body_entered）：OUT/LEAVING → ENTERING；已在 ENTERING/INSIDE 幂等
func enter() -> void:
	if _state == S.ENTERING or _state == S.INSIDE:
		return
	_state = S.ENTERING


## 出区（body_exited）：ENTERING/INSIDE → LEAVING；OUT/LEAVING 幂等
func exit() -> void:
	if _state == S.OUT or _state == S.LEAVING:
		return
	_state = S.LEAVING


## 推帧：恒定速率（全跨 0.7 ÷ 0.2s，Tween linear 同语义）趋近目标，到点落态。
func advance(delta: float) -> float:
	var target := ALPHA_OUTSIDE
	match _state:
		S.ENTERING:
			target = ALPHA_INSIDE
		S.LEAVING:
			target = ALPHA_OUTSIDE
		_:
			return _alpha
	if delta <= 0.0:
		return _alpha
	var step := absf(ALPHA_INSIDE - ALPHA_OUTSIDE) / FADE_SEC * delta
	var diff := target - _alpha
	if absf(step) >= absf(diff):
		_alpha = target
		_state = S.INSIDE if _state == S.ENTERING else S.OUT
	else:
		_alpha += signf(diff) * step
	return _alpha
