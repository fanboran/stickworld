extends RefCounted
## 聚落面板·页签门控（模拟台裁决43）、页签角标与面板共享的只读视图查询。
##
## 信息有主人，不是 UI 免费送的：除组织页外，各页要对应槽位在编才解锁——
## 生产←根组织「生产」槽 / 建造←任一「建造」槽（建造线归生产辖，工程队入驻即算）/
## 运输←根组织「运输」槽 / 情报←根组织「情报」槽。
## 「在编」与任命＝放机构同一效果（裁决49）：槽有人，或入驻机构的子树里有在编——
## 空机构不算在岗。本文件只读 economy api 状态、零副作用；UI 禁用态与单测共用
## 这一份规则（校验双轨会漂移）。
##
## gate 写法："root:槽名"（根组织某槽）/ "any:槽名"（全树任一同名槽）/ ""（常开）。
## 页签角标（各页的要紧数，一眼看出哪页有事）：生产「停N」/ 建造「建N·缺料/缺工」/
## 运输「堵N」/ 情报「新N」，悬停页签见逐条原因。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const Production := preload("res://modules/economy/scripts/sim/sim_production.gd")

const ROOT_ORG_ID := "o001"
## 仓库分类（与运输页分类容量条同序）
const CATEGORIES: Array[String] = ["basic", "mat", "prod"]
## 矿洞场地堆离满几件算「将满」
const MINE_NEAR_FULL := 5.0
## 分类容量过了这个比例算「将满」
const CAP_HOT := 0.9
## 设计岗 = 工程队·大匠（掌墨师即设计师，裁决52）：在编才解锁内部结构预览
const DESIGNER_TEMPLATE := "construction_crew"
const DESIGNER_SLOT := "大匠"

## 页签表（顺序即页签序；icon = 图标管线母题名，缺母题不得硬造）
const TABS: Array = [
	{"id": "org", "label": "组织", "icon": &"旗帜", "gate": "", "hint": "组织树与槽位板：点空槽＝自动任命"},
	{"id": "prod", "label": "生产", "icon": &"齿轮", "gate": "root:生产", "hint": "生产局统筹的三条线：采集 / 工序链"},
	{"id": "build", "label": "建造", "icon": &"房屋", "gate": "any:建造", "hint": "工程队的工地：城市街带 / 加层 / 内部结构"},
	{"id": "haul", "label": "运输", "icon": &"货运板车", "gate": "root:运输", "hint": "运输队的库房：收货政策 / 容量 / 场地堆"},
	{"id": "intel", "label": "情报", "icon": &"望远镜", "gate": "root:情报", "hint": "情报局的文书：一站式总览快照"},
]


static func tab_def(tab_id: String) -> Dictionary:
	for tab in TABS:
		if String(tab["id"]) == tab_id:
			return tab
	return {}


static func tab_index(tab_id: String) -> int:
	for i in TABS.size():
		if String(TABS[i]["id"]) == tab_id:
			return i
	return 0


# ───────────────────────── 在编判定 ─────────────────────────

static func _persons(org_data: Dictionary, slot_name: String) -> Array:
	return ((org_data.get("slots", {}) as Dictionary).get(slot_name, {}) as Dictionary).get("persons", [])


## 机构子树内是否有在编（沿机构嵌套边全搜索，带访问集防环）。
static func subtree_staffed(api, org_id: String) -> bool:
	var seen := {}
	var queue: Array = [org_id]
	while not queue.is_empty():
		var current := String(queue.pop_back())
		if seen.has(current):
			continue
		seen[current] = true
		var o: Dictionary = api.get_org(current)
		if o.is_empty():
			continue
		for fn in (o.get("slots", {}) as Dictionary):
			var slot: Dictionary = o.slots[fn]
			if not (slot.get("persons", []) as Array).is_empty():
				return true
			var inst := String(slot.get("institution", ""))
			if not inst.is_empty() and not seen.has(inst):
				queue.append(inst)
	return false


