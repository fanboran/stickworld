extends Node
## 跨城旅行链路走查（T9）—— 城内 → 城门提示 → 过渡 → 目的地城门内侧 → 回程。
##
## 运行（带窗、不可见桌面，出图）：
##   bash tools/dev/shot.sh res://tests/dev/verify_travel_flow.tscn --timeout 900
## 产物：stick-world/temp/travel_flow/（截图 1~5 + verify_log.txt）
##
## 覆盖：城门选项框（含"回 <出发聚落>"来路项）/ 输入锁 / 淡出 + 路线卡 /
## 落目的地城门内侧且面向城内 / 镜头缩放不变 / 时间与聚落上下文不丢 /
## 回程从进图门出去落回原门（对称）/ 失败态记录。
## 自动选择路网直连的城市档聚落（l1_settlement_01~05/07）；战略图未就绪时
## 回退资源图链路并在日志标注。

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const OUT_DIR := "res://temp/travel_flow"
const START_MAP := "hd2d_street"
## 城市档聚落图（SETTLEMENT_TIERS：00/06 是镇，其余为 city）
const CITY_MAP_IDS: Array[String] = [
	"l1_settlement_01", "l1_settlement_02", "l1_settlement_03",
	"l1_settlement_04", "l1_settlement_05", "l1_settlement_07",
]

var _root: Node = null
var _sl: Node = null
var _api: Node = null
var _fails: int = 0
var _checks: int = 0
var _log: PackedStringArray = []
var _transition_fired: bool = false
var _transition_count: int = 0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	await _run()
	_write_log()
	print("[travel_flow] DONE fails=%d checks=%d" % [_fails, _checks])
	await get_tree().create_timer(0.5).timeout
	get_tree().quit(0 if _fails == 0 else 1)


