extends RefCounted
## behavior_attack_yalign.gd —— 接敌 y 纵深对齐子域助手（SWL y 对齐 6 函数
## 直译，dump legacy_AI_classes.cs L156-184；自 behavior_attack 下沉，行数棘轮口径）。
##
## 接敌 y 走位不是纯随机漂移：ShouldAdjustYPositionTowardsTarget 判定（门槛 =
## IsCloseEnoughToAdjustYTowardsTarget / adjustYEarly）→ DetermineYComponentWhenRunningToTarget
## 出 y 分量 → AdjustGoalYToMoveTowardsTarget 把"目标 y + 个性漂移带"夹进可走带。
## CanAdjustYPositionOnly = x 已到位只调 y（裁决#32 后无消费者）；
## CanWalkTowardsTarget = 可直走（绕障/城墙玩法未复刻，挂 11e 总账，恒真）。
##
## 位置一律读宿主本拍快照 `_self_pos/_tpos`（同拍内位置不变，免逐处
## global_position getter）。宿主保留 `_apply_y_walk` 薄壳（调用点一字不动）。

## 宿主 behavior_attack 回引（禁类型标注防循环 preload）
var h = null
## y 纵深个性漂移（SWL personalityControlledY 直译）：相对目标 y 的个性偏移与重掷计时
## （11a 改造：漂移从"独立随机游走"并入 y 对齐 6 函数的 goal_y）
var _drift_offset: float = 0.0
var _drift_timer: float = 0.0


func _init(host) -> void:
	h = host


## 接敌 y 走位合成：ShouldAdjust 判定通过时把 y 对齐分量叠加进移动方向。
func apply_y_walk(dir: Vector2, delta: float) -> Vector2:
	if dir == Vector2.ZERO or not _should_adjust():
		return dir
	# 接敌方向不以水平为主（绕后/背身包抄）时不调 y——纯 y 走位在侧视里
	# 观感是"背对敌人朝队友走"（2026-08-31 四轮审计）
	if absf(dir.x) < 0.4:
		return dir
	var y_comp: float = _determine_y_component(delta)
	if absf(y_comp) <= 0.0:
		return dir
	return (dir + Vector2(0.0, y_comp)).normalized()


## 行为重入时清漂移状态（enter 等价语义：原实现 enter 里清零两字段）
func reset() -> void:
	_drift_offset = 0.0
	_drift_timer = 0.0


## ShouldAdjustYPositionTowardsTarget（dump L181）：目标 y 未对齐（超死区）且
## 可朝目标走，且（提前对齐 || 水平已足够近）→ true。
func _should_adjust() -> bool:
	if not _can_walk_towards_target():
		return false
	if h._pv_y_drift_band <= 0.0:
		return false
	if absf(h._tpos.y - h._self_pos.y) <= h.Y_ALIGN_DY_THRESHOLD:
		return false
	# adjustYEarly（远程兵种提前对齐）跳过"足够近"门槛（dump RunToPosition 参数）
	if not h._pv_y_align_early and not _is_close_enough_to_adjust_y():
		return false
	return true


## IsCloseEnoughToAdjustYTowardsTarget（dump L184；ArcherAi L245 override 收紧 →
## 档案 y_align_x_range 分型）：|Δx| 足够近才调 y，远处浪费走位、弓手靠抛物线覆盖。
func _is_close_enough_to_adjust_y() -> bool:
	return absf(h._tpos.x - h._self_pos.x) <= h._pv_y_align_x_range


## CanWalkTowardsTarget（dump L178）：目标存活可直走。城墙/雕像绕障未复刻
## （RestrictTargetSpotWhenBehindWall 系挂 11e 总账），恒真直译。
func _can_walk_towards_target() -> bool:
	return h._target != null and is_instance_valid(h._target) \
			and not (h._target.has_method("is_dead") and h._target.is_dead())


## DetermineYComponentWhenRunningToTarget（dump L157）：跑向目标时的 y 分量
## （±y_align_strength，goal_y 死区内不出分量）。
func _determine_y_component(delta: float) -> float:
	# 个性漂移偏移重掷（DIRECTION_CHANGE_FREQUENCY=0.5s 节奏对齐）
	_drift_timer -= delta
	if _drift_timer <= 0.0:
		var iv: Vector2 = h._pv_y_drift_interval
		_drift_timer = h._roll_range(iv.x, iv.y)
		_drift_offset = h._roll_range(-h._pv_y_drift_band, h._pv_y_drift_band)
	var dy: float = _adjust_goal_y() - h._self_pos.y
	if absf(dy) < 10.0:
		return 0.0
	return signf(dy) * h._pv_y_align_strength


## AdjustGoalYToMoveTowardsTarget（dump L169）：goal_y = 目标 y + 个性漂移偏移
## （personalityControlledY 语义），夹紧可走带（MapInstance 注入的 ground_y~ground_bottom）。
func _adjust_goal_y() -> float:
	var ty: float = h._tpos.y + _drift_offset
	var gy: float = float(h.entity.get("ground_y")) if "ground_y" in h.entity else 0.0
	var gb: float = float(h.entity.get("ground_bottom")) if "ground_bottom" in h.entity else 0.0
	if gb > gy:
		return clampf(ty, gy + 20.0, gb - 20.0)
	return ty
