class_name SimConstruction
extends RefCounted
## 施工子域：结构工作量制环节 DAG、形制工序链、工种班组真并行、逐环节扣料、
## 等料停摆、按座落成/加层/软装。
##
## 规则真相源 tools/org_sim_web/src/sim.js planOf/buildBlocked/advance ⑤
## （裁决 37/39/40/41/42/44/52）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")


# ─────────────────────────── 计划 ────────────────────────────

## 生成施工计划（环节数组）。kind: shell/floor/interior。
static func plan_of(state, kind: String, building_type: String, item: String = "", storeys: int = 1) -> Array:
	var def: Dictionary = DB.get_building(building_type)
	if def.is_empty():
		return []
	if kind == "interior":
		var entry := _interior_entry(def, item)
		if entry.is_empty():
			return []
		return [{
			"id": "安装", "name": "安装", "trade": "小工",
			"vol": float(entry.get("work", 1.0)),
			"cost": (entry.get("cost", {}) as Dictionary).duplicate(true),
			"deps": [], "done": 0.0, "paid": false, "waiting": false, "nostaff": false,
		}]
	if kind == "floor":
		return _floor_plan(def, building_type)
	var u := float(int(def.get("width", 8))) / 8.0
	var form := String(def.get("form", "棚"))
	var phase_ids: Array = DB.get_form_phases(form)
	var construction: Dictionary = DB.get_construction()
	var phases_lib: Dictionary = construction.get("phases", {})
	var deps_lib: Dictionary = construction.get("deps", {})
	var framed: Dictionary = construction.get("framed_overrides", {})
	var patch: Dictionary = def.get("patch", {})
	var out: Array = []
	for phase_id_v in phase_ids:
		var phase_id := String(phase_id_v)
		var base: Dictionary = phases_lib.get(phase_id, {}).duplicate(true)
		if base.is_empty():
			continue
		if form == "架" and framed.has(phase_id):
			_merge_dict(base, framed[phase_id])
		if patch.has(phase_id):
			_merge_dict(base, patch[phase_id])
		var scaled_cost: Dictionary = {}
		var cost: Dictionary = base.get("cost", {})
		for goods_id in cost:
			scaled_cost[String(goods_id)] = maxi(1, roundi(float(cost[goods_id]) * u))
		var deps: Array = []
		for dep in (deps_lib.get(phase_id, []) as Array):
			if phase_ids.has(String(dep)):
				deps.append(String(dep))
		out.append({
			"id": phase_id, "name": String(base.get("name", phase_id)),
			"trade": String(base.get("trade", "小工")),
			"vol": maxf(1.0, roundf(float(base.get("vol", 1.0)) * u)),
			"cost": scaled_cost, "deps": deps,
			"done": 0.0, "paid": false, "waiting": false, "nostaff": false,
		})
	return out


static func _floor_plan(def: Dictionary, building_type: String) -> Array:
	var u := float(int(def.get("width", 8))) / 8.0
	var sc := func(n: float) -> int: return maxi(1, roundi(n * u))
	var is_framed := String(def.get("form", "")) == "架"
	var roof_cost := {"shingle": sc.call(2)} if is_framed else {"thatch": sc.call(2)}
	var roof_trade := "木匠" if is_framed else "瓦匠"
	var rows := [
		["拆旧顶", 2, "小工", {}],
		["接柱立架", 3, "木匠", {"log": sc.call(2), "beam": sc.call(1)}],
		["架楼板", 2, "木匠", {"beam": sc.call(1), "plank": sc.call(2)}],
		["上层墙", 3, "木匠", {"plank": sc.call(2)} if is_framed else {"log": sc.call(2)}],
		["楼梯", 2, "木匠", {"plank": sc.call(1)}],
	]
	var deps := [["拆旧顶"], ["拆旧顶"], ["接柱立架"], ["架楼板"], ["架楼板"]]
	var out: Array = []
	for i in rows.size():
		out.append({
			"id": rows[i][0], "name": rows[i][0], "trade": rows[i][2],
			"vol": float(sc.call(float(rows[i][1]))), "cost": rows[i][3],
			"deps": deps[i], "done": 0.0, "paid": false, "waiting": false, "nostaff": false,
		})
	out.append({
		"id": "盖新顶", "name": "盖新顶", "trade": roof_trade,
		"vol": float(sc.call(3)), "cost": roof_cost,
		"deps": ["上层墙", "楼梯"], "done": 0.0, "paid": false, "waiting": false, "nostaff": false,
	})
	return out


