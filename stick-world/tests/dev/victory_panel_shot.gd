extends Node
## 统合世界终局面板出图（验收证据：终局 UI 观感）。
##   godot --path stick-world --audio-driver Dummy --position -3200,-2000 \
##     res://tests/dev/victory_panel_shot.tscn --resolution 1920x1080
## 产物：user://shots/world_victory.png

const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _frames(4)
	var modal: Control = ui.get_node_or_null("ModalOverlay") as Control
	if modal == null:
		print("[VictoryShot] ModalOverlay 缺失")
		get_tree().quit(1)
		return
	var panel := UIAPI.create_world_victory_panel()
	if ui.has_method("add_to_slot"):
		ui.add_to_slot("ModalOverlay", panel)
	else:
		modal.add_child(panel)
	panel.setup("你已控制 830 / 1036 座城市（80.1%）——世界在你的名下重新归一。",
			{"owned": 830, "total": 1036, "days": 412, "factions": 7})
	await _frames(8)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("user://shots")
	var path := "user://shots/world_victory.png"
	get_viewport().get_texture().get_image().save_png(path)
	print("[VictoryShot] %s" % ProjectSettings.globalize_path(path))
	get_tree().quit(0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
