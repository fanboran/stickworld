extends Node
## 设置·按键页出图（真实 SettingsMenuPanel + KeybindSettingsView）。
## 运行（须带窗）：
##   godot --path stick-world res://tests/dev/keybind_settings_shot.tscn --resolution 1920x1080
## 产物：user://shots/keybind_default.png（列表态）、keybind_capture.png（捕获态）

const SHOT_DIR := "user://shots"
const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const SettingsScript := preload("res://modules/ui_global/scripts/panels/settings_menu_panel.gd")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _frames(4)
	var modal: Control = ui.get_node_or_null("ModalOverlay") as Control
	if modal == null:
		print("[KeybindShot] ModalOverlay 缺失")
		get_tree().quit(1)
		return
	var sp := UIKit.full_rect(SettingsScript, "SettingsMenuPanel")
	modal.add_child(sp)
	sp.setup(null)
	sp.open()
	await _frames(4)
	sp.call("_select_category", "keys")
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/keybind_default.png" % SHOT_DIR)
	print("[KeybindShot] %s" % ProjectSettings.globalize_path("%s/keybind_default.png" % SHOT_DIR))
	# 捕获态：把「空挥 G」那一格切到「按键…」
	var view: Control = sp.find_child("KeybindSettingsView", true, false) as Control
	if view == null:
		# 视图节点名由类名自动派生，兜底按类找
		for c in sp.find_children("*", "VBoxContainer", true, false):
			if c is KeybindSettingsView:
				view = c
				break
	if view != null:
		for btn in view.find_children("*", "Button", true, false):
			if (btn as Button).text == "G":
				view.call("_start_capture", "user_control/swing", 0, btn)
				break
		await _frames(4)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/keybind_capture.png" % SHOT_DIR)
		print("[KeybindShot] %s" % ProjectSettings.globalize_path("%s/keybind_capture.png" % SHOT_DIR))
	print("[KeybindShot] done")
	get_tree().quit(0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
