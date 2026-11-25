class_name SimPopulation
extends RefCounted
## 人口与自动化子域：床位驱动的移民来投、闲置离乡、人事局补员（饱和判据）、
## 工程队自动扩建、常备军军械磨损、聚落升格、训练落个体。
##
## 规则真相源 tools/org_sim_web/src/sim.js advance ⑥/⑥′（裁决 31/33/43/47/48/50）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimGearQualityScript := preload("res://modules/economy/scripts/sim/sim_gear_quality.gd")


static func advance_automation(state, dt: float, mult: float) -> void:
	_advance_hr(state, dt)
	_advance_engineer(state)
	_advance_migration(state, dt)
	_advance_wear(state, dt)
	_advance_upgrade(state)


# ─────────────────────────── 人事局补员 ────────────────────────────

static func _advance_hr(state, dt: float) -> void:
	var hr: Dictionary = state.first_org_of_template("hr_bureau")
	if hr.is_empty():
		return
	var n_hr := (hr.get("slots", {}).get("人事", {}).get("persons", []) as Array).size()
	if n_hr <= 0:
		return
	state.auto_cooldown += dt
	if state.auto_cooldown < 8.0 / float(n_hr):
		return
	state.auto_cooldown = 0.0
	var idle: Array = state.idle_people()
	var pid := ""
	if not idle.is_empty():
		pid = String(idle[0].get("id", ""))
	else:
		pid = _borrow_from_multi_slot(state)
	if pid.is_empty():
		return
	# 目标：必须岗缺员、且未饱和（搬运不足两时活不补；采集线卫星堆满/收货关且堆已压两时产能不补）
	var haulers := 0
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		haulers += (o.get("slots", {}).get("搬运", {}).get("persons", []) as Array).size()
	var buf_sum := 0.0
	for key in state.buffers:
		buf_sum += float(state.buffers.get(key, 0.0))
	var target: Dictionary = {}
	var target_org: Dictionary = {}
	var target_fn := ""
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		for fn in (o.get("slots", {}) as Dictionary):
			var slot: Dictionary = o.slots[fn]
			var def: Dictionary = slot.get("def", {})
			if String(def.get("pos", "")) != "must" or not String(slot.get("institution", "")).is_empty():
				continue
			var persons: Array = slot.get("persons", [])
			if persons.size() >= SimOrgs.slot_cap(state, o, String(fn)):
				continue
			if String(fn) == "搬运" and buf_sum < float(haulers) * float(state.knobs.get("haul", 1.2)) * 2.0:
				continue
			if _gather_saturated(state, def, String(fn)):
				continue
			if target.is_empty() or persons.size() < (target.get("persons", []) as Array).size():
				target = slot
				target_org = o
				target_fn = String(fn)
	if target.is_empty():
		# 补不了：人退回待业（避免被 _borrow 摘出后消失）
		var p: Dictionary = state.person(pid)
		if not p.is_empty():
			p["org_id"] = ""
		return
	(target["persons"] as Array).append(pid)
	var person: Dictionary = state.person(pid)
	person["org_id"] = String(target_org.get("id", ""))
	person["slot"] = target_fn
	state.feed.append({"t": state.hours, "text": "人事局补员：%s「%s」补进 %s" % [
		String(target_org.get("name", "")), target_fn, String(person.get("name", "村民"))], "level": "good"})


## 无闲人：从多人非必须岗匀一人（不拆 must 岗）。
static func _borrow_from_multi_slot(state) -> String:
	var best_slot: Dictionary = {}
	var best_org: Dictionary = {}
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		for fn in (o.get("slots", {}) as Dictionary):
			var slot: Dictionary = o.slots[fn]
			var def: Dictionary = slot.get("def", {})
			if String(def.get("pos", "")) == "must" or not String(slot.get("institution", "")).is_empty():
				continue
			var persons: Array = slot.get("persons", [])
			if persons.size() <= 1:
				continue
			if best_slot.is_empty() or persons.size() > (best_slot.get("persons", []) as Array).size():
				best_slot = slot
				best_org = o
	if best_slot.is_empty():
		return ""
	var persons: Array = best_slot["persons"]
	var pid := String(persons.pop_back())
	var p: Dictionary = state.person(pid)
	p["org_id"] = ""
	p["slot"] = ""
	state.feed.append({"t": state.hours, "text": "人事局调剂：%s「%s」匀一人补缺" % [
		String(best_org.get("name", "")), String(best_slot.get("def", {}).get("fn", ""))], "level": "good"})
	return pid