static func plan_total(phases: Array) -> Dictionary:
	var cost: Dictionary = {}
	var vol := 0.0
	for ph in phases:
		vol += float(ph.get("vol", 0.0))
		for goods_id in (ph.get("cost", {}) as Dictionary):
			cost[String(goods_id)] = float(cost.get(String(goods_id), 0.0)) + float(ph.cost[goods_id])
	return {"cost": cost, "vol": vol}


## 施工前置/资源校验（按钮禁用与 queue_build 同一真相源）。
static func build_blocked(state, kind: String, building_type: String, item: String, idx: int, storeys: int = 1) -> String:
	var def: Dictionary = DB.get_building(building_type)
	if def.is_empty():
		return "未知建筑: %s" % building_type
	var unlock_id := String(def.get("unlock", ""))
	if not unlock_id.is_empty() and not state.has_unlock(unlock_id):
		return "未解锁：%s" % unlock_id
	if kind == "interior":
		var inst: Dictionary = state.building(building_type, idx)
		if inst.is_empty():
			return "%s 第 %d 座尚不存在" % [String(def.get("name_zh", building_type)), idx + 1]
		if (inst.get("interior", {}) as Dictionary).has(item):
			return "已装"
		for o in state.build_orders:
			if String(o.get("type", "")) == building_type and String(o.get("item", "")) == item and int(o.get("idx", -1)) == idx:
				return "已在施工队列"
		var entry := _interior_entry(def, item)
		var w := int(entry.get("w", 1))
		if interior_used(state, building_type, idx) + w > interior_cap(building_type, int(inst.get("storeys", 1))):
			return "室内格已满（%d 格）——加层或另建一座" % interior_cap(building_type, int(inst.get("storeys", 1)))
	if kind == "floor":
		var inst: Dictionary = state.building(building_type, idx)
		if inst.is_empty():
			return "%s 第 %d 座尚不存在" % [String(def.get("name_zh", building_type)), idx + 1]
		if int(inst.get("storeys", 1)) >= int(def.get("floors", 3)):
			return "本形制上限 %d 层（材质定层）" % int(def.get("floors", 3))
		for o in state.build_orders:
			if String(o.get("kind", "")) == "floor" and String(o.get("type", "")) == building_type and int(o.get("idx", -1)) == idx:
				return "已在施工队列"
	var total := plan_total(plan_of(state, kind, building_type, item, storeys))
	return "" if state.can_pay(total["cost"]) else "资源不足：%s" % _cost_str(total["cost"])


static func queue_build(state, kind: String, building_type: String, item: String, idx: int, side: String = "右", storeys: int = 1) -> bool:
	var why := build_blocked(state, kind, building_type, item, idx, storeys)
	if not why.is_empty():
		state.feed.append({"t": state.hours,
			"text": "%s：%s" % [String(DB.get_building(building_type).get("name_zh", building_type)), why],
			"level": "bad"})
		return false
	var phases := plan_of(state, kind, building_type, item, storeys)
	var total := plan_total(phases)
	state.seq["order"] = int(state.seq.get("order", 0)) + 1
	state.build_orders.append({
		"id": "bo%03d" % int(state.seq["order"]),
		"kind": kind, "type": building_type, "item": item, "idx": idx,
		"side": side, "storeys": storeys,
		"vol": float(total["vol"]), "done": 0.0, "phases": phases,
	})
	var tag := "·新座" if kind == "shell" else ("·加层" if kind == "floor" else "·" + item)
	state.feed.append({"t": state.hours,
		"text": "开工 %s%s——%d 道工序（预检 %s，逐环节扣料；总工作量 %d）" % [
			String(DB.get_building(building_type).get("name_zh", building_type)), tag,
			phases.size(), _cost_str(total["cost"]), int(total["vol"])],
		"level": "good"})
	return true


