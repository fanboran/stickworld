extends RefCounted
## 聚落面板·情报页：一站式总览——文书链与快照新鲜度 / 人口各线 / 快照库存 / 技能台账 / 呈报流。
##
## 总览不亲自产信息（01 §5.3）：各组织面板的数据由它们自己的信息位收集，全段常显；
## 情报链只决定总览快照的更新效率——文书要真的有人拿回市政厅（汇总在编才有更新，
## 采编每人把周期缩短；无人＝停更标陈旧）。库存/流量段读快照（settlement_sim._refresh_snapshot），
## 人口/在编/技能段读各信息位的现值。
## 版面：左栏自上而下是题行与读数格（快照 / 人口与各线 / 快照库存 / 技能 / 追随者 / 施工队列），
## 右栏整栏是呈报流——消息流与读数并排，二十条消息与全部读数一屏放下，不出滚动条。
## 行高：题行与读数格取清单行下限 ROW_H，字与芯片在行内居中；呈报流是消息流——一条消息一行，
## 按正文字号行高 16 + 上下各 4 = 24（二十条消息按清单行排要 720 高）。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const Notes := preload("res://modules/economy/ui/settlement_empty_notes.gd")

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
## 呈报流一条消息的行高：正文字号行高 16 + 上下各 4
const MSG_H := 24.0
## 呈报流栏宽：一行放得下常见的短消息（「村民 ∧ 冶炼坊 | 出铁 | 罐」约 190）并给长消息留两行的余量；
## 左栏因此约 1000 宽——各线在编九对一行、快照库存五项一行。
const FEED_W := 480.0


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var body := HBoxContainer.new()
	body.name = "IntelBody"
	body.add_theme_constant_override("separation", 16)
	parent.add_child(body)
	var left := VBoxContainer.new()
	left.name = "IntelMain"
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 12)
	body.add_child(left)
	var right := VBoxContainer.new()
	right.name = "IntelFeed"
	right.custom_minimum_size.x = FEED_W
	right.add_theme_constant_override("separation", 8)
	body.add_child(right)
	_chain(panel, left)
	_population(panel, left)
	_snapshot(panel, left)
	_skills(panel, left)
	_candidate(panel, left)
	_queue(panel, left)
	_feed(panel, right)


## 题行：一张卡片的题 + 右侧的芯片 / 说明，行高 ROW_H，成员垂直居中、间距 10。
static func _head(parent: Control, node_name: String, title: String) -> HBoxContainer:
	var row := TypeFace.row(parent, node_name)
	row.add_theme_constant_override("separation", 10)
	TypeFace.mid(TypeFace.label(row, title, TypeFace.Kind.CARD, Color.TRANSPARENT, "Title"))
	return row


## 文书链：汇总在编才有更新；采编每人缩短周期；无人＝停更。快照龄超出周期即标陈旧。
static func _chain(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var row := _head(parent, "Chain", "总览快照")
	var state := Chip.new("", StickTokens.TEXT)
	state.name = "State"
	row.add_child(TypeFace.mid(state))
	var age := Chip.new("", StickTokens.TEXT)
	age.name = "Age"
	row.add_child(TypeFace.mid(age))
	var hint := TypeFace.mid(TypeFace.label(row, "", TypeFace.Kind.AUX, Color.TRANSPARENT, "Hint")) as Label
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
			age.tone = StickTokens.DANGER if stale else StickTokens.TEXT)   # 停更陈旧＝停摆


