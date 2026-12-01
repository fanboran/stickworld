extends Node
## 主街城门选项框 —— 玩家走近 ±城门触发线时弹在头顶的按钮组（2D 村图同款
## "靠近城门蹦出弹窗"口径，创始人 2026-09-15：城墙即传送门指的是弹窗确认，
## 不是静默瞬移）。选项：资源图直达（出口表）+ 附近聚落（战略图出生 L1 直连
## 邻村，城门到城门直达）/ 来路（回出发聚落）/ 收起；弹出时同步在城外上空
## 展开城外舆图（hd2d_sky_region_map.gd，Tab 战略图同源数据），悬浮聚落项 →
## 舆图对应地块高亮。
## 选中后不直接调 SceneLoader：统一交 GateTravelFlow（锁输入 → 淡出 + 路线卡
## → 换图 → 落目的地城门内侧 → 淡入），见 modules/world/scripts/travel/。
## UI 挂 UIRoot HudOverlay 槽（AGENTS 核心指令 5），每帧跟随玩家屏幕坐标；
## 村民不经过本组件——采集 AI 走静默传送带（gate_router 协议）。

## 触发语义：玩家进入墙内 ~120px 触发带弹出；退回 120px 以上收起（滞回防抖）。

const _SkyRegionMapScript := preload("res://modules/world/scripts/map/hd2d_sky_region_map.gd")
const _GateTravelFlowScript := preload("res://modules/world/scripts/travel/gate_travel_flow.gd")
const _SkyViewScript := preload("res://modules/world/scripts/map/hd2d_gate_prompt_sky.gd")
const _DestinationsScript := preload("res://modules/world/scripts/map/hd2d_gate_destinations.gd")

var _map: Node2D = null
var _map_id: String = ""
var _panel: Control = null
## 城外舆图子域（_init 注入本节点）
var _sky: RefCounted = null
## 目的地数据子域（战略图邻村/来路/名字映射）
var _dest: RefCounted = null
var _shown_side: int = 0        # 当前弹出侧（-1 西 / +1 东 / 0 无）
var _suppress_side: int = 0     # 收起后抑制同侧再弹（直到退出触发带）

## 触发带（px）：墙内沿往城内 24~132
const TRIGGER_NEAR := 24.0
const TRIGGER_FAR := 132.0
const HYSTERESIS := 120.0


var _root: Node = null   # GameRoot（scene_loader 旅行用）

func setup(map: Node2D) -> void:
	_map = map
	_sky = _SkyViewScript.new(self)
	_dest = _DestinationsScript.new(self)
	var n: Node = _map
	while n != null:
		if "scene_loader" in n:
			_root = n
			break
		n = n.get_parent()


func _process(_delta: float) -> void:
	if _map == null or not is_instance_valid(_map):
		return
	var player: Node2D = _find_player()
	if player == null:
		_hide_panel()
		return
	var side := _side_at(player.global_position)
	if side != 0:
		if side != _shown_side and side != _suppress_side:
			_show(player, side)
		elif _panel != null and _shown_side == side:
			_follow(player)
			if _sky != null:
				_sky.follow(_shown_side, _wall_px())
	elif _shown_side != 0:
		# 退出触发带：收起并允许下次再弹
		_suppress_side = 0
		_hide_panel()


## 玩家在哪侧城门触发带内（0 = 都不在）
func _side_at(pos: Vector2) -> int:
	var wall_px: float = _wall_px()
	if wall_px <= 0.0:
		return 0
	var ax: float = absf(pos.x)
	# 已越过墙线（理论上传送即刻发生，不会停留）不算
	if ax < wall_px - TRIGGER_FAR or ax > wall_px - TRIGGER_NEAR:
		return 0
	return -1 if pos.x < 0.0 else 1


func _wall_px() -> float:
	if _map.has_method("get_wall_px"):
		return float(_map.get_wall_px())
	return 0.0


func _find_player() -> Node2D:
	var host: Node2D = _map.get_node_or_null(WorldAPI.PATH_MAP_ENTITY_HOST) as Node2D
	if host == null:
		return null
	for u in host.get_children():
		if is_instance_valid(u) and u.has_method("is_user_controlled") and u.is_user_controlled():
			return u
	return null


