extends RefCounted
## 聚落面板·建造页：顶部一行提示 → 状态行（施工队列条 + 停摆行）→ 城市街景条（两端常驻扩建位）
## → 下半区（模式区）。
##
## 城市一排（03 §八）：市政厅居中，向两翼扩建；卫星区单列。街景条每栋楼一块定宽的块
## （楼名 / 层数 / 材质可读、点得中），楼多过一屏横向滚动。下半区：点开扩建位＝扩建菜单；
## 否则选中建筑＝详情（剖视图 / 软装 / 加层六环节 / 产线配置），未选＝导览卡。
## 街景条的滚动位置记在面板 meta 上（不进结构指纹）：页面重建不跳回，首开滚到市政厅居中。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Strip := preload("res://modules/economy/ui/settlement_city_strip.gd")
const Anchor := preload("res://modules/economy/ui/settlement_city_anchor.gd")
const CityStatus := preload("res://modules/economy/ui/settlement_city_status.gd")
const QueueBar := preload("res://modules/economy/ui/settlement_queue_bar.gd")
const BuildMenu := preload("res://modules/economy/ui/settlement_build_menu.gd")
const Detail := preload("res://modules/economy/ui/settlement_building_detail.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")

## 顶部一行提示（整段「这一页怎么用」换成它）
const HINT := "点街上的楼＝看内部结构与加层 · 点两端扩建位再选楼＝落到那一翼（卫星区只收仓库）"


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
	strip.block_clicked.connect(func(t: String, i: int) -> void:
		panel.selection = {"org": "", "slot": "", "building_type": t, "building_idx": i}
		panel.ui_state["city_menu"] = ""
		panel.ui_state["placing_type"] = ""
		panel.ui_state["floor_open"] = false
		panel.request_refresh())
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
	var area := VBoxContainer.new()
	area.name = "ModeArea"
	area.add_theme_constant_override("separation", 8)
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(area)
	if not armed.is_empty():
		strip.set_placing(String(panel.ui_state.get("placing_type", "")), armed)
		BuildMenu.build(panel, area, armed, strip)
	elif not sel_b.is_empty() and not api.state.building(sel_b, sel_i).is_empty():
		Detail.build(panel, area, sel_b, sel_i)
	else:
		_guide(panel, area)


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


## 导览卡（未选建筑时）：怎么用这一页 + 材质定层口径 + 当前施工人力。
## 三句用法各占一行（辅助字号，放不下就换行——不截字）。
static func _guide(panel, area: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := SketchPanel.new()
	card.name = "GuideCard"
	card.tone = SketchPanel.Tone.LIGHT
	card.compact = true
	area.add_child(card)
	var box := VBoxContainer.new()
	box.name = "GuideBox"
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	TypeFace.label(box, "这一页怎么用", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	for line in [
		"点街带两端的扩建位 → 选建筑 → 落到这一翼（卫星区只收仓库）",
		"点街带上的建筑块 → 内部结构预览（需工程队大匠在编）/ 软装设备 / 加层 / 产线配置",
		"加层＝对既有座的施工单：拆旧顶→接柱立架→架楼板→上层墙→楼梯→盖新顶，层数上限由材质定",
	]:
		TypeFace.note(box, "· " + line)
	var mats := StickKit.row(box, 8)
	mats.name = "Materials"
	TypeFace.label(mats, "材质定层", TypeFace.Kind.AUX)
	for key in ["thatch", "wood", "stone", "brick"]:
		var m: Dictionary = CityModel.MATERIALS[key]
		var chip := Chip.new("%s %d 层" % [String(m["name"]), int(m["floors"])],
				StickTokens.content_color(m["color"]))
		chip.tooltip_text = "形制——棚（开敞无墙）/ 屋（圆木围合）/ 架（梁柱换料）；石、砖档随石砖经济开"
		mats.add_child(chip)
	var crews := CityModel.Orgs.collect_crews(api.state)
	var parts := PackedStringArray()
	for trade in ["木匠", "瓦匠", "小工"]:
		parts.append("%s %d" % [trade, (crews.get(trade, []) as Array).size()])
	TypeFace.note(box, "施工人力：" + " / ".join(parts) + "（工程队与入驻匠班的在编；对应工种无人＝该环节停摆）",
			Color.TRANSPARENT, "Crew")