func _run() -> void:
	_root = GameRootScene.instantiate()
	add_child(_root)
	_sl = _root.get("scene_loader")
	var ok := await _await_condition(func() -> bool:
		var p: Node2D = _player()
		return p != null and _cur_map_id() == START_MAP, 90.0, "开局主街与玩家就位")
	_check(ok, "开局落在主街")
	if not ok:
		return
	await _wait(1.0)
	_api = _strategic_api()
	var zoom0: float = _camera_zoom()
	var time0: float = float(WorldState.game_time)
	var bag0 := _bag_entries()
	_check(bag0 >= 0, "背包服务可读（%d 条目）" % bag0)
	var anchor0 := _anchor_id()
	var origin_name := _place_name(anchor0)
	_check(not anchor0.is_empty(), "战略图锚聚落可读（%s）" % anchor0)
	print("[travel_flow] 锚聚落=%s（%s） zoom=%.3f time=%.2f" % [anchor0, origin_name, zoom0, time0])

	var target := _pick_city_neighbor(anchor0)
	var dest_map := str(target.get("map_id", ""))
	var dest_name := str(target.get("name", ""))
	var dest_sid := str(target.get("settlement_id", ""))
	if dest_map.is_empty():
		# 战略图直连没有城市档：回退资源图（链路仍可走，日志标注）
		dest_map = "hd2d_resource_w"
		dest_name = "西郊林地"
		dest_sid = ""
		_log.append("WARN 无城市档直连邻村，回退资源图链路")
	print("[travel_flow] 目的地=%s（%s）" % [dest_name, dest_map])

	# ── 城内 → 西门提示 ──
	var map: Node2D = _cur_map()
	var wall: float = float(map.get_wall_px())
	_check(wall > 0.0, "主街墙线可读（%.0f px）" % wall)
	_move_to_gate(map, -wall + 80.0)
	var panel_ok := await _await_condition(func() -> bool:
		return _gate_panel_visible(), 6.0, "城门选项框弹出")
	_check(panel_ok, "走到西门弹出选项框")
	_check(_button_texts().has("回 %s" % dest_name) == false, "出发时无来路项（首程）")
	print("[travel_flow] 出发门选项: %s" % str(_button_texts()))
	await _capture("01_gate_prompt_depart.png")

	# 预取 GateTravelFlow（首次由选项框懒建）并挂截图钩子
	var flow: Node = _ensure_flow()
	if flow != null:
		flow.connect("transition_shown", _on_transition_shown)

	var btn := _find_button(dest_name)
	_check(btn != null, "选项框含目的地按钮「%s」" % dest_name)
	if btn == null:
		return
	btn.emit_signal("pressed")
	# 输入锁：淡出开始后玩家接管应被释放（InputDispatcher = UI）
	var locked := await _await_condition(func() -> bool:
		var disp: Node = _root.get("input_dispatcher")
		return disp != null and int(disp.get_mode()) == PlayerControlAPI.Mode.UI, 3.0, "输入锁定")
	_check(locked, "过渡期间输入锁（UI 模式）")
	_check(await _await_flow_idle(flow, 120.0), "换图在超时内完成")
	_check(_transition_fired, "路线卡过渡帧已上屏（截图 03）")
	await _capture("04_arrive_destination.png")

	# ── 到达断言 ──
	var map2: Node2D = _cur_map()
	_check(map2 != null and _cur_map_id() == dest_map, "到达目的地（%s）" % _cur_map_id())
	var entry_side := int(_sl.get_last_entry_side()) if _sl.has_method("get_last_entry_side") else -1
	_check(entry_side == WorldAPI.EntrySide.RIGHT,
			"西门出发 → 目的地西缘进（实得 %d）" % entry_side)
	var wall2: float = float(map2.get_wall_px()) if map2 != null else 0.0
	if map2 != null and _player() != null:
		var px: float = _player().global_position.x
		# 城门落点内缩 168px（Hd2dMapBase.GATE_SPAWN_INSET_PX，工装侧直接常量）
		var expect_x := wall2 - 168.0
		_check(absf(px - expect_x) < 12.0,
				"落目的地东门内侧（期望 %.0f，实得 %.0f）" % [expect_x, px])
		_check(int(_player().get_facing()) == -1, "面向城内（朝西）")
	_check(absf(_camera_zoom() - zoom0) < 0.001,
			"镜头缩放保持（%.3f → %.3f）" % [zoom0, _camera_zoom()])
	_check(float(WorldState.game_time) >= time0, "游戏时间未回退")
	_check(_bag_entries() == bag0, "背包条目数不变（%d）" % bag0)
	if not dest_sid.is_empty():
		_check(_anchor_id() == dest_sid, "聚落上下文切到目的地（%s）" % _anchor_id())

	# ── 目的地东门：来路项 + 回程 ──
	_move_to_gate(map2, wall2 - 80.0)
	var panel2 := await _await_condition(func() -> bool:
		return _gate_panel_visible(), 6.0, "目的地城门框弹出")
	_check(panel2, "目的地东门弹出选项框")
	print("[travel_flow] 来路门选项: %s" % str(_button_texts()))
	await _capture("05_gate_prompt_return.png")
	var back_btn: Button = null
	if not origin_name.is_empty():
		back_btn = _find_button("回 %s" % origin_name)
	# 出发地名读不到时按前缀兜底（按钮文字仍应是"回 …"）
	if back_btn == null:
		back_btn = _find_button_prefix("回 ")
	_check(back_btn != null and (
			origin_name.is_empty() or String(back_btn.text) == "回 %s" % origin_name),
			"来路门第一项是「回 %s」" % origin_name)
	if back_btn == null:
		return
	back_btn.emit_signal("pressed")
	_check(await _await_flow_idle(flow, 120.0), "回程换图在超时内完成")
	await _capture("06_arrive_home.png")

	# ── 回程断言（对称） ──
	_check(_cur_map_id() == START_MAP, "回到出发图（%s）" % _cur_map_id())
	var map3: Node2D = _cur_map()
	if map3 != null and _player() != null:
		var wall3: float = float(map3.get_wall_px())
		var px3: float = _player().global_position.x
		var expect3 := -wall3 + 168.0
		_check(absf(px3 - expect3) < 12.0,
				"落回出发图西门内侧（期望 %.0f，实得 %.0f）" % [expect3, px3])
		_check(int(_player().get_facing()) == 1, "面向城内（朝东）")
	_check(_anchor_id() == anchor0, "聚落上下文回到出发聚落（%s）" % _anchor_id())
	_check(absf(_camera_zoom() - zoom0) < 0.001, "回程镜头缩放保持")
	_check(_bag_entries() == bag0, "回程背包条目数不变（%d）" % bag0)
	var disp: Node = _root.get("input_dispatcher")
	_check(disp != null and int(disp.get_mode()) == PlayerControlAPI.Mode.EXPLORE, "到达后输入恢复 EXPLORE")
	_check(_player() != null and _player().is_user_controlled(), "玩家接管恢复")


