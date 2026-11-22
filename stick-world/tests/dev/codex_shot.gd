extends Node
## 图鉴面板出图（真实 UIRoot + UIAPI.open_codex；物品/建筑/组织三页各一张）。
## 运行（须带窗）：
##   godot --path stick-world res://tests/dev/codex_shot.tscn --resolution 1920x1080
## 产物：user://shots/codex_{goods,buildings,orgs}.png

const SHOT_DIR := "user://shots"
const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")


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
		print("[CodexShot] ModalOverlay 缺失")
		get_tree().quit(1)
		return
	UIAPI.open_codex(modal)
	await _frames(10)
	var panel: Control = ui.find_child("CodexPanel", true, false) as Control
	if panel == null:
		print("[CodexShot] 面板未打开")
		get_tree().quit(1)
		return
	var sections := ["goods", "buildings", "orgs"]
	for section in sections:
		panel.call("_set_section", section)
		await _frames(6)
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path := "%s/codex_%s.png" % [SHOT_DIR, section]
		img.save_png(path)
		print("[CodexShot] %s" % ProjectSettings.globalize_path(path))
	print("[CodexShot] done")
	get_tree().quit(0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
