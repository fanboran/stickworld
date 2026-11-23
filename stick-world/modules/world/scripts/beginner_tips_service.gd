extends Node
## 新手提示分层服务（world）：在少数关键节点只提示一次，读档不重弹。
##
## 触发点（数据驱动，文案在 config/dialogues/beginner_tips.json）：
##   street_enter        首次进入出生主街（EventBus.map_loaded == hd2d_street）
##   settlement_panel    首次打开聚落管理面板（GameRoot 快捷键路径 duck 通知）
##   hire_candidate      首次出现可招募的追随者候选（economy.settlement_changed 轮询）
##   expedition          首次发起出征（EventBus.conquest_requested）
##
## 一次性语义：本服务持有 TipMemory，随 `world_state` 表的 `beginner_tips`
## 模块行往返（同 economy 的 settlement_economy 行口径；旧档无行 = 空池）。
## 播报前先记已读，读档/重进都不会再弹。不设强制教程步骤——提示只是通知流里
## 的一条，玩家可以照做也可以无视。
##
## 键位不硬编码：文案里的 {key:<动作名>} 由 InputBindings 当前绑定替换
## （玩家改键后，提示文案自然跟着变）。

const Catalog := preload("res://modules/world/scripts/dialogue/dialogue_catalog.gd")
const TipMemory := preload("res://modules/world/scripts/dialogue/tip_memory.gd")
const DATA_PATH := "res://config/dialogues/beginner_tips.json"
const SERVICE_GROUP := "beginner_tips_service"
const HOME_MAP_ID := "hd2d_street"
const SAVE_MODULE := "beginner_tips"
const SQL_ROW_DELETE := "DELETE FROM world_state WHERE slot_id = ? AND module_name = 'beginner_tips'"
const SQL_ROW_SELECT := "SELECT data FROM world_state WHERE slot_id = ? AND module_name = 'beginner_tips'"

var _tips: Array = []
## 已读位（模块自有存档行）
var _memory := TipMemory.new()
## 一次检查一帧：settlement_changed 高频，候选判定只需要"出现过就记"
var _hire_checked := false
var _economy: Node = null
## 是否已经历过本局开始/读档完成：此前 economy 的初始化/读档信号不参与提示判定
## （读档时 economy.from_dict 会先发 settlement_changed，此时已读位尚未从档内恢复）
var _runtime_ready := false


func setup(root: Node) -> void:
	add_to_group(SERVICE_GROUP)
	_tips = Catalog.load_tips(DATA_PATH)
	_economy = get_tree().get_first_node_in_group("economy_api")
	var bus := root.get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("map_loaded"):
			bus.map_loaded.connect(_on_map_loaded)
		if bus.has_signal("conquest_requested"):
			bus.conquest_requested.connect(_on_expedition)
		if bus.has_signal("game_saving"):
			bus.game_saving.connect(_on_game_saving)
		if bus.has_signal("game_loaded"):
			bus.game_loaded.connect(_on_game_loaded)
	# new_run_started 是 WorldState 的信号（不在 EventBus；WorldState 自己 emit）
	var ws := root.get_node_or_null("/root/WorldState")
	if ws != null and ws.has_signal("new_run_started"):
		ws.new_run_started.connect(_on_new_run)
	if _economy != null and _economy.has_signal("settlement_changed"):
		_economy.settlement_changed.connect(_on_settlement_changed)


## 是否已读过某条提示（测试/调试观测口）。
func has_seen(tip_id: String) -> bool:
	return _memory.has(tip_id)


## 外部触发入口（聚落面板打开等没有现成信号的节点；GameRoot 快捷键 duck 调用）。
func notify_trigger(trigger: String) -> void:
	fire_trigger(trigger)


