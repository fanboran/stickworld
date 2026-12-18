extends Node
## 聚落经济岗位 → 场景实体的运行期投影（world 组合根侧；economy 不反向依赖场景树）。
##
## 定位：E7 生产可见性——把 economy 组织槽位里在编的工人变成「看得见的人去建筑
## 工作点干活」。经济 tick 是唯一产量真相源；本节点只下发**命令覆盖**
##（AIController.set_order("economy_work", …)）驱动实体上下班与劳作动画，
## **不推进产量、不写经济状态**——离屏/无实体/无匹配建筑时数值照常推进，
## 不双算（口径见 docs/技术/架构/场景与战斗/建筑与聚落.md §4.3.5）。
##
## 数据流：
##   economy api（people/orgs/buildings，权威）
##     → SettlementWorkPlanner.plan（纯静态：人→岗位/归家点）
##     → 本节点按 0.5s 节拍推给实体（AI 命令覆盖；签名不变不重发）
##     → BehaviorEconomyWork（走到工作点 / 播工作动作 / 夜间归家休息）
##
## 场景建筑快照：扫描 "building" 组（真 Building 实体），按 CityGen plan 条目
## 反查管线 def 与分区判家族；工作点优先消费场景 WorkSlots/Marker2D，无 marker
## 时按占地宽度在占地内派生兜底点（任何物化建筑都有可用工作点）。
##
## 只在出生主街图（hd2d_street）投影（同 settlement_bridge 口径）：跨图旅行时
## 实体随场景释放，经济继续数值推进；回城后本节点重新下发。

const Planner := preload("res://modules/world/scripts/settlement/settlement_work_planner.gd")

## 投影主图（与 settlement_bridge.HOME_MAP_ID 同口径）
const HOME_MAP_ID := "hd2d_street"
## 下发节拍（秒）：经济状态每帧变化，场景侧 2Hz 足够且不抖
const SYNC_INTERVAL: float = 0.5
## 场景建筑快照 TTL（秒）：施工完工/拆除后最多滞后这么久进/出投影
const CACHE_TTL: float = 1.5
## 条带宽（px）：与 PlacementGrid.CELL_SIZE 同源（core/constants）
const CELL_PX: float = PlacementMetrics.CELL_PX

var _root: Node = null
var _economy: Node = null
var _map: Node2D = null
var _timer: float = 0.0
var _cache_age: float = 999.0
## 场景建筑快照 [{scene_id, family, x, work_points:[Vector2]}]
var _scene_buildings: Array = []
## 归家锚点 [Vector2]（住屋门前 + 街市落脚点）
var _home_points: Array = []
## 工作/归家站位线 y（px）：开放街面（通勤横向走这条线，见 _rebuild_scene_cache）
var _work_lane_y: float = 850.0
## 店前站位带（px）：最终工作/归家点取「楼脚基线 + 此偏移」——紧贴店门且
## 在建筑实心带以南（行为先沿开放街面走到同 x，再上抬到店前）
const STAND_OFFSET: float = 64.0
## 已下发订单 {entity_id: signature}（签名不变不重发，防逐拍重入行为）
var _orders: Dictionary = {}
## 最近一拍的规划结果（观测/测试/截图证据）
var _last_plan: Dictionary = {}


## 装配（economy_bootstrap 收尾调用；root = GameRoot）
func setup(root: Node) -> void:
	_root = root
	_economy = _find_economy()
	# 观测组（截图工装/调试面板按组发现投影状态，不给 GameRoot 加字段）
	add_to_group("settlement_workforce")
	set_process(true)


func _process(delta: float) -> void:
	if _root == null:
		return
	_timer += delta
	if _timer < SYNC_INTERVAL:
		return
	_timer = 0.0
	sync_now()


## 立即同步一拍（单测/截图工装可直调，不依赖帧节拍）。
func sync_now() -> void:
	if _economy == null or not is_instance_valid(_economy):
		_economy = _find_economy()
	if _economy == null or not _economy.has_method("is_initialized") \
			or not _economy.is_initialized():
		return
	var map: Node2D = _root.get_current_map() if _root.has_method("get_current_map") else null
	if map == null or not is_instance_valid(map):
		_clear_all_orders()
		return
	if not _is_home_map():
		_clear_all_orders()
		return
	if map != _map:
		# 换图：旧实体随场景释放，订单全部作废并重建快照
		_clear_all_orders()
		_map = map
		_cache_age = 999.0
	_cache_age += SYNC_INTERVAL
	if _cache_age >= CACHE_TTL:
		_rebuild_scene_cache(map)
	var hour: float = 0.0
	var initialized := false
	var ws := get_node_or_null("/root/WorldState")
	if ws != null:
		hour = float(ws.get("game_time"))
		initialized = hour > 0.0
	var is_work: bool = Planner.is_work_hour(hour, initialized)
	var people: Array = _economy.get_people()
	_last_plan = Planner.plan(people, _economy.get_orgs(), _economy.get_order(),
			_economy.get_buildings(), _scene_buildings, _home_points, is_work, _economy.get_haul_jobs())
	_apply_plan(_last_plan, people, map)