## 人口与各线：题行放人口 / 待业 / 床位 / 铜币四枚读数，下面是各线在编数（六列读数格）。
static func _population(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var top := _head(parent, "Population", "人口与各线")
	var pop := Chip.new("", StickTokens.TEXT)
	var idle := Chip.new("", StickTokens.TEXT)
	var beds := Chip.new("", StickTokens.TEXT)
	var coin := Chip.new("", StickTokens.TEXT)
	for c in [pop, idle, beds, coin]:
		top.add_child(TypeFace.mid(c))
	panel.bind(func() -> void:
		pop.text = "人口 %d" % api.get_population()
		idle.text = "待业 %d" % api.state.idle_people().size()
		beds.text = "床位 %d / 民居 %d 座" % [api.get_housing_cap(), api.state.count_buildings("house")]
		coin.text = "铜币 %d · 人望 %d" % [int(float(api.get_stocks().get("coin", 0.0))), int(api.state.renown)])
	# 每行九对（名 + 数）：左栏约 1000 宽放得下九对，十六对排两行；行高 36——六列排六行要 216 高
	# 十六线全无组织时整片都是「-」：注脚出「各线无组织 + 去向钮」，别让 - 读成没数据
	var staffed := 0
	for pair_v in LINE_TEMPLATES:
		for org in api.state.orgs_of_template(String((pair_v as Array)[0])):
			staffed += api.state.members_of(org)
	var note := Notes.attach(parent, panel, Notes.LINES)
	Notes.sync(note, api, Notes.LINES, staffed == 0)
	var grid := GridContainer.new()
	grid.name = "Lines"
	grid.columns = 18
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 0)
	parent.add_child(grid)
	for pair in LINE_TEMPLATES:
		var template := String(pair[0])
		TypeFace.cell(TypeFace.label(grid, String(pair[1]), TypeFace.Kind.BODY, Color.TRANSPARENT,
				"Line_%s_Name" % template), 48.0)
		var n := TypeFace.cell(TypeFace.label(grid, "", TypeFace.Kind.BODY, Color.TRANSPARENT,
				"Line_%s_Value" % template), 24.0)
		panel.bind(func() -> void:
			var total := 0
			for org in api.state.orgs_of_template(template):
				total += api.state.members_of(org)
			n.text = "%d" % total if total > 0 else "-"
			n.modulate = StickTokens.TEXT if total > 0 else StickTokens.TEXT_FAINT)