## 机构子树的在编总数（本机构 + 沿入驻边下辖的各级机构）：卡头「在编 N」与槽行
## 「下辖在编 N」的口径——机构自己 0 人、下辖有人时，履职的是整棵子树。
static func subtree_members(api, org_id: String) -> int:
	var seen := {}
	var queue: Array = [org_id]
	var total := 0
	while not queue.is_empty():
		var current := String(queue.pop_back())
		if seen.has(current):
			continue
		seen[current] = true
		var o: Dictionary = api.get_org(current)
		if o.is_empty():
			continue
		total += api.state.members_of(o)
		for fn in (o.get("slots", {}) as Dictionary):
			var inst := String(o.slots[fn].get("institution", ""))
			if not inst.is_empty() and not seen.has(inst):
				queue.append(inst)
	return total


## 槽是否履职：有人在编，或入驻机构子树有在编（机构入驻即算在岗）。
static func slot_staffed(api, org_data: Dictionary, slot_name: String) -> bool:
	var slot: Dictionary = (org_data.get("slots", {}) as Dictionary).get(slot_name, {})
	if slot.is_empty():
		return false
	if not (slot.get("persons", []) as Array).is_empty():
		return true
	var inst := String(slot.get("institution", ""))
	return not inst.is_empty() and subtree_staffed(api, inst)


## 槽内在编一览文案：「村民×2」/「机构：工程队·在编 8 人」；空 = 空串。
static func slot_who(api, org_data: Dictionary, slot_name: String) -> String:
	var slot: Dictionary = (org_data.get("slots", {}) as Dictionary).get(slot_name, {})
	if slot.is_empty():
		return ""
	var inst := String(slot.get("institution", ""))
	if not inst.is_empty():
		var child: Dictionary = api.get_org(inst)
		if child.is_empty():
			return "机构：已解散"
		return "机构：%s·在编 %d 人" % [String(child.get("name", inst)), api.state.members_of(child)]
	var names := {}
	for pid in _persons(org_data, slot_name):
		var name := String(api.get_person(String(pid)).get("name", "?"))
		names[name] = int(names.get(name, 0)) + 1
	var parts: Array = []
	for name in names:
		parts.append("%s×%d" % [name, names[name]] if int(names[name]) > 1 else String(name))
	return "、".join(parts)


# ───────────────────────── 门控 ─────────────────────────

## 单条门控的判定结果 {staffed, where, who, has_slot, inst}。
## where = 缺的那个槽（「聚落『运输』槽」）；全树无此槽时 has_slot=false；
## inst = 该槽入驻机构名（空 = 槽内没有机构），空编锁因用。
static func gate_summary(api, gate: String) -> Dictionary:
	if gate.is_empty():
		return {"staffed": true, "where": "", "who": "", "has_slot": true, "inst": ""}
	var parts := gate.split(":")
	var fn := parts[1] if parts.size() > 1 else ""
	if parts[0] == "root":
		var root: Dictionary = api.get_org(ROOT_ORG_ID)
		var has_slot: bool = not root.is_empty() and (root.get("slots", {}) as Dictionary).has(fn)
		return {
			"staffed": has_slot and slot_staffed(api, root, fn),
			"where": "%s「%s」槽" % [String(root.get("name", "聚落")), fn],
			"who": slot_who(api, root, fn) if has_slot else "",
			"has_slot": has_slot,
			"inst": _slot_inst_name(api, root, fn) if has_slot else "",
		}
	var where := ""
	var who := ""
	var inst_name := ""
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if o.is_empty() or not (o.get("slots", {}) as Dictionary).has(fn):
			continue
		if where.is_empty():
			where = "%s「%s」槽" % [String(o.get("name", "")), fn]
			who = slot_who(api, o, fn)
			inst_name = _slot_inst_name(api, o, fn)
		if slot_staffed(api, o, fn):
			return {"staffed": true, "where": where, "who": slot_who(api, o, fn), "has_slot": true,
				"inst": _slot_inst_name(api, o, fn)}
	return {"staffed": false, "where": where, "who": who, "has_slot": not where.is_empty(), "inst": inst_name}


## 槽的入驻机构名（空 = 没有入驻机构）：空编锁因写「<机构名>空编」。
static func _slot_inst_name(api, org_data: Dictionary, slot_name: String) -> String:
	var slot: Dictionary = (org_data.get("slots", {}) as Dictionary).get(slot_name, {})
	var inst := String(slot.get("institution", ""))
	if inst.is_empty():
		return ""
	var child: Dictionary = api.get_org(inst)
	return String(child.get("name", inst)) if not child.is_empty() else inst