func _show(player: Node2D, side: int) -> void:
	_shown_side = side
	if _panel == null:
		var ui_root: CanvasLayer = _find_ui_root()
		if ui_root == null:
			return
		_panel = _build_panel(side)
		ui_root.add_to_slot("HudOverlay", _panel)
	else:
		_refresh_panel(side)
	if _panel == null:
		return
	_panel.visible = true
	if _sky != null:
		_sky.show_map()
	_follow(player)
	if _sky != null:
		_sky.follow(side, _wall_px())


## 同一选项框复用时按当前侧重刷目的地项（西/东出口表不同）
func _refresh_panel(side: int) -> void:
	# 整框重建：项数随侧变化，局部增删比重建更绕
	_panel.queue_free()
	var ui_root: CanvasLayer = _find_ui_root()
	if ui_root == null:
		_panel = null
		return
	_panel = _build_panel(side)
	ui_root.add_to_slot("HudOverlay", _panel)


## 经注册 group 通道取 UIRoot（ui_root.gd 注册，勿回退全树扫描）；
## 裸树/测试无 UIRoot 时返回 null，调用方按空值分支静默跳过。
func _find_ui_root() -> CanvasLayer:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group("ui_root") as CanvasLayer


func _hide_panel() -> void:
	_shown_side = 0
	if _panel != null and is_instance_valid(_panel):
		_panel.visible = false
	if _sky != null:
		_sky.hide_map()


func _exit_tree() -> void:
	_shown_side = 0
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	if _sky != null:
		_sky.dispose()
	_panel = null


# ──────────────────────────── 城外舆图（天空悬浮图）────────────────────────────

## 目的地悬浮 → 舆图对应地块高亮（聚落传 settlement_id，资源图无舆图地块不亮）
func _on_dest_hover(dest_id: String) -> void:
	if _sky != null:
		_sky.highlight(dest_id)


# ─────────────────────────────── 选项框 UI ────────────────────────────────

## 选项框跟随玩家头顶（世界 → 屏幕坐标）
func _follow(player: Node2D) -> void:
	var ui_root: CanvasLayer = _find_ui_root()
	if ui_root == null:
		return
	# 地面锚经视觉域协议 remap（HD-2D 图 = 视觉脚线，origin 直绘会浮在角色
	# 上方 (1−k)×纵深处）；上提 130px 是身体纵向偏移，按协议铁律不参与压缩
	var anchor: Vector2 = player.global_position
	var remapper: Node = get_tree().get_first_node_in_group("fx_pos_remapper")
	if remapper != null and remapper.has_method("remap_fx_pos"):
		anchor = remapper.remap_fx_pos(anchor)
	var screen_pos: Vector2 = ui_root.get_viewport().get_canvas_transform() * anchor
	_panel.position = screen_pos - Vector2(_panel.size.x * 0.5, 130.0)


