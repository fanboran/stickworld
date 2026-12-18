extends RefCounted
## 聚落面板·生产页：三线采集条 + 厂房线卡阵。
##
## 一屏看清生产半边「谁在编 / 在干什么 / 卡在哪」：采集三线的场地堆、在编与收货政策
## 在顶上一条；下面每厂一张线卡，逐道工序一行（设备/配方/在编/厂内半成品/这道的态）。
## 卡头 ⏸ 是整坊的停摆原因；点「内部结构」跳到建造页那一座（剖视图 / 软装 / 加层）。
## 线卡两列并排：工序行（settlement_slot_row.gd）按列宽自适应——卡宽约 700，设备 / 半成品
## 芯片之后还放得下配方要点；行高与组织页同一套。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const LineRows := preload("res://modules/economy/ui/settlement_line_rows.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const Notes := preload("res://modules/economy/ui/settlement_empty_notes.gd")

const TERRAIN_LINES: Array = [["树林", "log"], ["矿洞", "iron_ore"], ["耕地", "crops"]]
## 采集行的线名芯片最小宽：三行对齐（「树林线 · 原木」约 111）
const TAG_W := 124.0
## 收货开关按钮宽：两种文案「收货：开 / 收货：不收」取宽的那句定宽，切换时按钮不跳宽
const TOGGLE_W := 108.0


## 整页自管滚动（宿主对 fill 页关了滚轴）：线卡随厂数增长，超出页面区要能滚到底。
static func build(panel, parent: VBoxContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "ProdScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	var box := VBoxContainer.new()
	box.name = "ProdBox"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 12)
	scroll.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	box.add_child(top)
	_gather(panel, top)
	_dispatch(panel, top)
	_lines(panel, box)


