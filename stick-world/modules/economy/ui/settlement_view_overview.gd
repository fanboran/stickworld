extends RefCounted
## 聚落面板·情报页：一站式总览——文书链与快照新鲜度 / 人口各线 / 快照库存 / 技能台账 / 呈报流。
##
## 总览不亲自产信息（01 §5.3）：各组织面板的数据由它们自己的信息位收集，全段常显；
## 情报链只决定总览快照的更新效率——文书要真的有人拿回市政厅（汇总在编才有更新，
## 采编每人把周期缩短；无人＝停更标陈旧）。库存/流量段读快照（settlement_sim._refresh_snapshot），
## 人口/在编/技能段读各信息位的现值。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")

const LINE_TEMPLATES := [
	["lumber_team", "伐木队"], ["mining_team", "采矿队"], ["farming_team", "农垦队"],
	["transport_team", "运输队"], ["warehouse_office", "库务所"],
	["sawmill_shop", "锯木坊"], ["smithy_shop", "锻造坊"], ["alchemy_shop", "药剂坊"],
	["woodcraft_shop", "木器坊"], ["smelter_shop", "冶炼坊"], ["charcoal_team", "烧炭队"],
	["construction_crew", "工程队"], ["standing_army", "常备军"],
	["research_academy", "科研院"], ["intel_bureau", "情报局"], ["hr_bureau", "人事局"],
]
const SNAPSHOT_KEYS: Array[String] = ["log", "iron_ore", "crops", "thatch", "timber", "charcoal", "plank",
	"beam", "shingle", "iron_ingot", "iron_sword", "potion", "handcart", "coin"]


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	_chain(panel, parent)
	var top := StickKit.row(parent, 10)
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", 10)
	top.add_child(facts)
	StickKit.label(top, "人口与各线", StickKit.LabelKind.SECTION)
	var pop := Chip.new("", StickTokens.TEXT)
	var idle := Chip.new("", StickTokens.TEXT)
	var beds := Chip.new("", StickTokens.TEXT)
	var coin := Chip.new("", StickTokens.TEXT)
	for c in [pop, idle, beds, coin]:
		facts.add_child(c)
	panel.bind(func() -> void:
		pop.text = "人口 %d" % api.get_population()
		idle.text = "待业 %d" % api.state.idle_people().size()
		idle.tone = StickTokens.WARN if api.state.idle_people().size() > 0 else StickTokens.TEXT
		beds.text = "床位 %d / 民居 %d 座" % [api.get_housing_cap(), api.state.count_buildings("house")]
		coin.text = "铜币 %d · 人望 %d" % [int(float(api.get_stocks().get("coin", 0.0))), int(api.state.renown)])
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	parent.add_child(grid)
	for pair in LINE_TEMPLATES:
		StickKit.label(grid, String(pair[1]), StickKit.LabelKind.HINT)
		var n := StickKit.label(grid, "", StickKit.LabelKind.BODY)
		var template := String(pair[0])
		panel.bind(func() -> void:
			var total := 0
			for org in api.state.orgs_of_template(template):
				total += api.state.members_of(org)
			n.text = "%d" % total if total > 0 else "-"
			n.modulate = StickTokens.TEXT if total > 0 else StickTokens.TEXT_FAINT)
	_snapshot(panel, parent)
	_skills(panel, parent)
	_candidate(panel, parent)
	_queue(panel, parent)
	_feed(panel, parent)