## 播报某触发点的全部未读提示。返回本次播报条数（测试断言用）。
func fire_trigger(trigger: String) -> int:
	var fired := 0
	for tip_v: Variant in Catalog.tips_for_trigger(_tips, trigger):
		var tip: Dictionary = tip_v
		var tip_id := String(tip.get("id", ""))
		# 先记已读再播报：存档落在播报之前也不会重弹
		if not _memory.mark(tip_id):
			continue
		var title := String(tip.get("title", "提示"))
		var body := Catalog.render_text(String(tip.get("text", "")), Callable(self, "_key_hint"))
		var bus := get_node_or_null("/root/EventBus")
		if bus != null and bus.has_signal("ui_notification"):
			bus.ui_notification.emit("新手提示 · %s" % title, body, "info")
		fired += 1
	return fired


func _on_map_loaded(map_id: String, _map_type: int) -> void:
	if map_id == HOME_MAP_ID:
		fire_trigger("street_enter")


func _on_expedition(_settlement_id: String) -> void:
	fire_trigger("expedition")


func _on_settlement_changed() -> void:
	if not _runtime_ready or _hire_checked or _economy == null:
		return
	if not _economy.has_method("is_initialized") or not _economy.is_initialized():
		return
	# 读档/存档窗口内 DB 打开：economy.from_dict 的 settlement_changed 先于本服务
	# 的 game_loaded 已读位恢复，此窗口只认显式 _check_hire_candidate（读档末尾补查）
	if _db() != null:
		return
	_check_hire_candidate()


## 候选出现检查（运行期由 settlement_changed 触发；读档完成 deferred 补查一次）。
func _check_hire_candidate() -> void:
	if _hire_checked or _economy == null:
		return
	var st: Variant = _economy.get("state")
	if st == null:
		return
	var cand: Variant = st.get("hire_candidate")
	if not (cand is Dictionary) or (cand as Dictionary).is_empty():
		return
	_hire_checked = true
	fire_trigger("hire_candidate")


# ─────────────────────────── 存档行（beginner_tips）───────────────────────────
# 与 economy/inventory 同契约：DELETE + INSERT JSON；无行 = 旧档空态。
# game_loaded 在 SaveManager.load_game 内同步发射，早于读档后的 map_loaded，
# 因此"进主街"提示在已读位恢复之后才判定，读档不重弹。

func _on_game_saving(slot_index: int) -> void:
	var db := _db()
	if db == null:
		return
	db.query_with_bindings(SQL_ROW_DELETE, [slot_index])
	if not db.insert_row("world_state", {
		"slot_id": slot_index,
		"module_name": SAVE_MODULE,
		"data": JSON.stringify(_memory.to_dict()),
	}):
		push_error("[BeginnerTips] 存档行写入失败 slot=%d: %s" % [
			slot_index, str(db.error_message)])


func _on_game_loaded(slot_index: int) -> void:
	_hire_checked = false
	_runtime_ready = true
	var db := _db()
	if db == null:
		call_deferred("_check_hire_candidate")
		return
	var rows: Array = []
	if not db.query_with_bindings(SQL_ROW_SELECT, [slot_index]):
		call_deferred("_check_hire_candidate")
		return  # 查询失败：保留内存态，不误清已读位
	rows = db.query_result
	if rows.is_empty():
		_memory.clear()
	else:
		var parsed: Variant = JSON.parse_string(str(rows[0].get("data", "")))
		if parsed is Dictionary:
			_memory.from_dict(parsed)
		else:
			_memory.clear()
	call_deferred("_check_hire_candidate")


func _on_new_run() -> void:
	_memory.clear()
	_hire_checked = false
	_runtime_ready = true


func _db() -> Object:
	if not is_inside_tree():
		return null
	var sm: Node = get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("get_db"):
		return sm.get_db()
	return null


## {key:<动作名>} 解析：展示层单一真相源 = InputBindings（含玩家改键覆盖）。
func _key_hint(action: String) -> String:
	var hint := String(InputBindings.action_key_hint(action))
	if not hint.is_empty():
		return hint
	var meta := InputBindings.action_meta(action)
	return String(meta.get("label", "未绑定"))
