extends Node
## 全界面质感审计出图（游戏内域）—— 真实 GameRoot/UIRoot，1920×1080。
##
## 覆盖：游戏内 HUD / 暂停菜单 / 设置（游戏·控制·按键）/ 聚落四页 / 技能台账 /
## 物流网络 / 总览报表 / 图鉴三页 / 成就墙 / 叙事档案（列表+信件）/ 背包 / 战斗 HUD。
## 公共层（城镇公共层）与战争情报（战略图）分别由 public_layer_shot / capture_war_intel
## 两个既有工装出图（需不同出身/独立战略图装配）。
##
## 运行（须带窗；静音 + 屏幕外）：
##   godot --path stick-world --audio-driver Dummy --position -3200,-2000 \
##       --resolution 1920x1080 res://tests/dev/ui_polish_game_shots.tscn \
##       -- --out F:/VSCode/stickworld/temp/ui-polish/before
## 产物：<out>/10_in_game_hud.png … 26_battle_hud.png

const GameRootScene: PackedScene = preload("res://modules/world/scenes/game_root.tscn")
const TestHelpers := preload("res://tests/core/test_helpers.gd")

var _out_dir := ""
var _gr: Node = null
var _ui: CanvasLayer = null
var _modal: Control = null


func _ready() -> void:
	_out_dir = _parse_out_dir("F:/VSCode/stickworld/temp/ui-polish/shots_game")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run")


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	_gr = GameRootScene.instantiate()
	add_child(_gr)
	var booted := await TestHelpers.await_condition(
			func() -> bool:
				var root_ui: Variant = _gr.get("ui_root")
				return _gr.get("_boot_world_phase") == false and _gr.get_current_map() != null \
						and root_ui != null and root_ui is CanvasLayer \
						and (root_ui as CanvasLayer).get_node_or_null("ModalOverlay") != null,
			60.0, "GameRoot boot + UIRoot 就绪")
	if not booted:
		push_error("[UIPolishShots] GameRoot 未就绪")
		get_tree().quit(1)
		return
	_ui = _gr.get("ui_root") as CanvasLayer
	_modal = _ui.get_node_or_null("ModalOverlay") as Control
	await _frames(30)
	await _shot("10_in_game_hud")

	# ── 暂停菜单 ──
	_escape()
	await _frames(10)
	await _shot("11_pause_menu")
	_escape()
	await _frames(6)

	# ── 设置：游戏 / 控制键鼠图 / 按键改绑 ──
	_gr.toggle_settings_menu()
	await _frames(10)
	var settings: Control = _gr.get("_settings_menu_panel")
	await _shot("12_settings_game")
	settings.call("_select_category", "control")
	await _frames(8)
	await _shot("13_settings_control")
	settings.call("_select_category", "keys")
	await _frames(10)
	await _shot("14_settings_keys")
	_gr.toggle_settings_menu()
	await _frames(8)

	# ── 聚落管理四页 ──
	var settlement: Control = get_tree().get_first_node_in_group("settlement_panel") as Control
	if settlement != null:
		settlement.open()
		await _frames(12)
		await _shot("15_settlement_org")
		for i in [1, 2, 3]:
			settlement.set("_tab_index", i)
			var tab_bar: Variant = settlement.get("_tab_bar")
			if tab_bar != null and tab_bar is TabBar:
				(tab_bar as TabBar).current_tab = i
			settlement.call("_refresh")
			await _frames(10)
			await _shot(["", "15_settlement_city", "15_settlement_stock", "15_settlement_overview"][i])
		settlement.close()
		await _frames(6)

	# ── 帝国功能面板（K/L/O）──
	await _open_empire("tech_tree", "16_skill_ledger", 16)
	await _open_empire("logistics", "17_logistics", 16)
	await _open_empire("empire_overview", "18_overview_report", 20)

	# ── 图鉴三页（走暂停菜单/快捷键同一 preset 路由，验证 codex 预设独立）──
	_open_empire_panel("codex")
	await _frames(10)
	var codex: Control = _modal.find_child("CodexPanel", true, false) as Control
	if codex != null:
		for section in ["goods", "buildings", "orgs"]:
			codex.call("_set_section", section)
			await _frames(8)
			await _shot("19_codex_%s" % section)
		_escape()
		await _frames(6)

	# ── 成就墙：先解锁几枚真实图章让墙面有对照（走公共 API，非视图摆拍）──
	for def_id in ["ach_first_blood", "ach_first_capture", "ach_first_takeover", "ach_townfolk"]:
		AchievementAPI.unlock(def_id)
	await _frames(6)
	var achievements: Control = _open_empire_panel("collection")
	if achievements != null:
		await _frames(12)
		await _shot("20_achievement_wall")
		_escape()
		await _frames(6)

	# ── 叙事档案（战报编年史）：真实条目 + 信件详情 ──
	UIAPI.narrative_push(UIAPI.NARRATIVE_REPORT, "据点易手",
			"第4天：玩家政权 攻占 青木镇（原属 西岭城邦）", {"day": 4})
	UIAPI.narrative_push(UIAPI.NARRATIVE_REPORT, "战斗结算",
			"第5天：青木镇外遭遇战告捷（歼敌 9，己方损失 5）", {"day": 5})
	UIAPI.narrative_push(UIAPI.NARRATIVE_LETTER, "阶段目标达成：锯木坊出材",
			"「锯木坊出材」达成。\n\n建锯木坊 → 装锯架 → 给锯解槽派人（原木→木材）\n\n下一程的路已在账上排开——账房会继续呈报。",
			{"sender": "聚落账房", "day": 5})
	var narrative: Control = get_tree().get_first_node_in_group("narrative_panel") as Control
	if narrative != null:
		narrative.open()
		await _frames(10)
		await _shot("21_narrative_list")
		var letters: Array = UIAPI.narrative_store().entries(UIAPI.NARRATIVE_LETTER)
		if not letters.is_empty():
			narrative.call("_on_row_pressed", String((letters[0] as NarrativeEntry).id))
			await _frames(6)
			await _shot("22_narrative_letter")
		narrative.close()
		await _frames(6)

	# ── 背包 / 装备 ──
	_gr.toggle_inventory()
	await _frames(10)
	await _shot("23_inventory")
	_gr.toggle_inventory()
	await _frames(6)

	# ── 战斗 HUD：切 BATTLE 模式 + 生成测试单位并框选 ──
	await _battle_hud_shots()

	print("[UIPolishShots] done -> %s" % _out_dir)
	get_tree().quit(0)