# ─────────────────────────────── 选目的地 / 驱动 ───────────────────────────────

func _pick_city_neighbor(anchor: String) -> Dictionary:
	var api := _api
	if api == null or anchor.is_empty():
		return {}
	var planner = api.get_travel_planner() if api.has_method("get_travel_planner") else null
	if planner == null or not planner.has_method("neighbors"):
		return {}
	var nb: Dictionary = planner.neighbors(anchor)
	var out: Array = []
	for sid: String in nb.keys():
		var ref: Resource = api.get_settlement_ref(sid) if api.has_method("get_settlement_ref") else null
		if ref == null:
			continue
		var mid := str(ref.get("map_id"))
		if not CITY_MAP_IDS.has(mid):
			continue
		out.append({"settlement_id": sid, "map_id": mid, "name": str(ref.get("name")),
			"length": float(nb[sid])})
	out.sort_custom(func(a, b): return float(a["length"]) < float(b["length"]))
	if out.is_empty():
		# 没有城市档直连 → 任取第一个有 map_id 的邻村
		for sid2: String in nb.keys():
			var ref2: Resource = api.get_settlement_ref(sid2) if api.has_method("get_settlement_ref") else null
			if ref2 != null and not str(ref2.get("map_id")).is_empty():
				return {"settlement_id": sid2, "map_id": str(ref2.get("map_id")),
					"name": str(ref2.get("name")), "length": float(nb[sid2])}
		return {}
	return out[0]


func _ensure_flow() -> Node:
	var flow: Node = _root.get_node_or_null("GateTravelFlow")
	if flow != null:
		return flow
	var map: Node2D = _cur_map()
	var prompt: Node = map.get_node_or_null("GatePrompt") if map != null else null
	if prompt != null and prompt.has_method("_ensure_travel_flow"):
		return prompt.call("_ensure_travel_flow")
	return null


func _await_flow_idle(flow: Node, timeout: float) -> bool:
	if flow == null:
		return false
	# 先确认已进入忙态（按钮 pressed 是同步调用，理论上查时已忙）
	var t := 0.0
	while t < timeout:
		if not bool(flow.call("is_busy")):
			return true
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	return false


func _on_transition_shown(_to_map: String) -> void:
	_transition_fired = true
	_transition_count += 1
	var tag := "out" if _transition_count == 1 else "return"
	# 信号在同步换图前一刻发出，上一帧已画出路线卡（CARD_HOLD 期间有多个渲染帧）
	_capture_sync("03_transition_%s.png" % tag)


# ─────────────────────────────── 场景读取 ───────────────────────────────

func _cur_map() -> Node2D:
	if _sl != null and _sl.has_method("get_current_map"):
		return _sl.get_current_map()
	return null


func _cur_map_id() -> String:
	return String(_sl.get("current_map_id")) if _sl != null else ""


func _player() -> Node2D:
	return _root.get_player_entity() if _root != null and _root.has_method("get_player_entity") else null


func _camera_zoom() -> float:
	var cam: Node = _root.get("camera_rig") if _root != null else null
	if cam != null and cam.has_method("get_user_zoom"):
		return float(cam.call("get_user_zoom"))
	return 1.0


