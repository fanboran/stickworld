class_name CodexPanel
extends StickScreen
## 图鉴面板（J / 顶栏「图鉴」）：物品 / 建筑 / 组织三类只读条目。
##
## 数据 = CodexData 直接读 config JSON（新增配置自动出现）；本面板不依赖玩法
## 模块，也不改任何数值。由 UIRoot 登记为 collection 预设的真实面板接管。

var _section: String = "goods"
var _list: VBoxContainer = null


func setup() -> void:
	panel_size = Vector2(840, 680)
	panel_title = "图鉴"
	bg_alpha = 0.62
	_build_screen()


func _build_content() -> void:
	var tabs := StickKit.row(_body, 8)
	for section in CodexData.SECTIONS:
		var sid := String(section["id"])
		var btn := StickKit.auto_button(tabs, String(section["title"]),
				_set_section.bind(sid),
				StickKit.ButtonKind.ACCENT if sid == _section else StickKit.ButtonKind.NORMAL, 28.0)
		btn.custom_minimum_size = Vector2(118, 28)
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


func _set_section(sid: String) -> void:
	_section = sid
	_refresh()


func _refresh() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		c.queue_free()
	# 页签高亮：重建代价可接受（三类共 70 余条；只在本面板打开时刷新）
	var tabs := _body.get_child(0) as HBoxContainer
	if tabs != null:
		var idx := 0
		for section in CodexData.SECTIONS:
			var btn := tabs.get_child(idx) as Control
			idx += 1
			if btn == null:
				continue
			var active := String(section["id"]) == _section
			btn.modulate = Color(1, 1, 1, 1) if active else Color(1, 1, 1, 0.55)
	var rows := CodexData.entries(_section)
	for row_v in rows:
		var row: Dictionary = row_v
		var card := StickKit.panel(_list)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		card.add_child(box)
		StickKit.label(box, String(row.get("title", "")), StickKit.LabelKind.SECTION)
		var desc := String(row.get("desc", ""))
		if not desc.is_empty():
			StickKit.label(box, desc, StickKit.LabelKind.BODY)
		StickKit.label(box, String(row.get("meta", "")), StickKit.LabelKind.HINT)
	if rows.is_empty():
		StickKit.label(_list, "暂无条目", StickKit.LabelKind.HINT)