# ─────────────────────────── 下发 ────────────────────────────

## 把规划结果推给有场景实体的工人；签名未变者跳过（防行为重入抖动）。
func _apply_plan(plan: Dictionary, people: Array, map: Node2D) -> void:
	var people_by_id: Dictionary = {}
	for p_v: Variant in people:
		var p: Dictionary = p_v if p_v is Dictionary else {}
		people_by_id[String(p.get("id", ""))] = p
	var seen: Dictionary = {}
	for pid_v: Variant in plan:
		var pid := String(pid_v)
		var assignment: Dictionary = plan[pid]
		var person: Dictionary = people_by_id.get(pid, {})
		var ent := _entity_of(person)
		if ent == null or not map.is_ancestor_of(ent):
			continue
		if ent.has_method("is_user_controlled") and ent.is_user_controlled():
			continue  # 玩家/被接管单位不投影
		if _in_battle(ent):
			continue  # 参战单位归战斗 AI，岗位命令避战
		if not ent.has_method("get_ai_controller"):
			continue
		var ai: Node = ent.get_ai_controller()
		if ai == null or not is_instance_valid(ai) or not ai.has_method("set_order"):
			continue
		var eid := str(ent.get_instance_id())
		seen[eid] = true
		var sig := _signature(assignment)
		if String(_orders.get(eid, "")) == sig:
			continue
		_orders[eid] = sig
		ai.set_order("economy_work", assignment.duplicate(true))
	# 不再分派/实体消失：撤单并让出决策层（回 idle 由玩家/AI 正常接管）
	var stale: Array = []
	for eid_v: Variant in _orders:
		var eid := String(eid_v)
		if seen.has(eid):
			continue
		stale.append(eid)
	for eid_v: Variant in stale:
		_clear_order(String(eid_v))


## 实体取用：经济 person.entity_id → 场景节点；失效/为空返回 null。
func _entity_of(person: Dictionary) -> Node2D:
	var eid := String(person.get("entity_id", ""))
	if eid.is_empty():
		return null
	var inst: Object = instance_from_id(int(eid))
	if inst == null or not is_instance_valid(inst):
		return null
	return inst as Node2D


## 撤单：清命令 + 若当前在岗位行为则切回 idle（避免残留行为挂到完成态）。
func _clear_order(eid: String) -> void:
	_orders.erase(eid)
	var inst: Object = instance_from_id(int(eid))
	if inst == null or not is_instance_valid(inst) or not (inst is Node):
		return
	var ent := inst as Node
	if not ent.has_method("get_ai_controller"):
		return
	var ai: Node = ent.get_ai_controller()
	if ai == null or not is_instance_valid(ai):
		return
	if ai.has_method("clear_order"):
		ai.clear_order()
	if ai.has_method("get_state_machine"):
		var sm: Node = ai.get_state_machine()
		if sm != null and is_instance_valid(sm) and sm.has_method("get_current_behavior_name") \
				and sm.get_current_behavior_name() == "economy_work":
			sm.travel("idle")
		if sm != null and is_instance_valid(sm) and sm.has_method("get_current_behavior_name") \
				and sm.get_current_behavior_name() == "idle" and ent.has_method("clear_action"):
			ent.clear_action()


func _clear_all_orders() -> void:
	if _orders.is_empty():
		return
	for eid_v: Variant in _orders.keys().duplicate():
		_clear_order(String(eid_v))


func _in_battle(ent: Node) -> bool:
	if not ent.has_method("get_battle_instance"):
		return false
	var bi: Node = ent.get_battle_instance()
	return bi != null and is_instance_valid(bi) and bi.has_method("is_active") and bi.is_active()


## 订单签名：阶段/工作点/归家点/动作/建筑中心任一变化即重发。
func _signature(a: Dictionary) -> String:
	var wp: Vector2 = a.get("work_point", Vector2.ZERO)
	var hp: Vector2 = a.get("home_point", Vector2.ZERO)
	return "%s|%.1f|%.1f|%.1f|%.1f|%.1f|%s|%s|%s|%s" % [
		String(a.get("phase", "")), wp.x, wp.y, hp.x, hp.y,
		float(a.get("lane_y", 0.0)),
		String(a.get("anim", "")), String(a.get("scene_id", "")),
		String(a.get("haul_phase", "")), String(a.get("source", ""))]


# ─────────────────────────── 场景快照 ────────────────────────────

