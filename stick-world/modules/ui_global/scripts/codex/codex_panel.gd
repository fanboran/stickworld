class_name CodexPanel
extends StickScreen
## 图鉴面板（J / 顶栏「图鉴」）：物品 / 建筑 / 组织三类只读条目。
##
## 数据 = CodexData 直接读 config JSON（新增配置自动出现）；本面板不依赖玩法
## 模块，也不改任何数值。由 UIRoot 登记为 collection 预设的真实面板接管。

var _section: String = "goods"
var _list: VBoxContainer = null
var _tabs: SketchTabBar = null


func setup() -> void:
	panel_size = Vector2(840, 680)
	panel_title = "图鉴"
	bg_alpha = 0.62
	_build_screen()


func _build_content() -> void:
	# 页签走 SketchTabBar（与聚落面板同一选中语义：琥珀下划线），不再用
	# 一堆独立按钮 + modulate 假装选中——按钮变体只表达动作，不表达"当前页"。
	_tabs = SketchTabBar.new()
	for section in CodexData.SECTIONS:
		_tabs.add_tab(String(section["title"]))
	_tabs.current_tab = _section_index()
	_tabs.tab_changed.connect(func(index: int) -> void:
		_set_section(String(CodexData.SECTIONS[index]["id"])))
	_body.add_child(_tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	StickKit.auto_button(_footer, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)
	_refresh()


func _section_index() -> int:
	for i in CodexData.SECTIONS.size():
		if String(CodexData.SECTIONS[i]["id"]) == _section:
			return i
	return 0


func _set_section(sid: String) -> void:
	if sid == _section:
		return
	_section = sid
	if _tabs != null:
		_tabs.current_tab = _section_index()
	_refresh()


func _refresh() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	var rows := CodexData.entries(_section)
	for row_v in rows:
		var row: Dictionary = row_v
		# 单行紧凑卡：名称是唯一的常驻文字；类别 / 规格（meta）与配方 / 规则（desc）
		# 拼进整卡悬停——先 meta 后 desc，空行不占位。compact 让行高与面板内
		# 其它单行条目（ROW_H 量级）一致，不再是三行大卡。
		var card := StickKit.panel(_list)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.compact = true
		var tips: Array[String] = []
		var meta := String(row.get("meta", ""))
		if not meta.is_empty():
			tips.append(meta)
		var desc := String(row.get("desc", ""))
		if not desc.is_empty():
			tips.append(desc)
		if not tips.is_empty():
			card.tooltip_text = "\n".join(tips)
		# 名称过长不换行：单行按卡宽省略号裁切（完整名称同样在悬停里可查）。
		var title := StickKit.label(card, String(row.get("title", "")),
				StickKit.LabelKind.SECTION)
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.clip_text = true
	if rows.is_empty():
		StickKit.label(_list, "暂无条目", StickKit.LabelKind.HINT)
