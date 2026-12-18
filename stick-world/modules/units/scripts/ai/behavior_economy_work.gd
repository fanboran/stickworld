class_name BehaviorEconomyWork
extends BehaviorBase
## 经济岗位行为 —— E7 生产可见性（「人真的在建筑里干活」的场景侧执行层）。
##
## 由 world 侧 SettlementWorkforce 经 `AIController.set_order("economy_work", …)`
## 下达（命令覆盖链，不抢决策层实现）：params 是 SettlementWorkPlanner 的分派：
##   - phase="work"：走到工作点，循环播工作动画（build 敲击 / harvest 挥工具 /
##     haul 载货短驳）；
##   - phase="rest"：走回家屋锚点待机（夜间归巢/休息最小可用版）。
## 工作点/归家点 y 由 world 侧统一取开放街面站位线（HD-2D 楼脚实心带以南，
## 横向通行零阻挡）；y<=0 的旧口径（纯 x 分派）回落实体地面线 + 40。
##
## ⚠️ 本行为**不推进任何产量**：经济 tick 是唯一产量真相源，本行为只做视觉，
## 不调 ResourcesApi、不碰 SettlementState（离屏/无实体时数值照常推进，不双算）。
##
## params 字段（见 SettlementWorkPlanner.plan）：
##   phase: "work" | "rest"
##   work_point: Vector2（工作点世界坐标，站位线 y 由 world 侧给）
##   home_point: Vector2（归家锚点世界坐标）
##   building_x: float（所属建筑中心 x，劳作时面向它）
##   anim: "build" | "harvest" | "haul"
##
## 观察面（单测/截图证据）：get_phase / has_arrived / get_work_anim。

## 到达阈值（同 BehaviorWork / BehaviorHarvest 口径）
const ARRIVE_THRESHOLD: float = 24.0
## 工作位相对地面线的下移（站位落在地面带内，同既有劳作行为口径）
const WORK_OFFSET_Y: float = 40.0
## 工作循环时长（秒）：build 动作一次循环 / harvest 一挥 / haul 一段短驳
const WORK_CYCLE: float = 2.0
## haul 短驳半程距离（px）：工作点两侧往返，载货姿态可见（须 > 到达阈值，
## 否则目标始终落在阈值内 = 原地不动）
const HAUL_LEG: float = 36.0

## 分派阶段（"work" / "rest"）
var _phase: String = "work"
## 工作点/归家点（世界坐标，只消费 x）
var _work_point: Vector2 = Vector2.ZERO
var _home_point: Vector2 = Vector2.ZERO
## 工作动作（build/harvest/haul）
var _anim: String = "build"
## 明确的取送任务只走向本段终点，载货与卸货由经济时钟决定。
var _haul_phase := ""
## 通勤安全街面 y（world 侧给；0 = 回落实体地面带前段）
var _lane_y: float = 0.0
## 所属建筑中心 x（劳作时面向）
var _building_x: float = 0.0
## 是否已到位
var _arrived: bool = false
## 工作循环计时
var _timer: float = 0.0
## build 动作锁是否已下发（避免逐帧重播同名动画）
var _action_started: bool = false
## haul 当前腿（0/1）与换腿计时
var _haul_leg: int = 0
var _haul_timer: float = 0.0


func _ready() -> void:
	behavior_name = "economy_work"


func enter(previous: String, params: Dictionary) -> void:
	super.enter(previous, params)
	_phase = String(params.get("phase", "work"))
	_work_point = params.get("work_point", Vector2.ZERO)
	_home_point = params.get("home_point", Vector2.ZERO)
	_anim = String(params.get("anim", "build"))
	_haul_phase = String(params.get("haul_phase", ""))
	_lane_y = float(params.get("lane_y", 0.0))
	_building_x = float(params.get("building_x", _work_point.x))
	_arrived = false
	_timer = 0.0
	_action_started = false
	_haul_leg = 0
	_haul_timer = 0.0
	# 无效分派（无工作点/无归家点）：立即结束，由决策层回 idle
	if _phase == "work" and _work_point == Vector2.ZERO:
		finish()
		return
	if _phase == "rest" and _home_point == Vector2.ZERO:
		finish()
		return
	if entity != null and entity.has_method("set_carrying"):
		entity.set_carrying(_phase == "work" and _anim == "haul" and _haul_phase in ["", "deliver"])


func update(delta: float) -> void:
	if is_finished() or entity == null or not is_instance_valid(entity):
		return
	if _phase == "rest":
		_update_rest(delta)
	else:
		_update_work(delta)


