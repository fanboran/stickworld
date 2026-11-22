class_name SettlementPanel
extends StickWindow
## 聚落管理面板 —— 经济内核的正片操作面（组织/建筑/仓库/总览四页）。
##
## 设计草稿 = tools/org_sim_web（同一套机制），正片落点见
## docs/技术/架构/数据与契约/聚落经济内核.md。本面板只做展示与转发，
## 规则/数值在 modules/economy/scripts/sim/*；不直接改状态字典。
##
## 入口：B 键（world/panel_settlement）；装配在 GameRoot.finish_setup。
## 布局：StickWindow FLOATING + 四页签 + 滚动内容；子域渲染在
## settlement_panel_org/city/stock/overview.gd（宿主只编排）。

const OrgView := preload("res://modules/economy/ui/settlement_panel_org.gd")
const CityView := preload("res://modules/economy/ui/settlement_panel_city.gd")
const StockView := preload("res://modules/economy/ui/settlement_panel_stock.gd")
const OverviewView := preload("res://modules/economy/ui/settlement_panel_overview.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")

const TABS: Array[String] = ["组织", "建筑", "仓库", "总览"]

var api: Node = null
var _tab_bar: SketchTabBar = null
var _header: VBoxContainer = null
var _scroll: ScrollContainer = null
var _content: VBoxContainer = null
var _tab_index: int = 0
var _refreshing: bool = false
var _refresh_queued: bool = false


func setup(_game_root: Node) -> void:
	add_to_group("settlement_panel")
	api = get_tree().get_first_node_in_group("economy_api")
	window_size = Vector2(1120, 700)
	window_title = "聚落管理"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	if api != null and api.has_signal("settlement_changed"):
		api.settlement_changed.connect(_on_changed)
	_refresh()


## 打开时补刷：面板可能在 API 初始化前就已装配（隐藏态不接收刷新），
## 首次按 B 打开必须重渲染，否则停在「经济内核未初始化」。
func open() -> void:
	super.open()
	if api != null and api.is_initialized():
		_refresh()


func _on_changed() -> void:
	if visible and not _refresh_queued:
		_refresh_queued = true
		call_deferred("_deferred_refresh")


func _deferred_refresh() -> void:
	_refresh_queued = false
	if visible:
		_refresh()


func _build_content() -> void:
	_header = VBoxContainer.new()
	_header.add_theme_constant_override("separation", 2)
	_body.add_child(_header)
	_tab_bar = SketchTabBar.new()
	for t in TABS:
		_tab_bar.add_tab(t)
	_tab_bar.tab_selected.connect(_on_tab_selected)
	_body.add_child(_tab_bar)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)


func content_box() -> VBoxContainer:
	return _content


func _on_tab_selected(tab: int) -> void:
	_tab_index = tab
	_refresh()


func _refresh() -> void:
	if _refreshing:
		return
	_refreshing = true
	_clear(_header)
	_clear(_content)
	if api == null or not api.is_initialized():
		StickKit.label(_header, "经济内核未初始化（新开局或读档后出现）", StickKit.LabelKind.HINT)
		_refreshing = false
		return
	_build_header()
	match _tab_index:
		0: OrgView.new().build(self, _content)
		1: CityView.new().build(self, _content)
		2: StockView.new().build(self, _content)
		3: OverviewView.new().build(self, _content)
	_refreshing = false


func _build_header() -> void:
	var top := StickKit.row(_header, 10)
	StickKit.label(top, "时 %.1f" % api.get_hours(), StickKit.LabelKind.BODY)
	StickKit.label(top, "人口 %d / 床位 %d" % [api.get_population(), api.get_housing_cap()], StickKit.LabelKind.BODY)
	var idle := 0
	for p in api.get_people():
		if String(p.get("org_id", "")).is_empty() and not bool(p.get("soldier", false)):
			idle += 1
	StickKit.label(top, "待业 %d" % idle, StickKit.LabelKind.BODY)
	var parts: Array = []
	for gid in ["log", "crops", "timber", "plank", "iron_ingot", "iron_sword", "charcoal", "coin"]:
		parts.append("%s %d" % [String(DB.goods_name(gid)), int(api.get_stocks().get(gid, 0.0))])
	StickKit.label(top, "  ".join(parts), StickKit.LabelKind.HINT)
	if not api.state.first_org_of_template("standing_army").is_empty():
		var soldiers := 0
		for person in api.get_people():
			if bool(person.get("soldier", false)):
				soldiers += 1
		StickKit.auto_button(top, "征募士兵（武器1）", func() -> void: api.recruit_soldier(),
				StickKit.ButtonKind.NORMAL, 26.0)
		StickKit.label(top, "在役士兵 %d" % soldiers, StickKit.LabelKind.HINT)
		if soldiers > 0:
			StickKit.auto_button(top, "复员", func() -> void: api.demobilize_soldiers(),
					StickKit.ButtonKind.NORMAL, 26.0)
	if api.state.building("town_hall", 0).is_empty():
		StickKit.auto_button(top, "建立聚落", func() -> void: api.found_settlement(),
				StickKit.ButtonKind.ACCENT, 26.0)
		StickKit.label(_header, "当前是流浪队伍：先「建立聚落」拿到市政厅/仓库，再按组织页搭生产线",
				StickKit.LabelKind.HINT)


func _clear(node: Node) -> void:
	for child in node.get_children():
		child.queue_free()


## 子域共用的“行 + 文本”快捷。
func text_row(parent: Control, text: String, hint: bool = false) -> Label:
	return StickKit.label(parent, text, StickKit.LabelKind.HINT if hint else StickKit.LabelKind.BODY)
