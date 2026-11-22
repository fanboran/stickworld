class_name SimProduction
extends RefCounted
## 采集 / 工序链子域：三线场地堆、工厂设备门槛、末道手艺、厂内 WIP、库存目标、
## 属性消费（str 采集 / cft 工序）、鼓风/上料提速、停产原因。
##
## 规则真相源 tools/org_sim_web/src/sim.js advance ②/②′/④（裁决 37~53）。
## `state` 无类型形参（单测直构 SettlementState）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")

## 地形→原料（原料窄口径：一地形一产物）
const TERRAIN_PRODUCT := {"树林": "log", "矿洞": "iron_ore", "耕地": "crops"}
const TERRAIN_SATELLITE := {"矿洞": true}
const TERRAIN_OFFMAP := {"树林": true}
const TERRAIN_IN_CITY := {"耕地": true}


static func buf_key(terrain: String, product: String) -> String:
	return terrain + "|" + product


static func slot_product(slot: Dictionary) -> String:
	var terrain := String(slot.get("def", {}).get("terrain", ""))
	return String(TERRAIN_PRODUCT.get(terrain, ""))


## 矿洞堆容：40 基础 + 80/卫星仓 + 20/支护 + 10/排水。
static func mine_buf_cap(state) -> float:
	var support := 0
	var drain := 0
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		for fn in (o.get("slots", {}) as Dictionary):
			var n := (o.slots[fn].get("persons", []) as Array).size()
			if String(fn) == "支护":
				support += n
			elif String(fn) == "排水":
				drain += n
	var sat := 0
	for entry in state.city_satellite:
		if String(entry.get("type", "")) == "warehouse":
			sat += 1
	return 40.0 + 80.0 * sat + 20.0 * support + 10.0 * drain


## 属性均值→系数（0.7 + 0.06×均值；均值 5=1.0、2=0.82、8=1.18）。
static func attr_mult(state, person_ids: Array, key: String) -> float:
	if person_ids.is_empty():
		return 1.0
	var total := 0.0
	var count := 0
	for pid in person_ids:
		var p: Dictionary = state.person(String(pid))
		if p.is_empty():
			continue
		total += float((p.get("attrs", {}) as Dictionary).get(key, 5))
		count += 1
	if count == 0:
		return 1.0
	return 0.7 + 0.06 * (total / float(count))


static func all_member_ids(org_data: Dictionary) -> Array:
	var out: Array = []
	for fn in (org_data.get("slots", {}) as Dictionary):
		for pid in (org_data.slots[fn].get("persons", []) as Array):
			out.append(String(pid))
	return out


## 库存目标盯的主产物：按厂种指定主产品（多产出厂不盯"最后一道"，
## 避免锯木坊盯木板/锻造坊盯铁矛导致主产品无上限或错线）。
static func target_res_of(state, org_data: Dictionary) -> String:
	var template := String(org_data.get("template", ""))
	match template:
		"sawmill_shop":
			return "timber" if String(org_data.get("settings", {}).get("出材偏好", "")) == "优先木材" else "plank"
		"smithy_shop":
			return "iron_sword"
		"woodcraft_shop":
			return "handcart"
		"alchemy_shop":
			return "potion"
		"smelter_shop":
			return "iron_ingot"
		"charcoal_team":
			return "charcoal"
		_:
			pass
	var steps: Array = org_data.get("steps", [])
	for i in range(steps.size() - 1, -1, -1):
		var out_city: Dictionary = steps[i].get("out_city", {})
		if not out_city.is_empty():
			return String(out_city.keys()[0])
	return ""


static func target_of(org_data: Dictionary) -> float:
	var v := String(org_data.get("settings", {}).get("库存目标", "不限"))
	if v.is_empty() or v == "不限":
		return INF
	return float(v.substr(1).to_float()) if v.length() > 1 else INF


static func target_hit(state, org_data: Dictionary) -> bool:
	var goods_id := target_res_of(state, org_data)
	return not goods_id.is_empty() and state.stock(goods_id) >= target_of(org_data)


## 单步库存门：只停"产出主产物"的那道工序；同厂别的工序（如锯木坊锯解）
## 继续供木材给燃料/建造，不被木板满仓一起闷死。
static func step_target_hit(state, org_data: Dictionary, st: Dictionary) -> bool:
	var goods_id := target_res_of(state, org_data)
	if goods_id.is_empty():
		return false
	if not (st.get("out_city", {}) as Dictionary).has(goods_id):
		return false
	return state.stock(goods_id) >= target_of(org_data)


