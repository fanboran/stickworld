class_name SimOrgs
extends RefCounted
## 聚落组织子域：人员出生/移民、组织模板实例化、槽位人员操作、工种采集、
## 筹建读条与人事/工程自动化。
##
## 数据真相源 config/economy/orgs.json；状态在 SettlementState。本类全部
## static 函数，`state` 以无类型形参传入（单测可直构 SettlementState）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimRng := preload("res://modules/economy/scripts/sim/sim_rng.gd")

## 技能（手艺与识字；采集三线/搬运/施工是基础行为，人人可为——裁决46）
const ARTS: Array[String] = ["木工", "锻造", "制药", "冶炼", "识字"]
const ART_RATE := {"木工": 0.25, "锻造": 0.25, "制药": 0.20, "冶炼": 0.20, "识字": 0.15}
const ART_RATE_IMMIGRANT := {"木工": 0.35, "锻造": 0.35, "制药": 0.25, "冶炼": 0.25, "识字": 0.20}

## 组织指令面板默认值（sim 的 ORG_PANELS 首选项；数据表不重复这些运行选项）
const DEFAULT_SETTINGS := {
	"常备军": {"兵役制度": "动员兵役"},
	"工程队": {"自动扩建": "关"},
	"运输队": {"载具": "人力搬运", "装卸规则": "均匀分运", "运输计划": "均匀"},
	"锯木坊": {"出材偏好": "优先木材"},
	"锻造坊": {"锻打原料": "铁水优先"},
	"科研院": {"选题": "实用优先"},
	"训练营": {"训练目标": "属性·cft"},
}

# ─────────────────────────── 人员 ────────────────────────────

## 出生/招募一条人员记录。fixed 可点名属性/技能（开局角色/样板）。
static func add_person_raw(state, name: String, fixed: Dictionary = {}) -> Dictionary:
	state.seq["person"] = int(state.seq.get("person", 0)) + 1
	var seq_n := int(state.seq["person"])
	var rng := _rng(state, seq_n)
	var attrs: Dictionary = fixed.get("attr", {})
	if attrs.is_empty():
		attrs = {
			"str": 2 + rng.randi_range(0, 6),
			"int": 2 + rng.randi_range(0, 6),
			"agi": 2 + rng.randi_range(0, 6),
			"cft": 2 + rng.randi_range(0, 6),
			"cmd": 2 + rng.randi_range(0, 6),
		}
	var skills: Array = fixed.get("skills", [])
	if not fixed.has("skills"):
		for art in ARTS:
			if rng.randf() < float(ART_RATE.get(art, 0.2)):
				skills.append(art)
	var p := {
		"id": "p%03d" % seq_n,
		"name": name,
		"attrs": attrs.duplicate(true),
		"skills": skills.duplicate(),
		"org_id": "",
		"slot": "",
		"idle_time": 0.0,
		"entity_id": "",
		"soldier": false,
		"weapon": "",
	}
	state.people.append(p)
	return p

## 移民入住：成年档案，属性 3~9，匠艺概率高于本地出生。
static func add_immigrant(state, name: String = "村民") -> Dictionary:
	state.seq["person"] = int(state.seq.get("person", 0)) + 1
	var seq_n := int(state.seq["person"])
	var rng := _rng(state, seq_n)
	var skills: Array = []
	for art in ARTS:
		if rng.randf() < float(ART_RATE_IMMIGRANT.get(art, 0.2)):
			skills.append(art)
	var p := {
		"id": "p%03d" % seq_n,
		"name": name,
		"attrs": {
			"str": 3 + rng.randi_range(0, 6),
			"int": 3 + rng.randi_range(0, 6),
			"agi": 3 + rng.randi_range(0, 6),
			"cft": 3 + rng.randi_range(0, 6),
			"cmd": 3 + rng.randi_range(0, 6),
		},
		"skills": skills,
		"org_id": "",
		"slot": "",
		"idle_time": 0.0,
		"entity_id": "",
		"soldier": false,
		"weapon": "",
	}
	state.people.append(p)
	return p