static func _gather_saturated(state, def: Dictionary, fn: String) -> bool:
	var terrain := String(def.get("terrain", ""))
	if terrain.is_empty():
		return false
	var key := SimProduction.buf_key(terrain, SimProduction.slot_product({"def": def}))
	var amount := float(state.buffers.get(key, 0.0))
	if bool(SimProduction.TERRAIN_SATELLITE.get(terrain, false)) and amount >= SimProduction.mine_buf_cap(state):
		return true
	var goods_id := SimProduction.slot_product({"def": def})
	if state.intake.get(goods_id, false) == false and amount >= 2.0 * float(state.knobs.get("gather", 0.8)):
		return true
	return false


# ─────────────────────────── 工程队自动扩建 ────────────────────────────

static func _advance_engineer(state) -> void:
	var eng: Dictionary = state.first_org_of_template("construction_crew")
	if eng.is_empty() or String(eng.get("settings", {}).get("自动扩建", "")) != "开":
		return
	if state.count_buildings("warehouse") <= 0:
		return
	var cap_total := _cap_total(state)
	if state.total_stock() < cap_total * 0.9:
		return
	if not state.build_orders.is_empty() and cap_total - state.total_stock() > 0.05:
		return
	var bill := SimConstruction.plan_total(SimConstruction.plan_of(state, "shell", "warehouse"))
	if not state.can_pay(bill["cost"]):
		return
	var emergency: bool = not state.build_orders.is_empty()
	var phases := SimConstruction.plan_of(state, "shell", "warehouse")
	state.seq["order"] = int(state.seq.get("order", 0)) + 1
	var order_data := {
		"id": "bo%03d" % int(state.seq["order"]),
		"kind": "shell", "type": "warehouse", "item": "", "idx": -1,
		"side": "右", "storeys": 1, "vol": float(bill["vol"]), "done": 0.0, "phases": phases,
	}
	if emergency:
		state.build_orders.push_front(order_data)
	else:
		state.build_orders.append(order_data)
	state.feed.append({"t": state.hours,
		"text": "工程队自动扩建%s：仓库近满，新一座已排队" % ("·急救插队" if emergency else ""),
		"level": "good"})


static func _cap_total(state) -> float:
	var total := 0.0
	for cat in ["basic", "mat", "prod"]:
		total += state.category_cap(cat)
	return total


# ─────────────────────────── 移民与离乡 ────────────────────────────

static func _advance_migration(state, dt: float) -> void:
	state.pop_cooldown += dt
	if state.pop_cooldown >= 24.0:
		state.pop_cooldown = 0.0
		if state.housing_cap() > state.population():
			SimOrgs.add_immigrant(state)
			state.feed.append({"t": state.hours,
				"text": "移民入住：城里有余房，外来匠人来投", "level": "good"})
	# 流失侧：闲置满 72 时（三天）离乡；开局角色（你/动员官）不离
	var keep: Array = []
	for p in state.people:
		if bool(p.get("soldier", false)) or not String(p.get("org_id", "")).is_empty():
			p["idle_time"] = 0.0
			keep.append(p)
			continue
		p["idle_time"] = float(p.get("idle_time", 0.0)) + dt
		if String(p.get("name", "")) == "村民" and float(p["idle_time"]) >= 72.0:
			state.feed.append({"t": state.hours,
				"text": "离乡谋生：闲置三天没活干，一名村民出城去了（有活干有人留）", "level": "warn"})
			continue
		keep.append(p)
	state.people = keep


# ─────────────────────────── 军械磨损与升格 ────────────────────────────

