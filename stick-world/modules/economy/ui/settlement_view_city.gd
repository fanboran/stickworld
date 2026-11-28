extends RefCounted
## 聚落面板·建造页：顶部一行提示 → 状态行（施工队列条 + 停摆行）→ 城市街景条（两端常驻扩建位）
## → 下半区（模式区）。
##
## 城市一排（03 §八）：市政厅居中，向两翼扩建；卫星区单列。街景条每栋楼一块定宽的块
## （楼名 / 层数 / 材质可读、点得中），楼多过一屏横向滚动。下半区：点开扩建位＝扩建菜单；
## 否则选中建筑＝详情（剖视图 / 软装 / 加层六环节 / 产线配置），未选＝左栏「现有建筑」表。
## 街景条的滚动位置记在面板 meta 上（不进结构指纹）：页面重建不跳回，首开滚到市政厅居中。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Strip := preload("res://modules/economy/ui/settlement_city_strip.gd")
const Anchor := preload("res://modules/economy/ui/settlement_city_anchor.gd")
const CityStatus := preload("res://modules/economy/ui/settlement_city_status.gd")
const QueueBar := preload("res://modules/economy/ui/settlement_queue_bar.gd")
const BuildMenu := preload("res://modules/economy/ui/settlement_build_menu.gd")
const Detail := preload("res://modules/economy/ui/settlement_building_detail.gd")
const Table := preload("res://modules/economy/ui/settlement_city_table.gd")

## 顶部一行提示（整段「这一页怎么用」换成它）
const HINT := "点街上的楼或表里的一行＝看内部结构与加层 · 点两端扩建位再选楼＝落到那一翼（卫星区只收仓库）"


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var box := VBoxContainer.new()
	box.name = "CityBox"
	box.add_theme_constant_override("separation", 8)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(box)
	TypeFace.label(box, HINT, TypeFace.Kind.AUX, Color.TRANSPARENT, "Hint")
	# 状态行：在办的施工（队列条）+ 停摆的楼
	var status := StickKit.row(box, 12)
	status.name = "StatusRow"
	var queue := QueueBar.new(panel)
	queue.name = "QueueBar"
	queue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.add_child(queue)
	var stall := CityStatus.new(panel)
	stall.name = "StallStatus"
	status.add_child(stall)
	# 街景条行：左翼端扩建位 | 滚动的街 | 右翼端扩建位
	var line := StickKit.row(box, 6)
	line.name = "StripRow"
	line.add_child(_anchor(panel, "左"))
	var scroll := ScrollContainer.new()
	scroll.name = "StripScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	line.add_child(scroll)
	var strip := Strip.new(panel)
	strip.name = "CityStrip"
	scroll.add_child(strip)
	line.add_child(_anchor(panel, "右"))
	var sel_b := String(panel.selection["building_type"])
	var sel_i := int(panel.selection["building_idx"])
	strip.selected_type = sel_b
	strip.selected_idx = sel_i
	var armed := String(panel.ui_state.get("city_menu", ""))
	strip.armed_side = armed
	strip.block_clicked.connect(func(t: String, i: int) -> void: Table.open_building(panel, strip, scroll, t, i))
	strip.anchor_clicked.connect(func(side: String) -> void: _on_anchor(panel, side))
	strip.placement_cancelled.connect(func() -> void: BuildMenu.close(panel))
	panel.escape_handler = func() -> bool:
		if not String(panel.ui_state.get("city_menu", "")).is_empty():
			BuildMenu.close(panel)
			return true
		if bool(panel.ui_state.get("floor_open", false)):
			panel.ui_state["floor_open"] = false
			panel.request_refresh()
			return true
		return false
	_keep_street(panel, scroll, strip)
	var area := HBoxContainer.new()
	area.name = "ModeArea"
	area.add_theme_constant_override("separation", 10)
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(area)
	if not armed.is_empty():
		strip.set_placing(String(panel.ui_state.get("placing_type", "")), armed)
		BuildMenu.build(panel, _fill_box(area, "MenuBox"), armed, strip)
	elif not sel_b.is_empty() and not api.state.building(sel_b, sel_i).is_empty():
		Detail.build(panel, _fill_box(area, "DetailBox"), sel_b, sel_i)
	else:
		Table.build(panel, area, strip, scroll)


## 模式区里撑满的一竖列（扩建菜单 / 建筑详情要竖排容器）
static func _fill_box(area: Control, node_name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = node_name
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_child(v)
	return v


static func _anchor(panel, side: String) -> Control:
	var a := Anchor.new(side, "左翼端" if side == "左" else "右翼端")
	a.name = "Anchor_" + side
	a.armed = String(panel.ui_state.get("city_menu", "")) == side
	a.pressed.connect(func(s: String) -> void: _on_anchor(panel, s))
	return a


## 点扩建位：选定这一翼（再点一次取消）。选定时右栏 / 扩建菜单里的楼落到这一端。
static func _on_anchor(panel, side: String) -> void:
	if String(panel.ui_state.get("city_menu", "")) == side:
		BuildMenu.close(panel)
		return
	panel.selection = {"org": "", "slot": "", "building_type": "", "building_idx": -1}
	panel.ui_state["city_menu"] = side
	panel.ui_state["placing_type"] = ""
	panel.ui_state["floor_open"] = false
	panel.request_refresh()


## 街景条滚动位置：扩建位点开时滚到那一端；否则沿用上次的位置，首开滚到市政厅居中。
static func _keep_street(panel, scroll: ScrollContainer, strip: Control) -> void:
	var place := func() -> void:
		if scroll.size.x <= 0.0 or strip.size.x <= 0.0:
			return
		var max_scroll := maxi(0, int(strip.size.x - scroll.size.x))
		var side := String(panel.ui_state.get("city_menu", ""))
		var target := -1
		if not side.is_empty():
			target = 0 if side == "左" else max_scroll
		elif panel.has_meta(Overview.SCROLL_META):
			target = clampi(int(panel.get_meta(Overview.SCROLL_META)), 0, max_scroll)
		else:
			target = clampi(int(strip.hall_center() - scroll.size.x * 0.5), 0, max_scroll)
			panel.set_meta(Overview.SCROLL_META, target)
		# 延到帧末再设：条面宽度是 _draw 里定的，滚动条此刻还没拿到新量程，当场设会被钳回 0
		scroll.set_deferred("scroll_horizontal", target)
	scroll.resized.connect(place)
	strip.resized.connect(place)
	scroll.get_h_scroll_bar().value_changed.connect(func(v: float) -> void:
		panel.set_meta(Overview.SCROLL_META, int(v)))
	place.call()
