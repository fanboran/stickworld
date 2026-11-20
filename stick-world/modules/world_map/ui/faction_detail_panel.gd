extends PanelContainer
class_name FactionDetailPanel
## 政权详情面板（M2 观测与消费侧）—— 单个政权的活的账面总览。
##
## 展示：政权名 / 都城 / 聚合实力（城数·总人口·总守军）/ 名下城市清单
## （名称 + 账面档位 + 人口 + 守军合计），底部「定位都城」按钮复用控制器的
## 相机聚焦路径（focus_fn 由控制器注入；未注入时只展示按钮不动作，不强行实现）。
##
## 数据源：WorldState.cities/factions 经 WorldStateView 只读视图（每 open 现查
## 现显——账面 tick 推进后重开即见新值）；城市名从 L1 包数据（L1WorldData）反查，
## 包外/未入包的城回退 settlement_id。
##
## 入口：ProvinceStatesPanel 行点击（控制器注入 detail_fn）。L2/L3 政权标签
## 暂无点击信号，尚不作为入口（信号落地时在此接线）。
##
## 场景布局：faction_detail_panel.tscn（根 PanelContainer + 本脚本）实例进
## strategic_map.tscn，挂 CanvasLayer 直下（同 ProvinceStatesPanel——Control 挂
## Node2D 下 anchor 参照矩形为 0 会跑位）。停靠政权列表左侧，垂直居中。
## 根 IGNORE 鼠标（不挡地图拖拽），滚动区/按钮照常收输入。

## 面板停靠尺寸（政权列表左侧、竖直居中；高容标题区 + 城市清单滚动区 + 底栏）
const PANEL_SIZE := Vector2(320.0, 460.0)
## 与右侧政权列表（248 宽 + 贴边距）的水平间隙：贴其左侧留一缝
const LEFT_OF_STATES_GAP := 276.0
## 城市清单行高
const CITY_ROW_H := 22.0

## 定位都城回调（控制器注入；收都城 settlement_id，复用相机聚焦路径）
var focus_fn: Callable = Callable()

var _title_label: Label = null
var _capital_label: Label = null
var _stats_label: Label = null
var _scroll: ScrollContainer = null
var _city_rows_box: VBoxContainer = null
var _locate_btn: Button = null
var _close_btn: Button = null
## 世界账面只读视图（_ready 绑 /root/WorldState；未绑定 = 全兜底空态）
var _view: WorldStateView = null
## 当前展示的政权（"" = 关闭态；测试/调试读取）
var _shown_state_id := ""


func _ready() -> void:
	theme = StickTheme.create()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 政权列表左侧（CanvasLayer 直下 Control 必须自设 anchors 与 offsets）：
	# 右缘 = 政权列表左缘再留一缝，垂直居中
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	offset_right = -LEFT_OF_STATES_GAP
	offset_left = offset_right - PANEL_SIZE.x
	offset_top = -PANEL_SIZE.y * 0.5
	offset_bottom = PANEL_SIZE.y * 0.5
	custom_minimum_size = PANEL_SIZE
	_build_widgets()
	_view = WorldStateView.from_node(self)
	visible = false


func _build_widgets() -> void:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vbox)
	# 标题行：政权名 + 关闭按钮
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title_row)
	_title_label = StickKit.label(title_row, "", StickKit.LabelKind.SECTION)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_close_btn = StickKit.auto_button(title_row, "✕", close,
			StickKit.ButtonKind.NORMAL, 30.0)
	_close_btn.custom_minimum_size = Vector2(30, 30)
	# 都城 + 聚合实力
	_capital_label = StickKit.label(vbox, "", StickKit.LabelKind.HINT, StickTokens.TEXT_DIM)
	_stats_label = StickKit.label(vbox, "", StickKit.LabelKind.BODY)
	vbox.add_child(HSeparator.new())
	# 城市清单（滚动；政权城多时列表内滚）
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.resized.connect(_refresh_row_width)
	vbox.add_child(_scroll)
	_city_rows_box = VBoxContainer.new()
	_city_rows_box.add_theme_constant_override("separation", 2)
	_city_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_city_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_city_rows_box)
	# 底栏：定位都城（复用相机聚焦；focus_fn 未注入时点击静默不动）
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 6)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bottom)
	_locate_btn = StickKit.sketch_button(bottom, "定位都城", _on_locate_pressed,
			StickKit.ButtonKind.PAPER, StickTokens.BTN_H_SM)
	_locate_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_locate_btn.tooltip_text = "相机聚焦该政权都城所在地块"


