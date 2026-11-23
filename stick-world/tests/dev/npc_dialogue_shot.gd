extends Node
## 城街人物对话实机截图（tools/dev 工装，须带窗运行）：
##   1. 周铁匠默认台词（尚无锻造坊）
##   2. 周铁匠·锻造坊立起来但没人看炉（状态切换后的台词）
##   3. 林药师·仓储缺料/缺药水
##
## 运行（1920×1080，窗口放到屏幕外防抢焦点）：
##   <godot> --path stick-world --audio-driver Dummy --position -3200,-2000 \
##           res://tests/dev/npc_dialogue_shot.tscn --resolution 1920x1080
## 产物：res://temp/npc_dialogue/*.png（绝对路径打印在 stdout）

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")
const OUT_DIR := "res://temp/npc_dialogue"


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	get_window().size = Vector2i(1920, 1080)
	var root: Node = GameRootScene.instantiate()
	add_child(root)
	var api: Node = null
	for i in 1800:
		await get_tree().process_frame
		api = get_tree().get_first_node_in_group("economy_api")
		if api != null and api.is_initialized() and root.get_current_map() != null \
				and get_tree().get_nodes_in_group("dialogue_npc").size() >= 3:
			break
	if api == null or not api.is_initialized():
		print("[NpcDialogueShot] 经济/地图/人物未就绪")
		get_tree().quit(1)
		return
	# 定钟 + 暂停：冻结昼夜/待机动作/通知动画相位
	WorldState.game_time = 12.0
	for i in 8:
		await get_tree().process_frame
	TimeManager.set_speed(TimeManager.Speed.PAUSED)
	for i in 4:
		await get_tree().process_frame

	# 机位/玩家：站到周铁匠旁边（相机跟随玩家，背景里能看到人）
	await _stand_near(root, "unique_smith_zhou")
	await _shot("01_smith_default", root, "unique_smith_zhou")

	# 状态切换：追加一座锻造坊（无人看炉）→ 周铁匠换台词
	(api.state.buildings.get("smithy", []) as Array).append({
		"id": "b_shot_smithy", "type": "smithy", "storeys": 1,
		"interior": {"熔炉": true}, "org_id": "", "operational": true,
	})
	api.settlement_changed.emit()
	await _shot("02_smith_forge_empty", root, "unique_smith_zhou")

	# 林药师：把农作物/药水压到低水位 → 缺料台词
	api.state.add_stock("crops", -float(api.get_stocks().get("crops", 0.0)))
	api.state.add_stock("potion", -float(api.get_stocks().get("potion", 0.0)))
	api.settlement_changed.emit()
	await _stand_near(root, "unique_herbalist_lin")
	await _shot("03_herbalist_low_stock", root, "unique_herbalist_lin")

	print("[NpcDialogueShot] DONE -> %s" % ProjectSettings.globalize_path(OUT_DIR))
	get_tree().quit(0)


## 玩家站到目标人物旁（对话窗非模态；走开 260px 会自动关，截图期间贴住）
func _stand_near(root: Node, npc_id: String) -> void:
	var npc := _find_npc(npc_id)
	if npc == null:
		return
	var player: Node2D = root.get_player_entity() if root.has_method("get_player_entity") else null
	if player == null:
		return
	player.global_position = npc.global_position + Vector2(40.0, 0.0)
	# 相机跟随玩家（HD-2D 图 2D/3D 镜像都跟）——工装直定机位，保证说话人在画面里
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		cam.global_position.x = npc.global_position.x
	var hd := _find_hd(get_tree().root)
	if hd != null and hd.has_method("set_cam_x"):
		hd.set_cam_x(npc.global_position.x / 24.0)
	for i in 4:
		await get_tree().process_frame


func _shot(shot_name: String, _root: Node, npc_id: String) -> void:
	EventBus.dialogue_requested.emit(npc_id)
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [OUT_DIR, shot_name]
	var err := img.save_png(path)
	print("[NpcDialogueShot] %s %dx%d -> %s" % [
		"SAVED" if err == OK else "SAVE_FAILED(%d)" % err,
		img.get_width(), img.get_height(), ProjectSettings.globalize_path(path)])


func _find_npc(npc_id: String) -> Node2D:
	for node: Node in get_tree().get_nodes_in_group("dialogue_npc"):
		var npc := node as Node2D
		if npc != null and is_instance_valid(npc) \
				and String(npc.get_meta("dialogue_npc_id", "")) == npc_id:
			return npc
	return null


## 3D 街景本体（Node3D + get_building_rects 代理；地图脚本也同名方法，只认 Node3D）
func _find_hd(root: Node) -> Node:
	if root is Node3D and root.has_method("get_building_rects"):
		return root
	for child in root.get_children():
		var found := _find_hd(child)
		if found != null:
			return found
	return null
