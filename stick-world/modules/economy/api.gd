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
signal soldier_ready(person_id: String)
signal soldiers_demobilized(person_ids: Array)
signal settlement_founded
const SimScript := preload("res://modules/economy/scripts/settlement_sim.gd")
const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SignalsScript := preload("res://modules/economy/scripts/api_signals.gd")
const DemoSript := preload("res://modules/economy/scripts/settlement_demo.gd")
const SaveScript := preload("res://modules/economy/scripts/api_save.gd")
const ActionsScript := preload("res://modules/economy/scripts/api_actions.gd")
const FollowersScript := preload("res://modules/economy/scripts/api_followers.gd")
const DefsScript := preload("res://modules/economy/scripts/api_defs.gd")
## 可建候选排除表：仓库这类预置建筑要能再建（矿井卫星区靠它扩堆容），只有市政厅中枢不开放。
const UNBUILDABLE := ["town_hall"]
var state: RefCounted = StateScript.new()
var followers: RefCounted = FollowersScript.new()
var _feed_seen: int = 0
var _initialized: bool = false
## 游戏时钟驱动（_process 读 WorldState.game_time 的小时差；暂停/倍速自动生效）
var _last_game_time: float = -1.0
var _time_accum: float = 0.0
## 信号差分助手（人口/组织/建筑/停摆；advance 与玩家操作后对比发射）
var _signals: RefCounted = SignalsScript.new()
## 存档 DB 注入（单测假 DB；null = /root/SaveManager 真库）
var save_db_override: Object = null
const TICK_STEP_HOURS := 0.25
func _ready() -> void:
	add_to_group("economy_api")
	followers.api = self
	var bus := get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("game_saving"):
			bus.game_saving.connect(_on_game_saving)
		if bus.has_signal("game_loaded"):
			bus.game_loaded.connect(_on_game_loaded)

# ─────────────────────────── 生命周期 ────────────────────────────

func setup(seed_value: int = 0, origin: String = "tribal") -> void:
	SimScript.reset(state, seed_value, origin)
	_bind_unlock_checker()
	_feed_seen = 0
	_last_game_time = -1.0
	_time_accum = 0.0
	_initialized = true
	_signals.snapshot(self)
	if OS.get_environment("STICK_ECONOMY_VERBOSE") == "1":
		print("[Economy] setup seed=%d people=%d orgs=%d" % [seed_value, state.people.size(), state.order.size()])
	if DisplayServer.get_name() != "headless":
		call_deferred("_post_intro_hint")
	settlement_changed.emit()

func load_demo() -> void:
	DemoSript.load_demo(state)
	_bind_unlock_checker()
	_feed_seen = 0
	_last_game_time = -1.0
	_time_accum = 0.0
	_initialized = true
	_signals.snapshot(self)
	settlement_changed.emit()

func _post_intro_hint() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("ui_notification"):
		bus.ui_notification.emit("聚落", "按 B 打开聚落管理（组织 / 建筑 / 仓库 / 总览）", "info")

## 征募士兵/阵亡移除/占领反哺：规则在 sim，动作编排在 api_actions.gd
func recruit_soldier() -> Dictionary:
	return ActionsScript.recruit_soldier(self)

func demobilize_soldiers() -> int:
	return ActionsScript.demobilize_soldiers(self)

func remove_person(person_id: String) -> void:
	ActionsScript.remove_person(self, person_id)

func apply_conquest_rewards(pop_gain: int = 2) -> void:
	ActionsScript.apply_conquest_rewards(self, pop_gain)

## 库存支出（玩家侧扣款/死亡惩罚）：不足按现有量扣，返回实扣量
func spend_stock(goods_id: String, amount: float) -> float:
	return ActionsScript.spend_stock(self, goods_id, amount)

## 建立聚落（该溜子/城邦平民起步；部落首领已有聚落返回 false）
func found_settlement() -> bool:
	return ActionsScript.found_settlement(self)

func get_origin() -> String:
	return state.origin

func is_initialized() -> bool:
	return _initialized

func advance(dt: float) -> void:
	if not _initialized or dt <= 0.0:
		return
	SimScript.advance(state, dt)
	_flush_feed()
	_signals.emit_diffs(self)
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


func _flush_feed() -> void:
	if state.feed.size() < _feed_seen:
		_feed_seen = 0
	while _feed_seen < state.feed.size():
		var row: Dictionary = state.feed[_feed_seen]
		feed_posted.emit(String(row.get("text", "")), String(row.get("level", "")))
		_feed_seen += 1


func _bind_unlock_checker() -> void:
	var ws := get_node_or_null("/root/WorldState") if is_inside_tree() else null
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


## 施工单预计还要多少游戏小时：队首按环节副本空推到完工（与真推进同一公式，
## 见 scripts/sim/sim_construction_eta.gd）。-1 = 现在推不动（缺工种 / 等料），
## -2 = 排队中或查不到这一单（同时只推进队首一单）——判定用 SimConstruction.ETA_*。
func build_eta(order_id: String) -> float:
	var order: Dictionary = {}
	for o in state.build_orders:
		if String((o as Dictionary).get("id", "")) == order_id:
			order = o
			break
	return SimConstruction.estimate_hours(state, order)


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
	for def in DefsScript.all_org_defs():
		if String(def.get("host", "")) == slot_name:
			out.append(def)
	return out


func get_build_candidates() -> Array:
	var out: Array = []
	for def in DefsScript.all_building_defs():
		if not UNBUILDABLE.has(String(def.get("id", ""))):
			out.append(def)
	return out


func can_pay(cost: Dictionary) -> bool:
	return state.can_pay(cost)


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


## def 中文名查询（反馈文案/UI 用；kind = "building" | "org"）。
## 外部不得 preload economy_db 内部文件取名字——本方法是唯一出口。
func get_def_name(kind: String, id: String) -> String:
	return DefsScript.def_name(kind, id)


func _after_action() -> void:
	_flush_feed()
	_signals.emit_diffs(self)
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
	SaveScript.save(self, slot_index)


func _on_game_loaded(slot_index: int) -> void:
	SaveScript.load(self, slot_index)
