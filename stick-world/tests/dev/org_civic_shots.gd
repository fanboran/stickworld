extends Node
## 组织控制中枢截图工装（必须带显示运行）——组织页 / 页签门控 / 建造页 / 剖视图的
## 逐态截图，供对话贴图判读与回归对照。
##
##   godot --audio-driver Dummy --position -3200,-2000 --resolution 1920x1080 \
##         --path stick-world res://tests/dev/org_civic_shots.tscn -- [--only=a,b]
##
## 产物：res://temp/org-civic/<名>.png（gitignored，每条打一行绝对路径）。
## 场景即真相：UIRoot 场景装配 + SettlementPanel 走 UIKit.full_rect 进 ModalOverlay 槽；
## 本脚本只造经济状态、驱动面板（真实鼠标事件走视口输入管线）与拍照。
## --only 只跑点名场景（逗号分隔）；不带参数全跑。

const OUT_DIR := "res://temp/org-civic/"
const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")
const ApiScript := preload("res://modules/economy/api.gd")


class FakeRoot extends Node:
	var api: Node = null

	func get_economy_api() -> Node:
		return api


var _api: Node = null
var _panel: Control = null
var _only: Array = []
var _out_dir := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			_only = arg.trim_prefix("--only=").split(",")
	_out_dir = ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(_out_dir)
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _frames(3)
	_api = ApiScript.new()
	_api.name = "EconomyAPI"
	add_child(_api)
	var fake := FakeRoot.new()
	fake.name = "FakeGameRoot"
	fake.api = _api
	add_child(fake)
	_panel = UIKit.full_rect(PanelScript, "SettlementPanel")
	ui.add_to_slot("ModalOverlay", _panel)
	_panel.setup(fake)
	await _scenes()
	print("=== ORG CIVIC SHOTS DONE ===")
	get_tree().quit()


func _scenes() -> void:
	# ① 页签门控：开局四页全锁
	_api.setup(20261124)
	_panel.open()
	await _stable()
	await _scene("01_tabs_locked", func() -> void:
		await _hover(_tab("prod")))
	# ② 点「生产」空槽 → 页签解锁过渡（中途一帧 + 落定）
	await _scene("02a_place_empty_hover", func() -> void:
		await _hover(_row("o001", "生产")))
	await _click(_row("o001", "生产"))
	await _frames(3)
	await _shot("02b_tab_unlocking")
	await _frames(30)
	await _shot("02c_placed_ops")
	# ③ 筹建读条：经「生产」槽操作条下筹建生产局
	var build := _find("Build_o001_生产_production_bureau")
	if build != null:
		_click(build)
		await _frames(6)
		_api.advance(1.6)
		_panel.request_refresh()
		await _stable()
		await _hover(_row("o001", "生产"))
		await _shot("03a_founding_bar")
		_api.advance(1.6)
		_panel.request_refresh()
		await _stable()
		_panel.select_org("o002")
		await _stable()
		await _shot("03b_founded_chief")
	# ④ 锁页不切走：在生产页撤走经办人 → 页面盖锁卡
	_panel.set_tab("prod")
	await _stable()
	_api.pull_persons("o002", "采集")
	_panel.selection = {"org": "", "slot": "", "building_type": "", "building_idx": -1}
	_panel.request_refresh()
	await _stable()
	await _frames(40)
	await _shot("04_page_relocked")
	# ⑤ 完全体样板：组织页全景
	_api.load_demo()
	_panel.set_tab("org")
	await _stable()
	await _shot("05_org_board_demo")
	_panel.select_org("o002")
	await _stable()
	await _shot("06_org_control_panel")
	var eng := ""
	for oid in _api.get_order():
		if String(_api.get_org(String(oid)).get("template", "")) == "construction_crew":
			eng = String(oid)
	if not eng.is_empty():
		_panel.select_org(eng)
		await _stable()
		await _shot("07_org_crew_two_tier")
	get_tree().quit(0)


# ───────────────────────── 场景调度 ─────────────────────────

func _wanted(name: String) -> bool:
	return _only.is_empty() or _only.has(name)


## 点名场景：不在 --only 名单直接跳过。
func _scene(name: String, body: Callable) -> void:
	if _wanted(name):
		await body.call()


# ───────────────────────── 驱动 ─────────────────────────

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## 让面板落定：强制刷新 + 等过渡走完。
func _stable() -> void:
	_panel.request_refresh()
	await _frames(3)


func _find(node_name: String) -> Control:
	var n := _panel.find_child(node_name, true, false)
	return n as Control


func _tab(tab_id: String) -> Control:
	return _panel.find_child("TabStrip", true, false) as Control


func _row(org_id: String, slot_name: String) -> Control:
	return _find("Slot_%s_%s" % [org_id, slot_name])


## 真实鼠标事件走视口输入管线（命中区/悬停态与玩家操作同路）。
func _mouse(control: Control, local: Vector2, pressed: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	_push_at(control, local, ev)


func _push_at(control: Control, local: Vector2, ev: InputEvent) -> void:
	var canvas := control.get_global_transform() * local
	var pos: Vector2 = get_viewport().get_final_transform() * canvas
	ev.position = pos
	if ev is InputEventMouse:
		(ev as InputEventMouse).global_position = pos
	get_viewport().push_input(ev)


func _click(control: Control, local: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if control == null:
		push_error("[OrgCivicShots] 点击目标缺失")
		return
	var at := control.size * 0.5 if local.x < 0.0 else local
	var move := InputEventMouseMotion.new()
	_push_at(control, at, move)
	var pos: Vector2 = get_viewport().get_final_transform() * (control.get_global_transform() * at)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	press.global_position = pos
	get_viewport().push_input(press)   # 按下即可能触发重建（控件随之失效），松开按坐标补发
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	release.global_position = pos
	get_viewport().push_input(release)


## 悬停到提示弹出（tooltip_delay + 余量）。
func _hover(control: Control, local: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if control == null:
		push_error("[OrgCivicShots] 悬停目标缺失")
		return
	var at := control.size * 0.5 if local.x < 0.0 else local
	var move := InputEventMouseMotion.new()
	_push_at(control, at, move)
	await _frames(45)


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s%s.png" % [_out_dir, shot_name]
	img.save_png(path)
	print("[OrgCivicShots] %s -> %s" % [shot_name, path])
