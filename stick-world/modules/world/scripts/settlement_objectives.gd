extends Node
## 聚落阶段目标链（O1 的轻量先行）：把经济内核的里程碑喂给既有 QuestPanel，
## 完成时经叙事档案落信件（UIAPI.narrative_push）。
##
## 设计：完整版蓝图 §二/§3.9 的起步阶段；这里只做「第一步」可读目标，
## 不替代后续三出身专属目标链。数据自 economy API（群体真值），不新增存档域
## （读档后按当前状态重算，已完成项不重复播报）。

## 里程碑 → 解锁发放（WorldState.grant_unlock；幂等，已解锁不重复播报）
const UNLOCK_GRANTS := {
	"sawmill": ["tech_smithing"],
	"forge": ["tech_medicine", "tech_military_1"],
	"army": ["tech_education"],
}
const UNLOCK_LABELS := {
	"tech_smithing": "锻造坊",
	"tech_medicine": "药剂坊",
	"tech_military_1": "兵营/训练场",
	"tech_education": "书院",
}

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
## 评估重入门（settlement_changed 是本函数的上游信号，目标完成时又会经
## followers.add_renown 再发一次——无门会同步递归到栈溢出，实机载入完全体
## 样板必现；重入时直接返回，待本轮推进完 _next/_done 后的下一拍再评估）
var _evaluating: bool = false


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
	if not (ui_root is CanvasLayer):
		return
	var panel: Control = UIAPI.QUEST_PANEL_SCRIPT.new()
	if not (ui_root as CanvasLayer).add_to_slot("HudOverlay", panel):
		panel.queue_free()
		return
	(ui_root as CanvasLayer).place_in_zone(&"top_left_stack", panel)
	_panel = panel


func _evaluate() -> void:
	if _evaluating:
		return
	if _api == null or not _api.is_initialized() or _panel == null:
		return
	_evaluating = true
	_evaluate_inner()
	_evaluating = false


func _evaluate_inner() -> void:
	# 无聚落出身（该溜子/城邦平民）：第一个目标不是生产，是建立聚落
	if _api.state.building("town_hall", 0).is_empty():
		_panel.show_quest("建立聚落", "按 B 打开聚落管理 → 点「建立聚落」拿到市政厅/仓库，再从组织页搭生产线")
		return
	while _next < OBJECTIVES.size():
		var obj: Dictionary = OBJECTIVES[_next]
		if not _is_done(String(obj["id"])):
			_panel.show_quest(String(obj["title"]), String(obj["desc"]))
			return
		# 先记账再发侧效应：renown 会同步触发 settlement_changed → _evaluate；
		# 重入门已挡住，但即使未来去掉门，先推进 _next 也不会对同一目标循环
		_panel.mark_done(String(obj["title"]))
		_grant_unlocks(String(obj["id"]))
		_done[String(obj["id"])] = true
		_next += 1
		if _api.followers != null:
			_api.followers.add_renown(2)
		_notify_objective_done(String(obj["id"]), String(obj["title"]), String(obj["desc"]))
	_panel.show_all_done()


## 阶段目标完成 → 叙事档案信件（真实事件源之一）。去重记忆 = WorldState.unlocks
## 的 objective_done_* 位（随档持久）：读档重算不重发信件。
func _notify_objective_done(obj_id: String, title: String, desc: String) -> void:
	var ws := get_node_or_null("/root/WorldState")
	if ws == null or not ws.has_method("grant_unlock"):
		return
	if not ws.grant_unlock("objective_done_" + obj_id):
		return
	# 阶段目标达成 = 玩法意义上的"任务完成"：quest_done 三音上行铃（一次性，
	# 500ms 节流；与采集的 harvest_gain 微奖励音分属不同层级）。
	if AudioManager != null:
		AudioManager.play_event("quest_done")
	var day := 0
	if ws.get("game_time") != null:
		day = int(float(ws.get("game_time")) / 24.0) + 1
	UIAPI.narrative_push(UIAPI.NARRATIVE_LETTER, "阶段目标达成：%s" % title,
			"「%s」达成。\n\n%s\n\n下一程的路已在账上排开——账房会继续呈报。" % [title, desc],
			{"sender": "聚落账房", "day": day, "meta": {"objective_id": obj_id}})


func _grant_unlocks(obj_id: String) -> void:
	var ws := get_node_or_null("/root/WorldState")
	if ws == null or not ws.has_method("grant_unlock"):
		return
	for unlock_id in (UNLOCK_GRANTS.get(obj_id, []) as Array):
		if not ws.grant_unlock(String(unlock_id)):
			continue
		var bus := get_node_or_null("/root/EventBus")
		if bus != null and bus.has_signal("ui_notification"):
			bus.ui_notification.emit("解锁",
					"新建筑可建：%s" % String(UNLOCK_LABELS.get(unlock_id, unlock_id)), "good")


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
