class_name AchievementManager
extends RefCounted
## 成就管理器 —— 图章注册表 + 幂等解锁记录 + 事件计数器（图章存档绑定）。
##
## 结构面（07-成就系统）：平权手工清单（无稀有度、无隐藏档——所有图章同等
## 可见）；解锁记录带获得时刻与帝国状态快照（部分图章附带历史记录，见
## AchievementRecord）；图章存档绑定（边缘情况——记录随档走，覆盖存档重新收集）。
## 机制面：解锁条件判定归 AchievementService（EventBus 计数 + 账面查询，经
## AchievementConditions 纯评估）；图章墙 UI 归 achievement/ui（灰暗剪影规则）、
## Steam 同步与模组图章"非官方"标记待后续批次。
## 计数器：服务端事件计数（战斗胜利/占领/科研出技能等累计值）随档保存——
## 读档后阈值类成就（如十战告捷）不从头重数。

signal achievement_unlocked(def_id: String)

## 图章清单路径（BalanceResource 行数组；平权清单，含 cond/threshold/icon 列）
const ACHIEVEMENTS_PATH := "res://config/achievements/achievements.tres"

var _defs: Array = []
var _records: Dictionary = {}     # {def_id: AchievementRecord}
var _counters: Dictionary = {}    # {事件计数键: int}（service 语义，随档 round-trip）
var _tables_loaded := false


# ─────────────────────────── 注册表 ────────────────────────────

func get_achievement_defs() -> Array:
	_ensure_loaded()
	return _defs


func get_achievement_def(def_id: String) -> Dictionary:
	if def_id.is_empty():
		return {}
	for row in get_achievement_defs():
		if row is Dictionary and String(row.get("id", "")) == def_id:
			return row
	return {}


func _ensure_loaded() -> void:
	if _tables_loaded:
		return
	_tables_loaded = true
	if not ResourceLoader.exists(ACHIEVEMENTS_PATH):
		push_warning("[AchievementManager] 图章清单不存在: %s" % ACHIEVEMENTS_PATH)
		return
	var res: Resource = load(ACHIEVEMENTS_PATH)
	if res == null or not (res is BalanceResource):
		push_warning("[AchievementManager] 图章清单加载失败: %s" % ACHIEVEMENTS_PATH)
		return
	_defs = BalanceResource.sanitized_rows(res)


# ─────────────────────────── 解锁（幂等记录） ────────────────────────────

## 解锁一枚图章：幂等（已获得再次调用 = 无操作、不重发信号——收藏不膨胀）。
## 快照存副本——解锁后调用方改原字典不影响档内记录。
func unlock(def_id: String, unlocked_at := 0.0, empire_snapshot := {}) -> Dictionary:
	var def := get_achievement_def(def_id)
	if def.is_empty():
		return {"ok": false, "error": "未知成就 id: %s" % def_id}
	if _records.has(def_id):
		return {"ok": true, "already": true}
	var record := AchievementRecord.new()
	record.def_id = def_id
	record.unlocked_at = unlocked_at
	record.empire_snapshot = empire_snapshot.duplicate()
	_records[def_id] = record
	achievement_unlocked.emit(def_id)
	return {"ok": true, "record": record.to_dict()}


func is_unlocked(def_id: String) -> bool:
	return _records.has(def_id)


func get_records() -> Array:
	return _records.values()


# ─────────────────────────── 事件计数器（随档） ────────────────────────────

## 累加一个事件计数（键语义由 AchievementService/AchievementConditions 约定）。
func increment_counter(key: String, amount := 1) -> void:
	_counters[key] = int(_counters.get(key, 0)) + amount


func get_counter(key: String) -> int:
	return int(_counters.get(key, 0))


# ─────────────────────────── 存档 round-trip ────────────────────────────

func to_dict() -> Dictionary:
	var records: Array = []
	for record in _records.values():
		records.append(record.to_dict())
	return {"records": records, "counters": _counters.duplicate()}


func from_dict(data: Dictionary) -> void:
	_records.clear()
	for d in data.get("records", []):
		if not (d is Dictionary):
			continue
		var record := AchievementRecord.from_dict(d)
		if not record.def_id.is_empty():
			_records[record.def_id] = record
	var counters: Variant = data.get("counters", {})
	_counters.clear()
	if counters is Dictionary:
		for k in counters:
			_counters[String(k)] = int(counters[k])


# ─────────────────────────── 存档行（inventory/WorldState 同款契约） ────────────────────────────

const _SQL_ROW_DELETE := "DELETE FROM world_state WHERE slot_id = ? AND module_name = 'achievement'"
const _SQL_ROW_SELECT := "SELECT data FROM world_state WHERE slot_id = ? AND module_name = 'achievement'"

## 存档回调：解锁记录写 world_state 模块行（图章存档绑定；由 AchievementAPI
## 单例首建时挂接）。
func _on_game_saving(_slot_index: int) -> void:
	var db = SaveManager.get_db() if SaveManager and SaveManager.has_method("get_db") else null
	var slot_id: int = SaveManager.get_current_slot() if SaveManager and SaveManager.has_method("get_current_slot") else -1
	if db == null or slot_id < 0:
		return
	db.query_with_bindings(_SQL_ROW_DELETE, [slot_id])
	if not db.insert_row("world_state", {
		"slot_id": slot_id,
		"module_name": "achievement",
		"data": JSON.stringify(to_dict()),
	}):
		push_error("[AchievementManager] 存档行写入失败 slot=%d: %s" % [slot_id, str(db.error_message)])


## 读档回调：无行 = 旧档空态；坏 JSON 按空恢复（inventory 同口径）。
func _on_game_loaded(slot_index: int) -> void:
	var db = SaveManager.get_db() if SaveManager and SaveManager.has_method("get_db") else null
	if db == null:
		return
	var rows: Array = []
	if db.query_with_bindings(_SQL_ROW_SELECT, [slot_index]):
		rows = db.query_result
	if rows.is_empty():
		return
	var parsed: Variant = JSON.parse_string(str(rows[0].get("data", "")))
	if parsed is Dictionary:
		from_dict(parsed)
