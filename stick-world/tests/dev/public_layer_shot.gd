extends Node
## 城镇公共层实机截图（城邦平民出身，出生在 AI 城）：
## 真 GameRoot 新开局 → 等经济/地图就绪 → C 键同路径 toggle_panel → 截图。
## 运行（须带窗）：
##   <godot> --path stick-world res://tests/dev/public_layer_shot.tscn --resolution 1920x1080
## 产物：user://shots/public_layer.png

const SHOT_DIR := "user://shots"
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	if WorldState != null:
		WorldState.player_origin = "townsman"
	var root: Node = GameRootScene.instantiate()
	add_child(root)
	var api: Node = null
	for i in 900:
		await get_tree().process_frame
		api = get_tree().get_first_node_in_group("economy_api")
		if api != null and api.is_initialized() and root.get_current_map() != null:
			break
	var svc: Node = get_tree().get_first_node_in_group("public_layer_service")
	if api == null or not api.is_initialized() or svc == null:
		print("[PublicLayerShot] 经济/服务未就绪")
		get_tree().quit(1)
		return
	# 等 world_map 完成玩家所在地反查（map_loaded 后一帧）
	for i in 30:
		await get_tree().process_frame
		if String(svc._current_city_id()).begins_with("settlement_"):
			break
	svc.toggle_panel()
	await get_tree().create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/public_layer.png" % SHOT_DIR
	var err := img.save_png(path)
	if err != OK:
		print("[PublicLayerShot] 截图失败 err=%d" % err)
		get_tree().quit(1)
		return
	print("[PublicLayerShot] %s  %dx%d  city=%s ai=%s" % [
		ProjectSettings.globalize_path(path), img.get_width(), img.get_height(),
		str(svc._city_id), str(svc._is_ai_city)])
	get_tree().quit(0)
