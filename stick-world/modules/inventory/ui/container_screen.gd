class_name ContainerScreen
extends StickScreen
## 容器交互窗口（翻包/村仓共用，1240×560，UIModalStack.Layer.CONTAINER 同类单例）。
##
## 左=外部容器（尸体遗物「翻检遗物」/ 区域仓储「村口仓库」），右=玩家背包
## （列表与背包窗口同一张表：图标 名称 品质 材质 关键属性 数量）。点选经
## ItemTransfer 原子转移——目标按单类 max_stack 截断，余量留源容器（列表制两侧
## 都不出错态）。外部容器是 ItemContainer 实例（尸体遗物=内存容器；村仓=
## RegionStorage 视图），由 open_with 注入，标题随实例。
## 分组与排序、行内文案全部取自 ItemPresenter（与背包界面同源）。

var _inv: PlayerInventory = null
var _external: ItemContainer = null
var _external_title: String = "容器"
var _left_box: VBoxContainer = null
var _right_box: VBoxContainer = null


func setup(_game_root: Node, service: Node) -> void:
	_inv = service.inventory
	# 两侧各要放得下一整行（图标到快捷栏号，关键数值不被截）：行按 560+ 估算
	panel_size = Vector2(1240, 560)
	panel_title = "容器"
	_build_screen()


func _build_content() -> void:
	# StickKit.label 内部已挂父（勿再外层 add_child——双重挂父报错）
	StickKit.label(_body,
			"左键 = 转 1 件到对面 · 右键 = 整类转完（对面按堆叠上限截断，余量留下）",
			StickKit.LabelKind.HINT)
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 24)
	_body.add_child(main)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# 左：外部容器
	var left_scroll := ScrollContainer.new()
	left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(left_scroll)
	_left_box = _list_box(left_scroll)
	# 中：转移指示
	StickKit.label(main, "⇄", StickKit.LabelKind.SECTION)
	# 右：玩家背包
	var right_scroll := ScrollContainer.new()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(right_scroll)
	_right_box = _list_box(right_scroll)


func _list_box(scroll: ScrollContainer) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 0)
	scroll.add_child(box)
	return box


## 打开并绑定外部容器（同类单例：开新容器替换旧绑定）
func open_with(external: ItemContainer, title: String) -> void:
	_external = external
	_external_title = title
	panel_title = title
	# 标题在 setup 建屏时已实例化；open_with 换标题须同步标签文本
	if _title_label != null:
		_title_label.text = title
	_rebuild_both()
	var stack := _modal_stack()
	if stack != null:
		stack.push(self, UIModalStack.Layer.CONTAINER)
	else:
		open()


func close() -> void:
	_external = null
	super.close()


# ─────────────────────────────── 刷新 ────────────────────────────────

func _rebuild_both() -> void:
	if _inv == null:
		return
	_rebuild_side(_left_box, _external, true)
	_rebuild_side(_right_box, _inv.bag, false)


## 一侧列表重建：分组表（ItemRow），左键转移 1 件/右键整类
func _rebuild_side(box: VBoxContainer, container: ItemContainer, to_player: bool) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	if container == null or container.is_empty():
		StickKit.label(box, "空空如也", StickKit.LabelKind.HINT)
		return
	var last_group: int = -1
	for e: Dictionary in ItemPresenter.sort_entries(container.entries()):
		var def: ItemDef = e["def"]
		var g: int = ItemPresenter.group_index(def.category)
		if g != last_group:
			if last_group >= 0:
				_spacer(box)
			last_group = g
			var head := StickKit.label(box, ItemPresenter.group_name(def.category),
					StickKit.LabelKind.SECTION)
			head.modulate = Color(StickTokens.ACCENT, 0.9)
		var row := ItemRow.create()
		box.add_child(row)
		var qual: int = int(e.get("qual", ItemQuality.NORMAL))
		var count: int = int(e["count"])
		row.setup(e["def_id"], qual, count)
		row.left_clicked.connect(func(id: StringName, q: int) -> void:
			_on_transfer(id, q, 1, to_player))
		row.right_clicked.connect(func(id: StringName) -> void:
			_on_transfer(id, qual, count, to_player))


## 分组之间的小空隙
func _spacer(parent: Control, h: float = 8.0) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0.0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)


# ─────────────────────────────── 转移 ────────────────────────────────

## 转移 count 件 (def_id, qual)（to_player=true：外部→玩家；false：玩家→外部）。
## 目标满了转不动 = 拒绝音；转动了 = 点击音（即时反馈）。
func _on_transfer(def_id: StringName, qual: int, count: int, to_player: bool) -> void:
	if _external == null or _inv == null:
		return
	var left: int = 0
	if to_player:
		left = ItemTransfer.move(_external, _inv.bag, def_id, count, qual)
	else:
		left = ItemTransfer.move(_inv.bag, _external, def_id, count, qual)
	if AudioManager != null and AudioManager.has_method("play_event"):
		AudioManager.play_event("ui_click" if left < count else "ui_denied")
	_rebuild_both()


# ─────────────────────────────── 内部 ────────────────────────────────

func _modal_stack() -> UIModalStack:
	# UIRoot 经注册 group 通道定位（勿全树扫描）；无 UIRoot（裸树/测试）走空值分支
	var tree := get_tree()
	if tree == null:
		return null
	var ui_root: Node = tree.get_first_node_in_group("ui_root")
	if ui_root != null and ui_root.has_method("get_modal_stack"):
		return ui_root.get_modal_stack()
	return null
