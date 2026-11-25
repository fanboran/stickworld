extends Node
## 战争情报 + 易手染色 验收捕图器（C4/M3 批次）—— 战略图「哪里在打」与占领
## 即时染色的可发行验收产物。真实视图链路（strategic_map.tscn + strategic_map_l3.tscn），
## 易手与战争经生产入口驱动（api.set_tile_owner / EventBus.war_started /
## EventBus.territory_captured），消费端（L1 染色/政权列表/战争情报面板/战争标记层、
## L3 城块覆染/战争标记）如实呈现，不做任何视图层摆拍。
##
## 用法（需真实渲染，不能 headless）：
##   godot --path stick-world --resolution 1920x1080 res://tests/dev/capture_war_intel.tscn
## 产物（gitignored）：stick-world/temp/war_intel/{war_l1.png, war_l3.png}

const SM_BASE := "res://config/strategic_map"
const L1_JSON := SM_BASE + "/l1_world.json"
const L1_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map.tscn")
const L3_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l3.tscn")
const OUT_DIR := "res://temp/war_intel"
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptFaction := preload("res://core/entities/faction_state.gd")

var _l1_scene: Node
var _l1_content: Node
var _api: Node
var _renderer: MapRenderer
var _cam: MapCamera
var _l3_scene: Node
var _l3_content: Node

## 选中目标（出生包内三枚聚落：易手城 / 战争目标×2）
var _captured_tile := ""
var _captured_sid := ""
var _captured_owner := ""
var _war_b_sid := ""
var _war_b_owner := ""
var _war_c_sid := ""
var _war_c_owner := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_run()


func _run() -> void:
	# ── L1 场景装配（capture_l1_view_ui 同款真实链路）──
	_l1_scene = L1_SCENE.instantiate()
	add_child(_l1_scene)
	_l1_content = _l1_scene.get_node_or_null("Content")
	_api = _l1_content.get_node_or_null("Api")
	_renderer = _l1_content.get_node_or_null("MapRenderer") as MapRenderer
	_cam = _l1_content.get_node_or_null("MapCamera") as MapCamera
	if _api == null or _renderer == null or _cam == null:
		print("WAR_CAPTURE_FAIL 装配缺失")
		get_tree().quit(1)
		return
	_api.initialize(L1_JSON, SM_BASE)
	# ── L3 场景装配（system_setup 同款：set_data + 注入下钻视图缺省不装）──
	_l3_scene = L3_SCENE.instantiate()
	add_child(_l3_scene)
	_l3_content = _l3_scene.get_node_or_null("Content")
	var l3_renderer: L3MapRenderer = _l3_content.get_node_or_null("L3MapRenderer") as L3MapRenderer
	l3_renderer.set_data(L3WorldData.load_from(
			"%s/l3_world.json" % SM_BASE, SM_BASE))
	await _wait_frames(4)

	# ── 选目标：出生包内三枚非玩家聚落 ──
	var data: L1WorldData = _api.get_data()
	for tile in data.tiles:
		if tile.settlement == null or tile.owner_state_id == "player":
			continue
		var sid := tile.settlement.settlement_id
		if _captured_sid.is_empty():
			_captured_tile = tile.tile_id
			_captured_sid = sid
			_captured_owner = tile.owner_state_id
		elif _war_b_sid.is_empty():
			_war_b_sid = sid
			_war_b_owner = tile.owner_state_id
		elif _war_c_sid.is_empty():
			_war_c_sid = sid
			_war_c_owner = tile.owner_state_id
	print("TARGETS cap=%s(%s) b=%s(%s) c=%s(%s)" % [_captured_sid, _captured_owner,
			_war_b_sid, _war_b_owner, _war_c_sid, _war_c_owner])
	# ── 账面：三个政权 + 三座城（人口/守军给情报面板与政权列表真值）──
	for pair in [["player", ""], [_captured_owner, _captured_sid],
			[_war_b_owner, _war_b_sid], [_war_c_owner, _war_c_sid]]:
		var fid := str(pair[0])
		WorldState.unregister_faction(fid)
		var f: RefCounted = ScriptFaction.new()
		f.state_id = fid
		if fid == "player":
			f.name = "玩家政权"
			f.capital_settlement_id = _captured_sid
		WorldState.register_faction(f)
	for pair in [[_captured_sid, _captured_tile, "player", 321, 6],
			[_war_b_sid, "", _war_b_owner, 512, 8],
			[_war_c_sid, "", _war_c_owner, 154, 4]]:
		var sid := str(pair[0])
		WorldState.unregister_city(sid)
		var c: RefCounted = ScriptCity.new()
		c.settlement_id = sid
		c.tile_key = str(pair[1])
		c.owner_state_id = str(pair[2])
		c.population = int(pair[3])
		c.garrison = {"stm_spear_001": int(pair[4])}
		WorldState.register_city(c)

	# ── 生产入口驱动：易手（染色链）+ 开战×2（战争标记链）+ 易手广播（摘要链）──
	_api.set_tile_owner(_captured_tile, "player")
	EventBus.territory_captured.emit(_captured_sid, _captured_owner, "player")
	EventBus.war_started.emit("pair_shot_b", _war_b_sid, _war_c_owner, _war_b_owner)
	EventBus.war_started.emit("pair_shot_c", _war_c_sid, "player", _war_c_owner)

	# ── L1 默认态（政治+城市）：易手城玩家疆域色 + 两处交战叉 + 战争情报面板 ──
	_l1_content.visible = true
	_l1_content.call("open")
	var guard := 0
	while _renderer._base_tex == null and guard < 900:
		guard += 1
		await get_tree().process_frame
	await _wait_frames(30)  # 邻包分帧装载部分就绪 + 脉冲环进入相位
	await _capture("war_l1")
	# 放大到易手城 + 战争目标邻域：交战叉/脉冲环/玩家疆域色近观
	var sref: SettlementRef = _api.get_settlement_ref(_captured_sid)
	if sref != null:
		_cam.set_zoom(2.2)
		_cam.set_offset(Vector2(960, 527) - sref.position * _cam.get_zoom())
		_renderer.queue_redraw()
		await _wait_frames(10)
		await _capture("war_l1_zoom")
	_l1_content.call("close")
	await _wait_frames(4)

	# ── L3 大世界：战争标记（8192 锚点）+ 易手城块覆染（政治层开）──
	_l3_content.call("open")
	await _wait_frames(12)
	await _capture("war_l3")
	print("WAR_CAPTURE_DONE")
	get_tree().quit()


func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _capture(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s.png" % [OUT_DIR, shot_name])
	img.save_png(path)
	print("SHOT ", shot_name, " -> ", path)