## 快照里的库存与净流量（随文书周期刷新，不随现实即时变）。
static func _snapshot(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.separator(parent)
	TypeFace.label(parent, "库存与净流量（快照）", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var grid := GridContainer.new()
	grid.name = "Snapshot"
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 0)
	parent.add_child(grid)
	for gid in SNAPSHOT_KEYS:
		var row := TypeFace.row(grid, "Snap_" + gid)
		row.add_theme_constant_override("separation", 6)
		TypeFace.cell(TypeFace.label(row, DB.goods_name(gid), TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"), 56.0)
		var amount := TypeFace.cell(TypeFace.label(row, "", TypeFace.Kind.BODY, Color.TRANSPARENT, "Value"), 46.0)
		amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		TypeFace.cell(TypeFace.label(row, "", TypeFace.Kind.AUX, Color.TRANSPARENT, "Rate"), 62.0)
		panel.bind(func() -> void:
			var snap: Dictionary = api.get_snapshot()
			var flow := float((snap.get("rates", {}) as Dictionary).get(gid, 0.0))
			amount.text = "%d" % int(float((snap.get("stocks", {}) as Dictionary).get(gid, 0.0)))
			row.get_node("Rate").text = "%+.1f/时" % flow
			row.get_node("Rate").modulate = StickTokens.TEXT_DIM if absf(flow) > 0.01 else StickTokens.TEXT_FAINT)


## 技能台账：活人身上的技能计数 + 科研院新技能进度。缺哪门手艺一眼可见。
static func _skills(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.separator(parent)
	var row := _head(parent, "Skills", "技能台账")
	for art in ["木工", "锻造", "冶炼", "制药", "识字"]:
		var chip := Chip.new("", StickTokens.TEXT)
		row.add_child(TypeFace.mid(chip))
		var a := String(art)
		panel.bind(func() -> void:
			var n := 0
			for p in api.get_people():
				if (p.get("skills", []) as Array).has(a):
					n += 1
			chip.text = "%s %d" % [a, n]
			chip.tone = StickTokens.TEXT if n > 0 else StickTokens.DANGER)   # 没人会的手艺＝缺
	var research := Chip.new("", StickTokens.TEXT_DIM, "科研院：识字实验员按智累积进度，满 120 实验员·时教出一门聚落尚缺的制造技能")
	row.add_child(TypeFace.mid(research))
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
	var row := TypeFace.row(parent, "Candidate")
	row.add_theme_constant_override("separation", 8)
	var tag := "慕名来投" if bool(cand.get("renown", false)) else "待雇佣"
	var skills: Array = cand.get("skills", [])
	var free := int(cand.get("cost", 0)) == 0
	TypeFace.mid(TypeFace.label(row, "%s：%s｜会%s｜%s" % [tag, String(cand.get("name", "游荡者")),
			"/".join(skills) if not skills.is_empty() else "无手艺", "免费" if free else "铜币 %d" % int(cand.get("cost", 0))],
			TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"))
	TypeFace.mid(TypeFace.button(row, "收留" if free else "雇佣", func() -> void: api.followers.hire()))   # 本页唯一主行动点
	TypeFace.mid(TypeFace.button(row, "婉拒", func() -> void: api.followers.dismiss(), StickKit.ButtonKind.NORMAL))


static func _queue(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var orders: Array = api.get_build_orders()
	if orders.is_empty():
		return
	StickKit.separator(parent)
	TypeFace.label(parent, "施工队列", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var lines := VBoxContainer.new()
	lines.name = "Orders"
	parent.add_child(lines)
	for o_v in orders:
		var o: Dictionary = o_v
		var def: Dictionary = DB.get_building(String(o.get("type", "")))
		var line := TypeFace.row(lines, "Order_%s" % String(o.get("id", orders.find(o))))
		TypeFace.cell(TypeFace.label(line, String(def.get("name_zh", o.get("type", ""))), TypeFace.Kind.BODY,
				Color.TRANSPARENT, "Name"), 80.0)
		var pct := Chip.new("", StickTokens.TEXT)
		pct.name = "Value"
		line.add_child(TypeFace.mid(pct))
		panel.bind(func() -> void:
			pct.text = "%d%%" % int(100.0 * float(o.get("done", 0.0)) / maxf(1.0, float(o.get("vol", 1.0)))))


## 呈报流（最近 20 条）：右栏整栏。级别只在左侧符号上着色，正文保持白字。一条消息一行（行高 MSG_H），
## 长消息在栏内换行。
static func _feed(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.separator(parent)
	TypeFace.label(parent, "呈报流（最近 20 条）", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var feed: Array = api.state.feed
	var start := maxi(0, feed.size() - 20)
	var lines := VBoxContainer.new()
	lines.name = "Feed"
	parent.add_child(lines)
	for i in range(start, feed.size()):
		var feed_row: Dictionary = feed[i]
		var level := String(feed_row.get("level", ""))
		var mark: String = String({"good": "✓", "warn": "!", "bad": "✗"}.get(level, "·"))
		# 级别只落在行首符号：好消息绿、坏消息红、提醒中性（琥珀留给选中态与关键数）
		var color: Color = StickTokens.SUCCESS if level == "good" else (
			StickTokens.DANGER if level == "bad" else StickTokens.TEXT_DIM)
		var line := TypeFace.row(lines, "Msg_%d" % i, MSG_H)
		line.add_theme_constant_override("separation", 6)
		TypeFace.mid(TypeFace.label(line, mark, TypeFace.Kind.BODY, color, "Mark")).custom_minimum_size.x = 14.0
		TypeFace.mid(TypeFace.label(line, "%.0f时" % float(feed_row.get("t", 0.0)), TypeFace.Kind.AUX, Color.TRANSPARENT,
				"At")).custom_minimum_size.x = 48.0
		var text_l := TypeFace.mid(TypeFace.label(line, String(feed_row.get("text", "")), TypeFace.Kind.BODY,
				Color.TRANSPARENT, "Text")) as Label
		text_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
