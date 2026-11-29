class_name BattlePanel
extends Control
## 战斗面板 —— BATTLE 模式下的底部 HUD。
##
## 详见 docs/技术/架构/场景与战斗/场景与战斗架构.md §10.1、§10.2、§8.3。
## 三大区域：
##   1. 框选信息：选中单位数量/概要
##   2. 编制：打开编制管理窗口（FormationPanel，队伍类型编制）
##   3. 指令按钮：前进/坚守/后撤/掩体（仅战斗职责小队可用）
##
## 由 GameRoot 在 _ready 中 set_script 装配，随后调用 setup(game_root)。
## 信号驱动更新：selection_changed / squad_created / squad_disbanded。
## 底栏质感：PanelContainer + StickStyle.window_panel_light（HUD 部件标准）。

# ─────────────────────────────── 引用 ────────────────────────────────
var _game_root: Node = null
var _selection: Node = null
var _formation: Node = null
var _tactical: Node = null

# ─────────────────────────────── UI 元素 ────────────────────────────────
var _selection_label: Label = null
var _squad_container: VBoxContainer = null
var _order_buttons: Dictionary = {}  # order_type(int) -> Button
var _open_formation_btn: Button = null
var _user_control_btn: Button = null

# ─────────────────────────────── 常量 ────────────────────────────────
## 前进号令的目标偏移（向右 800px，P0 简化）
const ADVANCE_OFFSET_X: float = 800.0


# ─────────────────────────────── 装配 ────────────────────────────────

## 由 GameRoot 调用，注入系统引用并构建 UI。
func setup(game_root: Node) -> void:
	_game_root = game_root
	_selection = game_root.get_selection_system() if game_root.has_method("get_selection_system") else null
	_formation = game_root.get_formation_system() if game_root.has_method("get_formation_system") else null
	_tactical = game_root.get_tactical_orders() if game_root.has_method("get_tactical_orders") else null
	_build_ui()
	_connect_signals()
	_refresh_all()


# ─────────────────────────────── UI 构建 ────────────────────────────────

func _build_ui() -> void:
	# 清空占位子节点
	for child in get_children():
		child.queue_free()
	# 底栏质感（HUD 部件标准：条状部件 = PanelContainer + window_panel_light，
	# 与顶栏/资源条同黑玻璃质感，不用裸背景）
	var bar := PanelContainer.new()
	bar.name = "Bar"
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BOTH
	bar.add_theme_stylebox_override("panel", StickStyle.window_panel_light())
	add_child(bar)
	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	bar.add_child(margin)

	# 根容器：水平布局，填满面板
	var hbox := HBoxContainer.new()
	hbox.name = "HBox"
	hbox.add_theme_constant_override("separation", 16)
	margin.add_child(hbox)

	# ── 1. 框选信息 ──
	var sel_section := StickKit.section(hbox, "框选")
	_selection_label = Label.new()
	_selection_label.text = "选中: 0 人"
	sel_section.add_child(_selection_label)

	# 分隔线
	StickKit.vseparator(hbox)

	# ── 2. 编制树 ──
	# 段名「小队」而不叫「编制」：右侧还有一段「编制」（打开编制窗口），
	# 两段同名会让玩家分不清哪边是清单、哪边是入口。
	var squad_section := StickKit.section(hbox, "小队")
	_squad_container = VBoxContainer.new()
	_squad_container.add_theme_constant_override("separation", 2)
	squad_section.add_child(_squad_container)
	var _no_squad_label := Label.new()
	_no_squad_label.text = "（无小队）"
	_no_squad_label.name = "NoSquadLabel"
	_squad_container.add_child(_no_squad_label)

	# 分隔线
	StickKit.vseparator(hbox)

	# ── 3. 指令按钮 ──
	var order_section := StickKit.section(hbox, "号令")
	var order_hbox := HBoxContainer.new()
	order_hbox.add_theme_constant_override("separation", 6)
	order_section.add_child(order_hbox)
	_create_order_button(order_hbox, "前进", TacticalOrders.OrderType.ADVANCE_ALL)
	_create_order_button(order_hbox, "坚守", TacticalOrders.OrderType.HOLD_POSITION)
	_create_order_button(order_hbox, "后撤", TacticalOrders.OrderType.RETREAT)
	_create_order_button(order_hbox, "掩体", TacticalOrders.OrderType.TAKE_COVER)

	# 分隔线
	StickKit.vseparator(hbox)

	# ── 4. 编制入口 ──
	var action_section := StickKit.section(hbox, "编制")
	var action_hbox := HBoxContainer.new()
	action_hbox.add_theme_constant_override("separation", 6)
	action_section.add_child(action_hbox)
	_open_formation_btn = StickKit.sketch_button(action_hbox, "打开编制窗口", _on_open_formation_pressed)

	# 分隔线
	StickKit.vseparator(hbox)

	# ── 5. 接管按钮 ──
	var user_control_section := StickKit.section(hbox, "接管")
	var user_control_hbox := HBoxContainer.new()
	user_control_hbox.add_theme_constant_override("separation", 6)
	user_control_section.add_child(user_control_hbox)
	_user_control_btn = StickKit.sketch_button(user_control_hbox, "接管选中单位", _on_user_control_pressed)


