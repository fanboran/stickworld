extends Node
## 编年史（W5 轻量先行）：把世界域的重要事件记成可回看的条目，并在发生时
## 经既有通知 feed 播报。数据源 = EventBus.territory_captured（C1 易手 / W3 离屏
## 战争共用）+ world_day_advanced；不新增存档域（运行时环形缓冲，读档重开）。

const MAX_ENTRIES := 200

var _root: Node = null
var _day: int = 0
var _last_capture_day: int = -1
var _entries: Array = []


func setup(root: Node) -> void:
	_root = root
	add_to_group("world_chronicle")
	var bus := root.get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if bus.has_signal("world_day_advanced"):
		bus.world_day_advanced.connect(_on_day)
	if bus.has_signal("territory_captured"):
		bus.territory_captured.connect(_on_capture)


func _on_day() -> void:
	_day += 1


func _on_capture(settlement_id: String, from_faction: String, to_faction: String) -> void:
	# 同一天多场易手只播第一条（防高速推进时通知刷屏；编年史仍全记）
	var broadcast := _day != _last_capture_day
	_last_capture_day = _day
	var to_name := _faction_name(to_faction)
	var from_name := _faction_name(from_faction)
	var city_name := _city_name(settlement_id)
	var text := "第%d天：%s 攻占 %s（原属 %s）" % [_day, to_name, city_name, from_name]
	_entries.append({"day": _day, "text": text, "settlement_id": settlement_id,
		"from": from_faction, "to": to_faction})
	if _entries.size() > MAX_ENTRIES:
		_entries.pop_front()
	if broadcast:
		var bus := get_node_or_null("/root/EventBus")
		if bus != null and bus.has_signal("ui_notification"):
			bus.ui_notification.emit("战报", text, "info")


func get_entries() -> Array:
	return _entries.duplicate(true)


func _faction_name(faction_id: String) -> String:
	if faction_id == "player":
		return "玩家政权"
	var ws := get_node_or_null("/root/WorldState")
	if ws != null:
		var f: Variant = (ws.get("factions") as Dictionary).get(faction_id, null)
		if f != null and "name" in f:
			return String(f.get("name"))
	return faction_id


func _city_name(settlement_id: String) -> String:
	var ws := get_node_or_null("/root/WorldState")
	if ws != null:
		var c: Variant = (ws.get("cities") as Dictionary).get(settlement_id, null)
		if c != null and "tile_key" in c:
			return String(c.get("tile_key"))
	return settlement_id
