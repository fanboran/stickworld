class_name OverviewReportPanel
extends StickScreen
## 总览报表（O · world/panel_empire）—— 玩家政权的最高层级一页纸。
##
## 聚合只读：WorldState 账面（城市/政权/解锁）、战争账本（WorldDayPulseBridge.war）、
## 聚落经济（economy_api 组：人口/常备军/铜币/建筑/组织/科研/人望）、技能台账规模。
## 不预设「帝国」称呼——头衔随实际职位、指挥链与统辖规模成长，报表只陈述事实。

var _root: Node = null


func setup(game_root: Node) -> void:
	_root = game_root
	panel_size = Vector2(860, 516)
	panel_title = "总览报表"
	bg_alpha = 0.62
	# 构建由 present_empire_screen 统一调用（与占位/成就墙同一路径，避免重复建窗）


func _build_content() -> void:
	var ws := _world_state()
	if ws == null:
		StickKit.label(_body, "世界尚未初始化。", StickKit.LabelKind.HINT, StickTokens.WARN)
		StickKit.auto_button(_footer, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)
		return
	_add_stat_grid(ws)
	_add_faction_ranking(ws)
	_add_wars()
	_add_settlement_summary()
	StickKit.auto_button(_footer, "刷新", _rebuild, StickKit.ButtonKind.NORMAL, 26.0)
	StickKit.auto_button(_footer, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)


func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	_build_content()


func _world_state() -> Node:
	if _root != null:
		return _root.get_node_or_null("/root/WorldState")
	return null


func _economy() -> Node:
	if _root != null and _root.is_inside_tree():
		return _root.get_tree().get_first_node_in_group("economy_api")
	return null


func _wars() -> Dictionary:
	if _root == null:
		return {}
	var bridge: Node = _root.get_node_or_null("WorldDayPulseBridge")
	if bridge == null or bridge.get("war") == null:
		return {}
	var war = bridge.get("war")
	return war.wars if war != null else {}


func _add_stat_grid(ws: Node) -> void:
	var cities: Dictionary = ws.cities
	var factions: Dictionary = ws.factions
	var owned := 0
	for sid in cities:
		var c: Variant = cities[sid]
		if c != null and "owner_state_id" in c and str(c.owner_state_id) == "player":
			owned += 1
	var econ := _economy()
	var soldiers := 0
	var population := 0
	var coin := 0
	var buildings := 0
	var orgs := 0
	var research := 0.0
	var research_target := 120.0
	var renown := 0
	if econ != null and econ.has_method("is_initialized") and econ.is_initialized():
		population = int(econ.get_population())
		for p_v in econ.get_people():
			if p_v is Dictionary and bool((p_v as Dictionary).get("soldier", false)):
				soldiers += 1
		coin = int(econ.get_stocks().get("coin", 0.0))
		buildings = econ.get_buildings().size()
		orgs = econ.get_order().size()
		if econ.get("state") != null:
			research = float(econ.state.research_prog)
			research_target = float(econ.state.research_target())
			renown = int(econ.state.renown)
	var ratio := 0.0 if cities.is_empty() else 100.0 * float(owned) / float(cities.size())
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for pair in [
		["城市", "%d / %d（%.1f%%）" % [owned, cities.size(), ratio]],
		["政权", "%d 个" % factions.size()],
		["进行中战争", "%d 场" % _wars().size()],
		["已解锁", "%d 项" % ws.unlocks.size()],
		["聚落人口", "%d 人" % population],
		["常备军", "%d 人" % soldiers],
		["铜币", "%d" % coin],
		["建筑 / 组织", "%d / %d" % [buildings, orgs]],
	]:
		_stat_card(grid, String(pair[0]), String(pair[1]))
	StickKit.label(_body, "科研进度 %d%% · 人望 %d · 游戏时间 第 %d 天 %.0f 时" % [
			int(100.0 * clampf(research / research_target, 0.0, 1.0)), renown,
			int(float(ws.game_time) / 24.0), fmod(float(ws.game_time), 24.0)],
			StickKit.LabelKind.HINT)