## 文书链：汇总在编才有更新；采编每人缩短周期；无人＝停更。快照龄超出周期即标陈旧。
static func _chain(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	StickKit.label(row, "总览快照", StickKit.LabelKind.SECTION)
	var state := Chip.new("", StickTokens.TEXT)
	row.add_child(state)
	var age := Chip.new("", StickTokens.TEXT)
	row.add_child(age)
	var hint := StickKit.label(row, "", StickKit.LabelKind.HINT)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.bind(func() -> void:
		var interval: float = Sim.intel_interval(api.state)
		var snapshot: Dictionary = api.get_snapshot()
		var taken := float(snapshot.get("at", -1.0))
		var hours: float = api.get_hours()
		var since: float = hours - taken if taken >= 0.0 else INF
		if interval == INF:
			state.text = "文书链未通"
			state.tone = StickTokens.DANGER
			hint.text = "情报局「汇总」岗无人在编——没人把各处文书运回市政厅，总览停更"
		else:
			var editors := (api.state.first_org_of_template("intel_bureau").get("slots", {}).get("采编", {})
					.get("persons", []) as Array).size() if not api.state.first_org_of_template("intel_bureau").is_empty() else 0
			state.text = "每 %d 时一报" % int(interval)
			state.tone = StickTokens.SUCCESS
			hint.text = "文书要真的有人拿回市政厅：采编 %d 人（每人缩短 3 时，下限 1 时）" % editors
		if since == INF:
			age.text = "尚无快照"
			age.tone = StickTokens.TEXT_DIM
		else:
			var stale: bool = interval == INF or since > interval + 0.5
			age.text = "快照龄 %.1f 时%s" % [since, " · 陈旧" if stale else ""]
			age.tone = StickTokens.WARN if stale else StickTokens.TEXT)


## 快照里的库存与净流量（随文书周期刷新，不随现实即时变）。
static func _snapshot(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.separator(parent)
	StickKit.label(parent, "库存与净流量（快照）", StickKit.LabelKind.SECTION)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	parent.add_child(grid)
	for gid in SNAPSHOT_KEYS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		grid.add_child(row)
		StickKit.label(row, DB.goods_name(gid), StickKit.LabelKind.BODY).custom_minimum_size = Vector2(48, 0)
		var amount := StickKit.label(row, "", StickKit.LabelKind.BODY)
		amount.custom_minimum_size = Vector2(46, 0)
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var rate := StickKit.label(row, "", StickKit.LabelKind.HINT)
		rate.custom_minimum_size = Vector2(62, 0)
		panel.bind(func() -> void:
			var snap: Dictionary = api.get_snapshot()
			var flow := float((snap.get("rates", {}) as Dictionary).get(gid, 0.0))
			amount.text = "%d" % int(float((snap.get("stocks", {}) as Dictionary).get(gid, 0.0)))
			rate.text = "%+.1f/时" % flow
			rate.modulate = StickTokens.SUCCESS if flow > 0.01 else (StickTokens.WARN if flow < -0.01 else StickTokens.TEXT_FAINT))


## 技能台账：活人身上的技能计数 + 科研院新技能进度。缺哪门手艺一眼可见。
static func _skills(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.separator(parent)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	StickKit.label(row, "技能台账", StickKit.LabelKind.SECTION)
	for art in ["木工", "锻造", "冶炼", "制药", "识字"]:
		var chip := Chip.new("", StickTokens.SUCCESS)
		row.add_child(chip)
		var a := String(art)
		panel.bind(func() -> void:
			var n := 0
			for p in api.get_people():
				if (p.get("skills", []) as Array).has(a):
					n += 1
			chip.text = "%s %d" % [a, n]
			chip.tone = StickTokens.SUCCESS if n > 0 else StickTokens.DANGER)
	var research := Chip.new("", StickTokens.INFO, "科研院：识字实验员按智累积进度，满 120 实验员·时教出一门聚落尚缺的制造技能")
	row.add_child(research)
	panel.bind(func() -> void:
		var rp := float(api.state.research_prog)
		research.text = "科研 %.0f%%" % (100.0 * minf(1.0, rp / api.state.research_target()))
		research.visible = rp > 0.01 or not api.state.first_org_of_template("research_academy").is_empty())


## 追随者：门口候选（雇佣/人望二机制；自然吸引走床位移民不在此列）。
static func _candidate(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var cand: Dictionary = api.state.hire_candidate
	if cand.is_empty():
		return
	StickKit.separator(parent)
	var row := StickKit.row(parent, 8)
	var tag := "慕名来投" if bool(cand.get("renown", false)) else "待雇佣"
	var skills: Array = cand.get("skills", [])
	var free := int(cand.get("cost", 0)) == 0
	StickKit.label(row, "%s：%s｜会%s｜%s" % [tag, String(cand.get("name", "游荡者")),
			"/".join(skills) if not skills.is_empty() else "无手艺", "免费" if free else "铜币 %d" % int(cand.get("cost", 0))],
			StickKit.LabelKind.BODY)
	StickKit.auto_button(row, "收留" if free else "雇佣", func() -> void: api.followers.hire(),
			StickKit.ButtonKind.ACCENT, 24.0)
	StickKit.auto_button(row, "婉拒", func() -> void: api.followers.dismiss(), StickKit.ButtonKind.NORMAL, 24.0)


static func _queue(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var orders: Array = api.get_build_orders()
	if orders.is_empty():
		return
	StickKit.separator(parent)
	StickKit.label(parent, "施工队列", StickKit.LabelKind.SECTION)
	for o_v in orders:
		var o: Dictionary = o_v
		var def: Dictionary = DB.get_building(String(o.get("type", "")))
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		parent.add_child(line)
		StickKit.label(line, String(def.get("name_zh", o.get("type", ""))), StickKit.LabelKind.BODY).custom_minimum_size = Vector2(72, 0)
		var pct := Chip.new("", StickTokens.ACCENT)
		line.add_child(pct)
		panel.bind(func() -> void:
			pct.text = "%d%%" % int(100.0 * float(o.get("done", 0.0)) / maxf(1.0, float(o.get("vol", 1.0)))))


## 呈报流（最近 20 条）：级别只在左侧符号上着色，正文保持白字。
static func _feed(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.separator(parent)
	StickKit.label(parent, "呈报流（最近 20 条）", StickKit.LabelKind.SECTION)
	var feed: Array = api.state.feed
	var start := maxi(0, feed.size() - 20)
	for i in range(start, feed.size()):
		var feed_row: Dictionary = feed[i]
		var level := String(feed_row.get("level", ""))
		var mark: String = String({"good": "✓", "warn": "!", "bad": "✗"}.get(level, "·"))
		var color: Color = StickTokens.SUCCESS if level == "good" else (
				StickTokens.WARN if level == "warn" else (
				StickTokens.DANGER if level == "bad" else StickTokens.TEXT_DIM))
		var line := StickKit.row(parent, 6)
		var mark_l := StickKit.label(line, mark, StickKit.LabelKind.BODY, color)
		mark_l.custom_minimum_size = Vector2(14, 0)
		var at := StickKit.label(line, "%.0f时" % float(feed_row.get("t", 0.0)), StickKit.LabelKind.HINT)
		at.custom_minimum_size = Vector2(48, 0)
		var text_l := StickKit.label(line, String(feed_row.get("text", "")), StickKit.LabelKind.BODY)
		text_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
