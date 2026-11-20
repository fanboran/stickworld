extends Node
## economy 模块公共接口契约：聚落经济内核的唯一对外面。
##
## 外部模块/UI 只经本文件读写；规则在 scripts/settlement_sim.gd 与 scripts/sim/*。
## 存档：订阅 EventBus.game_saving/game_loaded，直写 world_state 模块行
## `settlement_economy`（同 org_slots/inventory 契约）；旧档无行 = 未初始化。

signal settlement_changed
signal feed_posted(text: String, level: String)
signal organization_ready(org_id: String, template: String)
signal building_completed(building_id: String, building_type: String)
signal person_joined(person_id: String)
signal person_left(person_id: String)
signal production_stalled(org_id: String, reason: String)

const SimScript := preload("res://modules/economy/scripts/settlement_sim.gd")
const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")

const SQL_ROW_DELETE := "DELETE FROM world_state WHERE slot_id = ? AND module_name = 'settlement_economy'"
const SQL_ROW_SELECT := "SELECT data FROM world_state WHERE slot_id = ? AND module_name = 'settlement_economy'"

var state: RefCounted = StateScript.new()
var _feed_seen: int = 0
var _initialized: bool = false
## 游戏时钟驱动（_process 读 WorldState.game_time 的小时差；暂停/倍速自动生效）
var _last_game_time: float = -1.0
var _time_accum: float = 0.0
## 信号差分快照（人口/组织/建筑/停摆；advance 与玩家操作后对比发射）
var _sig_people: Dictionary = {}
var _sig_orgs: Dictionary = {}
var _sig_buildings: Dictionary = {}
var _sig_stalls: Dictionary = {}
const TICK_STEP_HOURS := 0.25


func _ready() -> void:
	add_to_group("economy_api")
	var bus := get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("game_saving"):
			bus.game_saving.connect(_on_game_saving)
		if bus.has_signal("game_loaded"):
			bus.game_loaded.connect(_on_game_loaded)


# ─────────────────────────── 生命周期 ────────────────────────────

func setup(seed_value: int = 0) -> void:
	SimScript.reset(state, seed_value)
	_bind_unlock_checker()
	_feed_seen = 0
	_last_game_time = -1.0
	_time_accum = 0.0
	_initialized = true
	_snapshot_signals()
	if OS.get_environment("STICK_ECONOMY_VERBOSE") == "1":
		print("[Economy] setup seed=%d people=%d orgs=%d" % [seed_value, state.people.size(), state.order.size()])
	if DisplayServer.get_name() != "headless":
		call_deferred("_post_intro_hint")
	settlement_changed.emit()


func load_demo() -> void:
	SimScript.load_demo(state)
	_bind_unlock_checker()
	_feed_seen = 0
	_last_game_time = -1.0
	_time_accum = 0.0
	_initialized = true
	_snapshot_signals()
	settlement_changed.emit()


func _post_intro_hint() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("ui_notification"):
		bus.ui_notification.emit("聚落", "按 B 打开聚落管理（组织 / 建筑 / 仓库 / 总览）", "info")


func is_initialized() -> bool:
	return _initialized


func advance(dt: float) -> void:
	if not _initialized or dt <= 0.0:
		return
	SimScript.advance(state, dt)
	_flush_feed()
	_emit_signal_diffs()
	settlement_changed.emit()


## 游戏时钟驱动：按 WorldState.game_time 的小时差推进（暂停/倍速由时钟本身承担）。
## 以 0.25 游戏小时为步长，避免掉帧时单次 dt 过大造成工序/施工速率跳变。
func _process(_delta: float) -> void:
	if not _initialized:
		return
	var ws := get_node_or_null("/root/WorldState")
	if ws == null:
		return
	var gt := float(ws.get("game_time"))
	if _last_game_time < 0.0:
		_last_game_time = gt
		return
	var dh := gt - _last_game_time
	if dh < 0.0:
		dh += 24.0
	_last_game_time = gt
	if dh <= 0.0:
		return
	_time_accum += dh
	while _time_accum >= TICK_STEP_HOURS:
		_time_accum -= TICK_STEP_HOURS
		SimScript.advance(state, TICK_STEP_HOURS)
		_flush_feed()
	settlement_changed.emit()


# ─────────────────────────── 信号差分 ────────────────────────────