## 撤单：未开工环节全额返料；已开工的料已砌进结构不返、工时沉没。
static func cancel_build(state, order_id: String) -> void:
	for i in state.build_orders.size():
		var o: Dictionary = state.build_orders[i]
		if String(o.get("id", "")) != order_id:
			continue
		var back := 0.0
		for ph in (o.get("phases", []) as Array):
			if bool(ph.get("paid", false)):
				continue
			for goods_id in (ph.get("cost", {}) as Dictionary):
				state.add_stock(String(goods_id), float(ph.cost[goods_id]))
				back += float(ph.cost[goods_id])
		state.build_orders.remove_at(i)
		state.feed.append({"t": state.hours,
			"text": "撤单 %s，未开工环节返料 %d 件（已开工的料已砌进结构、工时沉没）" % [
				String(DB.get_building(String(o.get("type", ""))).get("name_zh", "")), int(back)],
			"level": "warn"})
		return


static func dismantle(state, building_type: String, idx: int, item: String) -> void:
	var inst: Dictionary = state.building(building_type, idx)
	if inst.is_empty() or not (inst.get("interior", {}) as Dictionary).has(item):
		return
	(inst["interior"] as Dictionary).erase(item)
	var entry := _interior_entry(DB.get_building(building_type), item)
	for goods_id in (entry.get("cost", {}) as Dictionary):
		state.add_stock(String(goods_id), float(entry.cost[goods_id]))
	state.feed.append({"t": state.hours, "text": "拆卸 %s·%s，返料 %s" % [
		String(DB.get_building(building_type).get("name_zh", building_type)), item,
		_cost_str(entry.get("cost", {}))], "level": "warn"})


static func interior_cap(building_type: String, storeys: int = 1) -> int:
	var def: Dictionary = DB.get_building(building_type)
	return int(def.get("width", 4)) * 2 * maxi(1, storeys)


static func interior_used(state, building_type: String, idx: int) -> int:
	var inst: Dictionary = state.building(building_type, idx)
	if inst.is_empty():
		return 0
	var def: Dictionary = DB.get_building(building_type)
	var w := 0
	for entry in (def.get("interior", []) as Array):
		if (inst.get("interior", {}) as Dictionary).has(String(entry.get("item", ""))):
			w += int(entry.get("w", 1))
	for o in state.build_orders:
		if String(o.get("kind", "")) == "interior" and String(o.get("type", "")) == building_type and int(o.get("idx", -1)) == idx:
			var e := _interior_entry(def, String(o.get("item", "")))
			w += int(e.get("w", 1))
	return w


# ─────────────────────────── 推进 ────────────────────────────

static func advance_construction(state, dt: float, mult: float) -> void:
	if state.build_orders.is_empty():
		return
	var crews := SimOrgs.collect_crews(state)
	if (crews["木匠"] as Array).is_empty() and (crews["瓦匠"] as Array).is_empty() and (crews["小工"] as Array).is_empty():
		return
	var order_data: Dictionary = state.build_orders[0]
	var phases: Array = order_data.get("phases", [])

	# 环节开工：料不齐 = 等料（不阻塞其他环节）
	var active: Array = []
	for ph in phases:
		if float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0)):
			continue
		var deps_done := true
		for dep in (ph.get("deps", []) as Array):
			if not _phase_done(phases, String(dep)):
				deps_done = false
				break
		if not deps_done:
			continue
		if not bool(ph.get("paid", false)):
			if not state.can_pay(ph.get("cost", {})):
				ph["waiting"] = true
				continue
			state.pay(ph.get("cost", {}))
			ph["paid"] = true
			ph["waiting"] = false
		active.append(ph)

	# 按工种并行出力（木匠/瓦匠 cft、小工 str；对应工种无人 = 环节干瞪眼）
	var by_trade := {"木匠": [], "瓦匠": [], "小工": []}
	for ph in active:
		by_trade[String(ph.get("trade", "小工"))].append(ph)
	for trade in ["木匠", "瓦匠", "小工"]:
		var list: Array = by_trade[trade]
		var crew: Array = crews[trade]
		for ph in list:
			ph["nostaff"] = crew.is_empty()
		if list.is_empty() or crew.is_empty():
			continue
		var attr_key := "str" if trade == "小工" else "cft"
		var out := float(crew.size()) * SimProduction.attr_mult(state, crew, attr_key) * mult * dt / float(list.size())
		for ph in list:
			ph["done"] = float(ph.get("done", 0.0)) + out
	order_data["done"] = 0.0
	var all_done := true
	for ph in phases:
		order_data["done"] = float(order_data["done"]) + minf(float(ph.get("done", 0.0)), float(ph.get("vol", 0.0)))
		if float(ph.get("done", 0.0)) < float(ph.get("vol", 0.0)):
			all_done = false
	if all_done:
		_complete_order(state, order_data)
		state.build_orders.pop_front()