# ─────────────────────────────── 面板开关 ────────────────────────────────

func _open_empire_panel(preset_id: String) -> Control:
	var opener: Callable = UIAPI.empire_panel_opener(preset_id)
	if not opener.is_valid():
		push_warning("[UIPolishShots] 预设未接管: %s" % preset_id)
		return null
	var panel: Variant = opener.call(_modal)
	return panel as Control


func _open_empire(preset_id: String, tag: String, wait: int) -> void:
	var panel: Control = _open_empire_panel(preset_id)
	if panel == null:
		return
	await _frames(wait)
	await _shot(tag)
	_escape()
	await _frames(8)


func _escape() -> void:
	if _gr != null and _gr.has_method("_handle_escape"):
		_gr.call("_handle_escape")


# ─────────────────────────────── 战斗 HUD ────────────────────────────────

func _battle_hud_shots() -> void:
	var dispatcher: Node = _gr.get("input_dispatcher")
	if dispatcher != null:
		dispatcher.set_mode(PlayerControlAPI.Mode.BATTLE)
	await _frames(8)
	var map: Node2D = _gr.get_current_map()
	var selection: Node = _gr.get_selection_system()
	if map == null or selection == null:
		return
	# 生成一列测试单位并把相机对准，框选后截战斗底栏
	var scene := preload("res://modules/units/scenes/stickman_entity.tscn")
	var spawn_y: float = map.ground_y + (map.ground_bottom - map.ground_y) * 0.5
	var units: Array = []
	for i in 6:
		var e: Node2D = map.spawn_entity(scene, Vector2(1500.0 + i * 70.0, spawn_y))
		if e != null:
			if e.has_method("set_user_controlled"):
				e.set_user_controlled(false)
			units.append(e)
	if _gr.get("camera_rig") != null and _gr.camera_rig.has_method("jump_to_x"):
		_gr.camera_rig.jump_to_x(1700.0)
	await _frames(8)
	# 围绕生成单位构造框选矩形
	var rect := Rect2(1450.0, spawn_y - 160.0, 520.0, 320.0)
	if selection.has_method("box_select"):
		selection.call("box_select", rect, false)
	await _frames(12)
	await _shot("26_battle_hud")


# ─────────────────────────────── 工具 ────────────────────────────────

func _parse_out_dir(fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			return args[i + 1]
	return fallback


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(tag: String) -> void:
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, tag]
	var err := img.save_png(path)
	print("[UIPolishShots] %s (err=%d)" % [path, err])
