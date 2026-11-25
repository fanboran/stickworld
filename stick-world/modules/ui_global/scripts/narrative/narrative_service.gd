extends Node
## 叙事服务 —— 把真实事件接进叙事档案库（战报/字幕的生产端）+ 面板/字幕条装配。
##
## 订阅面（零跨模块 get_node）：
##   - EventBus.territory_captured / battle_settled / world_day_advanced
##   - economy api（group economy_api，鸭型 connect）feed_posted —— 经济内核
##     呈报流的"佳报"行（科研院出技能、占领反哺等）转字幕条
## 阶段目标完成信件由 world 的 settlement_objectives 直接经 UIAPI.narrative_push
## 写入（那是目标链本体，不在本服务重复推导）。
## 条目为运行时环形缓冲（world_chronicle 同口径），新开局经 UIAPI.narrative_reset 清空。
## 装配：UIAPI.mount_narrative_service(root)（幂等，组内查重）。

const PANEL_SCRIPT: GDScript = preload("res://modules/ui_global/scripts/narrative/narrative_panel.gd")
const OVERLAY_SCRIPT: GDScript = preload("res://modules/ui_global/scripts/narrative/subtitle_overlay.gd")

var _root: Node = null
var _overlay: SubtitleOverlay = null
var _store: NarrativeStore = null
## economy api 未挂上标记（装配序晚于本服务时每帧一探，挂上即停）
var _econ_pending := true


func setup(root: Node) -> void:
	_root = root
	_store = UIAPI.narrative_store()
	add_to_group("narrative_service")
	_store.entry_pushed.connect(_on_entry_pushed)
	var bus := get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("world_day_advanced"):
			bus.world_day_advanced.connect(_on_day_advanced)
		if bus.has_signal("territory_captured"):
			bus.territory_captured.connect(_on_capture)
		if bus.has_signal("battle_settled"):
			bus.battle_settled.connect(_on_battle_settled)
	# 经济内核呈报流（佳报 → 字幕条）
	_connect_economy_feed()
	_mount_ui(root)


## economy api 可能晚于本服务进树（装配序依赖时）：每帧一探补挂。
func _process(_delta: float) -> void:
	if _econ_pending:
		_connect_economy_feed()


func _connect_economy_feed() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var econ: Node = tree.get_first_node_in_group("economy_api")
	if econ != null and econ.has_signal("feed_posted") \
			and not econ.feed_posted.is_connected(_on_feed_posted):
		econ.feed_posted.connect(_on_feed_posted)
		_econ_pending = false


## 面板挂 ModalOverlay 槽（V 键契约组 chronicle_panel）；字幕条钉 bottom_center zone。
func _mount_ui(root: Node) -> void:
	var ui_root: Variant = root.get("ui_root")
	if not (ui_root is CanvasLayer):
		return
	var layer: CanvasLayer = ui_root as CanvasLayer
	var panel: Control = UIKit.full_rect(PANEL_SCRIPT, "NarrativePanel")
	if layer.add_to_slot("ModalOverlay", panel):
		panel.setup(root)
	else:
		panel.queue_free()
	_overlay = OVERLAY_SCRIPT.new()
	_overlay.name = "SubtitleOverlay"
	if layer.add_to_slot("HudOverlay", _overlay) and layer.has_method("place_in_zone"):
		layer.place_in_zone(&"bottom_center", _overlay)
	else:
		_overlay.queue_free()
		_overlay = null


# ─────────────────────────── 事件 → 叙事 ────────────────────────────

func _on_day_advanced() -> void:
	_econ_pending = true  # 天脉冲顺带探一次补挂（零事件期兜底）


## 世界易手 → 战报（AI 互战与玩家征服同表；文本口径与 world_chronicle 一致）
func _on_capture(settlement_id: String, from_faction: String, to_faction: String) -> void:
	var day := _current_day()
	var text := "第%d天：%s 攻占 %s（原属 %s）" % [
		day, _faction_name(to_faction), _city_name(settlement_id), _faction_name(from_faction)]
	_store.push(NarrativeEntry.KIND_REPORT, "据点易手", text,
			{"day": day, "meta": {"settlement_id": settlement_id, "to": to_faction}})


## 战斗结算 → 战报（只记玩家阵营参战的战斗；AI 互战由易手战报承载）
## 玩家是否参战看 BattleContext（slot 枚举不是政权 id；player_faction 是
## FACTION_ATTACKER/DEFENDER 的 int 槽位，不能当政权 id 比较——2026-11 全流程
## QA 在此触发 String(int) 构造错误，故改读 ctx 的账面字段）。
func _on_battle_settled(battle_id: String, summary: Dictionary) -> void:
	var ctx: Variant = summary.get("context", null)
	var player_involved: bool = false
	if ctx != null:
		player_involved = bool(ctx.get("is_player_attacker")) \
				or str(ctx.get("defender_faction_id")) == "player"
	if not player_involved:
		return
	var day := _current_day()
	var wins: bool = bool(summary.get("player_wins", false))
	var cas: Dictionary = summary.get("casualties", {})
	var total_cas := 0
	for k in cas:
		total_cas += int(cas[k])
	var result := "我方获胜" if wins else "我方战败"
	var text := "第%d天：战斗结束——%s（双方阵亡 %d 人，历时 %d 秒）" % [
		day, result, total_cas, int(float(summary.get("duration", 0.0)))]
	_store.push(NarrativeEntry.KIND_REPORT, "战斗结算", text,
			{"day": day, "meta": {"battle_id": battle_id, "wins": wins}})


## 经济佳报 → 字幕条（科研院出新技能、占领反哺等；原文照播，零转述失真）
func _on_feed_posted(text: String, level: String) -> void:
	if level != "good":
		return
	_store.push(NarrativeEntry.KIND_SUBTITLE, "", text, {"day": _current_day()})


## 字幕条目即时上屏（信件/战报不走上屏，进面板队列）
func _on_entry_pushed(e: NarrativeEntry) -> void:
	if e.kind == NarrativeEntry.KIND_SUBTITLE and _overlay != null:
		_overlay.push_caption(e.body)


# ─────────────────────────── 名称解析（WorldState 账面） ────────────────────────────

func _current_day() -> int:
	if WorldState == null:
		return 0
	return int(WorldState.game_time / 24.0) + 1


func _faction_name(faction_id: String) -> String:
	if faction_id == "player":
		return "玩家政权"
	if WorldState == null:
		return faction_id
	var f: Variant = (WorldState.get("factions") as Dictionary).get(faction_id, null)
	if f != null and "name" in f:
		return String(f.get("name"))
	return faction_id


func _city_name(settlement_id: String) -> String:
	if WorldState == null:
		return settlement_id
	var c: Variant = (WorldState.get("cities") as Dictionary).get(settlement_id, null)
	if c != null and "tile_key" in c:
		return String(c.get("tile_key"))
	return settlement_id
