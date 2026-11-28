extends RefCounted
## 聚落面板·建造页：施工队列条 + 城市街带（落位）+ 扩建菜单 / 建筑详情。
##
## 城市一排（03 §八）：市政厅居中，向两翼扩建；卫星区单列。街带块宽＝占格数，
## 块面叠层示层数，材质色示材质（茅草棚/木板房）。加层入口在建筑详情（裁决44）。
## 模式区二选一：扩建菜单开＝候选卡阵 + 街带落位预览；否则选中建筑＝详情
## （剖视图 / 软装 / 加层六环节 / 产线配置），未选＝导览卡。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Strip := preload("res://modules/economy/ui/settlement_city_strip.gd")
const QueueBar := preload("res://modules/economy/ui/settlement_queue_bar.gd")
const BuildMenu := preload("res://modules/economy/ui/settlement_build_menu.gd")
const Detail := preload("res://modules/economy/ui/settlement_building_detail.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var queue := QueueBar.new(panel)
	queue.name = "QueueBar"
	parent.add_child(queue)
	var strip_scroll := ScrollContainer.new()
	strip_scroll.name = "StripScroll"
	strip_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	strip_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(strip_scroll)
	var strip := Strip.new(panel)
	strip.name = "CityStrip"
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_scroll.add_child(strip)
	var sel_b := String(panel.selection["building_type"])
	var sel_i := int(panel.selection["building_idx"])
	strip.selected_type = sel_b
	strip.selected_idx = sel_i
	strip.block_clicked.connect(func(t: String, i: int) -> void:
		panel.selection = {"org": "", "slot": "", "building_type": t, "building_idx": i}
		panel.ui_state["city_menu"] = ""
		panel.ui_state["placing_type"] = ""
		panel.ui_state["floor_open"] = false
		panel.request_refresh())
	strip.anchor_clicked.connect(func(side: String) -> void:
		panel.selection = {"org": "", "slot": "", "building_type": "", "building_idx": -1}
		panel.ui_state["city_menu"] = side
		panel.ui_state["placing_type"] = ""
		panel.request_refresh())
	strip.placed.connect(func(side: String) -> void:
		if not strip.placing_type.is_empty():
			BuildMenu.commit(panel, strip.placing_type, side))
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
	var menu := String(panel.ui_state.get("city_menu", ""))
	var area := VBoxContainer.new()
	area.name = "ModeArea"
	area.add_theme_constant_override("separation", 8)
	area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(area)
	if not menu.is_empty():
		strip.set_placing(String(panel.ui_state.get("placing_type", "")), menu)
		BuildMenu.build(panel, area, menu, strip)
	elif not sel_b.is_empty() and not api.state.building(sel_b, sel_i).is_empty():
		Detail.build(panel, area, sel_b, sel_i)
	else:
		_guide(panel, area)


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
