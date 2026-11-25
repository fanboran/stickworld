extends Node
## 战争情报出图（战略图 L1 全链路）—— 1920×1080，真实 strategic_map 场景 +
## 生产入口驱动的战争/易手（同 capture_war_intel，额外诊断情报面板可见性）。
##
## 运行（须带窗）：
##   godot --path stick-world --audio-driver Dummy --position -3200,-2000 \
##       --resolution 1920x1080 res://tests/dev/ui_polish_war_intel_shots.tscn \
##       -- --out F:/VSCode/stickworld/temp/ui-polish/before
## 产物：<out>/25_war_intel.png（L1 + 战争情报面板）

const SM_BASE := "res://config/strategic_map"
const L1_JSON := SM_BASE + "/l1_world.json"
const L1_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map.tscn")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptFaction := preload("res://core/entities/faction_state.gd")

var _out_dir := ""
var _l1_scene: Node
var _content: Node
var _api: Node
var _renderer: MapRenderer
var _cam: MapCamera
var _cap_sid := ""
var _cap_tile := ""
var _cap_owner := ""
var _war_b_sid := ""
var _war_b_owner := ""
var _war_c_sid := ""
var _war_c_owner := ""


func _ready() -> void:
	_out_dir = _parse_out_dir("F:/VSCode/stickworld/temp/ui-polish/shots_war")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run")


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	_l1_scene = L1_SCENE.instantiate()
	add_child(_l1_scene)
	_content = _l1_scene.get_node_or_null("Content")
	_api = _content.get_node_or_null("Api")
	_renderer = _content.get_node_or_null("MapRenderer") as MapRenderer
	_cam = _content.get_node_or_null("MapCamera") as MapCamera
	if _api == null or _renderer == null or _cam == null:
		push_error("[UIPolishWar] 装配缺失")
		get_tree().quit(1)
		return
	_api.initialize(L1_JSON, SM_BASE)
	await _frames(4)
	# 出生包内三座非玩家聚落：易手 / 两处开战
	var data: L1WorldData = _api.get_data()
	for tile in data.tiles:
		if tile.settlement == null or tile.owner_state_id == "player":
			continue
		var sid := tile.settlement.settlement_id
		if _cap_sid.is_empty():
			_cap_tile = tile.tile_id
			_cap_sid = sid
			_cap_owner = tile.owner_state_id
		elif _war_b_sid.is_empty():
			_war_b_sid = sid
			_war_b_owner = tile.owner_state_id
		elif _war_c_sid.is_empty():
			_war_c_sid = sid
			_war_c_owner = tile.owner_state_id
	# 账面：政权 + 城市（情报面板取真名/守军）；截图夹具给非玩家政权中文名，
	# 免得情报面板回退成 state_xxx 内部 id（真实开局由世界生成灌真名）
	var display_names := {
		_cap_owner: "河原城邦", _war_b_owner: "青岭联盟", _war_c_owner: "沙港公国",
	}
	for pair in [["player", ""], [_cap_owner, _cap_sid],
			[_war_b_owner, _war_b_sid], [_war_c_owner, _war_c_sid]]:
		var fid := str(pair[0])
		WorldState.unregister_faction(fid)
		var f: RefCounted = ScriptFaction.new()
		f.state_id = fid
		if fid == "player":
			f.name = "玩家政权"
			f.capital_settlement_id = _cap_sid
		else:
			f.name = String(display_names.get(fid, "地方政权"))
		WorldState.register_faction(f)
	for pair in [[_cap_sid, _cap_tile, "player", 321, 6],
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
	_api.set_tile_owner(_cap_tile, "player")
	EventBus.territory_captured.emit(_cap_sid, _cap_owner, "player")
	EventBus.war_started.emit("pair_shot_b", _war_b_sid, _war_c_owner, _war_b_owner)
	EventBus.war_started.emit("pair_shot_c", _war_c_sid, "player", _war_c_owner)
	_content.call("open")
	var guard := 0
	while _renderer._base_tex == null and guard < 900:
		guard += 1
		await get_tree().process_frame
	await _frames(30)
	# 诊断情报面板：自然可见性 / 行数 / 位置
	var panel: Control = _l1_scene.get_node_or_null("WarIntelPanel") as Control
	if panel != null:
		var war_box: Variant = panel.get("_war_box")
		var rows: int = (war_box as Node).get_child_count() if war_box is Node else -1
		print("[UIPolishWar] panel visible=%s rect=%s rows=%d empty=%s intel=%s" % [
			str(panel.visible), str(panel.get_global_rect()), rows,
			str(panel.get("_empty")), str(panel.get("_intel") != null)])
		# 出图兜底：面板若因数据时序仍未显示，强制显形供布局判读（诊断行已打印）
		if not panel.visible and rows > 0:
			panel.visible = true
	await _frames(4)
	await _shot("25_war_intel")
	print("[UIPolishWar] done -> %s" % _out_dir)
	get_tree().quit(0)


func _parse_out_dir(fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			return args[i + 1]
	return fallback


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(tag: String) -> void:
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, tag]
	var err := img.save_png(path)
	print("[UIPolishWar] %s (err=%d)" % [path, err])
