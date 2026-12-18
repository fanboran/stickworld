extends RefCounted
## 聚落面板·运输页：收货政策 / 分类容量 / 货物瓦片 / 产地场地堆 / 厂内半成品 / 运输队载具与磨损。
##
## 拉动制物流（裁决34）：产出先堆产地，仓库收货政策开着才回运；仓库逐座可限定收货类型，
## 某类容量＝收该类的仓库座数 × 单座容量（各类独立，满一类不堵别的）。
## 载具磨损是物理 sink：手推车每 240 行车小时折损一辆（木器坊持续有单）。
## 数值走活绑定（宿主 bind），瓦片与容量条逐拍回填。
## 行高：这一页全是「一项一行」的读数清单（分类容量 / 库存 / 场地堆 / 半成品），一律取清单行
## 下限 ROW_H（36），与组织页槽位行同口径；行内成员垂直居中——芯片 24 高、读条 12 高、
## 字在行内居中，行与行不再另加间距。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const Bar := preload("res://modules/economy/ui/settlement_bar.gd")
const Side := preload("res://modules/economy/ui/settlement_org_side.gd")
const Notes := preload("res://modules/economy/ui/settlement_empty_notes.gd")

const CATS := [["basic", "基础原料"], ["mat", "材料"], ["prod", "制品"]]
## 右栏宽：载具行「手推车磨损」（正文字号 70）+ 读条 + 「库中 2 辆」，与三条运输设置钮
## （最长「装卸规则：大宗优先」154）都要单行放下；再宽就挤左栏库存表。
const SIDE_W := 440.0
## 手推车折损周期（行车小时/辆），与 SimLogistics.advance_haul 同值
const CART_WEAR := SimLogistics.CART_LIFE


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var body := HBoxContainer.new()
	body.name = "HaulBody"
	body.add_theme_constant_override("separation", 14)
	parent.add_child(body)
	var left := VBoxContainer.new()
	left.name = "HaulMain"
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 12)
	body.add_child(left)
	var right := VBoxContainer.new()
	right.name = "HaulSide"
	right.custom_minimum_size = Vector2(SIDE_W, 0)
	right.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	right.add_theme_constant_override("separation", 12)
	body.add_child(right)
	_intake(panel, left)
	_capacity(panel, left)
	_tiles(panel, left)
	_buffers(panel, right)
	_wip(panel, right)
	_transport(panel, right)


## 卡片盒（卡 + 内衬竖排盒）：盒内是「题 → 说明 → 行」的顺序，盒内间距 8。
static func _card(parent: VBoxContainer, node_name: String) -> VBoxContainer:
	var card := SketchPanel.new()
	card.name = node_name
	card.tone = SketchPanel.Tone.LIGHT
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	return box


## 一叠清单行（行自带上下留白，行间不再加间距）。
static func _lines(parent: Control, node_name: String = "") -> VBoxContainer:
	var box := VBoxContainer.new()
	if not node_name.is_empty():
		box.name = node_name
	parent.add_child(box)
	return box


