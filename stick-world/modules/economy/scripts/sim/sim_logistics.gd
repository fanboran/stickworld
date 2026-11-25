class_name SimLogistics
extends RefCounted
## 拉动制物流子域：产地堆→仓库收货政策→分类容量→搬运坑位/运距/载具/
## 装卸规则/运输计划；载具磨损是物理 sink（车会用坏）。
##
## 规则真相源 tools/org_sim_web/src/sim.js advance ③（裁决 34/53）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")


static func sat_warehouses(state) -> int:
	var n := 0
	for entry in state.city_satellite:
		if String(entry.get("type", "")) == "warehouse":
			n += 1
	return n


static func goods_name(goods_id: String) -> String:
	return String(DB.get_goods(goods_id).get("name_zh", goods_id))


## 某场地堆的运输计划权重：调度在岗且该线被偏重→2，否则 1。
static func plan_weight(state, org_data: Dictionary, goods_id: String, active: bool = false) -> float:
	if not active:
		return 1.0
	var plan := String(org_data.get("settings", {}).get("运输计划", ""))
	if plan.is_empty() or plan == "均匀":
		return 1.0
	return 2.0 if plan.contains(goods_name(goods_id)) else 1.0


static func advance_haul(state, dt: float, mult: float, flow: Dictionary,
		notified: Dictionary) -> void:
	var haulers := 0
	var keeper := false
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var kp: Dictionary = o.get("slots", {}).get("库管", {})
		if not kp.is_empty():
			var inst := String(kp.get("institution", ""))
			if not (kp.get("persons", []) as Array).is_empty() or (not inst.is_empty() and state.members_of(state.org(inst)) > 0):
				keeper = true
		var hp: Dictionary = o.get("slots", {}).get("搬运", {})
		if not hp.is_empty():
			haulers += (hp.get("persons", []) as Array).size()
	if not keeper or haulers <= 0:
		return

	var bulk_first := false
	var plan := ""
	var disp_staffed := false
	var haul_pids: Array = []
	var carts_left := int(state.stock("handcart"))
	var boosted := 0
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		var hp: Dictionary = o.get("slots", {}).get("搬运", {})
		if hp.is_empty():
			continue
		var n := (hp.get("persons", []) as Array).size()
		if String(o.get("settings", {}).get("载具", "")) == "手推车" and n > 0 and carts_left >= 1:
			carts_left -= 1
			boosted += n
		if String(o.get("settings", {}).get("装卸规则", "")) == "大宗优先":
			bulk_first = true
		plan = String(o.get("settings", {}).get("运输计划", ""))
		disp_staffed = (o.get("slots", {}).get("调度", {}).get("persons", []) as Array).size() > 0
		for pid in (hp.get("persons", []) as Array):
			haul_pids.append(String(pid))

	var haul_str := SimProduction.attr_mult(state, haul_pids, "str")
	var sat := sat_warehouses(state)
	var keys: Array = []
	var w_sum := 0.0
	for key in state.buffers.keys():
		var amount := float(state.buffers.get(key, 0.0))
		if amount <= 0.001:
			continue
		var goods_id := String(key).split("|")[1]
		# 只有三类基础原料有收货开关；副产茅草等未登记项默认允许回运
		# （sim intake[key] !== false 口径：未登记 ≠ 关闭）
		if state.intake.has(goods_id) and state.intake[goods_id] == false:
			continue
		keys.append(String(key))
		var w := plan_weight(state, _transport_org(state), goods_id, disp_staffed)
		var dist := (1.0 if sat > 0 else 0.6) if String(key).begins_with("矿洞|") else 1.0
		w_sum += amount * w / dist
	var total_buf := 0.0
	for key in keys:
		total_buf += float(state.buffers.get(key, 0.0))
	if keys.is_empty() or w_sum <= 0.0:
		return
	var move := minf(float(state.knobs.get("haul", 1.2)) * haul_str
			* (float(boosted) * 1.5 + float(haulers - boosted)) * mult * dt, total_buf)
	if move <= 0.0:
		return
	if bulk_first:
		keys.sort_custom(func(a, b): return float(state.buffers.get(a, 0.0)) > float(state.buffers.get(b, 0.0)))
	var remaining := move
	for key in keys:
		var goods_id := String(key).split("|")[1]
		var amount := float(state.buffers.get(key, 0.0))
		var w := plan_weight(state, _transport_org(state), goods_id, disp_staffed)
		var dist := (1.0 if sat > 0 else 0.6) if String(key).begins_with("矿洞|") else 1.0
		var share := minf(remaining, amount) if bulk_first else move * (amount * w / dist) / w_sum
		var disc := float(state.knobs.get("uninfo", 0.5)) if notified.get(key, true) == false else 1.0
		var room: float = state.category_room(String(DB.category_of(goods_id)))
		var moved := minf(minf(share * disc, amount), room)
		if bulk_first:
			remaining -= moved
		state.buffers[key] = amount - moved
		state.add_stock(goods_id, moved)
		flow[goods_id] = float(flow.get(goods_id, 0.0)) + moved
	if boosted > 0:
		state.wear["cart"] = float(state.wear.get("cart", 0.0)) + dt * float(boosted)
		while float(state.wear["cart"]) >= 240.0:
			state.wear["cart"] = float(state.wear["cart"]) - 240.0
			if state.stock("handcart") >= 1.0:
				state.add_stock("handcart", -1.0)
				flow["handcart"] = float(flow.get("handcart", 0.0)) - 1.0
				state.feed.append({"t": state.hours, "text": "一辆手推车损耗报废（木器坊可再产）", "level": "warn"})


static func _transport_org(state) -> Dictionary:
	for oid in state.order:
		var o: Dictionary = state.orgs.get(oid, {})
		if String(o.get("template", "")) == "transport_team":
			return o
	return {}
