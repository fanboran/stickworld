class_name NarrativePanel
extends StickWindow
## 叙事档案 —— 通用叙事容器的可回看面板（战报流水 + 信纸两版式 + 字幕历史）。
##
## 数据源 = UIAPI.narrative_store()（NarrativeStore 环形缓冲）；三类条目同一
## 面板不同版式：战报/字幕=一行流水，信件=信纸详情页（点行展开，展开即已读）。
## 挂 ModalOverlay 槽；组 "chronicle_panel" 保留 V 键开关契约（原战报编年史
## 升格为本面板，见 docs/技术/架构/场景与战斗/UI.md §10.8）。

var _kind_filter: String = ""          ## 当前类目页签（"" = 全部）
var _unread_only := false              ## 只看未读
var _detail_id: String = ""            ## 信件详情页当前条目（空 = 列表页）

var _tabs_row: HBoxContainer = null
var _kind_tabs: SketchTabBar = null
var _hint: Label = null
var _unread_btn: Button = null
var _readall_btn: Button = null
var _list: VBoxContainer = null
var _detail: VBoxContainer = null

## 类目页签数据（顺序 = 页签顺序）：[显示名, kind 过滤键]
const KIND_TABS: Array = [["全部", ""], ["战报", NarrativeEntry.KIND_REPORT],
	["信件", NarrativeEntry.KIND_LETTER], ["字幕", NarrativeEntry.KIND_SUBTITLE]]


func setup(_root: Node) -> void:
	window_size = Vector2(780, 560)
	window_title = "叙事档案"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	add_to_group("chronicle_panel")   # V 键开关契约（game_root_shortcuts）
	add_to_group("narrative_panel")


func open() -> void:
	super.open()
	_refresh()


func _build_content() -> void:
	_build_header()
	# 列表页
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	scroll.add_child(_list)
	# 信件详情页（默认隐藏）
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 8)
	_detail.visible = false
	_body.add_child(_detail)
	var store := UIAPI.narrative_store()
	store.entry_pushed.connect(func(_e: NarrativeEntry) -> void:
		if visible:
			_refresh())
	store.read_state_changed.connect(func() -> void:
		if visible:
			_refresh())


## 页签 + 过滤 + 全部已读一行
func _build_header() -> void:
	_tabs_row = StickKit.row(_body, 8)
	# 类目页签走 SketchTabBar（与聚落/图鉴同一套选中语义：琥珀下划线）；
	# 只看未读/全部已读是动作，留在右侧按钮位。
	_kind_tabs = SketchTabBar.new()
	for pair: Array in KIND_TABS:
		_kind_tabs.add_tab(String(pair[0]))
	_kind_tabs.current_tab = maxi(0, _kind_index())
	# HBox 里 TabBar 的最小宽只按首个页签报，不给扩展位会被右两个按钮挤成
	# 「只有全部 + 滚动箭头」；给最小宽 + 吃剩余宽，四个页签完整露出。
	_kind_tabs.custom_minimum_size = Vector2(300, 0)
	_kind_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kind_tabs.tab_changed.connect(func(index: int) -> void:
		_on_kind_tab(String(KIND_TABS[clampi(index, 0, KIND_TABS.size() - 1)][1])))
	_tabs_row.add_child(_kind_tabs)
	_unread_btn = StickKit.auto_button(_tabs_row, "", _toggle_unread)
	_unread_btn.toggle_mode = true
	_unread_btn.button_pressed = _unread_only
	_readall_btn = StickKit.auto_button(_tabs_row, "全部已读", _on_mark_all_read)
	_hint = StickKit.label(_body, "", StickKit.LabelKind.HINT)


func _kind_index() -> int:
	for i in KIND_TABS.size():
		if String(KIND_TABS[i][1]) == _kind_filter:
			return i
	return 0


func _on_kind_tab(kind: String) -> void:
	if kind == _kind_filter:
		return
	_kind_filter = kind
	_detail_id = ""
	if _kind_tabs != null:
		_kind_tabs.current_tab = _kind_index()
	_refresh()


func _toggle_unread() -> void:
	_unread_only = not _unread_only
	_unread_btn.button_pressed = _unread_only
	_refresh()


func _on_mark_all_read() -> void:
	UIAPI.narrative_store().mark_all_read()


func _refresh() -> void:
	if _list == null or _detail == null:
		return
	var store := UIAPI.narrative_store()
	_hint.text = "未读 %d · 第 %d 天 · 开档案即已读" % [store.unread_count(), _current_day()]
	_unread_btn.text = "只看未读: 开" if _unread_only else "只看未读: 关"
	if not _detail_id.is_empty():
		_show_detail(store.get_entry(_detail_id))
		return
	_detail.visible = false
	_list.get_parent().visible = true
	for child in _list.get_children():
		child.queue_free()
	var rows: Array = store.entries(_kind_filter, _unread_only)
	if rows.is_empty():
		StickKit.label(_list, "暂无记录（世界发生易手/战斗结算/阶段目标达成时在此落档）",
				StickKit.LabelKind.HINT)
		return
	for e: NarrativeEntry in rows:
		_list.add_child(_make_row(e))
	# 开档案即已读：流水类目（战报/字幕）一眼即读；信件逐封点开计读
	for e: NarrativeEntry in rows:
		if e.kind != NarrativeEntry.KIND_LETTER:
			store.mark_read(e.id)


func _make_row(e: NarrativeEntry) -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.text = ("● " if not e.read else "　 ") + _row_text(e)
	btn.add_theme_font_size_override("font_size", StickTokens.FONT_BODY)
	btn.pressed.connect(_on_row_pressed.bind(e.id))
	btn.tooltip_text = e.kind_label()
	return btn


func _row_text(e: NarrativeEntry) -> String:
	# 战报/字幕正文自带"第N天"句式（服务端拼装），不重复加前缀；信件行摘标题
	if e.kind == NarrativeEntry.KIND_LETTER:
		var day_prefix := "第%d天 " % e.day if e.day > 0 else ""
		return "%s[%s] %s" % [day_prefix, e.sender if not e.sender.is_empty() else e.kind_label(), e.title]
	return e.body if not e.body.is_empty() else e.title


func _on_row_pressed(entry_id: String) -> void:
	var e := UIAPI.narrative_store().get_entry(entry_id)
	if e == null:
		return
	if e.kind == NarrativeEntry.KIND_LETTER:
		_detail_id = entry_id
		UIAPI.narrative_store().mark_read(entry_id)
		_refresh()


## 信纸版式：信头（发件方/天数）+ 分隔 + 正文段落 + 返回
func _show_detail(e: NarrativeEntry) -> void:
	if e == null:
		_detail_id = ""
		_refresh()
		return
	_list.get_parent().visible = false
	_detail.visible = true
	for child in _detail.get_children():
		child.queue_free()
	StickKit.label(_detail, e.sender if not e.sender.is_empty() else e.kind_label(),
			StickKit.LabelKind.SECTION)
	StickKit.label(_detail, "第 %d 天" % e.day, StickKit.LabelKind.TINY)
	StickKit.separator(_detail)
	var body := StickKit.label(_detail, e.body, StickKit.LabelKind.BODY)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 返回是页脚动作，不铺满整行（整行宽按钮在大面板里读作第二条标题栏）
	var back := StickKit.auto_button(_detail, "返回列表", func() -> void:
		_detail_id = ""
		_refresh())
	back.size_flags_horizontal = Control.SIZE_SHRINK_END


func _current_day() -> int:
	if WorldState == null:
		return 0
	return int(WorldState.game_time / 24.0) + 1
