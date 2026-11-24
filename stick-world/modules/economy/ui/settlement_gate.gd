extends RefCounted
## 聚落面板·页签门控（模拟台裁决43）与面板共享的只读视图查询。
##
## 信息有主人，不是 UI 免费送的：除组织页外，各页要对应槽位在编才解锁——
## 生产←根组织「生产」槽 / 建造←任一「建造」槽（建造线归生产辖，工程队入驻即算）/
## 运输←根组织「运输」槽 / 情报←根组织「情报」槽。
## 「在编」与放人＝放机构同一效果（裁决49）：槽有人，或入驻机构的子树里有在编——
## 空机构不算在岗。本文件只读 economy api 状态、零副作用；UI 禁用态与单测共用
## 这一份规则（校验双轨会漂移）。
##
## gate 写法："root:槽名"（根组织某槽）/ "any:槽名"（全树任一同名槽）/ ""（常开）。

const ROOT_ORG_ID := "o001"
## 设计岗 = 工程队·大匠（掌墨师即设计师，裁决52）：在编才解锁内部结构预览
const DESIGNER_TEMPLATE := "construction_crew"
const DESIGNER_SLOT := "大匠"

## 页签表（顺序即页签序；icon = 图标管线母题名，缺母题不得硬造）
const TABS: Array = [
	{"id": "org", "label": "组织", "icon": &"旗帜", "gate": "", "hint": "组织树与槽位板：点空槽＝自动放人"},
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

## 单条门控的判定结果 {staffed, where, who, has_slot}。
## where = 缺的那个槽（「聚落『运输』槽」）；全树无此槽时 has_slot=false。
static func gate_summary(api, gate: String) -> Dictionary:
	if gate.is_empty():
		return {"staffed": true, "where": "", "who": "", "has_slot": true}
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
		}
	var where := ""
	var who := ""
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if o.is_empty() or not (o.get("slots", {}) as Dictionary).has(fn):
			continue
		if where.is_empty():
			where = "%s「%s」槽" % [String(o.get("name", "")), fn]
			who = slot_who(api, o, fn)
		if slot_staffed(api, o, fn):
			return {"staffed": true, "where": where, "who": slot_who(api, o, fn), "has_slot": true}
	return {"staffed": false, "where": where, "who": who, "has_slot": not where.is_empty()}


## 页签状态 {id, unlocked, reason, who}；reason = 锁页示因（空 = 已解锁）。
static func tab_state(api, tab_id: String) -> Dictionary:
	var tab := tab_def(tab_id)
	var g := gate_summary(api, String(tab.get("gate", "")))
	var reason := ""
	if not bool(g["staffed"]):
		if not bool(g["has_slot"]):
			reason = "尚无「%s」槽——%s" % [String(tab.get("gate", ":")).split(":")[1], String(tab.get("hint", ""))]
		elif String(g["who"]).begins_with("机构："):
			reason = "%s的入驻机构空编，不算在岗" % String(g["where"])
		else:
			reason = "%s无人在编" % String(g["where"])
	return {"id": tab_id, "unlocked": bool(g["staffed"]), "reason": reason,
		"who": String(g["who"]), "where": String(g["where"])}


static func all_tab_states(api) -> Array:
	var out: Array = []
	for tab in TABS:
		out.append(tab_state(api, String(tab["id"])))
	return out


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
