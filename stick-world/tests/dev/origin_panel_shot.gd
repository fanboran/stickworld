extends Node
## 出身选择面板截图（需显示运行）：
##   godot --path stick-world --resolution 1920x1080 res://tests/dev/origin_panel_shot.tscn
const PanelScript := preload("res://modules/ui_global/scripts/menus/origin_select_panel.gd")
func _ready() -> void:
	call_deferred("_run")
func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	var p: Control = PanelScript.new()
	add_child(p)
	p.setup(func(origin: String) -> void: print("[OriginShot] selected=", origin))
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://shots/origin_select.png")
	print("[OriginShot] origin_select.png")
	get_tree().quit()
