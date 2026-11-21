extends RefCounted
## EconomyAPI 存档行读写（world_state 模块行 settlement_economy）。
##
## 与 org_slots/inventory 同契约：DELETE + INSERT JSON；读档无行 = 旧档空态。
## API 只持 save_db_override（单测注入假 DB）或经 /root/SaveManager 取真 DB。

const SQL_ROW_DELETE := "DELETE FROM world_state WHERE slot_id = ? AND module_name = 'settlement_economy'"
const SQL_ROW_SELECT := "SELECT data FROM world_state WHERE slot_id = ? AND module_name = 'settlement_economy'"


static func save(api, slot_index: int) -> void:
	var db: Object = _db(api)
	if db == null:
		return
	db.query_with_bindings(SQL_ROW_DELETE, [slot_index])
	if not db.insert_row("world_state", {
		"slot_id": slot_index,
		"module_name": "settlement_economy",
		"data": JSON.stringify(api.to_dict()),
	}):
		push_error("[EconomyAPI] 存档行写入失败 slot=%d: %s" % [slot_index, str(db.error_message)])


static func load(api, slot_index: int) -> void:
	var db: Object = _db(api)
	if db == null:
		return
	var rows: Array = []
	if db.query_with_bindings(SQL_ROW_SELECT, [slot_index]):
		rows = db.query_result
	if rows.is_empty():
		return
	var parsed: Variant = JSON.parse_string(str(rows[0].get("data", "")))
	if parsed is Dictionary:
		api.from_dict(parsed)


static func _db(api) -> Object:
	if api.save_db_override != null:
		return api.save_db_override
	var sm: Node = api.get_node_or_null("/root/SaveManager")
	if sm != null and sm.has_method("get_db"):
		return sm.get_db()
	return null