## 玩家背包条目数（背包服务 GameRoot 常驻；跨图不重建 = 内容不丢）
func _bag_entries() -> int:
	var svc: Node = InventoryAPI.get_service()
	if svc == null:
		svc = _root.get_node_or_null("InventoryService") if _root != null else null
	if svc == null or not ("inventory" in svc):
		return -1
	var inv = svc.inventory
	if inv == null or not ("bag" in inv):
		return -1
	return int(inv.bag.entry_count())


func _move_to_gate(map: Node2D, x: float) -> void:
	var p := _player()
	if p == null:
		return
	p.velocity = Vector2.ZERO
	p.global_position = Vector2(x, 757.5)


func _strategic_api() -> Node:
	var sm: Node = _root.get("_strategic_map") if _root != null else null
	if sm == null or not is_instance_valid(sm):
		return null
	var content: Node = sm.get_node_or_null("Content")
	var api: Node = content.get_node_or_null("Api") if content != null else null
	if api != null and api.has_method("is_initialized") and api.is_initialized():
		return api
	return null


func _anchor_id() -> String:
	var api := _api if _api != null else _strategic_api()
	if api == null or not api.has_method("get_player_settlement"):
		return ""
	return String(api.call("get_player_settlement"))


func _place_name(settlement_id: String) -> String:
	var api := _api if _api != null else _strategic_api()
	if api == null or settlement_id.is_empty() or not api.has_method("get_settlement_ref"):
		return ""
	var ref: Resource = api.call("get_settlement_ref", settlement_id)
	return str(ref.get("name")) if ref != null else ""


# ─────────────────────────────── 选项框读取 ───────────────────────────────

func _gate_panel() -> Control:
	for n in get_tree().root.find_children("Hd2dGatePromptBox", "PanelContainer", true, false):
		return n as Control
	return null


func _gate_panel_visible() -> bool:
	var p := _gate_panel()
	return p != null and p.visible


func _panel_buttons() -> Array:
	var out: Array = []
	var panel := _gate_panel()
	if panel == null:
		return out
	for n in panel.find_children("*", "Button", true, false):
		out.append(n)
	return out


func _button_texts() -> Array:
	var out: Array = []
	for b in _panel_buttons():
		out.append(String(b.text))
	return out


func _find_button(text: String) -> Button:
	for b in _panel_buttons():
		if String(b.text) == text and not b.disabled:
			return b
	return null


func _find_button_prefix(prefix: String) -> Button:
	for b in _panel_buttons():
		if String(b.text).begins_with(prefix) and not b.disabled:
			return b
	return null


# ─────────────────────────────── 截图 / 日志 ───────────────────────────────

func _capture(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	_capture_sync(file_name)


func _capture_sync(file_name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_warning("[travel_flow] 截图空帧: %s" % file_name)
		return
	var path := ProjectSettings.globalize_path(OUT_DIR.path_join(file_name))
	img.save_png(path)
	print("[travel_flow] shot -> %s" % path)


func _write_log() -> void:
	var path := ProjectSettings.globalize_path(OUT_DIR.path_join("verify_log.txt"))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_line("# 跨城旅行链路走查（T9）")
	f.store_line("fails=%d checks=%d" % [_fails, _checks])
	for line in _log:
		f.store_line(line)
	f.close()


# ─────────────────────────────── 通用 ───────────────────────────────

func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("[travel_flow] OK   " + what)
		_log.append("OK   " + what)
	else:
		_fails += 1
		push_error("[travel_flow] FAIL " + what)
		_log.append("FAIL " + what)


func _await_condition(cond: Callable, timeout: float, desc: String) -> bool:
	var t := 0.0
	while t < timeout:
		if bool(cond.call()):
			return true
		await get_tree().create_timer(0.1).timeout
		t += 0.1
	push_warning("[travel_flow] 超时: " + desc)
	return false


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
