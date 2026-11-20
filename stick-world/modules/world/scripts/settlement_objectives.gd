extends Node
## 聚落阶段目标链（O1 的轻量先行）：把经济内核的里程碑喂给既有 QuestPanel。
##
## 设计：完整版蓝图 §二/§3.9 的起步阶段；这里只做「第一步」可读目标，
## 不替代后续三出身专属目标链。数据自 economy API（群体真值），不新增存档域
## （读档后按当前状态重算，已完成项不重复播报）。

const QuestPanelScript := preload("res://modules/ui_global/scripts/hud/quest_panel.gd")

const OBJECTIVES := [
	{"id": "production", "title": "搭起生产局",
		"desc": "根组织「生产」槽派人，再筹建生产局（采集/建造/制造三线）"},
	{"id": "lumber", "title": "建伐木队",
		"desc": "生产局→采集→采集中心→伐木槽派人→筹建伐木队，并建一座伐木小屋"},
	{"id": "sawmill", "title": "锯木坊出材",
		"desc": "建锯木坊 → 装锯架 → 给锯解槽派人（原木→木材）"},
	{"id": "forge", "title": "锻造坊开炉",
		"desc": "建锻造坊 → 装熔炉 → 熔炼槽派人（铁矿+木材→铁水→铁剑）"},
	{"id": "army", "title": "常备军成军",
		"desc": "建兵营 → 根组织军事槽筹建常备军 → 军事岗派人"},
	{"id": "first_blood", "title": "第一次出征",
		"desc": "带兵出征，打赢一场战斗并占领敌城（Tab 战略图选目标）"},
]

var _root: Node = null
var _api: Node = null
var _panel: Control = null
var _next: int = 0
var _done: Dictionary = {}


func setup(root: Node) -> void:
	_root = root
	_api = root.get_tree().get_first_node_in_group("economy_api")
	_mount_panel(root)
	if _api != null and _api.has_signal("settlement_changed"):
		_api.settlement_changed.connect(_evaluate)
	var bus := root.get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("territory_captured"):
		bus.territory_captured.connect(_on_territory_captured)
	call_deferred("_evaluate")


func _mount_panel(root: Node) -> void:
	var ui_root: Variant = root.get("ui_root")
	if not (ui_root is Control):
		return
	var panel: Control = QuestPanelScript.new()
	if not (ui_root as Control).add_to_slot("HudOverlay", panel):
		panel.queue_free()
		return
	(ui_root as Control).place_in_zone(&"top_left_stack", panel)
	_panel = panel


func _evaluate() -> void:
	if _api == null or not _api.is_initialized() or _panel == null:
		return
	while _next < OBJECTIVES.size():
		var obj: Dictionary = OBJECTIVES[_next]
		if not _is_done(String(obj["id"])):
			_panel.show_quest(String(obj["title"]), String(obj["desc"]))
			return
		_panel.mark_done(String(obj["title"]))
		_done[String(obj["id"])] = true
		_next += 1
	_panel.show_all_done()


func _is_done(obj_id: String) -> bool:
	match obj_id:
		"production":
			return not _api.state.first_org_of_template("production_bureau").is_empty()
		"lumber":
			var o: Dictionary = _api.state.first_org_of_template("lumber_team")
			return not o.is_empty() and not String(o.get("building_id", "")).is_empty()
		"sawmill":
			var o: Dictionary = _api.state.first_org_of_template("sawmill_shop")
			return not o.is_empty() and not String(o.get("building_id", "")).is_empty() \
				and _api.state.org_equip(o, "锯架")
		"forge":
			var o: Dictionary = _api.state.first_org_of_template("smithy_shop")
			return not o.is_empty() and not String(o.get("building_id", "")).is_empty() \
				and _api.state.org_equip(o, "熔炉")
		"army":
			var o: Dictionary = _api.state.first_org_of_template("standing_army")
			return not o.is_empty() and (o.get("slots", {}).get("军事", {}).get("persons", []) as Array).size() > 0
		"first_blood":
			return bool(_done.get("first_blood", false))
	return false


func _on_territory_captured(_settlement_id: String, _from: String, to: String) -> void:
	if to != "player":
		return
	_done["first_blood"] = true
	_evaluate()
