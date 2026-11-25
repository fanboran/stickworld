extends RefCounted
## 聚落面板·生产页：三线采集条 + 厂房线卡阵。
##
## 一屏看清生产半边「谁在编 / 在干什么 / 卡在哪」：采集三线的场地堆、在编与收货政策
## 在顶上一条；下面每厂一张线卡，逐道工序一行（设备/配方/在编/厂内半成品/这道的态）。
## 卡头 ⏸ 是整坊的停摆原因；点「内部结构」跳到建造页那一座（剖视图 / 软装 / 加层）。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const LineRows := preload("res://modules/economy/ui/settlement_line_rows.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")

const TERRAIN_LINES: Array = [["树林", "log"], ["矿洞", "iron_ore"], ["耕地", "crops"]]


static func build(panel, parent: VBoxContainer) -> void:
	_gather(panel, parent)
	_lines(panel, parent)


## 三线采集：场地堆（等搬运）/ 在编 / 净流量 / 收货政策（拉动制：开着才回运）。
static func _gather(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := SketchPanel.new()
	card.tone = SketchPanel.Tone.LIGHT
	card.compact = true
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	var head := StickKit.row(box, 8)
	StickKit.label(head, "采集三线", StickKit.LabelKind.SECTION)
	StickKit.label(head, "产出进场地堆待运——仓库收货政策开着才回运（拉动制）", StickKit.LabelKind.HINT)
	for line in TERRAIN_LINES:
		var terrain := String(line[0])
		var gid := String(line[1])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.name = "Gather_" + terrain
		box.add_child(row)
		var tag := Chip.new("%s线 · %s" % [terrain, CityModel.DB.goods_name(gid)], StickTokens.INFO)
		tag.custom_minimum_size.x = 110.0
		row.add_child(tag)
		var heap := Chip.new("", StickTokens.TEXT)
		heap.tooltip_text = "场地堆：三线产出先堆在产地，搬运工按收货政策拉回仓库" \
				if terrain != "矿洞" else "矿洞是卫星城，堆容有限（40 + 80×卫星仓 + 20×支护 + 10×排水）；堆满停采"
		row.add_child(heap)
		var staff := Chip.new("", StickTokens.TEXT)
		row.add_child(staff)
		var opened := bool(api.get_intake().get(gid, false))
		var toggle := StickKit.auto_button(row, "收货：开" if opened else "收货：不收", func() -> void:
			api.set_intake(gid, not bool(api.get_intake().get(gid, false)))
			panel.request_refresh(), StickKit.ButtonKind.ACCENT if opened else StickKit.ButtonKind.NORMAL, 24.0)
		toggle.tooltip_text = "开＝搬运工把这条线的场地堆拉回仓库；关＝继续堆产地（树林/耕地无上限）"
		toggle.custom_minimum_size = Vector2(128.0, 0)
		panel.bind(func() -> void:
			var amount := float(api.get_buffers().get("%s|%s" % [terrain, gid], 0.0))
			var rate := float(api.get_rates().get(gid, 0.0))
			if terrain == "矿洞":
				var cap := CityModel.Production.mine_buf_cap(api.state)
				heap.text = "场地堆 %d / %d" % [int(amount), int(cap)]
				heap.tone = StickTokens.WARN if cap - amount < 5.0 else StickTokens.TEXT
			else:
				heap.text = "场地堆 %d" % int(amount)
				heap.tone = StickTokens.WARN if amount > float(api.state.knobs.get("buffer", 40.0)) else StickTokens.TEXT
			staff.text = "在编 %d · %+.1f/时" % [_workers(api, terrain), rate]
			staff.tone = StickTokens.SUCCESS if rate > 0.01 else StickTokens.TEXT_DIM)
	var sub := StickKit.label(box, "", StickKit.LabelKind.HINT)
	panel.bind(func() -> void:
		sub.text = "耕地副产：茅草 场地堆 %d（收割副产，铺顶料；与农作物同堆同运）" % int(
				float(api.get_buffers().get("耕地|thatch", 0.0))))


static func _workers(api, terrain: String) -> int:
	var n := 0
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		for fn in (o.get("slots", {}) as Dictionary):
			var def: Dictionary = o.slots[fn].get("def", {})
			if String(def.get("terrain", "")) == terrain:
				n += (o.slots[fn].get("persons", []) as Array).size()
	return n


## 厂房线卡阵：每厂一张（工序行组 + 驻址 + 跳到内部结构）。停摆的排前。
static func _lines(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.label(parent, "厂房线卡——逐道工序：设备 / 配方 / 在编 / 厂内半成品 / 这道的态", StickKit.LabelKind.SECTION)
	var stalled: Array = []
	var running: Array = []
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if (o.get("steps", []) as Array).is_empty():
			continue
		if String(api.get_stall_info(String(oid_v))).is_empty():
			running.append(o)
		else:
			stalled.append(o)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	for o in stalled:
		_line_card(panel, grid, o, true)
	for o2 in running:
		_line_card(panel, grid, o2, false)


static func _line_card(panel, grid: GridContainer, org: Dictionary, stalled: bool) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var card := SketchPanel.new()
	card.tone = SketchPanel.Tone.LIGHT
	card.compact = true
	card.name = "Line_" + org_id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if stalled:
		card.outline_override = Color(StickTokens.WARN, 0.6)
	grid.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)
	LineRows.build(panel, box, org)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 6)
	box.add_child(foot)
	var bid := String(org.get("building_id", ""))
	if bid.is_empty():
		var need := String(Model.DB.get_org(String(org.get("template", ""))).get("bldg", ""))
		StickKit.label(foot, "未驻建筑：缺%s——工序停摆，建造页建一座落成后自动进驻" % String(
				Model.DB.get_building(need).get("name_zh", need)), StickKit.LabelKind.HINT)
		StickKit.auto_button(foot, "去建造", func() -> void: panel.set_tab("build"), StickKit.ButtonKind.ACCENT, 22.0)
	else:
		var inst: Dictionary = api.state.building_by_id(bid)
		var btype := String(inst.get("type", ""))
		var list: Array = api.state.buildings_of_type(btype)
		var idx := 0
		for i in list.size():
			if String(list[i].get("id", "")) == bid:
				idx = i
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot.add_child(spacer)
		StickKit.auto_button(foot, "内部结构 / 软装 →", func() -> void: panel.focus_building(btype, idx),
				StickKit.ButtonKind.NORMAL, 22.0).tooltip_text = "到建造页的这一座：剖视图 / 软装设备 / 加层"
