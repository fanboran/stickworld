extends Node
## 终局判定：玩家政权控制 ≥80% 城市 → 统合世界面板（一次）。
## 只读 WorldState 聚合；不停止游戏（面板关闭后继续沙盒）。

const VICTORY_RATIO := 0.80

var _root: Node = null
var _won: bool = false


func setup(root: Node) -> void:
	_root = root
	var bus := root.get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("world_day_advanced"):
		bus.world_day_advanced.connect(_check)
	if bus != null and bus.has_signal("territory_captured"):
		bus.territory_captured.connect(func(_s: String, _f: String, _t: String) -> void: _check())
	call_deferred("_check")


func _check() -> void:
	if _won:
		return
	var ws := get_node_or_null("/root/WorldState")
	if ws == null:
		return
	var cities: Dictionary = ws.get("cities")
	var total := cities.size()
	if total <= 0:
		return
	var owned := 0
	for sid in cities:
		var c: Variant = cities[sid]
		if c != null and "owner_state_id" in c and str(c.owner_state_id) == "player":
			owned += 1
	if owned < maxi(1, int(ceil(float(total) * VICTORY_RATIO))):
		return
	_won = true
	if ws.has_method("grant_unlock"):
		ws.grant_unlock("world_unified")
	# 通关礼炮（victory_fanfare）：与战斗结算的 battle_ended_win 分键——
	# 这是"统合世界"的一次性仪式，不是某一场战斗的胜负。
	if AudioManager != null:
		AudioManager.play_event("victory_fanfare")
	var ui_root: Variant = _root.get("ui_root")
	if ui_root is CanvasLayer:
		var panel: Control = UIAPI.create_world_victory_panel()
		if (ui_root as CanvasLayer).add_to_slot("ModalOverlay", panel):
			panel.setup("你已控制 %d / %d 座城市（%.0f%%）——世界在你的名下重新归一。" % [
				owned, total, 100.0 * float(owned) / float(total)],
				{"owned": owned, "total": total,
				"days": int(float(ws.game_time) / 24.0),
				"factions": (ws.factions as Dictionary).size()})
		else:
			panel.queue_free()
