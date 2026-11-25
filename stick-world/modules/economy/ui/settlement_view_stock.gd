extends RefCounted
## 聚落面板·运输页：收货政策 / 分类容量 / 货物瓦片 / 产地场地堆 / 厂内半成品 / 运输队载具与磨损。
##
## 拉动制物流（裁决34）：产出先堆产地，仓库收货政策开着才回运；仓库逐座可限定收货类型，
## 某类容量＝收该类的仓库座数 × 单座容量（各类独立，满一类不堵别的）。
## 载具磨损是物理 sink：手推车每 240 搬运人时折损一辆（木器坊持续有单）。
## 数值走活绑定（宿主 bind），瓦片与容量条逐拍回填。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const Bar := preload("res://modules/economy/ui/settlement_bar.gd")

const CATS := [["basic", "基础原料"], ["mat", "材料"], ["prod", "制品"]]
const SIDE_W := 430.0
## 手推车折损周期（搬运人时/辆），与 SimLogistics.advance_haul 同值
const CART_WEAR := 240.0


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	parent.add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	body.add_child(left)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(SIDE_W, 0)
	right.add_theme_constant_override("separation", 8)
	body.add_child(right)
	_intake(panel, left)
	_capacity(panel, left)
	_tiles(panel, left)
	_buffers(panel, right)
	_wip(panel, right)
	_transport(panel, right)


## 收货政策：三类基础原料独立开关（默认全关）。
static func _intake(panel, left: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(left)
	StickKit.label(card, "仓库收货政策", StickKit.LabelKind.SECTION)
	StickKit.label(card, "三类基础原料各自独立；开＝搬运工把产地堆拉回仓库，关＝继续堆产地", StickKit.LabelKind.HINT)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	for gid in ["log", "iron_ore", "crops"]:
		var id := String(gid)
		var btn := StickKit.auto_button(row, "", func() -> void:
			api.set_intake(id, not bool(api.get_intake().get(id, false)))
			panel.request_refresh(), StickKit.ButtonKind.NORMAL, 26.0)
		btn.name = "Intake_" + id
		btn.tooltip_text = "这条线的场地堆要不要回运"
		panel.bind(func() -> void:
			var opened: bool = bool(api.get_intake().get(id, false))
			btn.text = "%s：收货" % DB.goods_name(id) if opened else "%s：不收" % DB.goods_name(id)
			btn.kind = SketchButton.Kind.ACCENT if opened else SketchButton.Kind.DARK)


## 分类容量：某类容量＝收该类的仓库座数 × 600（各类独立）。
static func _capacity(panel, left: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(left)
	StickKit.label(card, "分类容量", StickKit.LabelKind.SECTION)
	for cat_v in CATS:
		var cat := String(cat_v[0])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)
		StickKit.label(row, String(cat_v[1]), StickKit.LabelKind.HINT).custom_minimum_size = Vector2(64, 0)
		var bar := Bar.new(0.0, StickTokens.INFO)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bar)
		var text := Chip.new("", StickTokens.TEXT)
		text.custom_minimum_size.x = 96.0
		row.add_child(text)
		panel.bind(func() -> void:
			var total := float(api.get_category_total(cat))
			var cap := maxf(1.0, float(api.get_category_cap(cat)))
			bar.ratio = total / cap
			bar.color = StickTokens.DANGER if total >= cap - 0.5 else (StickTokens.WARN if total >= cap * 0.9 else StickTokens.INFO)
			text.text = "%d / %d" % [int(total), int(cap)])


## 货物瓦片：名 / 存量 / 净流量（每时）。
static func _tiles(panel, left: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(left)
	StickKit.label(card, "库存", StickKit.LabelKind.SECTION)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 2)
	card.add_child(grid)
	for def_v in DB.all_goods():
		var def: Dictionary = def_v
		var gid := String(def.get("id", ""))
		if String(def.get("category", "")) == "wip":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.tooltip_text = String(def.get("desc", ""))
		grid.add_child(row)
		StickKit.label(row, String(def.get("name_zh", gid)), StickKit.LabelKind.BODY).custom_minimum_size = Vector2(62, 0)
		var amount := StickKit.label(row, "", StickKit.LabelKind.BODY)
		amount.custom_minimum_size = Vector2(58, 0)
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var rate := StickKit.label(row, "", StickKit.LabelKind.HINT)
		rate.custom_minimum_size = Vector2(66, 0)
		panel.bind(func() -> void:
			var flow := float(api.get_rates().get(gid, 0.0))
			amount.text = "%d" % int(float(api.get_stocks().get(gid, 0.0)))
			rate.text = "%+.1f/时" % flow
			rate.modulate = StickTokens.SUCCESS if flow > 0.01 else (StickTokens.WARN if flow < -0.01 else StickTokens.TEXT_FAINT))