func _build_panel(side: int) -> Control:
	var box := PanelContainer.new()
	box.name = "Hd2dGatePromptBox"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.09, 0.07, 0.92)
	style.border_color = Color(0.85, 0.82, 0.75, 0.8)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	box.add_theme_stylebox_override("panel", style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	box.add_child(col)
	var title := Label.new()
	# 箭头 = 出门方向（文字最少化：方向交给字形，不再写"传送"）
	title.text = "← 西城门" if side < 0 else "东城门 →"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	col.add_child(title)
	if _map_id.is_empty():
		_map_id = _owner_map_id()
	var sl: Node = _root.scene_loader if _root != null else null
	# 来路：本门是刚才进图的那道门时，第一项固定是"回 <出发聚落>"——
	# 回程走同一套城门链，从这道门出去、落回出发图原来那道门（对称）。
	var ret: Dictionary = _dest.return_context()
	var ret_from := str(ret.get("from_map", ""))
	var ret_label := str(ret.get("from_label", ""))
	var at_return_gate: bool = not ret_from.is_empty() and int(ret.get("arrival_gate_side", 0)) == side
	if at_return_gate:
		var back := Button.new()
		var back_name: String = ret_label if not ret_label.is_empty() else _dest.title_or_id(ret_from)
		back.text = "回 %s" % back_name
		back.pressed.connect(_request_travel.bind(side, ret_from, back_name))
		col.add_child(back)
	# 动态项：本方向出口表的资源图直达（§5.5.5 一方向多条可选）；道路目标
	# 跳过——「去附近聚落」改走战略图数据（村间道路入口撤下，创始人）
	if sl != null and sl.has_method("get_map_exits"):
		var side_key := WorldAPI.EntrySide.LEFT if side < 0 else WorldAPI.EntrySide.RIGHT
		for exit_info: Dictionary in sl.get_map_exits(_map_id, side_key):
			var target := String(exit_info["target"])
			if target.begins_with("road"):
				continue
			var btn := Button.new()
			var target_name: String = _dest.title_or_id(target)
			btn.text = target_name
			btn.pressed.connect(_request_travel.bind(side, target, target_name))
			col.add_child(btn)
	# 动态项：附近聚落（战略图出生 L1 路网的直连邻村，按路程升序）——
	# 城门到城门直达；悬浮项 → 舆图对应地块高亮
	var api: Node = _dest.api()
	var villages: Array = _dest.nearby_villages(api, _dest.anchor_id(api))
	if not villages.is_empty():
		var cap := Label.new()
		cap.text = "—— 附近聚落 ——"
		cap.add_theme_font_size_override("font_size", 12)
		cap.add_theme_color_override("font_color", Color(0.75, 0.70, 0.60, 0.9))
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(cap)
	for v: Dictionary in villages:
		var ref: Resource = v["ref"]
		var sid := str(ref.get("settlement_id"))
		var mid: String = _dest.scene_map_id_for(api, sid, ref)
		if at_return_gate and mid == ret_from:
			continue   # 来路已在第一项，不重复列
		var vname := str(ref.get("name"))
		if vname.is_empty():
			vname = sid
		var open: bool = bool(v["open"]) \
				and (sl == null or not sl.has_method("has_map") or sl.has_map(mid))
		var vbtn := Button.new()
		if open:
			vbtn.text = vname
			vbtn.pressed.connect(_request_travel.bind(side, mid, vname))
		else:
			vbtn.text = "%s（未开放）" % vname
			vbtn.disabled = true
		vbtn.mouse_entered.connect(_on_dest_hover.bind(sid))
		vbtn.mouse_exited.connect(_on_dest_hover.bind(""))
		col.add_child(vbtn)
	var btn_last := Button.new()
	btn_last.text = "收起"
	btn_last.pressed.connect(_on_choice.bind("dismiss"))
	col.add_child(btn_last)
	return box


func _owner_map_id() -> String:
	var sl: Node = _root.scene_loader if _root != null else null
	if sl != null and "current_map_id" in sl:
		return String(sl.current_map_id)
	return ""


func _on_choice(act: String) -> void:
	match act:
		"dismiss":
			# 收起：抑制同侧再弹，直到玩家退出触发带
			_suppress_side = _shown_side
			_hide_panel()


## 选中目的地的唯一出口：收起选项框/舆图后交 GateTravelFlow。
## gate_side = 本图哪道门（-1 西 / +1 东，选项框内部口径）；
## EntrySide 的换算（西 = LEFT / 东 = RIGHT）在这里收口，进图侧由旅行状态机取反。
## 裸场景（无 GameRoot）时回退旧直连，保证工装/单测不依赖完整装配。
func _request_travel(gate_side: int, map_id: String, label: String) -> void:
	_hide_panel()
	# 出发期间抑制同侧再弹（淡出期间地图还在，不抑制会立刻重新弹出）
	_suppress_side = gate_side
	if _root == null or _root.scene_loader == null:
		return
	var exit_side: int = WorldAPI.EntrySide.LEFT if gate_side < 0 else WorldAPI.EntrySide.RIGHT
	var flow: Node = _ensure_travel_flow()
	if flow != null and flow.has_method("start"):
		if flow.start(exit_side, map_id, label, WorldAPI.TravelMode.TELEPORT,
				_dest.current_place_name(_map_id)):
			return
	# 兜底：旅行编排不可用（裸图/工装）
	var entry_side: int = WorldAPI.EntrySide.RIGHT if exit_side == WorldAPI.EntrySide.LEFT \
			else WorldAPI.EntrySide.LEFT
	_root.scene_loader.travel_to_map(map_id, WorldAPI.TravelMode.TELEPORT, entry_side)


## GameRoot 常驻的旅行编排节点（跨图不随地图释放；存在即复用）
func _ensure_travel_flow() -> Node:
	var flow: Node = _root.get_node_or_null("GateTravelFlow")
	if flow != null:
		return flow
	flow = Node.new()
	flow.set_script(_GateTravelFlowScript)
	flow.name = "GateTravelFlow"
	_root.add_child(flow)
	if flow.has_method("setup"):
		flow.setup(_root)
	return flow


## 换图失败回到旧图后由 GateTravelFlow 调用：解除收起抑制，玩家还在触发带里
## 时能立刻重试
func rearm() -> void:
	_suppress_side = 0
