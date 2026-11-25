extends Node
## 聚落管理面板截图自检（必须带显示运行）：
##   godot --path stick-world --resolution 1920x1080 res://tests/dev/economy_panel_shots.tscn
## 产物：user://shots/settlement_*.png（组织/建筑/仓库/总览四页）。
## 场景即真相：UIRoot 场景装配 + SettlementPanel 走 UIKit.full_rect 进 ModalOverlay 槽；
## 本脚本只造经济状态与拍照。

const SHOT_DIR := "user://shots"
const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")
const ApiScript := preload("res://modules/economy/api.gd")


class FakeRoot extends Node:
	var api: Node = null

	func get_economy_api() -> Node:
		return api


var _api: Node = null
var _panel: Control = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _frames(3)
	_api = ApiScript.new()
	_api.name = "EconomyAPI"
	add_child(_api)
	_api.setup(20261120)  # 先拍开局空槽形态
	var fake := FakeRoot.new()
	fake.name = "FakeGameRoot"
	fake.api = _api
	add_child(fake)
	_panel = UIKit.full_rect(PanelScript, "SettlementPanel")
	ui.add_to_slot("ModalOverlay", _panel)
	_panel.setup(fake)
	_panel.open()
	await _frames(8)
	await _shot("settlement_00_start")
	_api.load_demo()
	# 总览技能台账/追随者候选的展示夹具（不影响前面开局截图）
	_api.state.renown = 8
	_api.state.hire_candidate = {
		"name": "游荡者", "attrs": {"str": 6, "int": 6, "agi": 5, "cft": 7, "cmd": 4},
		"skills": ["木工", "锻造"], "cost": 36, "renown": false,
	}
	await _frames(4)
	await _shot("settlement_01_org")
	_panel._tab_index = 1
	_panel._refresh()
	await _frames(6)
	await _shot("settlement_02_city")
	_panel._tab_index = 2
	_panel._refresh()
	await _frames(6)
	await _shot("settlement_03_stock")
	_panel._tab_index = 3
	_panel._refresh()
	await _frames(6)
	await _shot("settlement_04_overview")
	print("=== SETTLEMENT PANEL SHOTS DONE ===")
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/%s.png" % [SHOT_DIR, shot_name])
	print("[SettlementShots] %s.png" % shot_name)