## 产地场地堆：等搬运的量（矿洞受堆容）。
static func _buffers(panel, right: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(right)
	var head := StickKit.row(card, 8)
	StickKit.label(head, "产地场地堆", StickKit.LabelKind.SECTION)
	var total := Chip.new("", StickTokens.TEXT)
	head.add_child(total)
	StickKit.label(card, "树林/耕地无上限；矿洞 40 + 80×卫星仓 + 20×支护 + 10×排水，堆满停采", StickKit.LabelKind.HINT)
	var lines := {}
	for key in api.get_buffers():
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		card.add_child(line)
		var name := String(key).split("|")[0] + " · " + DB.goods_name(String(String(key).split("|")[1]))
		StickKit.label(line, name, StickKit.LabelKind.BODY).custom_minimum_size = Vector2(150, 0)
		var amount := Chip.new("", StickTokens.TEXT)
		line.add_child(amount)
		var state := Chip.new("", StickTokens.TEXT)
		line.add_child(state)
		lines[String(key)] = {"amount": amount, "state": state}
	panel.bind(func() -> void:
		var sum := 0.0
		for key in lines:
			var amount := float(api.get_buffers().get(key, 0.0))
			sum += amount
			var parts: PackedStringArray = String(key).split("|")
			(lines[key]["amount"] as Control).text = "%d" % int(amount)
			var gid := parts[1]
			var hauled: bool = bool(api.get_intake().get(gid, true))
			(lines[key]["state"] as Control).text = "回运中" if hauled else "收货关·堆着"
			(lines[key]["state"] as Control).tone = StickTokens.SUCCESS if hauled else StickTokens.WARN
		total.text = "共 %d" % int(sum))


## 厂内半成品：不可出厂，堆到 20 本道满料停机。
static func _wip(panel, right: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(right)
	StickKit.label(card, "厂内半成品", StickKit.LabelKind.SECTION)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)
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
					var line := HBoxContainer.new()
					line.add_theme_constant_override("separation", 8)
					box.add_child(line)
					var who := StickKit.label(line, "%s · %s" % [String(org.get("name", "")), DB.goods_name(String(item))],
							StickKit.LabelKind.BODY)
					who.custom_minimum_size = Vector2(190, 0)
					var chip := Chip.new("", StickTokens.ACCENT)
					line.add_child(chip)
					rows[key] = chip
				var chip2: Control = rows[key]
				chip2.text = "%.1f / 20" % amount
				chip2.tone = StickTokens.DANGER if amount >= 18.0 else StickTokens.ACCENT)


## 运输队：载具（库中手推车）与磨损、装卸规则、运输计划。
static func _transport(panel, right: VBoxContainer) -> void:
	var api: Node = panel.api
	var card := _card(right)
	StickKit.label(card, "运输队", StickKit.LabelKind.SECTION)
	var team: Dictionary = api.state.first_org_of_template("transport_team")
	if team.is_empty():
		StickKit.label(card, "尚未筹建运输队——组织页「运输」槽放人后筹建", StickKit.LabelKind.HINT)
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	card.add_child(row)
	StickKit.label(row, "手推车磨损", StickKit.LabelKind.HINT).custom_minimum_size = Vector2(84, 0)
	var wear := Bar.new(0.0, StickTokens.WARN)
	wear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(wear)
	var stock := Chip.new("", StickTokens.TEXT)
	stock.custom_minimum_size.x = 92.0
	row.add_child(stock)
	panel.bind(func() -> void:
		var w := float(api.state.wear.get("cart", 0.0))
		wear.ratio = w / CART_WEAR
		stock.text = "库中 %d 辆" % int(float(api.get_stocks().get("handcart", 0.0)))
		stock.tone = StickTokens.SUCCESS if float(api.get_stocks().get("handcart", 0.0)) > 0.0 else StickTokens.WARN)
	wear.get_parent().tooltip_text = "每 %d 搬运人时折损一辆——车是用坏的，木器坊持续有单" % int(CART_WEAR)
	var settings: Dictionary = team.get("settings", {})
	var org_id := String(team.get("id", ""))
	var keys := ["载具", "装卸规则", "运输计划"]
	var tips := {
		"载具": "手推车 1.8/人时、人力 1.2/人时——一队一车按队占编，库中需有车",
		"装卸规则": "均匀分运＝各场地按堆量比例；大宗优先＝先清最大堆",
		"运输计划": "被偏重线运力翻倍——调度在岗才生效",
	}
	for key in keys:
		var k := String(key)
		var choices: Array = Side.SETTING_CHOICES.get(k, [])
		if choices.is_empty():
			continue
		var btn := StickKit.auto_button(card, "", func() -> void:
			var idx := choices.find(String(settings.get(k, "")))
			api.set_setting(org_id, k, String(choices[(idx + 1) % choices.size()]) if idx >= 0 else String(choices[0]))
			panel.request_refresh(), StickKit.ButtonKind.NORMAL, 24.0)
		btn.tooltip_text = String(tips[k])
		panel.bind(func() -> void: btn.text = "%s：%s" % [k, String(settings.get(k, ""))])


static func _card(parent: VBoxContainer) -> VBoxContainer:
	var card := SketchPanel.new()
	card.tone = SketchPanel.Tone.LIGHT
	card.compact = true
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	return box


const Side := preload("res://modules/economy/ui/settlement_org_side.gd")
