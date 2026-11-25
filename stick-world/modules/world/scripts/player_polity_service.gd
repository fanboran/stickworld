extends Node
## 成政权节点（M5 先行）：玩家聚落所在 tile 归属改为 "player"，并同步战略图染色。
##
## 触发：
##   - 部落首领：WorldState.new_run_started 后（经济已初始化且已有市政厅）
##   - 该溜子/城邦平民：EconomyAPI.settlement_founded（建立聚落后）
## 只改 CityState.owner_state_id + world_map.api.set_tile_owner；不改世界规则。
## 这是玩家被 AI 纳入战争判定的节点（蓝图 §3.9）。

var _root: Node = null
var _api: Node = null


func setup(root: Node) -> void:
	_root = root
	_api = root.get_tree().get_first_node_in_group("economy_api")
	if _api != null and _api.has_signal("settlement_founded"):
		_api.settlement_founded.connect(_on_founded)
	var ws := root.get_node_or_null("/root/WorldState")
	if ws != null and ws.has_signal("new_run_started"):
		ws.new_run_started.connect(func() -> void: call_deferred("_maybe_claim"))
	call_deferred("_maybe_claim")


func _on_founded() -> void:
	_claim()


func _maybe_claim() -> void:
	if _api == null or not _api.is_initialized():
		return
	if _api.get_origin() != "tribal":
		return
	_claim()


func _claim() -> void:
	if _api == null or not _api.is_initialized():
		return
	if _api.state.building("town_hall", 0).is_empty():
		return
	var strategic: Node = _root.get("_strategic_map")
	var map_api: Node = strategic.get_node_or_null("Content/Api") if strategic != null else null
	if map_api == null or not map_api.has_method("get_player_settlement"):
		return
	var sid := String(map_api.get_player_settlement())
	if sid.is_empty():
		return
	var ws := _root.get_node_or_null("/root/WorldState")
	if ws == null:
		return
	var cities: Dictionary = ws.get("cities")
	var city: Variant = cities.get(sid, null)
	if city == null:
		return
	if str(city.owner_state_id) == "player":
		return
	city.owner_state_id = "player"
	if map_api.has_method("set_tile_owner"):
		map_api.set_tile_owner(String(city.tile_key), "player")
	var factions: Dictionary = ws.get("factions")
	var pf: Variant = factions.get("player", null)
	if pf != null and "capital_settlement_id" in pf:
		pf.capital_settlement_id = sid
	var bus := get_node_or_null("/root/EventBus")
	if OS.get_environment("STICK_ECONOMY_VERBOSE") == "1":
		print("[Polity] claimed ", sid, " tile=", String(city.tile_key))
	if bus != null and bus.has_signal("ui_notification"):
		bus.ui_notification.emit("成政权", "聚落所在领地已归你名下——世界将把你当作一个政权对待", "good")
	_api.state.feed.append({"t": _api.state.hours,
		"text": "成政权：%s 归属玩家政权；AI 政权开始把你纳入战争判定" % sid, "level": "good"})