static func remove_person(state, person_id: String) -> void:
	for i in state.people.size():
		if String(state.people[i].get("id", "")) == person_id:
			state.people.remove_at(i)
			return

# ─────────────────────────── 组织实例化 ────────────────────────────

## 实例化一个组织模板（不负责挂到父槽；create_org_at 负责）。
static func add_org_raw(state, template_id: String, name_override: String = "", kind: String = "") -> Dictionary:
	var tpl: Dictionary = DB.get_org(template_id)
	if tpl.is_empty():
		push_error("[SimOrgs] 未知组织模板: %s" % template_id)
		return {}
	state.seq["org"] = int(state.seq.get("org", 0)) + 1
	var org_id := "o%03d" % int(state.seq["org"])
	var org := {
		"id": org_id,
		"template": template_id,
		"name": name_override if not name_override.is_empty() else String(tpl.get("name_zh", template_id)),
		"building_id": "",
		"settings": {},
		"slots": {},
		"steps": (tpl.get("steps", []) as Array).duplicate(true),
		"train_prog": 0.0,
		"train_lv": 0,
		"train_target": "",
	}
	for key in DEFAULT_SETTINGS.get(template_id, {}):
		org.settings[key] = DEFAULT_SETTINGS[template_id][key]
	# 槽位：同名下辖槽（总坊的 厂坊×3）键去重——首槽原名、后续加序号
	for def in (tpl.get("slots", []) as Array):
		var fn := String(def.get("fn", ""))
		if fn.is_empty():
			continue
		var key := fn
		var suffix := 2
		while org.slots.has(key):
			key = "%s%d" % [fn, suffix]
			suffix += 1
		org.slots[key] = {"def": (def as Dictionary).duplicate(true), "persons": [], "institution": ""}
	# 无显式 lead 岗的模板：首槽即士官长（裁决50）
	var has_lead := false
	for key in org.slots:
		if bool(org.slots[key]["def"].get("lead", false)):
			has_lead = true
			break
	if not has_lead and not org.slots.is_empty():
		var first: String = org.slots.keys()[0]
		org.slots[first]["def"]["lead"] = true
	if kind != "hall":
		org.settings["库存目标"] = "满80"
	state.orgs[org_id] = org
	state.order.append(org_id)
	_try_occupy_building(state, org)
	return org

## 自动进驻一座空置同类建筑；没有则空挂（基础运转受限，工序停摆）。
static func _try_occupy_building(state, org_data: Dictionary) -> void:
	var tpl: Dictionary = DB.get_org(String(org_data.get("template", "")))
	var bldg_type := String(tpl.get("bldg", ""))
	if bldg_type.is_empty():
		return
	var list: Array = state.buildings.get(bldg_type, [])
	for inst in list:
		if String(inst.get("org_id", "")).is_empty():
			inst["org_id"] = String(org_data.get("id", ""))
			org_data["building_id"] = String(inst.get("id", ""))
			return

# ─────────────────────────── 槽位人员 ────────────────────────────

static func slot_cap(state, org_data: Dictionary, slot_name: String) -> int:
	var def: Dictionary = (org_data.get("slots", {}).get(slot_name, {}) as Dictionary).get("def", {})
	if String(def.get("fn", "")) == "搬运":
		return 5 * maxi(1, state.count_buildings("warehouse"))
	return maxi(1, int(def.get("n", 1)))

static func slot_def(org_data: Dictionary, slot_name: String) -> Dictionary:
	return ((org_data.get("slots", {}).get(slot_name, {}) as Dictionary).get("def", {}) as Dictionary)

static func slot_persons(org_data: Dictionary, slot_name: String) -> Array:
	return ((org_data.get("slots", {}).get(slot_name, {}) as Dictionary).get("persons", []) as Array)


## 在编有人会某技能（组织级；机构入驻人员由其自身组织提供）。
static func members_have(state, org_data: Dictionary, art: String) -> bool:
	for fn in (org_data.get("slots", {}) as Dictionary):
		for pid in slot_persons(org_data, String(fn)):
			var p: Dictionary = state.person(String(pid))
			if (p.get("skills", []) as Array).has(art):
				return true
	return false