## 停产原因（UI ⏸ 徽标）：空串 = 有工序在转。
static func stall_info(state, org_data: Dictionary) -> String:
	var steps: Array = org_data.get("steps", [])
	if not steps.is_empty():
		if state.members_of(org_data) <= 0:
			return ""
		if String(org_data.get("building_id", "")).is_empty():
			return "未驻建筑——工序停摆"
		var any_staffed := false
		for st in steps:
			var slot: Dictionary = (org_data.get("slots", {}) as Dictionary).get(
					String(st.get("name", "")), {})
			if not (slot.get("persons", []) as Array).is_empty():
				any_staffed = true
				break
		if not any_staffed:
			return "工序无人——槽位空置"
		var all_no_equip := true
		for st in steps:
			if state.org_equip(org_data, String(st.get("equip", ""))):
				all_no_equip = false
				break
		if all_no_equip:
			return "缺设备——工序停摆"
		var can_run := false
		for st in steps:
			var slot2: Dictionary = (org_data.get("slots", {}) as Dictionary).get(
					String(st.get("name", "")), {})
			if (slot2.get("persons", []) as Array).is_empty():
				continue
			if step_target_hit(state, org_data, st):
				continue
			if _step_runnable(state, org_data, st):
				can_run = true
				break
		if can_run:
			return ""
		if target_hit(state, org_data):
			return "主产物库存达标·歇线"
		var missing_arts: Array = []
		for st in steps:
			var art := String(st.get("art", ""))
			if not art.is_empty() and not SimOrgs.members_have(state, org_data, art) and not missing_arts.has(art):
				missing_arts.append(art)
		if not missing_arts.is_empty():
			return "缺手艺：无人在编会%s——训练营练人或等对口新生儿" % "/".join(missing_arts)
		return "缺原料——工序停摆"
	for fn in (org_data.get("slots", {}) as Dictionary):
		var def: Dictionary = org_data.slots[fn].get("def", {})
		var terrain := String(def.get("terrain", ""))
		if terrain.is_empty() or not bool(TERRAIN_SATELLITE.get(terrain, false)):
			continue
		var key := buf_key(terrain, slot_product({"def": def}))
		if float(state.buffers.get(key, 0.0)) >= mine_buf_cap(state):
			return "卫星堆满·停采"
	return ""


static func _step_runnable(state, org_data: Dictionary, st: Dictionary) -> bool:
	if not state.org_equip(org_data, String(st.get("equip", ""))):
		return false
	var art := String(st.get("art", ""))
	if not art.is_empty() and not SimOrgs.members_have(state, org_data, art):
		return false
	var wip_id := String(st.get("wip", ""))
	if not wip_id.is_empty() and _wip_of(state, org_data, wip_id) >= 20.0:
		return false
	var in_city: Dictionary = st.get("in_city", {})
	if not in_city.is_empty():
		for goods_id in in_city:
			if state.stock(String(goods_id)) < 0.001:
				return false
		return true
	var wip_in := String(st.get("wip_in", ""))
	if not wip_in.is_empty():
		if _wip_of(state, org_data, wip_in) > 0.001:
			return true
	var alt: Dictionary = st.get("alt_city", {})
	if not alt.is_empty():
		for goods_id in alt:
			if state.stock(String(goods_id)) < 0.001:
				return false
		return true
	return false


static func _wip_of(state, org_data: Dictionary, wip_id: String) -> float:
	var org_id := String(org_data.get("id", ""))
	var bag: Dictionary = state.wip.get(org_id, {})
	return float(bag.get(wip_id, 0.0))


static func _add_wip(state, org_data: Dictionary, wip_id: String, amount: float) -> void:
	var org_id := String(org_data.get("id", ""))
	if not state.wip.has(org_id):
		state.wip[org_id] = {}
	state.wip[org_id][wip_id] = float(state.wip[org_id].get(wip_id, 0.0)) + amount


# ─────────────────────────── 信息通报与移调 ────────────────────────────

