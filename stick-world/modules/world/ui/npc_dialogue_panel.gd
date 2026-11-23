class_name NpcDialoguePanel
extends StickWindow
## 城街人物对话窗（world/ui）：一句身份介绍 + 2~4 行状态台词，只读。
##
## 骨架 = StickWindow FLOATING（与聚落管理面板同族：可拖、无全屏遮罩、ESC 关）。
## 数据与条件筛选在 world 的 StreetDialogueService；本窗只渲染 view 字典：
##   {name, identity, status, lines: Array[String], readonly_hint}
##
## 设计口径：不做分支选项、不写数值、不进入剧情状态机——世界里的人说世界的事。

const WINDOW_SIZE := Vector2(720, 400)

var _scroll: ScrollContainer = null
var _content: VBoxContainer = null


func setup() -> void:
	window_size = WINDOW_SIZE
	window_title = "城街人物"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()


func _build_content() -> void:
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 10)
	_scroll.add_child(_content)
	var foot := StickKit.row(_body, 8)
	StickKit.label(foot, "对话只读：不改变任何数值。", StickKit.LabelKind.HINT)
	StickKit.auto_button(foot, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)


## 渲染一帧对话（重复调用 = 换人/刷新，不重建窗口骨架）。
func show_dialogue(view: Dictionary) -> void:
	if _content == null:
		return
	_clear_content()
	var name := String(view.get("name", "路人"))
	set_title("与 %s 交谈" % name)
	StickKit.label(_content, String(view.get("identity", "")), StickKit.LabelKind.SECTION)
	var status := String(view.get("status", ""))
	if not status.is_empty():
		StickKit.label(_content, status, StickKit.LabelKind.HINT)
	StickKit.separator(_content)
	var lines: Array = view.get("lines", [])
	for line_v: Variant in lines:
		_add_line(String(line_v))
	open()


func _add_line(text: String) -> void:
	# 台词按"引文块"排版：暗底小面板 + 自动换行，长句不撑破窗口
	var card := StickKit.panel(_content, SketchPanel.Tone.DARK)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var label := Label.new()
	label.text = "「%s」" % text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", StickTokens.FONT_BODY)
	card.add_child(label)


func _clear_content() -> void:
	for child in _content.get_children():
		child.queue_free()