## 从待业选最合适者放入空槽：会本组织所需手艺优先，其次对应属性。
static func put_best(state, org_id: String, slot_name: String) -> bool:
	var org_data: Dictionary = state.org(org_id)
	if org_data.is_empty():
		return false
	var slot: Dictionary = org_data.get("slots", {}).get(slot_name, {})
	if slot.is_empty() or not String(slot.get("institution", "")).is_empty():
		return false
	if not (slot.get("persons", []) as Array).is_empty():
		return false
	var idles: Array = state.idle_people()
	if idles.is_empty():
		state.feed.append({"t": state.hours, "text": "无待业者可派", "level": "bad"})
		return false
	var org_arts: Array = []
	for st in (org_data.get("steps", []) as Array):
		var art := String(st.get("art", ""))
		if not art.is_empty() and not org_arts.has(art):
			org_arts.append(art)
	var def := slot_def(org_data, slot_name)
	var attr_key := "str" if not String(def.get("terrain", "")).is_empty() else "cft"
	var best: Dictionary = {}
	var best_score := -1.0
	for p in idles:
		var score := 0.0
		for art in (p.get("skills", []) as Array):
			if org_arts.has(String(art)):
				score += 2.0
		score += float((p.get("attrs", {}) as Dictionary).get(attr_key, 5)) / 10.0
		if score > best_score:
			best_score = score
			best = p
	if not best.is_empty():
		put_person(state, org_id, slot_name, String(best.get("id", "")))
		return true
	return false


static func put_person(state, org_id: String, slot_name: String, person_id: String) -> bool:
	var org_data: Dictionary = state.org(org_id)
	if org_data.is_empty():
		return false
	var slot: Dictionary = org_data.get("slots", {}).get(slot_name, {})
	if slot.is_empty():
		return false
	var persons: Array = slot.get("persons", [])
	if not String(slot.get("institution", "")).is_empty():
		slot["institution"] = ""
	# 只有同质化槽受坑位上限约束；异质化/工序槽 n:1 是设备语义，不是工位上限
	# （裁决30：一设备可多班；sim putPerson 同口径）
	var def: Dictionary = slot_def(org_data, slot_name)
	if bool(def.get("homog", false)) and persons.size() >= slot_cap(state, org_data, slot_name):
		state.feed.append({"t": state.hours, "text": "「%s」坑位已满" % slot_name, "level": "bad"})
		return false
	if persons.has(person_id):
		return true
	var p: Dictionary = state.person(person_id)
	if p.is_empty():
		return false
	if bool(p.get("soldier", false)):
		state.feed.append({"t": state.hours, "text": "在役士兵不能派往民间岗位（先复员）", "level": "bad"})
		return false
	# 一人只占一岗：先从旧岗撤出
	_unassign_from_any(state, person_id)
	persons.append(person_id)
	p["org_id"] = org_id
	p["slot"] = slot_name
	state.feed.append({"t": state.hours,
		"text": "%s 入 %s「%s」槽" % [String(p.get("name", "村民")), String(org_data.get("name", "")), slot_name],
		"level": "good"})
	return true


static func pull_persons(state, org_id: String, slot_name: String) -> void:
	var org_data: Dictionary = state.org(org_id)
	if org_data.is_empty():
		return
	var slot: Dictionary = org_data.get("slots", {}).get(slot_name, {})
	for pid in (slot.get("persons", []) as Array):
		var p: Dictionary = state.person(String(pid))
		if not p.is_empty():
			p["org_id"] = ""
			p["slot"] = ""
	slot["persons"] = []


static func _unassign_from_any(state, person_id: String) -> void:
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		for fn in (o.get("slots", {}) as Dictionary):
			var persons: Array = o.slots[fn].get("persons", [])
			if persons.has(person_id):
				persons.erase(person_id)