## 锁页去处：第一个带该槽的组织 → {org, slot}；全树无此槽退根组织「生产」槽
## （筹建生产局＝补上这些槽的路）。gate 为空（组织页常开）返回空。
static func slot_dest(api, gate: String) -> Dictionary:
	if gate.is_empty():
		return {}
	var parts := String(gate).split(":")
	var slot_name := parts[1] if parts.size() > 1 else ""
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if (o.get("slots", {}) as Dictionary).has(slot_name):
			return {"org": String(oid_v), "slot": slot_name}
	return {"org": ROOT_ORG_ID, "slot": "生产"}


## 页签状态 {id, unlocked, reason, why, who, where, dest}。
## reason = 锁页状态词（空 = 已解锁）；why = 原整句（只进悬停）；dest = 锁页去处 {org, slot}。
static func tab_state(api, tab_id: String) -> Dictionary:
	var tab := tab_def(tab_id)
	var gate := String(tab.get("gate", ""))
	var g := gate_summary(api, gate)
	var slot_name := ""
	var gate_parts := gate.split(":")
	if gate_parts.size() > 1:
		slot_name = gate_parts[1]
	var reason := ""
	var why := ""
	if not bool(g["staffed"]):
		if not bool(g["has_slot"]):
			reason = "无「%s」槽" % slot_name
			why = "尚无「%s」槽——%s" % [slot_name, String(tab.get("hint", ""))]
		elif not String(g.get("inst", "")).is_empty():
			reason = "%s空编" % String(g["inst"])
			why = "%s的入驻机构空编，不算在岗" % String(g["where"])
		else:
			reason = "「%s」槽无人在编" % slot_name
			why = "%s无人在编" % String(g["where"])
	return {"id": tab_id, "unlocked": bool(g["staffed"]), "reason": reason, "why": why,
		"who": String(g["who"]), "where": String(g["where"]), "dest": slot_dest(api, gate)}


static func all_tab_states(api) -> Array:
	var out: Array = []
	for tab in TABS:
		out.append(tab_state(api, String(tab["id"])))
	return out


# ───────────────────────── 页签角标 ─────────────────────────

## 页签角标与悬停注解：{badges: [按 TABS 序的文案], notes: [按 TABS 序的原因行数组]}。
## 生产「停N」＝在办却停摆的厂数；建造「建N」＝在办施工单数（队首卡住时缀「·缺料/·缺工」）；
## 运输「堵N」＝haul_jams 条数；情报「新N」＝上次看情报页（intel_seen_t）之后的呈报条数。
static func tab_badges(api, intel_seen_t: float = -INF) -> Dictionary:
	var badges: Array = []
	var notes: Array = []
	for tab in TABS:
		badges.append("")
		notes.append(PackedStringArray())
	var stalls := stalled_lines(api)
	if not stalls.is_empty():
		badges[tab_index("prod")] = "停%d" % stalls.size()
		notes[tab_index("prod")] = stalls
	var build := build_stuck(api)
	badges[tab_index("build")] = String(build.get("badge", ""))
	notes[tab_index("build")] = build.get("notes", PackedStringArray())
	var jams := haul_jams(api)
	if not jams.is_empty():
		badges[tab_index("haul")] = "堵%d" % jams.size()
		notes[tab_index("haul")] = jams
	var fresh := intel_unread(api, intel_seen_t)
	if fresh > 0:
		badges[tab_index("intel")] = "新%d" % fresh
		notes[tab_index("intel")] = PackedStringArray(["上次看情报页之后新增 %d 条呈报" % fresh])
	return {"badges": badges, "notes": notes}


## 停摆的厂（有工序、有人在编、却报停摆原因）：「锻造坊：缺原料」逐厂一行。
static func stalled_lines(api) -> PackedStringArray:
	var out := PackedStringArray()
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if (o.get("steps", []) as Array).is_empty() or api.state.members_of(o) == 0:
			continue
		var why := String(api.get_stall_info(String(oid_v)))
		if not why.is_empty():
			out.append("%s：%s" % [String(o.get("name", "")), why])
	return out