func _snapshot_signals() -> void:
	_sig_people = {}
	for p in state.people:
		_sig_people[String(p.get("id", ""))] = true
	_sig_orgs = {}
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		_sig_orgs[String(oid)] = String(o.get("template", ""))
	_sig_buildings = {}
	for type in state.buildings:
		var list: Array = state.buildings[type]
		_sig_buildings[String(type)] = list.size()
	_sig_stalls = {}
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var reason := SimProduction.stall_info(state, o)
		if not reason.is_empty():
			_sig_stalls[String(oid)] = reason


func _emit_signal_diffs() -> void:
	# 人口进出
	for p in state.people:
		var pid := String(p.get("id", ""))
		if not _sig_people.has(pid):
			person_joined.emit(pid)
			_sig_people[pid] = true
	for pid in _sig_people.keys():
		if state.person(String(pid)).is_empty():
			person_left.emit(String(pid))
			_sig_people.erase(pid)
	# 组织新增（筹建/程序构筑）
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		if not _sig_orgs.has(String(oid)):
			_sig_orgs[String(oid)] = String(o.get("template", ""))
			organization_ready.emit(String(oid), String(o.get("template", "")))
	# 建筑落成（按类型计数增加；取该类型最后一座 id）
	for type in state.buildings:
		var count: int = (state.buildings[type] as Array).size()
		if count > int(_sig_buildings.get(String(type), 0)):
			var list: Array = state.buildings[type]
			var inst: Dictionary = list[count - 1]
			building_completed.emit(String(inst.get("id", "")), String(type))
		_sig_buildings[String(type)] = count
	# 停摆新出现
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var reason := SimProduction.stall_info(state, o)
		if not reason.is_empty() and not _sig_stalls.has(String(oid)):
			production_stalled.emit(String(oid), reason)
	if not _sig_stalls.is_empty():
		_sig_stalls = {}
		for oid in state.order:
			var o: Dictionary = state.orgs.get(oid, {})
			var reason := SimProduction.stall_info(state, o)
			if not reason.is_empty():
				_sig_stalls[String(oid)] = reason


func _flush_feed() -> void:
	if state.feed.size() < _feed_seen:
		_feed_seen = 0
	while _feed_seen < state.feed.size():
		var row: Dictionary = state.feed[_feed_seen]
		feed_posted.emit(String(row.get("text", "")), String(row.get("level", "")))
		_feed_seen += 1


func _bind_unlock_checker() -> void:
	var ws := get_node_or_null("/root/WorldState")
	state.unlock_checker = Callable(ws, "has_unlock") if ws != null and ws.has_method("has_unlock") else Callable()


# ─────────────────────────── 查询 ────────────────────────────

func get_stocks() -> Dictionary:
	return state.stocks


func get_rates() -> Dictionary:
	return state.rates


func get_buffers() -> Dictionary:
	return state.buffers


func get_wip() -> Dictionary:
	return state.wip


func get_intake() -> Dictionary:
	return state.intake


func get_category_cap(category: String) -> float:
	return state.category_cap(category)


func get_category_total(category: String) -> float:
	return state.category_total(category)


func get_buildings() -> Dictionary:
	return state.buildings


func get_orgs() -> Dictionary:
	return state.orgs


func get_order() -> Array:
	return state.order


func get_people() -> Array:
	return state.people


func get_build_orders() -> Array:
	return state.build_orders


func get_snapshot() -> Dictionary:
	return state.snapshot


func get_hours() -> float:
	return state.hours


func get_population() -> int:
	return state.population()


func get_housing_cap() -> int:
	return state.housing_cap()


func get_org(org_id: String) -> Dictionary:
	return state.org(org_id)


func get_person(person_id: String) -> Dictionary:
	return state.person(person_id)


func get_building(building_type: String, index: int) -> Dictionary:
	return state.building(building_type, index)


func get_city_layout() -> Dictionary:
	return {"left": state.city_left, "right": state.city_right, "satellite": state.city_satellite}


func get_stall_info(org_id: String) -> String:
	var org_data: Dictionary = state.org(org_id)
	return "" if org_data.is_empty() else SimProduction.stall_info(state, org_data)


func get_slot_candidates(slot_name: String) -> Array:
	var out: Array = []
	for def in _all_org_defs():
		if String(def.get("host", "")) == slot_name:
			out.append(def)
	return out