func _create_order_button(parent: Container, text: String, order_type: int) -> void:
	var btn := StickKit.sketch_button(parent, text, Callable(self, "_on_order_pressed").bind(order_type))
	_order_buttons[order_type] = btn


# ─────────────────────────────── 信号连接 ────────────────────────────────

func _connect_signals() -> void:
	if _selection != null and _selection.has_signal("selection_changed"):
		_selection.selection_changed.connect(_on_selection_changed)
	if _formation != null:
		if _formation.has_signal("squad_created"):
			_formation.squad_created.connect(_on_squad_changed)
		if _formation.has_signal("squad_disbanded"):
			_formation.squad_disbanded.connect(_on_squad_changed)
	# EventBus 备用通道
	if EventBus != null:
		if EventBus.has_signal("commander_assigned"):
			EventBus.commander_assigned.connect(_on_squad_changed)


# ─────────────────────────────── 信号回调 ────────────────────────────────

func _on_selection_changed(_unit_ids: Array) -> void:
	_refresh_selection_info()
	_refresh_buttons()


func _on_squad_changed(_arg1 = null, _arg2 = null) -> void:
	_refresh_squad_list()
	_refresh_buttons()


# ─────────────────────────────── 刷新 ────────────────────────────────

func _refresh_all() -> void:
	_refresh_selection_info()
	_refresh_squad_list()
	_refresh_buttons()


func _refresh_selection_info() -> void:
	if _selection_label == null:
		return
	var count: int = 0
	if _selection != null and _selection.has_method("get_selected_count"):
		count = _selection.get_selected_count()
	_selection_label.text = "选中: %d 人" % count


func _refresh_squad_list() -> void:
	if _squad_container == null or _formation == null:
		return
	# 清空旧条目
	for child in _squad_container.get_children():
		child.queue_free()
	var squads: Array = _formation.get_all_squads() if _formation.has_method("get_all_squads") else []
	if squads.is_empty():
		var label := Label.new()
		label.text = "（无小队）"
		_squad_container.add_child(label)
		return
	for squad_id in squads:
		var squad_size: int = _formation.get_squad_size(squad_id) if _formation.has_method("get_squad_size") else 0
		var leader: Node = _formation.get_squad_leader(squad_id) if _formation.has_method("get_squad_leader") else null
		var leader_str: String = "无" if leader == null else _role_zh(leader.get_role() if leader.has_method("get_role") else "")
		var squad_name := ""
		if _formation.has_method("get_squad_name"):
			squad_name = String(_formation.get_squad_name(squad_id))
		if squad_name.is_empty():
			squad_name = "小队"
		var entry := Label.new()
		entry.text = "%s (%d人, 排长:%s)" % [squad_name, squad_size, leader_str]
		_squad_container.add_child(entry)


func _refresh_buttons() -> void:
	# 编制窗口始终可用
	if _open_formation_btn != null:
		_open_formation_btn.disabled = false
	# 号令按钮：选中单位所在小队为战斗职责小队时可用
	var has_selection: bool = _selection != null and _selection.has_method("get_selected_count") and _selection.get_selected_count() > 0
	var can_order: bool = false
	if has_selection and _formation != null and _formation.has_method("get_unit_squad") and _formation.has_method("is_combat_squad"):
		var units: Array = _selection.get_selected_units() if _selection.has_method("get_selected_units") else []
		if not units.is_empty() and is_instance_valid(units[0]):
			var sid: String = _formation.get_unit_squad(units[0])
			can_order = (not sid.is_empty()) and _formation.is_combat_squad(sid)
	for btn in _order_buttons.values():
		btn.disabled = not can_order
	# 接管按钮：有选中单位时可用
	if _user_control_btn != null:
		_user_control_btn.disabled = not has_selection


