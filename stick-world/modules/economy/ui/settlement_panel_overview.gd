extends RefCounted
## 聚落管理·总览页：人口/床位/待业、各线在编、施工队列、呈报流；dev 样板入口。

const DB := preload("res://modules/economy/scripts/economy_db.gd")

const LINE_TEMPLATES := [
	["lumber_team", "伐木队"], ["mining_team", "采矿队"], ["farming_team", "农垦队"],
	["transport_team", "运输队"], ["warehouse_office", "库务所"],
	["sawmill_shop", "锯木坊"], ["smithy_shop", "锻造坊"], ["alchemy_shop", "药剂坊"],
	["woodcraft_shop", "木器坊"], ["smelter_shop", "冶炼坊"], ["charcoal_team", "烧炭队"],
	["construction_crew", "工程队"], ["standing_army", "常备军"],
	["research_academy", "科研院"], ["intel_bureau", "情报局"], ["hr_bureau", "人事局"],
]


func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var pop := int(api.get_population())
	var idle := 0
	for p in api.get_people():
		if String(p.get("org_id", "")).is_empty() and not bool(p.get("soldier", false)):
			idle += 1
	var houses := 0
	var buildings: Dictionary = api.get_buildings()
	for inst in buildings.get("house", []):
		houses += 1
	var top := StickKit.row(parent, 10)
	StickKit.label(top, "人口 %d（待业 %d）" % [pop, idle], StickKit.LabelKind.SECTION)
	StickKit.label(top, "床位 %d" % int(api.get_housing_cap()), StickKit.LabelKind.BODY)
	StickKit.label(top, "民居 %d 座" % houses, StickKit.LabelKind.BODY)
	StickKit.label(top, "组织 %d 个" % api.get_order().size(), StickKit.LabelKind.BODY)
	StickKit.label(top, "铜币 %d" % int(api.get_stocks().get("coin", 0.0)), StickKit.LabelKind.BODY)
	StickKit.label(top, "人望 %d" % int(api.state.renown), StickKit.LabelKind.BODY)
	StickKit.label(top, "时 %.1f" % api.get_hours(), StickKit.LabelKind.HINT)
	var mob := StickKit.auto_button(top, "复员" if bool(api.state.mobilized) else "动员",
			func() -> void: api.set_mobilized(not bool(api.state.mobilized)),
			StickKit.ButtonKind.ACCENT if bool(api.state.mobilized) else StickKit.ButtonKind.NORMAL, 26.0)
	mob.tooltip_text = "动员兵役：全体产率减半；常备兵役不减产"

	StickKit.separator(parent)
	StickKit.label(parent, "各线在编", StickKit.LabelKind.SECTION)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 2)
	parent.add_child(grid)
	for pair in LINE_TEMPLATES:
		var total := 0
		for org in api.state.orgs_of_template(String(pair[0])):
			total += api.state.members_of(org)
		StickKit.label(grid, String(pair[1]), StickKit.LabelKind.BODY)
		StickKit.label(grid, "%d" % total, StickKit.LabelKind.BODY)

	# 技能台账（科技＝个人技能；组织呈报口径）：活人身上的技能计数 +
	# 科研院新技能进度。缺哪门手艺一眼可见，去哪里补人（训练/科研/征服）由玩家定。
	StickKit.separator(parent)
	var skill_row := StickKit.row(parent, 12)
	StickKit.label(skill_row, "技能台账", StickKit.LabelKind.SECTION)
	var counts := {"木工": 0, "锻造": 0, "冶炼": 0, "制药": 0, "识字": 0}
	for p in api.get_people():
		for art in (p.get("skills", []) as Array):
			var key := String(art)
			if counts.has(key):
				counts[key] = int(counts[key]) + 1
	for art in counts:
		StickKit.label(skill_row, "%s %d" % [art, int(counts[art])], StickKit.LabelKind.BODY)
	# 科研进度：120 实验员·时为一项新技能（SimResearch.PROGRESS_PER_SKILL）
	var rp := float(api.state.research_prog)
	if rp > 0.01:
		StickKit.label(skill_row, "科研 %.0f%%" % (100.0 * minf(1.0, rp / 120.0)),
				StickKit.LabelKind.HINT)

	# 追随者：门口候选（雇佣/人望二机制；自然吸引走床位移民不在此列）
	var cand: Dictionary = api.state.hire_candidate
	if not cand.is_empty():
		StickKit.separator(parent)
		var crow := StickKit.row(parent, 8)
		var tag := "慕名来投" if bool(cand.get("renown", false)) else "待雇佣"
		var skills: Array = cand.get("skills", [])
		StickKit.label(crow, "%s：%s｜会%s｜%s" % [
			tag, String(cand.get("name", "游荡者")),
			"/".join(skills) if not skills.is_empty() else "无手艺",
			"免费" if int(cand.get("cost", 0)) == 0 else "铜币 %d" % int(cand.get("cost", 0))],
			StickKit.LabelKind.BODY)
		StickKit.auto_button(crow, "收留" if int(cand.get("cost", 0)) == 0 else "雇佣",
				func() -> void: api.followers.hire(), StickKit.ButtonKind.ACCENT, 24.0)
		StickKit.auto_button(crow, "婉拒",
				func() -> void: api.followers.dismiss(), StickKit.ButtonKind.NORMAL, 24.0)

	var queue: Array = api.get_build_orders()
	if not queue.is_empty():
		StickKit.separator(parent)
		StickKit.label(parent, "施工队列", StickKit.LabelKind.SECTION)
		for o_v in queue:
			var o: Dictionary = o_v
			var def: Dictionary = DB.get_building(String(o.get("type", "")))
			var vol := maxf(1.0, float(o.get("vol", 1.0)))
			StickKit.label(parent, "%s  %d%%" % [String(def.get("name_zh", o.get("type", ""))),
					int(100.0 * float(o.get("done", 0.0)) / vol)], StickKit.LabelKind.BODY)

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
		# 呈报流是正片可读流水，走 BODY 而不是 HINT（12px 在 1120 宽窗口里
		# 像细密脚注）；级别只在左侧符号上着色，正文保持白字。
		var line := StickKit.row(parent, 6)
		var mark_l := StickKit.label(line, mark, StickKit.LabelKind.BODY, color)
		mark_l.custom_minimum_size = Vector2(14, 0)
		var text_l := StickKit.label(line, String(feed_row.get("text", "")), StickKit.LabelKind.BODY)
		text_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# dev 样板入口只在调试构建出现（原型转正门槛：开发工装不进发行包界面）
	if OS.is_debug_build():
		StickKit.separator(parent)
		var dev := StickKit.row(parent, 8)
		StickKit.auto_button(dev, "载入完全体样板（dev）", func() -> void:
			StickKit.confirm(panel, "载入完全体样板", "将替换当前聚落为 57 人满编样板，确定？",
					func() -> void: api.load_demo())
		, StickKit.ButtonKind.NORMAL, 26.0)