func get_build_candidates() -> Array:
	var out: Array = []
	for def in _all_building_defs():
		if not bool(def.get("prebuilt", false)):
			out.append(def)
	return out


func can_pay(cost: Dictionary) -> bool:
	return state.can_pay(cost)


func _all_org_defs() -> Array:
	var all = DB.all_orgs()
	return all.values() if all is Dictionary else all


func _all_building_defs() -> Array:
	var all = DB.all_buildings()
	return all.values() if all is Dictionary else all


# ─────────────────────────── 玩家操作 ────────────────────────────

func queue_shell(building_type: String, side: String = "右") -> bool:
	var ok := SimScript.queue_shell(state, building_type, side)
	_after_action()
	return ok


func queue_floor(building_type: String, idx: int) -> bool:
	var ok := SimScript.queue_floor(state, building_type, idx)
	_after_action()
	return ok


func install_equipment(building_type: String, idx: int, item: String) -> bool:
	var ok := SimScript.install_equipment(state, building_type, idx, item)
	_after_action()
	return ok


func cancel_build(order_id: String) -> void:
	SimScript.cancel_build(state, order_id)
	_after_action()


func dismantle(building_type: String, idx: int, item: String) -> void:
	SimScript.dismantle(state, building_type, idx, item)
	_after_action()


func start_org_task(container_id: String, slot_name: String, template_id: String) -> bool:
	var ok := SimScript.start_org_task(state, container_id, slot_name, template_id)
	_after_action()
	return ok


func put_best(org_id: String, slot_name: String) -> bool:
	var ok := SimScript.put_best(state, org_id, slot_name)
	_after_action()
	return ok


func put_person(org_id: String, slot_name: String, person_id: String) -> bool:
	var ok := SimScript.put_person(state, org_id, slot_name, person_id)
	_after_action()
	return ok


func pull_persons(org_id: String, slot_name: String) -> void:
	SimScript.pull_persons(state, org_id, slot_name)
	_after_action()


func disband_org(org_id: String) -> void:
	SimScript.disband_org(state, org_id)
	_after_action()


func set_setting(org_id: String, key: String, value: String) -> void:
	SimScript.set_setting(state, org_id, key, value)
	_after_action()


func set_intake(goods_id: String, enabled: bool) -> void:
	SimScript.set_intake(state, goods_id, enabled)
	_after_action()


func set_mobilized(enabled: bool) -> void:
	state.mobilized = enabled
	_after_action()


func bind_entity(person_id: String, entity_id: String) -> void:
	var p: Dictionary = state.person(person_id)
	if not p.is_empty():
		p["entity_id"] = entity_id
		settlement_changed.emit()


func get_person_by_entity(entity_id: String) -> Dictionary:
	for p in state.people:
		if String(p.get("entity_id", "")) == entity_id:
			return p
	return {}


func _after_action() -> void:
	_flush_feed()
	_emit_signal_diffs()
	settlement_changed.emit()


# ─────────────────────────── 存档 ────────────────────────────

func to_dict() -> Dictionary:
	return state.to_dict()


func from_dict(data: Dictionary) -> void:
	state.from_dict(data)
	_bind_unlock_checker()
	_initialized = true
	_feed_seen = 0
	_last_game_time = -1.0
	_time_accum = 0.0
	settlement_changed.emit()


func _on_game_saving(slot_index: int) -> void:
	if not _initialized:
		return
	var sm := get_node_or_null("/root/SaveManager")
	var db = sm.get_db() if sm != null and sm.has_method("get_db") else null
	if db == null:
		return
	db.query_with_bindings(SQL_ROW_DELETE, [slot_index])
	if not db.insert_row("world_state", {
		"slot_id": slot_index,
		"module_name": "settlement_economy",
		"data": JSON.stringify(to_dict()),
	}):
		push_error("[EconomyAPI] 存档行写入失败 slot=%d: %s" % [slot_index, str(db.error_message)])


func _on_game_loaded(slot_index: int) -> void:
	var sm := get_node_or_null("/root/SaveManager")
	var db = sm.get_db() if sm != null and sm.has_method("get_db") else null
	if db == null:
		return
	var rows: Array = []
	if db.query_with_bindings(SQL_ROW_SELECT, [slot_index]):
		rows = db.query_result
	if rows.is_empty():
		return
	var parsed: Variant = JSON.parse_string(str(rows[0].get("data", "")))
	if parsed is Dictionary:
		from_dict(parsed)