func _stat_card(parent: Control, title: String, value: String) -> void:
	var card := StickKit.panel(parent)
	card.custom_minimum_size = Vector2(196, 58)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)
	StickKit.label(box, title, StickKit.LabelKind.HINT)
	# 关键数值走 HUD 档（17）而不是 SECTION（14）：报表的第一眼是数字，
	# 数值比小标题还小会读成脚注。
	var value_l := StickKit.label(box, value, StickKit.LabelKind.BODY, StickTokens.ACCENT)
	value_l.add_theme_font_size_override("font_size", StickTokens.FONT_HUD)


## 政权排行（按名下城市数）：玩家行用琥珀高亮；城数右对齐成列，
## 不跟政权名跑（名字长短不一时数字会忽左忽右）
func _add_faction_ranking(ws: Node) -> void:
	StickKit.label(_body, "势力排行", StickKit.LabelKind.SECTION)
	var counts: Dictionary = {}
	for sid in ws.cities:
		var c: Variant = ws.cities[sid]
		if c == null or not ("owner_state_id" in c):
			continue
		var owner := str(c.owner_state_id)
		counts[owner] = int(counts.get(owner, 0)) + 1
	var ids := counts.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return int(counts[a]) > int(counts[b]))
	for i in mini(ids.size(), 6):
		var fid: String = ids[i]
		var faction: Variant = ws.factions.get(fid)
		var name := "玩家政权" if fid == "player" else (
				str(faction.name) if faction != null and "name" in faction else fid)
		var row := StickKit.row(_body, 10)
		var color := StickTokens.ACCENT if fid == "player" else StickTokens.TEXT
		var name_l := StickKit.label(row, "%d. %s" % [i + 1, name], StickKit.LabelKind.BODY, color)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var count_l := StickKit.label(row, "%d 城" % int(counts[fid]), StickKit.LabelKind.HINT, color)
		count_l.custom_minimum_size = Vector2(72, 0)
		count_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _add_wars() -> void:
	StickKit.label(_body, "战事", StickKit.LabelKind.SECTION)
	var wars := _wars()
	if wars.is_empty():
		StickKit.label(_body, "此刻无战事——世界在酝酿下一次兼并。", StickKit.LabelKind.HINT)
		return
	var ws := _world_state()
	var keys := wars.keys()
	keys.sort()
	for i in mini(keys.size(), 5):
		var w: Dictionary = wars[keys[i]]
		var attacker := _faction_name(ws, str(w.get("attacker", "")))
		var defender := _faction_name(ws, str(w.get("defender", "")))
		var city = ws.cities.get(str(w.get("target_city", "")))
		var city_name := str(city.settlement_id) if city != null and "settlement_id" in city else str(w.get("target_city", ""))
		var progress := float(w.get("progress", 0.0))
		StickKit.label(_body, "%s → %s · 目标 %s · 推进 %+.0f" % [
				attacker, defender, city_name, progress], StickKit.LabelKind.BODY)


func _faction_name(ws: Node, fid: String) -> String:
	if fid == "player":
		return "你"
	var f: Variant = ws.factions.get(fid)
	if f != null and "name" in f:
		return str(f.name)
	return fid


func _add_settlement_summary() -> void:
	var econ := _economy()
	if econ == null or not econ.has_method("is_initialized") or not econ.is_initialized():
		return
	StickKit.label(_body, "聚落", StickKit.LabelKind.SECTION)
	var people: Array = econ.get_people()
	var idle := 0
	var assigned := 0
	for p_v in people:
		if not (p_v is Dictionary):
			continue
		var p: Dictionary = p_v
		if bool(p.get("soldier", false)):
			continue
		if String(p.get("org_id", "")).is_empty():
			idle += 1
		else:
			assigned += 1
	StickKit.label(_body, "在岗 %d 人 · 闲置 %d 人 · 床位 %d · 科研院进度 %d%%" % [
			assigned, idle, int(econ.get_housing_cap()),
			int(100.0 * clampf(float(econ.state.research_prog) / float(econ.state.research_target()), 0.0, 1.0))],
			StickKit.LabelKind.BODY)

## 覆盖 StickScreen：帝国面板为瞬态（每次打开新建），关闭即销毁，不残留隐藏实例
func close() -> void:
	super.close()
	queue_free()