## 返回 {notified: {buf_key: bool}, away_from: {"org|slot": int}}。
## 采集线场地堆过阈值且信息槽无人 → 从作业岗移调一人（被移调者本拍离岗）。
static func build_notifications(state) -> Dictionary:
	var notified: Dictionary = {}
	var away_from: Dictionary = {}
	var notify_base := float(state.knobs.get("buffer", 40.0))
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var work_slots: Array = []
		var info_slots: Array = []
		for fn in (o.get("slots", {}) as Dictionary):
			var def: Dictionary = o.slots[fn].get("def", {})
			if not String(def.get("terrain", "")).is_empty():
				work_slots.append(String(fn))
			if String(fn).contains("信息"):
				info_slots.append(String(fn))
		if work_slots.is_empty():
			continue
		var line := notify_base * (0.15 if state.org_equip(o, "额外椅子") else 0.3)
		for fn in work_slots:
			var key := buf_key(String(o.slots[fn].get("def", {}).get("terrain", "")),
					slot_product(o.slots[fn]))
			if float(state.buffers.get(key, 0.0)) <= line:
				notified[key] = true
				continue
			var staffed := false
			for info_fn in info_slots:
				if not (o.slots[info_fn].get("persons", []) as Array).is_empty():
					staffed = true
					break
				var inst := String(o.slots[info_fn].get("institution", ""))
				if not inst.is_empty() and state.members_of(state.org(inst)) > 0:
					staffed = true
					break
			if staffed:
				notified[key] = true
				continue
			if not info_slots.is_empty() and not (o.slots[fn].get("persons", []) as Array).is_empty():
				notified[key] = true
				var away_key: String = String(o.get("id", "")) + "|" + fn
				away_from[away_key] = int(away_from.get(away_key, 0)) + 1
			else:
				notified[key] = false
	return {"notified": notified, "away_from": away_from}


## ③ 采集：三线产出进场地堆（树林/耕地无上限，矿洞受堆容）。
static func advance_gather(state, dt: float, mult: float, flow: Dictionary,
		notified: Dictionary, away_from: Dictionary) -> void:
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		for fn in (o.get("slots", {}) as Dictionary):
			var def: Dictionary = o.slots[fn].get("def", {})
			var terrain := String(def.get("terrain", ""))
			if terrain.is_empty():
				continue
			var away := int(away_from.get(String(o.get("id", "")) + "|" + String(fn), 0))
			var workers := (o.slots[fn].get("persons", []) as Array).size() - away
			if workers <= 0:
				continue
			var rate := float(state.knobs.get("gather", 0.8))
			if String(fn) == "采药":
				rate = 0.4
			if terrain == "树林" and state.org_equip(o, "工具架"):
				rate *= 1.25
			if terrain == "矿洞" and (o.get("slots", {}).get("提升", {}).get("persons", []) as Array).size() > 0:
				rate *= 1.25
			var persons: Array = o.slots[fn].get("persons", [])
			var amt := rate * attr_mult(state, persons, "str") * float(workers) * mult * dt
			if terrain == "耕地":
				var thatch_key := buf_key("耕地", "thatch")
				state.buffers[thatch_key] = float(state.buffers.get(thatch_key, 0.0)) + amt * 0.5
			var product := String(TERRAIN_PRODUCT.get(terrain, ""))
			if product.is_empty():
				continue
			var key := buf_key(terrain, product)
			var cap := mine_buf_cap(state) if bool(TERRAIN_SATELLITE.get(terrain, false)) else INF
			var got := minf(amt, maxf(0.0, cap - float(state.buffers.get(key, 0.0))))
			state.buffers[key] = float(state.buffers.get(key, 0.0)) + got
			flow[product] = float(flow.get(product, 0.0)) + got


## ②′ 生产局·采集兜底：无专门队时泛采集 0.4/人时，均摊进各线场地堆。
static func advance_dept_gather(state, dt: float, mult: float, flow: Dictionary) -> void:
	var dept: Dictionary = state.first_org_of_template("production_bureau")
	if dept.is_empty():
		return
	var gatherers := (dept.get("slots", {}).get("采集", {}).get("persons", []) as Array).size()
	if gatherers <= 0:
		return
	var amt := float(state.knobs.get("dept_gather", 0.4)) * float(gatherers) * mult * dt
	var keys: Array = state.buffers.keys()
	if keys.is_empty():
		return
	var per := amt / float(keys.size())
	for key in keys:
		var cap := mine_buf_cap(state) if String(key).begins_with("矿洞|") else INF
		var got := minf(per, maxf(0.0, cap - float(state.buffers.get(key, 0.0))))
		state.buffers[key] = float(state.buffers.get(key, 0.0)) + got
		flow[String(key).split("|")[1]] = float(flow.get(String(key).split("|")[1], 0.0)) + got


