extends Node
## 主菜单出图（发行观感自查）：真实 main_menu.tscn → 稳定后 1920×1080 截图。
## 运行（须带窗）：
##   godot --path stick-world res://tests/dev/main_menu_shot.tscn --resolution 1920x1080
## 产物：user://shots/main_menu.png

const MenuScene := preload("res://modules/ui_global/scenes/menus/main_menu.tscn")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	var menu := MenuScene.instantiate()
	add_child(menu)
	# 等标题入场/呼吸稳定（90 帧，约 1.5s）
	for i in 90:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://shots")
	var path := "user://shots/main_menu.png"
	img.save_png(path)
	print("[MainMenuShot] %s" % ProjectSettings.globalize_path(path))
	get_tree().quit(0)