static func _advance_wear(state, dt: float) -> void:
	var army: Dictionary = state.first_org_of_template("standing_army")
	if army.is_empty():
		return
	if String(army.get("settings", {}).get("兵役制度", "")) != "常备兵役":
		return
	var soldiers: int = state.members_of(army)
	if soldiers <= 0:
		return
	# 磨损按**在役人数**累积：1 人 1 剑/150 小时，10 人同窗口换 10 把
	#（旧口径按全军 1 把/150h，军备几乎不消耗 → 铁剑无限囤积）
	state.wear["sword"] = float(state.wear.get("sword", 0.0)) + dt * float(soldiers)
	while float(state.wear["sword"]) >= 150.0:
		state.wear["sword"] = float(state.wear["sword"]) - 150.0
		var quartermaster := (army.get("slots", {}).get("军需", {}).get("persons", []) as Array).size() > 0
		if quartermaster and state.stock("iron_sword") >= 1.0:
			# 军械换装同走品质台账（扣一件；旧剑品质随报废不入新档）
			SimGearQualityScript.take_one(state, "iron_sword")
			state.add_stock("iron_sword", -1.0)
			state.feed.append({"t": state.hours, "text": "常备军军械换装：领铁剑×1（军需岗呈报）", "level": "warn"})
		elif quartermaster:
			state.feed.append({"t": state.hours, "text": "军械待换：库中铁剑不足——锻造坊该开工了", "level": "bad"})
		else:
			state.feed.append({"t": state.hours, "text": "军械磨损待换：军需岗无人，领用没人办", "level": "bad"})


static func _advance_upgrade(state) -> void:
	if state.population() < 30:
		return
	var root: Dictionary = state.org(String("o001"))
	if root.is_empty():
		return
	if String(root.get("name", "")) == "聚落":
		root["name"] = "市政厅"
		state.feed.append({"t": state.hours, "text": "聚落升格为市政厅（人口达 30）", "level": "good"})


# ─────────────────────────── 训练 ────────────────────────────

static func advance_training(state, dt: float, mult: float) -> void:
	for oid in state.order:
		var camp: Dictionary = state.orgs.get(oid, {})
		if String(camp.get("template", "")) != "training_camp":
			continue
		var trainee_id := String(camp.get("settings", {}).get("受训组织", ""))
		if trainee_id.is_empty():
			continue
		var trainee: Dictionary = state.org(trainee_id)
		if trainee.is_empty():
			continue
		var trainers: Array = camp.get("slots", {}).get("教官", {}).get("persons", [])
		if trainers.is_empty():
			continue
		var goal := String(camp.get("settings", {}).get("训练目标", "属性·cft"))
		var is_art := goal.begins_with("技能·")
		var key := goal.substr(3)
		if is_art:
			var teacher_ok := false
			for tid in trainers:
				var t: Dictionary = state.person(String(tid))
				if (t.get("skills", []) as Array).has(key):
					teacher_ok = true
					break
			if not teacher_ok:
				continue
		var trainee_ids := SimProduction.all_member_ids(trainee)
		var progress := 4.0 * float(trainers.size())
		progress *= SimProduction.attr_mult(state, trainers, "cmd")
		progress *= SimProduction.attr_mult(state, trainee_ids, "int")
		progress *= mult * dt
		camp["train_prog"] = float(camp.get("train_prog", 0.0)) + progress
		if float(camp["train_prog"]) < 100.0:
			continue
		camp["train_prog"] = 0.0
		camp["train_lv"] = int(camp.get("train_lv", 0)) + 1
		if is_art:
			for pid in trainee_ids:
				var p: Dictionary = state.person(String(pid))
				if not p.is_empty() and not (p.get("skills", []) as Array).has(key):
					(p["skills"] as Array).append(key)
			state.feed.append({"t": state.hours, "text": "%s 全员习得「%s」（%s 教官呈报）" % [
				String(trainee.get("name", "")), key, String(camp.get("name", ""))], "level": "good"})
		else:
			var up := 0
			for pid in trainee_ids:
				var p: Dictionary = state.person(String(pid))
				if p.is_empty():
					continue
				var attrs: Dictionary = p.get("attrs", {})
				if float(attrs.get(key, 0)) < 10.0:
					attrs[key] = minf(10.0, float(attrs.get(key, 0)) + 1.0)
					up += 1
			state.feed.append({"t": state.hours,
				"text": ("%s 集训结业：%d 人 %s+1（%s 教官呈报）" % [String(trainee.get("name", "")), up, key, String(camp.get("name", ""))])
					if up > 0 else ("%s %s 已全员满级——换个训练目标" % [String(trainee.get("name", "")), key]),
				"level": "good" if up > 0 else "warn"})
