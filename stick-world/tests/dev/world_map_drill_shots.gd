extends Node
## 战略图「下钻路径」截图工装（tests/dev 工装）：照生产装配起三个视图（与
## tests/integration/test_map_drill_down.gd 同款），拍三张验收图——
##   ① L2 地区政治层（政权 fill 是否越出 context 窗口、压在窗口外的空白上）；
##   ② 下钻到非玩家所在省的 L1（玩家不在那里：不该有「你在这里」描边与位置标记）；
##   ③ 切回玩家所在省的 L1（描边与位置标记回来）。
##
## 用法（经 tools/dev/shot.sh 起在不可见桌面上，不占屏 / 不抢焦点 / 静音）：
##   bash tools/dev/shot.sh res://tests/dev/world_map_drill_shots.tscn
## 环境变量（可选）：WC_OUT = 输出目录（默认 res://temp/world-culture，gitignored）；
## WC_TAG = 文件名前缀（默认 shot）；WC_REGION = 下钻起点地区（默认 region_002）。
## 下钻走 StrategicMapController.open_l1（= L2 点击路径的入口），点击换算本身由集成套件守。

const SM_BASE := "res://config/strategic_map"
const L1_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map.tscn")
const L3_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l3.tscn")
const L2_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l2.tscn")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")

var _vp_size: Vector2
var _out_dir := "res://temp/world-culture"
var _tag := "shot"
var _region := "region_002"


func _ready() -> void:
	# 交付口径 = 1920×1080 实像素（窗口摆屏外可能被 OS 夹小，显式钉回并等一帧）
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await get_tree().process_frame
	await get_tree().process_frame
	_vp_size = get_viewport().get_visible_rect().size
	var env := OS.get_environment("WC_OUT")
	if not env.is_empty():
		_out_dir = env
	env = OS.get_environment("WC_TAG")
	if not env.is_empty():
		_tag = env
	env = OS.get_environment("WC_REGION")
	if not env.is_empty():
		_region = env
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	print("DRIVER ", RenderingServer.get_current_rendering_driver_name(),
			" vp=", _vp_size, " out=", _out_dir, " tag=", _tag, " region=", _region)
	await _run()
	print("DRILL_SHOTS_DONE")
	get_tree().quit()


func _run() -> void:
	# ── 装配（生产顺序：L1 场景 + Api.initialize → L3 set_data → L2 → 视图互接）──
	var l1: CanvasLayer = L1_SCENE.instantiate()
	l1.name = "StrategicMap"
	add_child(l1)
	var l3: CanvasLayer = L3_SCENE.instantiate()
	l3.name = "StrategicMapL3"
	add_child(l3)
	var l2: CanvasLayer = L2_SCENE.instantiate()
	l2.name = "StrategicMapL2"
	add_child(l2)
	var v1: Node = l1.get_node("Content")
	var v2: Node = l2.get_node("Content")
	var v3: Node = l3.get_node("Content")
	v1.api.initialize(SM_BASE + "/l1_world.json", SM_BASE)
	v3.map_renderer.set_data(L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE))
	v3.set_l2_view(v2)
	v2.set_l1_view(v1)
	await _wait_until(func() -> bool:
		return WorldStyle.is_ready() or WorldStyle.state() == WorldStyle.State.FAILED)
	# 政治层 + 城市层开（与 W2b / W3 出图同口径）
	MapModeManager.set_layer_on(MapModeManager.Layer.POLITICAL, true)
	MapModeManager.set_layer_on(MapModeManager.Layer.CITY, true)

	# ── ① L2 地区（政治层）：政权 fill 应止于 context 窗口 ──
	v3.open()
	v3.open_region(_region)
	await _hold(20)
	await _capture("l2_%s_political" % _region)

	# ── ② 下钻到非玩家所在省的 L1 ──
	var api: Node = v1.api
	var player: int = api.get_current_l1_label()
	var label := _pick_other_province(v2.data, player, api)
	if label <= 0:
		push_warning("DRILL_SHOTS 找不到可下钻的非玩家省地块，跳过 L1 两张")
		return
	print("DRILL player=#%d target=#%d" % [player, label])
	_runner_open_l1(v1, label)
	await _wait_base(v1)
	await _hold(12)
	print("DRILL 下钻后：玩家标记=%s、描边点=%d"
			% [str(v1.map_renderer._player_visible), v1.map_renderer._glow_outline.size()])
	await _capture("l1_drill_%03d" % label)

	# ── ③ 切回玩家所在省的 L1（ESC 结束下钻会话 → 再开图）──
	v1.handle_escape()
	await _hold(4)
	v1.open()
	await _wait_base(v1)
	await _hold(12)
	print("DRILL 切回玩家所在省 #%d：玩家标记=%s、描边点=%d"
			% [player, str(v1.map_renderer._player_visible), v1.map_renderer._glow_outline.size()])
	await _capture("l1_player_%03d" % player)


## 地区包里的非玩家省地块（有 L1 数据包的那块；下钻走 open_l1，不需要精确可点位置）
func _pick_other_province(data: RefCounted, player: int, api: Node) -> int:
	if data == null:
		return 0
	for t in data.tiles:
		var label := int((t as Dictionary).get("global_l1_label", 0))
		if label > 0 and label != player and api.has_l1_data(label):
			return label
	return 0


func _runner_open_l1(v1: Node, label: int) -> void:
	if not v1.open_l1(label):
		push_warning("DRILL_SHOTS open_l1(#%d) 失败" % label)


## 等 L1 风格化底图落位（贴图异步；超时只告警，不挂死）
func _wait_base(v1: Node) -> void:
	await _wait_until(func() -> bool: return v1.map_renderer._base_tex != null)


func _wait_until(cond: Callable) -> void:
	for i in 900:
		if cond.call():
			return
		await get_tree().process_frame
	push_warning("DRILL_SHOTS wait timeout")


func _hold(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _capture(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s_%s.png" % [_out_dir, _tag, shot_name])
	img.save_png(path)
	print("SHOT ", shot_name, " ", img.get_size(), " -> ", path)