## 三线采集：场地堆（等搬运）/ 在编 / 净流量 / 收货政策（拉动制：开着才回运）。
static func _gather(panel, parent: HBoxContainer) -> void:
	var api: Node = panel.api
	var card := SketchPanel.new()
	card.name = "GatherCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.tone = SketchPanel.Tone.LIGHT
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.name = "GatherBox"
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	var head := StickKit.row(box, 12)
	TypeFace.label(head, "采集三线", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	head.tooltip_text = "开启收货后，搬运工从产地运至仓库"
	# 三线一条人都没有时，块内第一行出「无人在编 + 去向钮」（整句进悬停）
	var note := Notes.attach(box, panel, Notes.GATHER)
	var lines := VBoxContainer.new()
	lines.name = "GatherLines"
	box.add_child(lines)
	for line in TERRAIN_LINES:
		var terrain := String(line[0])
		var gid := String(line[1])
		# 采集行：一条线一行，行高取清单行下限 ROW_H；芯片（24）与收货钮（30）在行内居中
		var row := TypeFace.row(lines, "Gather_" + terrain)
		var tag := Chip.new("%s线 · %s" % [terrain, CityModel.DB.goods_name(gid)], StickTokens.TEXT)
		tag.icon = StickIcons.goods(gid)
		tag.min_w = TAG_W
		row.add_child(TypeFace.mid(tag))
		var heap := Chip.new("", StickTokens.TEXT)
		heap.name = "Heap"
		heap.tooltip_text = "场地堆：三线产出先堆在产地，搬运工按收货政策拉回仓库" \
				if terrain != "矿洞" else "矿洞是卫星城，堆容有限（40 + 80×卫星仓 + 20×支护 + 10×排水）；堆满停采"
		row.add_child(TypeFace.mid(heap))
		var staff := Chip.new("", StickTokens.TEXT)
		staff.name = "Staff"
		row.add_child(TypeFace.mid(staff))
		var opened := bool(api.get_intake().get(gid, false))
		var toggle := TypeFace.button(row, "收货：开" if opened else "收货：不收", func() -> void:
			api.set_intake(gid, not bool(api.get_intake().get(gid, false)))
			panel.request_refresh(), StickKit.ButtonKind.ACCENT if opened else StickKit.ButtonKind.NORMAL)
		toggle.name = "Intake_" + terrain
		toggle.custom_minimum_size.x = TOGGLE_W
		TypeFace.mid(toggle)
		toggle.tooltip_text = "开＝搬运工把这条线的场地堆拉回仓库；关＝继续堆产地（树林/耕地无上限）"
		panel.bind(func() -> void:
			var amount := float(api.get_buffers().get("%s|%s" % [terrain, gid], 0.0))
			var rate := float(api.get_rates().get(gid, 0.0))
			if terrain == "矿洞":
				var cap := CityModel.Production.mine_buf_cap(api.state)
				heap.text = "场地堆 %d / %d" % [int(amount), int(cap)]
				heap.tone = StickTokens.DANGER if cap - amount < 5.0 else StickTokens.TEXT   # 将满＝堵
			else:
				heap.text = "场地堆 %d" % int(amount)
				# 过了堆线＝堵（红）；没过＝中性
				var over_line: bool = amount > float(api.state.knobs.get("buffer", 40.0))
				heap.tone = StickTokens.DANGER if over_line else StickTokens.TEXT
			staff.text = "在编 %d · 净 %+.1f/时" % [_workers(api, terrain), rate]
			staff.tone = StickTokens.SUCCESS if rate > 0.01 else StickTokens.TEXT_DIM)   # 在产＝绿
	var byproduct := TypeFace.row(box, "Byproduct", 26.0)
	TypeFace.goods_icon(byproduct, "thatch")
	var sub := TypeFace.label(byproduct, "", TypeFace.Kind.AUX, Color.TRANSPARENT, "Note")
	panel.bind(func() -> void:
		sub.text = "茅草 · 场地堆 %d" % int(
				float(api.get_buffers().get("耕地|thatch", 0.0))))
	# 三条线都没有在编＝整块读数全是 0、收货全关：注脚出「无人在编」，点去向钮去组织页派
	panel.bind(func() -> void:
		var staffed := 0
		for line_v in TERRAIN_LINES:
			staffed += _workers(api, String(line_v[0]))
		Notes.sync(note, api, Notes.GATHER, staffed == 0))


## 编制和运单合看。只呈现本地运输页可读的数据，编制未开时不泄露承运人。
static func _dispatch(panel, parent: HBoxContainer) -> void:
	var card := SketchPanel.new()
	card.name = "DispatchCard"
	card.tone = SketchPanel.Tone.LIGHT
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	var head := TypeFace.row(box)
	TypeFace.label(head, "运单", TypeFace.Kind.CARD)
	var total := TypeFace.label(head, "", TypeFace.Kind.BODY)
	total.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var jump := TypeFace.button(head, "运输页", func() -> void: panel.set_tab("haul"))
	var rows: Array[Label] = []
	var icons: Array[TextureRect] = []
	for i in 4:
		var row := TypeFace.row(box, "", 26.0)
		icons.append(TypeFace.goods_icon(row))
		var item := TypeFace.label(row, "", TypeFace.Kind.BODY)
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		rows.append(item)
	panel.bind(func() -> void:
		var api: Node = panel.api
		var unlocked: bool = Gate.tab_state(api, "haul").unlocked
		jump.visible = unlocked
		var jobs: Dictionary = api.get_haul_jobs() if unlocked else {}
		var ids := jobs.keys()
		var receipts: Array = api.state.recent_receipts if unlocked else []
		total.text = "  进行中 %d" % ids.size() if unlocked else "  未接管"
		for i in rows.size():
			var item := rows[i]
			var active := i < ids.size() + receipts.size()
			item.get_parent().visible = active
			if not active:
				icons[i].texture = null
				continue
			if i >= ids.size():
				var entry: Dictionary = receipts[i - ids.size()]
				TypeFace.set_goods_icon(icons[i], entry.goods)
				item.text = "%s    %s    %s × %s    实收    %s 时" % [entry.name,
						"推车" if entry.cart else "徒手", CityModel.DB.goods_name(entry.goods),
						String.num(entry.amount, 2), String.num(entry.at, 2)]
				item.modulate = StickTokens.SUCCESS
				continue
			var job: Dictionary = jobs[ids[i]]
			TypeFace.set_goods_icon(icons[i], job.goods)
			var person: Dictionary = api.get_person(ids[i])
			var phase := "取货" if job.phase == "pickup" else ("待卸" if job.remaining <= 0.000001 else "在途")
			var amount := float(job.reserved if job.phase == "pickup" else job.amount)
			item.text = "%s    %s    %s × %s    %s" % [person.get("name", ids[i]),
					"推车" if job.cart else "徒手", CityModel.DB.goods_name(job.goods),
					String.num(amount, 2), phase]
			item.modulate = StickTokens.DANGER if phase == "待卸" else StickTokens.TEXT)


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
	TypeFace.label(parent, "工坊",
			TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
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
	grid.name = "LineGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	parent.add_child(grid)
	# 一张厂卡都没有（有生产局、还没建厂）：整块只剩标题——注脚出「未建 + 去向钮」，
	# 点钮去组织页「制造」槽或建造页；有厂卡即隐藏，卡片布局与原来一致
	var note := Notes.attach(parent, panel, Notes.FACTORY)
	Notes.sync(note, api, Notes.FACTORY, stalled.is_empty() and running.is_empty())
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
		card.outline_override = Color(StickTokens.DANGER, 0.6)   # 停摆的卡红边
	grid.add_child(card)
	var box := VBoxContainer.new()
	box.name = "LineBox"
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	LineRows.build(panel, box, org)
	var foot := HBoxContainer.new()
	foot.name = "Foot"
	foot.add_theme_constant_override("separation", 8)
	box.add_child(foot)
	var bid := String(org.get("building_id", ""))
	if bid.is_empty():
		var need := String(Model.DB.get_org(String(org.get("template", ""))).get("bldg", ""))
		# 未驻建筑的整句说明：占掉按钮左侧的余位，放不下就换行；按钮靠右
		TypeFace.note(foot, "未驻建筑：缺%s——工序停摆，建造页建一座落成后自动进驻" % String(
				Model.DB.get_building(need).get("name_zh", need)), StickTokens.DANGER, "Note")
		TypeFace.button(foot, "去建造", func() -> void: panel.set_tab("build"))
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
		TypeFace.button(foot, "内部结构 / 软装 →", func() -> void: panel.focus_building(btype, idx),
				StickKit.ButtonKind.NORMAL).tooltip_text = "到建造页的这一座：剖视图 / 软装设备 / 加层"