static func _phase_done(phases: Array, phase_id: String) -> bool:
	for ph in phases:
		if String(ph.get("id", "")) == phase_id:
			return float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0))
	return true


static func _complete_order(state, order_data: Dictionary) -> void:
	var kind := String(order_data.get("kind", ""))
	var building_type := String(order_data.get("type", ""))
	var def: Dictionary = DB.get_building(building_type)
	if kind == "shell":
		var list: Array = state.buildings.get(building_type, [])
		state.seq["building"] = int(state.seq.get("building", 0)) + 1
		var inst := {
			"id": "b%03d" % int(state.seq["building"]),
			"type": building_type,
			"storeys": 1,
			"interior": {},
			"org_id": "",
			"operational": true,
		}
		list.append(inst)
		state.buildings[building_type] = list
		var side := String(order_data.get("side", "右"))
		var entry := {"type": building_type, "instance_id": String(inst["id"])}
		if side == "矿卫":
			state.city_satellite.append(entry)
		elif side == "左":
			state.city_left.append(entry)
		else:
			state.city_right.append(entry)
		# 组建在建筑之前的空挂组织：落成即自动进驻
		for oid in state.order:
			var o: Dictionary = state.orgs.get(oid, {})
			if String(o.get("building_id", "")).is_empty():
				var tpl: Dictionary = DB.get_org(String(o.get("template", "")))
				if String(tpl.get("bldg", "")) == building_type:
					o["building_id"] = String(inst["id"])
					inst["org_id"] = oid
					break
		state.feed.append({"t": state.hours, "text": "%s 第 %d 座落成" % [
			String(def.get("name_zh", building_type)), list.size()], "level": "good"})
	elif kind == "floor":
		var inst: Dictionary = state.building(building_type, int(order_data.get("idx", -1)))
		if not inst.is_empty():
			inst["storeys"] = int(inst.get("storeys", 1)) + 1
			state.feed.append({"t": state.hours, "text": "%s 加层落成——%d 层" % [
				String(def.get("name_zh", building_type)), int(inst["storeys"])], "level": "good"})
	elif kind == "interior":
		var inst: Dictionary = state.building(building_type, int(order_data.get("idx", -1)))
		if not inst.is_empty():
			(inst["interior"] as Dictionary)[String(order_data.get("item", ""))] = true
			state.feed.append({"t": state.hours, "text": "%s·%s 装好" % [
				String(def.get("name_zh", building_type)), String(order_data.get("item", ""))], "level": "good"})


# ─────────────────────────── 内部 ────────────────────────────

static func _interior_entry(def: Dictionary, item: String) -> Dictionary:
	for entry in (def.get("interior", []) as Array):
		if String(entry.get("item", "")) == item:
			return entry
	return {}


static func _merge_dict(base: Dictionary, override: Dictionary) -> void:
	for key in override:
		if override[key] is Dictionary and base.get(key) is Dictionary:
			var sub: Dictionary = base[key]
			for k2 in override[key]:
				sub[k2] = override[key][k2]
		else:
			base[key] = override[key]


static func _cost_str(cost: Dictionary) -> String:
	var parts: Array = []
	for goods_id in cost:
		parts.append("%d%s" % [int(cost[goods_id]), String(DB.get_goods(String(goods_id)).get("name_zh", goods_id))])
	return " ".join(parts) if not parts.is_empty() else "无"