static func del_org(state, org_id: String) -> void:
	var o: Dictionary = state.org(org_id)
	if o.is_empty():
		return
	var bid := String(o.get("building_id", ""))
	if not bid.is_empty():
		var inst: Dictionary = state.building_by_id(bid)
		if not inst.is_empty():
			inst["org_id"] = ""
	for fn in (o.get("slots", {}) as Dictionary):
		for pid in (o.slots[fn].get("persons", []) as Array):
			var p: Dictionary = state.person(String(pid))
			if not p.is_empty():
				p["org_id"] = ""
				p["slot"] = ""
	state.orgs.erase(org_id)
	state.order.erase(org_id)
	for oid in state.order:
		for fn in (state.orgs[oid].get("slots", {}) as Dictionary):
			if String(state.orgs[oid].slots[fn].get("institution", "")) == org_id:
				state.orgs[oid].slots[fn]["institution"] = ""


# ─────────────────────────── 构筑/筹建 ────────────────────────────

## 在当前组织的某槽里构筑子组织。槽必须先有人在编（裁决47）；首位在编者
## 转任新组织 lead 岗，其余回待业。
static func create_org_at(state, container_id: String, slot_name: String, template_id: String) -> bool:
	var container: Dictionary = state.org(container_id)
	if container.is_empty():
		return false
	var slot: Dictionary = container.get("slots", {}).get(slot_name, {})
	if slot.is_empty():
		return false
	if not String(slot.get("institution", "")).is_empty():
		_feed_bad(state, "%s「%s」槽已有机构" % [String(container.get("name", "")), slot_name])
		return false
	var movers: Array = (slot.get("persons", []) as Array).duplicate()
	if movers.is_empty():
		_feed_bad(state, "「%s」槽需先放人——放完人才可以构筑组织" % slot_name)
		return false
	var tpl: Dictionary = DB.get_org(template_id)
	var cost: Dictionary = tpl.get("cost", {})
	var prereq := String(cost.get("prereq_skill", ""))
	if not prereq.is_empty() and not _faction_knows(state, prereq):
		_feed_bad(state, "明面前提未满足：在编有人会「%s」" % prereq)
		return false
	var goods_cost: Dictionary = cost.get("goods", {})
	if not goods_cost.is_empty() and not state.can_pay(goods_cost):
		_feed_bad(state, "构筑「%s」资源不足" % String(tpl.get("name_zh", template_id)))
		return false
	if not goods_cost.is_empty():
		state.pay(goods_cost)
	var o := add_org_raw(state, template_id)
	if o.is_empty():
		return false
	slot["persons"] = []
	slot["institution"] = String(o.get("id", ""))
	var head: String = String(movers[0]) if not movers.is_empty() else ""
	var lead_slot := _lead_slot(o)
	if not head.is_empty() and not lead_slot.is_empty():
		(o["slots"][lead_slot]["persons"] as Array).append(head)
		var p: Dictionary = state.person(head)
		p["org_id"] = String(o.get("id", ""))
		p["slot"] = lead_slot
	for i in range(1, movers.size()):
		var p: Dictionary = state.person(String(movers[i]))
		if not p.is_empty():
			p["org_id"] = ""
			p["slot"] = ""
	state.feed.append({"t": state.hours,
		"text": "构筑 %s，入驻 %s「%s」槽" % [String(o.get("name", "")), String(container.get("name", "")), slot_name],
		"level": "good"})
	return true