# ─────────────────────────────── 按钮回调 ────────────────────────────────

## 打开编制管理窗口（FormationPanel）
func _on_open_formation_pressed() -> void:
	if _game_root != null and _game_root.has_method("toggle_formation_panel"):
		_game_root.toggle_formation_panel()


## 号令按钮：对选中单位所在小队下达号令
func _on_order_pressed(order_type: int) -> void:
	if _selection == null or _formation == null or _tactical == null:
		return
	var units: Array = _selection.get_selected_units() if _selection.has_method("get_selected_units") else []
	if units.is_empty():
		return
	var unit: Node = units[0]
	if not is_instance_valid(unit):
		return
	if not _formation.has_method("get_unit_squad"):
		return
	var squad_id: String = _formation.get_unit_squad(unit)
	if squad_id.is_empty():
		_show_notify("单位不在任何编队中，请先到编制窗口编队")
		return
	# 战斗号令仅限战斗职责小队
	if _formation.has_method("is_combat_squad") and not _formation.is_combat_squad(squad_id):
		_show_notify("该编队无战斗职责，无法下达战斗号令")
		return
	# 前进号令需要目标位置：选中单位平均位置 + 右偏移
	var target: Vector2 = Vector2.ZERO
	if order_type == TacticalOrders.OrderType.ADVANCE_ALL:
		target = _compute_advance_target(units)
	if _tactical.has_method("issue"):
		var ok: bool = _tactical.issue(order_type, squad_id, target)
		if ok:
			var name_str: String = _tactical.get_order_name(order_type) if _tactical.has_method("get_order_name") else str(order_type)
			_show_notify("号令已下达: %s" % name_str)


# ─────────────────────────────── 内部 ────────────────────────────────

## 计算前进号令目标位置：选中单位平均 X + 偏移
func _compute_advance_target(units: Array) -> Vector2:
	var avg_x: float = 0.0
	var avg_y: float = 0.0
	var count: int = 0
	for u in units:
		if is_instance_valid(u) and u is Node2D:
			avg_x += (u as Node2D).global_position.x
			avg_y += (u as Node2D).global_position.y
			count += 1
	if count == 0:
		return Vector2.ZERO
	avg_x /= count
	avg_y /= count
	return Vector2(avg_x + ADVANCE_OFFSET_X, avg_y)


## 接管选中单位：切换到 USER_CONTROL 模式
func _on_user_control_pressed() -> void:
	if _selection == null:
		return
	var units: Array = _selection.get_selected_units() if _selection.has_method("get_selected_units") else []
	if units.is_empty():
		_show_notify("请先选中一个单位")
		return
	var unit: Node = units[0]
	if not is_instance_valid(unit):
		return
	if unit.has_method("is_dead") and unit.is_dead():
		_show_notify("不能接管已死亡的单位")
		return
	# 切换到 USER_CONTROL 模式
	if _game_root != null and _game_root.has_method("get") and _game_root.get("input_dispatcher") != null:
		var dispatcher: Node = _game_root.input_dispatcher
		# 先设置 pending entity（SelectionSystem 在模式切换时会清空选择）
		var pi: Node = _game_root.get_user_control_interface() if _game_root.has_method("get_user_control_interface") else null
		if pi != null and pi.has_method("set_pending_entity"):
			pi.set_pending_entity(unit)
		if dispatcher.has_method("enter_user_control_mode"):
			dispatcher.enter_user_control_mode()


func _show_notify(msg: String) -> void:
	if EventBus != null and EventBus.has_signal("ui_notification"):
		EventBus.ui_notification.emit("战斗", msg, "info")


## 角色英文 id → 中文显示名（fighter/builder/worker）
func _role_zh(role: String) -> String:
	match role:
		"fighter": return "战士"
		"builder": return "建造工"
		"worker": return "工人"
		_: return "火柴人"