## 打开某政权详情（控制器入口：收 state_id + 当前 L1 包数据）。
## 政权不在账面（registered=false）也照开——显示空账面（0 城），不误导不崩。
func open_faction(state_id: String, data: L1WorldData) -> void:
	if _city_rows_box == null:
		return
	_shown_state_id = state_id
	var row: Dictionary = _view.faction_summary(state_id)
	_title_label.text = "政权 · %s" % _view.faction_display_name(state_id)
	_capital_label.text = "都城 %s" % _capital_name(row, data)
	_stats_label.text = WorldStateView.faction_stats_line(row)
	_rebuild_city_rows(row, data)
	_refresh_row_width()
	visible = true


## 关闭（行重按同 id 也只是重刷，不闪隐；ESC/关闭按钮/地图关闭走这里）
func close() -> void:
	visible = false
	_shown_state_id = ""


## 是否打开（测试/控制器读取）
func is_open() -> bool:
	return visible


## 当前展示的政权 id（测试/调试读取；关闭态为 ""）
func current_state_id() -> String:
	return _shown_state_id


## 城市清单行数（测试/调试读取）
func city_row_count() -> int:
	return _city_rows_box.get_child_count() if _city_rows_box != null else 0


## 定位都城：转发控制器注入的 focus_fn（都城 settlement_id）；未注入静默不动
func _on_locate_pressed() -> void:
	var row: Dictionary = _view.faction_summary(_shown_state_id)
	var capital_id := str(row.get("capital_settlement_id", ""))
	if not capital_id.is_empty() and focus_fn.is_valid():
		focus_fn.call(capital_id)


## 都城显示名：优先 L1 包聚落名，包外回退都城 settlement_id，无都城回退「—」
func _capital_name(row: Dictionary, data: L1WorldData) -> String:
	var capital_id := str(row.get("capital_settlement_id", ""))
	if capital_id.is_empty():
		return "—"
	if data != null:
		var sref: SettlementRef = data.get_settlement(capital_id)
		if sref != null and not sref.name.is_empty():
			return sref.name
	return capital_id


## 重建城市清单：名下各城一行「名称 · T2 镇 · 人口 332 · 守军 4」，
## 按 settlement_id 升序（WorldState.get_faction_cities 排序口径）；城市名从
## L1 包反查，包外回退 settlement_id
func _rebuild_city_rows(row: Dictionary, data: L1WorldData) -> void:
	for child in _city_rows_box.get_children():
		_city_rows_box.remove_child(child)
		child.queue_free()
	var state_id := str(row.get("state_id", ""))
	var cities: Array = _view.cities_of(state_id)
	# 无都城登记时首行插都城候选提示（账面有城但政权未登记都城——旧档兼容展示）
	for c in cities:
		var city := c as CityState
		var name := ""
		if data != null:
			var sref: SettlementRef = data.get_settlement(city.settlement_id)
			if sref != null:
				name = sref.name
		var line := StickKit.label(_city_rows_box,
				WorldStateView.city_list_line(name, _city_summary(city)),
				StickKit.LabelKind.TINY, StickTokens.TEXT_DIM)
		line.custom_minimum_size = Vector2(0.0, CITY_ROW_H)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if cities.is_empty():
		var empty := StickKit.label(_city_rows_box, "名下无城", StickKit.LabelKind.TINY,
				StickTokens.TEXT_FAINT)
		empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_city_rows_box.add_child(empty)


## CityState → city_summary 同形摘要（复用视图的行文案口径）
func _city_summary(city: CityState) -> Dictionary:
	return {
		"found": true, "settlement_id": city.settlement_id,
		"population": int(city.population), "level": city.level,
		"garrison": WorldStateView.city_garrison_total(city),
	}


## 行宽 = 滚动区可视宽（清单行不撑出横向滚动）
func _refresh_row_width() -> void:
	if _scroll == null or _city_rows_box == null:
		return
	var w: float = _scroll.size.x
	if w <= 1.0:
		w = PANEL_SIZE.x - 16.0
	for child in _city_rows_box.get_children():
		(child as Control).custom_minimum_size = Vector2(w, CITY_ROW_H)