## 在办施工与卡点：{badge: "建N·缺料", notes: [逐单一行]}。只推进队首，卡点看队首
## 第一道前置已齐的环节（与 settlement_city_model.phase_state 同判：料 → 工种）。
static func build_stuck(api) -> Dictionary:
	var orders: Array = api.get_build_orders()
	if orders.is_empty():
		return {"badge": "", "notes": PackedStringArray()}
	var notes := PackedStringArray()
	for o_v in orders:
		var o: Dictionary = o_v
		notes.append("%s%s%s · %d%%" % [String(DB.get_building(String(o.get("type", ""))).get("name_zh", "")),
				"第%d座" % (int(o.get("idx", -1)) + 1) if int(o.get("idx", -1)) >= 0 else "新座",
				{"floor": "·加层", "interior": "·装%s" % String(o.get("item", "")), "shell": ""}.get(
					String(o.get("kind", "shell")), ""),
				int(100.0 * float(o.get("done", 0.0)) / maxf(1.0, float(o.get("vol", 1.0))))])
	var head: Dictionary = orders[0]
	var stuck := ""
	var phases: Array = head.get("phases", [])
	var crews := Orgs.collect_crews(api.state)
	for ph in phases:
		var ready := true
		for dep in (ph.get("deps", []) as Array):
			if not _phase_done(phases, String(dep)):
				ready = false
		if float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0)) or not ready:
			continue
		if not bool(ph.get("paid", false)) and not api.can_pay(ph.get("cost", {})):
			stuck = "缺料"
			notes.append("队首卡在「%s」：缺料" % String(ph.get("name", "")))
		elif (crews.get(String(ph.get("trade", "小工")), []) as Array).is_empty():
			stuck = "缺工"
			notes.append("队首卡在「%s」：没有%s在编" % [String(ph.get("name", "")), String(ph.get("trade", "小工"))])
		break
	return {"badge": "建%d" % orders.size() + ("·" + stuck if not stuck.is_empty() else ""), "notes": notes}


static func _phase_done(phases: Array, phase_id: String) -> bool:
	for ph in phases:
		if String(ph.get("id", "")) == phase_id:
			return float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0))
	return true


## 运输「堵」的原因：收货关着而场地堆过了堆线 / 矿洞场地堆将满（堆满停采）/ 某类仓容将满。
static func haul_jams(api) -> PackedStringArray:
	var out := PackedStringArray()
	var buffers: Dictionary = api.get_buffers()
	var intake: Dictionary = api.get_intake()
	var line := float(api.state.knobs.get("buffer", 40.0))
	for key in buffers:
		var parts: PackedStringArray = String(key).split("|")
		if parts.size() < 2:
			continue
		var amount := float(buffers[key])
		if String(parts[0]) == "矿洞":
			var cap := float(Production.mine_buf_cap(api.state))
			if cap - amount < MINE_NEAR_FULL:
				out.append("矿洞场地堆将满（%d / %d）——堆满停采，开收货或加卫星仓/支护" % [int(amount), int(cap)])
		elif not bool(intake.get(String(parts[1]), true)) and amount > line:
			out.append("%s收货关着，场地堆 %d 已过堆线 %d" % [DB.goods_name(String(parts[1])), int(amount), int(line)])
	for cat in CATEGORIES:
		var cap2 := float(api.get_category_cap(String(cat)))
		if cap2 > 0.0 and float(api.get_category_total(String(cat))) >= cap2 * CAP_HOT:
			out.append("%s仓将满（%d / %d）" % [String(CAT_LABEL[String(cat)]), int(float(api.get_category_total(String(cat)))),
					int(cap2)])
	return out


const CAT_LABEL := {"basic": "基础原料", "mat": "材料", "prod": "制品"}


## 情报「新」：呈报流里时刻晚于 intel_seen_t 的条数（-INF = 从未看过，全算新）。
static func intel_unread(api, seen_t: float) -> int:
	var n := 0
	for row in api.state.feed:
		if float((row as Dictionary).get("t", 0.0)) > seen_t:
			n += 1
	return n


## 设计岗在编（裁决43）：工程队·大匠有人在编才看得到建筑的内部结构预览。
static func has_designer(api) -> bool:
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if String(o.get("template", "")) == DESIGNER_TEMPLATE \
				and not _persons(o, DESIGNER_SLOT).is_empty():
			return true
	return false


## 任一工程队组织 id（空 = 尚未筹建工程队）；内部结构预览锁页的去处。
static func first_crew(api) -> String:
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if String(o.get("template", "")) == DESIGNER_TEMPLATE:
			return String(o.get("id", ""))
	return ""