static func start_org_task(state, container_id: String, slot_name: String, template_id: String) -> bool:
	var container: Dictionary = state.org(container_id)
	if container.is_empty():
		return false
	var slot: Dictionary = container.get("slots", {}).get(slot_name, {})
	if slot.is_empty() or not String(slot.get("institution", "")).is_empty():
		return false
	var persons: Array = slot.get("persons", [])
	if persons.is_empty():
		_feed_bad(state, "「%s」槽需先放人才能筹建" % slot_name)
		return false
	for task in state.org_tasks:
		if String(task.get("container_id", "")) == container_id and String(task.get("slot", "")) == slot_name:
			_feed_bad(state, "「%s」槽已有筹建任务在办" % slot_name)
			return false
	var tpl: Dictionary = DB.get_org(template_id)
	var cost: Dictionary = tpl.get("cost", {})
	var prereq := String(cost.get("prereq_skill", ""))
	if not prereq.is_empty() and not _faction_knows(state, prereq):
		_feed_bad(state, "明面前提未满足：在编有人会「%s」" % prereq)
		return false
	state.org_tasks.append({
		"container_id": container_id, "slot": slot_name, "template": template_id,
		"holder_id": String(persons[0]), "progress": 0.0, "need": 3.0,
	})
	state.feed.append({"t": state.hours,
		"text": "筹建任务下达：%s 着手筹建 %s（3 时成编制）" % [
			String(state.person(String(persons[0])).get("name", "村民")),
			String(tpl.get("name_zh", template_id))], "level": "good"})
	return true


static func tick_org_tasks(state, dt: float) -> void:
	var remaining: Array = []
	for task in state.org_tasks:
		var container: Dictionary = state.org(String(task.get("container_id", "")))
		var slot: Dictionary = container.get("slots", {}).get(String(task.get("slot", "")), {})
		var persons: Array = slot.get("persons", [])
		if slot.is_empty() or not persons.has(String(task.get("holder_id", ""))):
			_feed_bad(state, "筹建作废：%s（经办人离岗）" % String(task.get("template", "")))
			continue
		task["progress"] = float(task.get("progress", 0.0)) + dt
		if float(task["progress"]) >= float(task.get("need", 3.0)):
			create_org_at(state, String(task["container_id"]), String(task["slot"]), String(task["template"]))
		else:
			remaining.append(task)
	state.org_tasks = remaining


static func _lead_slot(org_data: Dictionary) -> String:
	for fn in (org_data.get("slots", {}) as Dictionary):
		if bool(slot_def(org_data, String(fn)).get("lead", false)):
			return String(fn)
	if not (org_data.get("slots", {}) as Dictionary).is_empty():
		return String(org_data.slots.keys()[0])
	return ""


static func _faction_knows(state, art: String) -> bool:
	for p in state.people:
		if not String(p.get("org_id", "")).is_empty() and (p.get("skills", []) as Array).has(art):
			return true
	return false


# ─────────────────────────── 工种采集 ────────────────────────────

## 在岗施工人力：工程队·木作/泥瓦/小工槽（直派+入驻匠班全员）。
## 匠班内班组长/匠人计本工种，配属小工计小工。
static func collect_crews(state) -> Dictionary:
	var crews := {"木匠": [], "瓦匠": [], "小工": []}
	var trade_of_slot := {"木作": "木匠", "泥瓦": "瓦匠", "小工": "小工"}
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		for fn in (o.get("slots", {}) as Dictionary):
			var trade := String(trade_of_slot.get(String(fn), ""))
			if trade.is_empty():
				continue
			var slot: Dictionary = o.slots[fn]
			for pid in (slot.get("persons", []) as Array):
				crews[trade].append(String(pid))
			var sub_id := String(slot.get("institution", ""))
			if not sub_id.is_empty() and state.orgs.has(sub_id):
				var sub: Dictionary = state.orgs[sub_id]
				for sfn in (sub.get("slots", {}) as Dictionary):
					var sub_trade := "小工" if String(sfn) == "小工" else trade
					for pid in (sub.slots[sfn].get("persons", []) as Array):
						crews[sub_trade].append(String(pid))
	return crews


## 某工种人数（UI 用）。
static func crew_counts(state) -> Dictionary:
	var c := collect_crews(state)
	return {"木匠": (c["木匠"] as Array).size(), "瓦匠": (c["瓦匠"] as Array).size(), "小工": (c["小工"] as Array).size()}


static func _rng(state, salt: int) -> RandomNumberGenerator:
	return SimRng.person(state.seed, salt)


static func _feed_bad(state, text: String) -> void:
	state.feed.append({"t": state.hours, "text": text, "level": "bad"})
