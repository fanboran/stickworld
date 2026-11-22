extends Node
## 实机内景链路截图（真实 GameRoot）：验证「玩家走进建筑交互区 → Area2D 触发 →
## 前墙檐口下化开 0.3 → 烘焙内景露出」的正式链，而不是工装直驱 set_inside_at。
##
## 运行（须带窗）：
##   <godot> --path stick-world res://tests/dev/interiors_ingame_shot.tscn --resolution 1920x1080
## 产物：user://shots/interiors_ingame_inside.png

const SHOT_DIR := "user://shots"
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	var root: Node = GameRootScene.instantiate()
	add_child(root)
	# 等新开局地图 + 经济就绪（HD-2D 首帧烘制较慢）
	var api: Node = null
	for i in 900:
		await get_tree().process_frame
		api = get_tree().get_first_node_in_group("economy_api")
		if api != null and api.is_initialized():
			break
	if api == null or not api.is_initialized():
		print("[InteriorsIngame] 经济未初始化（超时）")
		get_tree().quit(1)
		return
	# 经济初始化早于地图落地：再等当前地图与 HD-2D 世界就位
	for i in 600:
		var m: Node = root.get_current_map() if root.has_method("get_current_map") else null
		if m != null and m.get("_hd") != null:
			break
		await get_tree().process_frame
	var map: Node = root.get_current_map() if root.has_method("get_current_map") else null
	var hd: Node = map.get("_hd") if map != null else null
	var interiors: RefCounted = hd.get("interiors") if hd != null else null
	if hd == null or interiors == null or not interiors.has_method("get_states"):
		print("[InteriorsIngame] HD-2D 世界/内景域未就位 map=%s script=%s hd=%s" % [
			str(map), str(map.get_script().resource_path) if map != null and map.get_script() != null else "?",
			str(hd)])
		get_tree().quit(1)
		return
	# 选一张 cottage 前排卡（没有就退回第一张可接内景卡）
	var states: Array = interiors.get_states()
	var pick: Dictionary = {}
	for s in states:
		if str(s.get("def", "")) == "cottage":
			pick = s
			break
	if pick.is_empty() and not states.is_empty():
		pick = states[0]
	if pick.is_empty():
		print("[InteriorsIngame] 无可接内景的前排卡")
		get_tree().quit(1)
		return
	var target_x: float = float(pick["x_px"])
	var player: Node2D = _find_player(map)
	if player == null:
		print("[InteriorsIngame] 未找到玩家实体")
		get_tree().quit(1)
		return
	# 把玩家送到该卡交互区中心；保留原 y（脚底贴地由物理/地图维持）
	player.global_position.x = target_x
	# 等 Area2D 物理回调 + 0.2s 淡出补间落地
	var inside := false
	for i in 120:
		await get_tree().process_frame
		for s in interiors.get_states():
			if str(s.get("card", "")) == str(pick.get("card", "")) and bool(s.get("inside", false)):
				inside = true
				break
		if inside and float(_state_alpha(interiors, str(pick["card"]))) <= 0.31:
			break
	if not inside:
		print("[InteriorsIngame] Area2D 未触发 inside（玩家 x=%.1f, 卡=%s）" % [
			player.global_position.x, str(pick.get("card", ""))])
		get_tree().quit(1)
		return
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/interiors_ingame_inside.png" % SHOT_DIR
	var err := img.save_png(path)
	if err != OK:
		print("[InteriorsIngame] 截图失败 err=%d" % err)
		get_tree().quit(1)
		return
	print("[InteriorsIngame] %s  %dx%d  card=%s alpha=%.2f" % [
		ProjectSettings.globalize_path(path), img.get_width(), img.get_height(),
		str(pick["card"]), _state_alpha(interiors, str(pick["card"]))])
	get_tree().quit(0)


func _find_player(map: Node) -> Node2D:
	if map == null or not map.has_method("get_entities"):
		return null
	for e in map.get_entities():
		if e != null and is_instance_valid(e) and e.has_method("is_user_controlled") \
				and e.is_user_controlled():
			return e as Node2D
	return null


func _state_alpha(interiors: RefCounted, card: String) -> float:
	for s in interiors.get_states():
		if str(s.get("card", "")) == card:
			return float(s.get("alpha", 1.0))
	return 1.0