## 收货政策：三类基础原料独立开关（默认全关）。
static func _intake(panel, left: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(left, "IntakeCard")
	TypeFace.label(card, "仓库收货政策", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	TypeFace.note(card, "三类基础原料各自独立；开＝搬运工把产地堆拉回仓库，关＝继续堆产地", Color.TRANSPARENT, "Note")
	var row := TypeFace.row(card, "Intakes")
	for gid in ["log", "iron_ore", "crops"]:
		var id := String(gid)
		TypeFace.goods_icon(row, id)
		var btn := TypeFace.button(row, "", func() -> void:
			api.set_intake(id, not bool(api.get_intake().get(id, false)))
			panel.request_refresh())
		btn.name = "Intake_" + id
		TypeFace.mid(btn)
		btn.tooltip_text = "这条线的场地堆要不要回运"
		panel.bind(func() -> void:
			var opened: bool = bool(api.get_intake().get(id, false))
			btn.text = "%s：收货" % DB.goods_name(id) if opened else "%s：不收" % DB.goods_name(id)
			btn.kind = SketchButton.Kind.ACCENT if opened else SketchButton.Kind.DARK)


## 分类容量：某类容量＝收该类的仓库座数 × 600（各类独立）。
static func _capacity(panel, left: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(left, "CapacityCard")
	TypeFace.label(card, "分类容量", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var lines := _lines(card, "Cats")
	for cat_v in CATS:
		var cat := String(cat_v[0])
		var row := TypeFace.row(lines, "Cat_" + cat)
		TypeFace.cell(TypeFace.label(row, String(cat_v[1]), TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"), 56.0)
		var bar := Bar.new(0.0, StickTokens.TEXT_DIM)
		bar.name = "Bar"
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(TypeFace.mid(bar))
		var value := Chip.new("", StickTokens.TEXT)
		value.name = "Value"
		value.min_w = 96.0   # 读数列定宽：「115 / 1200」与「0 / 1200」右缘对齐，数值变长不跳列
		row.add_child(TypeFace.mid(value))
		panel.bind(func() -> void:
			var total := float(api.get_category_total(cat))
			var cap := maxf(1.0, float(api.get_category_cap(cat)))
			bar.ratio = total / cap
			bar.color = StickTokens.DANGER if total >= cap * 0.9 else StickTokens.TEXT_DIM   # 将满＝堵
			value.text = "%d / %d" % [int(total), int(cap)])


## 货物瓦片：名 / 存量 / 净流量（每时）。
static func _tiles(panel, left: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(left, "StockCard")
	TypeFace.label(card, "库存", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var grid := GridContainer.new()
	grid.name = "Goods"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 0)
	card.add_child(grid)
	for def_v in DB.all_goods():
		var def: Dictionary = def_v
		var gid := String(def.get("id", ""))
		if String(def.get("category", "")) == "wip":
			continue
		var row := TypeFace.row(grid, "Good_" + gid)
		row.tooltip_text = String(def.get("desc", ""))
		TypeFace.goods_icon(row, gid)
		TypeFace.cell(TypeFace.label(row, String(def.get("name_zh", gid)), TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"), 62.0)
		var amount := TypeFace.cell(TypeFace.label(row, "", TypeFace.Kind.BODY, Color.TRANSPARENT, "Value"), 58.0)
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var rate := TypeFace.cell(TypeFace.label(row, "", TypeFace.Kind.AUX, Color.TRANSPARENT, "Rate"), 66.0)
		panel.bind(func() -> void:
			var flow := float(api.get_rates().get(gid, 0.0))
			amount.text = "%d" % int(float(api.get_stocks().get(gid, 0.0)))
			rate.text = "%+.1f/时" % flow
			rate.modulate = StickTokens.TEXT_DIM if absf(flow) > 0.01 else StickTokens.TEXT_FAINT)


## 产地场地堆：等搬运的量（矿洞受堆容）。堆全空时块内第一行出「空 + 去向钮」（整句进悬停），
## 有堆了立刻收起——有内容的块与原来一致，不占位。
static func _buffers(panel, right: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(right, "BufferCard")
	var head := StickKit.row(card, 8)
	head.name = "Head"
	TypeFace.label(head, "产地场地堆", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var total := Chip.new("", StickTokens.TEXT)
	total.name = "Total"
	head.add_child(total)
	var note := Notes.attach(card, panel, Notes.BUFFERS)
	TypeFace.note(card, "树林/耕地无上限；矿洞 40 + 80×卫星仓 + 20×支护 + 10×排水，堆满停采", Color.TRANSPARENT, "Note")
	var lines := _lines(card, "Lines")
	var rows := {}
	for key in api.get_buffers():
		var line := TypeFace.row(lines, "Buf_" + String(key).replace("|", "_"))
		var parts := String(key).split("|")
		TypeFace.goods_icon(line, parts[1])
		TypeFace.cell(TypeFace.label(line, "%s · %s" % [parts[0], DB.goods_name(parts[1])], TypeFace.Kind.BODY,
				Color.TRANSPARENT, "Name"), 104.0)
		var amount := Chip.new("", StickTokens.TEXT)
		amount.name = "Value"
		line.add_child(TypeFace.mid(amount))
		var state := Chip.new("", StickTokens.TEXT)
		state.name = "State"
		line.add_child(TypeFace.mid(state))
		rows[String(key)] = {"amount": amount, "state": state}
	panel.bind(func() -> void:
		var sum := 0.0
		var loads := {}
		var collecting := {}
		var waiting := {}
		for job in api.get_haul_jobs().values():
			if job.phase == "pickup":
				collecting[job.source] = true
			else:
				loads[job.source] = float(loads.get(job.source, 0)) + float(job.amount)
				if float(job.remaining) <= 0.000001:
					waiting[job.source] = true
		for key in rows:
			var amount := float(api.get_buffers().get(key, 0.0))
			sum += amount
			(rows[key]["amount"] as Control).text = "%d" % int(amount)
			var enabled := bool(api.get_intake().get(String(key).get_slice("|", 1), true))
			var state: Control = rows[key]["state"]
			state.tone = StickTokens.TEXT_DIM
			if loads.has(key):
				state.text = ("待卸 %.1f" if waiting.has(key) else "在途 %.1f") % loads[key]
				state.tone = StickTokens.DANGER if waiting.has(key) else StickTokens.SUCCESS
			elif collecting.has(key):
				state.text = "取货中"
			elif enabled:
				state.text = "待运" if amount > 0 else "空"
			else:
				state.text = "收货关"
				if amount > float(api.state.knobs.get("buffer", 40.0)):
					state.tone = StickTokens.DANGER
		total.text = "共 %d" % int(sum)
		Notes.sync(note, api, Notes.BUFFERS, sum <= 0.001 and loads.is_empty() and collecting.is_empty()))


## 厂内半成品：不可出厂，堆到 20 本道满料停机。没工序在转时块里只有栏头——
## 出一行「无工序在转 + 去向钮」，别让玩家以为坏了。
static func _wip(panel, right: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(right, "WipCard")
	TypeFace.label(card, "厂内半成品", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var note := Notes.attach(card, panel, Notes.WIP)
	var box := _lines(card, "Lines")
	var rows := {}
	panel.bind(func() -> void:
		for oid in api.get_wip():
			var org: Dictionary = api.get_org(String(oid))
			for item in api.get_wip()[oid]:
				var amount := float(api.get_wip()[oid][item])
				if amount <= 0.001:
					continue
				var key := "%s|%s" % [oid, item]
				if not rows.has(key):
					var line := TypeFace.row(box, "Wip_%s_%s" % [String(oid), String(item)])
					TypeFace.cell(TypeFace.label(line, "%s · %s" % [String(org.get("name", "")), DB.goods_name(String(item))],
							TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"), 132.0)
					var chip := Chip.new("", StickTokens.TEXT)
					chip.name = "Value"
					line.add_child(TypeFace.mid(chip))
					rows[key] = chip
				var chip2: Control = rows[key]
				chip2.text = "%.1f / 20" % amount
				chip2.tone = StickTokens.DANGER if amount >= 18.0 else StickTokens.TEXT
		Notes.sync(note, api, Notes.WIP, rows.is_empty()))


## 运输队：载具（库中手推车）与磨损、装卸规则、运输计划。
## 没成编制时整个块只有一行注脚：状态词 + 「去运输」钮（点钮去组织页「运输」槽筹建，O6b 的直达做法）；
## 三条设置钮看着灰（中性按钮），悬停里连「现在缺什么 / 等什么」一起说——灰不是坏了。
static func _transport(panel, right: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(right, "TeamCard")
	TypeFace.label(card, "运输队", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var team: Dictionary = api.state.first_org_of_template("transport_team")
	if team.is_empty():
		var note := Notes.attach(card, panel, Notes.TEAM)
		Notes.sync(note, api, Notes.TEAM, true)
		return
	var row := TypeFace.row(card, "Wear")
	TypeFace.cell(TypeFace.label(row, "手推车磨损", TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"), 84.0)
	var wear := Bar.new(0.0, StickTokens.DANGER)
	wear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(TypeFace.mid(wear))
	var stock := Chip.new("", StickTokens.TEXT)
	stock.name = "Value"
	stock.min_w = 92.0
	row.add_child(TypeFace.mid(stock))
	panel.bind(func() -> void:
		var w := float(api.state.wear.get("cart", 0.0))
		wear.ratio = w / CART_WEAR
		var count := int(api.get_stocks().get("handcart", 0))
		var busy := 0
		for job in api.get_haul_jobs().values():
			if job.cart:
				busy += 1
		stock.text = "空闲 %d/%d" % [maxi(0, count - busy), count]
		stock.tone = StickTokens.TEXT if count > busy else StickTokens.TEXT_DIM)
	wear.get_parent().tooltip_text = "累计行车 %d 小时折损一辆" % int(CART_WEAR)
	var settings: Dictionary = team.get("settings", {})
	var org_id := String(team.get("id", ""))
	var keys := ["载具", "装卸规则", "运输计划"]
	var tips := {
		"载具": "徒手每趟 10，手推车 50。无空车时徒手分运",
		"装卸规则": "均匀分运＝按堆量与运距轮转；大宗优先＝先清最大堆",
		"运输计划": "均运时偏重线调度权重翻倍——调度在岗才生效",
	}
	for key in keys:
		var k := String(key)
		var choices: Array = Side.SETTING_CHOICES.get(k, [])
		if choices.is_empty():
			continue
		var btn := TypeFace.button(card, "", func() -> void:
			var idx := choices.find(String(settings.get(k, "")))
			api.set_setting(org_id, k, String(choices[(idx + 1) % choices.size()]) if idx >= 0 else String(choices[0]))
			panel.request_refresh())
		btn.name = "Set_" + k
		# 现值：设置缺键取 sim 默认档（画面不出「装卸规则：」这种空值）；悬停随库存 / 在编逐拍补
		# 「现在缺什么、等什么」——这三枚是中性按钮，看着灰，但不是坏了
		panel.bind(func() -> void:
			btn.text = "%s：%s" % [k, Model.setting_of(team, k, choices)]
			btn.tooltip_text = _setting_tip(api, k, String(tips[k])))


## 设置钮的悬停全文：这档改什么 + 眼下生效要什么（缺车 / 缺调度就明说，别让灰按钮读成故障）。
static func _setting_tip(api, key: String, base: String) -> String:
	match key:
		"载具":
			var carts := int(float(api.get_stocks().get("handcart", 0.0)))
			return base + ("\n库中还没有手推车（木器坊出品）——换到这档也还是人力搬" if carts <= 0
					else "\n库中 %d 辆——按趟分配，大单优先用车" % carts)
		"运输计划":
			var team: Dictionary = api.state.first_org_of_template("transport_team")
			var slots: Dictionary = team.get("slots", {})
			var staffed := not ((slots.get("调度", {}) as Dictionary).get("persons", []) as Array).is_empty()
			return base + ("\n调度岗无人在编——现在换偏重也不生效" if not staffed else "\n调度在岗——均运时偏重线调度权重翻倍")
		"装卸规则":
			return base + "\n随时可换，没有前提：改的只是搬运先后次序"
	return base