## 重建场景建筑/归家锚点快照（2Hz 节拍下的 TTL 缓存）。
##
## 站位线口径（E7 实地校准）：通勤沿**开放街面**（ground_bottom−150）横走，
## 最终工作点取**楼脚基线 + STAND_OFFSET**——HD-2D 建筑实心带覆盖「深端~楼脚」
## 整段，直线斜穿会被邻楼墙带卡在街心（实测工人卡在 y≈512）；两段式（沿街面
## 走到同 x 再上抬到店前）既零阻挡又贴店门。行为侧同口径（BehaviorEconomyWork）。
func _rebuild_scene_cache(map: Node2D) -> void:
	_cache_age = 0.0
	_scene_buildings = []
	_home_points = []
	var plan_entries: Array = map.get_plan_buildings() if map.has_method("get_plan_buildings") else []
	var ground_y: float = float(map.get("ground_y")) if "ground_y" in map else 810.0
	var ground_bottom: float = float(map.get("ground_bottom")) if "ground_bottom" in map else 1080.0
	_work_lane_y = clampf(ground_bottom - 150.0, ground_y + 40.0, ground_bottom - 60.0)
	for node_v: Variant in get_tree().get_nodes_in_group("building"):
		var b := node_v as Node2D
		if b == null or not is_instance_valid(b) or not b.is_inside_tree():
			continue
		if not map.is_ancestor_of(b):
			continue
		if b.has_method("is_operational") and not b.is_operational():
			continue
		var def_id := String(b.get("def_id")) if "def_id" in b else ""
		var width: int = int(b.get("width")) if "width" in b else 1
		var origin_x: float = b.global_position.x
		var bid := String(b.get_meta("plan_instance_id", ""))
		var entry: Dictionary = _match_plan_entry(plan_entries, origin_x, bid)
		var family: String = Planner.classify_scene_building(
				def_id, String(entry.get("def", "")), String(entry.get("zone", "")))
		if family.is_empty():
			continue
		# 店前站位线：建筑原点 ≈ 楼脚基线（原点 = 基线 − 碰撞底×缩放）
		var stand_y: float = b.global_position.y + STAND_OFFSET
		var points: Array = []
		if b.has_method("get_work_slot_positions"):
			for p_v: Variant in b.get_work_slot_positions():
				var p: Vector2 = p_v if p_v is Vector2 else Vector2.ZERO
				# marker 的 y = 场景基线（楼脚）；忽略它、统一用实测量到的店前线
				points.append(Vector2(p.x, stand_y))
		if points.is_empty():
			for x_v: Variant in Planner.fallback_work_point_xs(origin_x, width):
				points.append(Vector2(float(x_v), stand_y))
		var center: float = origin_x + float(width) * CELL_PX * 0.5
		_scene_buildings.append({
			"scene_id": str(b.get_instance_id()),
			"instance_id": bid if not bid.is_empty() else String(entry.get("instance_id", "")),
			"family": family,
			"x": center,
			"work_points": points,
			"lane_y": _work_lane_y,
		})
		if family == "house":
			_home_points.append(Vector2(center, stand_y))
	# 街市/村口落脚点兜底：住屋少于人口时人群按序分散（也覆盖无住屋的小图）
	if map.has_method("get_npc_spawn_points"):
		for p_v: Variant in map.get_npc_spawn_points():
			var p: Vector2 = p_v if p_v is Vector2 else Vector2.ZERO
			_home_points.append(p)


## CityGen plan 条目反查：物化层把建筑左沿钉在 (x - cells/2)×24，
## 与 Building.global_position.x 同值（容差 1px）。
func _match_plan_entry(entries: Array, origin_x: float, bid: String) -> Dictionary:
	for e_v: Variant in entries:
		var e: Dictionary = e_v if e_v is Dictionary else {}
		if not bid.is_empty():
			if String(e.get("instance_id", "")) == bid:
				return e
			continue
		var left: float = (float(e.get("x", 0.0)) - float(e.get("cells", 0.0)) * 0.5) * CELL_PX
		if absf(left - origin_x) <= 1.0:
			return e
	return {}


# ─────────────────────────── 环境 ────────────────────────────

func _find_economy() -> Node:
	if not is_inside_tree():
		return null
	return get_tree().get_first_node_in_group("economy_api")


func _is_home_map() -> bool:
	if _root == null:
		return false
	var loader: Node = _root.scene_loader if "scene_loader" in _root else null
	if loader == null or not loader.has_method("get_current_map_id"):
		return true
	return String(loader.get_current_map_id()) == HOME_MAP_ID


# ─────────────────────────── 观测（单测/截图证据）───────────────────────────

## 最近一拍规划结果（person_id → 分派）。
func get_last_plan() -> Dictionary:
	return _last_plan


## 场景建筑快照条数。
func get_scene_building_count() -> int:
	return _scene_buildings.size()


## 归家锚点数。
func get_home_anchor_count() -> int:
	return _home_points.size()


## 工作/归家站位线 y（px；截图工装对镜头用）。
func get_work_lane_y() -> float:
	return _work_lane_y


## 当前生效订单数。
func get_order_count() -> int:
	return _orders.size()