func exit(_next: String) -> void:
	super.exit(_next)
	if entity != null and is_instance_valid(entity):
		if entity.has_method("set_carrying"):
			entity.set_carrying(false)
		if entity.has_method("clear_action"):
			entity.clear_action()
		if entity.has_method("hide_action_progress"):
			entity.hide_action_progress()
		if entity.has_method("ai_stop"):
			entity.ai_stop()


# ─────────────────────────── 工作 ────────────────────────────

func _update_work(delta: float) -> void:
	# 搬运：工作点两侧短驳（载货走动的可见形态）
	if _anim == "haul" and _haul_phase.is_empty():
		_update_haul(delta)
		return
	var target := _stand_point(_work_point)
	if not _arrived:
		if _approach(target, delta):
			_arrived = true
			if entity.has_method("ai_stop"):
				entity.ai_stop()
		return
	if entity.has_method("ai_stop"):
		entity.ai_stop()
	if _anim == "haul":
		return
	# 面向所属建筑（挥锤/操作设备方向正确）
	face_position(Vector2(_building_x, entity.global_position.y))
	if _anim == "harvest":
		# 工具挥击（play_attack 按武器路由；oneshot 播完自动回切）
		_timer += delta
		if _timer >= WORK_CYCLE:
			_timer = 0.0
			if entity.has_method("play_attack"):
				entity.play_attack()
		return
	# build：锁定动作动画（一次下发，避免逐帧重播）
	if not _action_started:
		_action_started = true
		if entity.has_method("set_action_anim"):
			entity.set_action_anim(_anim)
	_timer += delta


func _update_haul(delta: float) -> void:
	var side: float = -HAUL_LEG if _haul_leg == 0 else HAUL_LEG
	var target := _stand_point(Vector2(_work_point.x + side, _work_point.y))
	if not _approach(target, delta):
		return
	if entity.has_method("ai_stop"):
		entity.ai_stop()
	_haul_timer += delta
	if _haul_timer < WORK_CYCLE:
		return
	_haul_timer = 0.0
	_haul_leg = 1 - _haul_leg


# ─────────────────────────── 休息 ────────────────────────────

func _update_rest(delta: float) -> void:
	var target := _stand_point(_home_point)
	if not _arrived:
		if _approach(target, delta):
			_arrived = true
			if entity.has_method("ai_stop"):
				entity.ai_stop()
			if entity.has_method("clear_action"):
				entity.clear_action()
			if entity.has_method("hide_action_progress"):
				entity.hide_action_progress()
		return
	# 到家：待机休息（wander 被命令覆盖挡住，夜里聚在屋前不再乱走）
	if entity.has_method("ai_stop"):
		entity.ai_stop()


# ─────────────────────────── 移动 ────────────────────────────

## 朝目标走一步；返回是否已到达（阈值内）。
func _walk_toward(target: Vector2, _delta: float) -> bool:
	if entity.global_position.distance_to(target) <= ARRIVE_THRESHOLD:
		return true
	var dir: Vector2 = (target - entity.global_position).normalized()
	if entity.has_method("ai_move"):
		entity.ai_move(dir)
	return false


## 两段式接近：横向未对齐时先沿开放街面（lane_y）横走，对齐后再上抬/下沉到
## 店前/家门前——HD-2D 楼排实心带覆盖深端到楼脚，斜穿会被邻楼墙带卡住。
## 返回 true = 已到最终点。
func _approach(target: Vector2, delta: float) -> bool:
	if absf(entity.global_position.x - target.x) > ARRIVE_THRESHOLD:
		_walk_toward(Vector2(target.x, _safe_lane_y()), delta)
		return false
	return _walk_toward(target, delta)


## 通勤安全街面 y：world 侧分派值优先；缺省取实体地面带前段 150px（开放区）。
func _safe_lane_y() -> float:
	if _lane_y > 0.0:
		return _lane_y
	var gb: float = float(entity.get("ground_bottom")) if "ground_bottom" in entity else 1080.0
	var gy: float = PlacementMetrics.ground_y_of(entity)
	return clampf(gb - 150.0, gy + 40.0, gb - 60.0)


## 站位点：分派点 y>0 直接用（world 侧给的开放街面站位线）；y<=0 的旧口径
## 回落实体地面线 + WORK_OFFSET_Y（同 BehaviorWork/BehaviorHarvest 口径）。
func _stand_point(point: Vector2) -> Vector2:
	var y: float = point.y
	if y <= 0.0:
		y = PlacementMetrics.ground_y_of(entity) + WORK_OFFSET_Y
	return Vector2(point.x, y)


# ─────────────────────────── 观察（测试/截图证据）───────────────────────────

func get_phase() -> String:
	return _phase


func has_arrived() -> bool:
	return _arrived


func get_work_anim() -> String:
	return _anim
