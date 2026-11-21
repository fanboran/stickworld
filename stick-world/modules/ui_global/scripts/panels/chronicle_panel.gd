class_name ChroniclePanel
extends StickWindow
## 战报编年史（W5）：世界易手事件的可回看列表。
## 数据源 = world/scripts/world_chronicle.gd 的运行时环形缓冲（group world_chronicle）。

const MAX_ROWS := 80

var _root: Node = null
var _list: VBoxContainer = null


func setup(root: Node) -> void:
	_root = root
	window_size = Vector2(720, 560)
	window_title = "战报编年史"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	add_to_group("chronicle_panel")


func open() -> void:
	super.open()
	_refresh()


func _build_content() -> void:
	StickKit.label(_body, "世界易手记录（AI 互战与玩家征服同表；本局运行时）",
			StickKit.LabelKind.HINT)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 3)
	scroll.add_child(_list)


func _refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
	var chronicle := get_tree().get_first_node_in_group("world_chronicle")
	if chronicle == null or not chronicle.has_method("get_entries"):
		StickKit.label(_list, "暂无战报（世界尚未发生易手）", StickKit.LabelKind.HINT)
		return
	var entries: Array = chronicle.call("get_entries")
	if entries.is_empty():
		StickKit.label(_list, "暂无战报（世界尚未发生易手）", StickKit.LabelKind.HINT)
		return
	var start := maxi(0, entries.size() - MAX_ROWS)
	for i in range(entries.size() - 1, start - 1, -1):
		var row: Dictionary = entries[i]
		StickKit.label(_list, String(row.get("text", "")), StickKit.LabelKind.BODY)
