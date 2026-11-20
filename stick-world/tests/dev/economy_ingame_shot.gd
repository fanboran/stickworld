extends Node
## 实机聚落管理面板截图（新开局真实 GameRoot，不是假 API）：
##   godot --path stick-world --resolution 1920x1080 res://tests/dev/economy_ingame_shot.tscn
## 产物：user://shots/economy_ingame.png；同时打印经济初始化/人口/实体数。

const SHOT_DIR := "user://shots"
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

var _game_root: Node = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	# 等新开局 + 地图加载 + 经济初始化（最多 30s）
	var api: Node = null
	for i in 300:
		await get_tree().process_frame
		api = get_tree().get_first_node_in_group("economy_api")
		if api != null and api.is_initialized():
			break
	if api == null or not api.is_initialized():
		print("[IngameShot] 经济未初始化（超时）")
		get_tree().quit(1)
		return
	print("[IngameShot] economy people=%d orgs=%d hours=%.1f" % [
		api.get_population(), api.get_order().size(), api.get_hours()])
	var panel: Control = get_tree().get_first_node_in_group("settlement_panel")
	if panel == null:
		print("[IngameShot] 面板未装配")
		get_tree().quit(1)
		return
	panel.open()
	await _frames(10)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("%s/economy_ingame.png" % SHOT_DIR)
	print("[IngameShot] economy_ingame.png  player_entities=%d" % _count_player_entities())
	get_tree().quit(0)


func _count_player_entities() -> int:
	var map: Node2D = _game_root.get_current_map() if _game_root.has_method("get_current_map") else null
	if map == null or not map.has_method("get_entities"):
		return 0
	var n := 0
	for e in map.get_entities():
		if e != null and is_instance_valid(e) and not (e.has_method("is_dead") and e.is_dead()):
			n += 1
	return n


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