# ─────────────────────────── ④ 工厂工序 ────────────────────────────

static func advance_factories(state, dt: float, mult: float, flow: Dictionary) -> void:
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var steps: Array = o.get("steps", [])
		if steps.is_empty():
			continue
		if state.members_of(o) <= 0:
			continue
		for i in steps.size():
			var st: Dictionary = steps[i]
			# 工序必须由**同名槽位**的人推动：空槽 = 该工序停着，不拿别的槽
			# 的人凑数（否则"只派锯解"会连刨光一起转，木材永远为 0）。
			var step_name := String(st.get("name", ""))
			var slot: Dictionary = (o.get("slots", {}) as Dictionary).get(step_name, {})
			var persons: Array = slot.get("persons", [])
			if persons.is_empty():
				continue
			if step_target_hit(state, o, st):
				continue
			if not _step_runnable(state, o, st):
				continue
			var want := float(state.knobs.get("craft", 0.6)) \
					* attr_mult(state, persons, "cft") * float(persons.size()) * mult * dt
			var out_city: Dictionary = st.get("out_city", {})
			if not out_city.is_empty():
				var unit := 0.0
				for goods_id in out_city:
					unit += float(out_city[goods_id])
				var category := String(DB.category_of(String(out_city.keys()[0])))
				if unit > 0.0:
					want = minf(want, state.category_room(category) / unit)
			if step_name == "熔炼" and _slot_count(o, "风箱") > 0 and state.org_equip(o, "风箱"):
				want *= 1.2
			if step_name == "冶炼":
				if _slot_count(o, "上料") > 0:
					want *= 1.2
				if _slot_count(o, "鼓风") > 0:
					want *= 1.2
			var produced := 0.0
			var in_city: Dictionary = st.get("in_city", {})
			if not in_city.is_empty():
				var can := want
				for goods_id in in_city:
					can = minf(can, state.stock(String(goods_id)) / float(in_city[goods_id]))
				if can > 0.0:
					for goods_id in in_city:
						var used := float(in_city[goods_id]) * can
						state.add_stock(String(goods_id), -used)
						flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) - used
					produced = can
			var wip_in := String(st.get("wip_in", ""))
			if not wip_in.is_empty():
				var inner := 0.0
				var outer := 0.0
				var alt: Dictionary = st.get("alt_city", {})
				var ingot_first := String(o.get("settings", {}).get("锻打原料", "")) == "铁锭优先" and not alt.is_empty()
				if ingot_first:
					var can_out := want
					for goods_id in alt:
						can_out = minf(can_out, state.stock(String(goods_id)) / float(alt[goods_id]))
					if can_out > 0.0:
						for goods_id in alt:
							var used := float(alt[goods_id]) * can_out
							state.add_stock(String(goods_id), -used)
							flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) - used
						outer = can_out
					inner = minf(want - outer, _wip_of(state, o, wip_in))
					_add_wip(state, o, wip_in, -inner)
				else:
					inner = minf(want, _wip_of(state, o, wip_in))
					_add_wip(state, o, wip_in, -inner)
					if not alt.is_empty():
						var can_out := minf(want - inner, _alt_can(state, alt))
						if can_out > 0.0:
							for goods_id in alt:
								var used := float(alt[goods_id]) * can_out
								state.add_stock(String(goods_id), -used)
								flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) - used
							outer = can_out
				produced = inner + outer
			if produced <= 0.0:
				continue
			var wip_out := String(st.get("wip", ""))
			if not wip_out.is_empty():
				_add_wip(state, o, wip_out, produced)
			elif not out_city.is_empty():
				for goods_id in out_city:
					var added := float(out_city[goods_id]) * produced
					state.add_stock(String(goods_id), added)
					flow[String(goods_id)] = float(flow.get(String(goods_id), 0.0)) + added


static func _alt_can(state, alt: Dictionary) -> float:
	var can := INF
	for goods_id in alt:
		can = minf(can, state.stock(String(goods_id)) / float(alt[goods_id]))
	return can if can != INF else 0.0


static func _slot_count(org_data: Dictionary, slot_name: String) -> int:
	return (org_data.get("slots", {}).get(slot_name, {}).get("persons", []) as Array).size()
