class_name SimLogistics
extends RefCounted
## 产地到仓库的拉动运输。每个搬运者独占一趟，货物只在装卸时转账。
const HAND_CAP := 10.0
const CART_CAP := 50.0
const CART_LIFE := 240.0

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


static func keeper_staffed(state, slots: Dictionary) -> bool:
	var keeper: Dictionary = slots.get("库管", {})
	var office := String(keeper.get("institution", ""))
	return not keeper.get("persons", []).is_empty() or (
			not office.is_empty() and state.members_of(state.org(office)) > 0)


static func advance_haul(state, dt: float, mult: float, flow: Dictionary,
		notified: Dictionary) -> void:
	var crew := {}
	var staffed := false
	for oid in state.order:
		var org: Dictionary = state.org(oid)
		var slots: Dictionary = org.get("slots", {})
		if keeper_staffed(state, slots):
			staffed = true
		for pid in slots.get("搬运", {}).get("persons", []):
			if not state.person(pid).is_empty():
				crew[pid] = org

	# 先清理撤岗/换队的委托，再计算这一步真正可用的车和库容。
	var reserved := {}
	var pending := {}
	var carts := int(state.stock("handcart"))
	for pid in state.haul_jobs.keys():
		var job: Dictionary = state.haul_jobs[pid]
		if not crew.has(pid) or crew[pid].id != job.org_id or state.building_by_id(job.destination).is_empty():
			cancel(state, pid)
			continue
		if job.cart:
			carts -= 1
		if job.phase == "pickup":
			pending[job.source] = float(pending.get(job.source, 0.0)) + float(job.reserved)
		var category := String(DB.category_of(job.goods))
		reserved[category] = float(reserved.get(category, 0.0)) + float(job.reserved)
	if not staffed or mult <= 0 or dt <= 0:
		return
	for pid in crew:
		var job: Dictionary = state.haul_jobs.get(pid, {})
		if job.is_empty():
			job = _dispatch(state, crew[pid], reserved, pending, carts > 0, notified)
			if job.is_empty():
				continue
			state.haul_jobs[pid] = job
			if job.cart:
				carts -= 1
	# 同一拍先派完所有委托，再移动装卸。否则先到者扣货后又会被未提货预留扣第二次。
	for pid in crew:
		var job: Dictionary = state.haul_jobs.get(pid, {})
		if job.is_empty():
			continue
		var speed := SimProduction.attr_mult(state, [pid], "str") * mult
		speed *= float(state.knobs.get("haul", 1.2)) / 1.2
		_advance_trip(state, pid, job, dt, speed, flow)


static func cancel(state, pid: String) -> void:
	var job: Dictionary = state.haul_jobs.get(pid, {})
	if job.is_empty():
		return
	# 撤销未交付数量，原堆可能已被其他搬运者取空。
	if float(job.amount) > 0:
		state.buffers[job.source] = float(state.buffers.get(job.source, 0.0)) + float(job.amount)
	state.haul_jobs.erase(pid)


static func _dispatch(state, org: Dictionary, reserved: Dictionary, pending: Dictionary, cart_free: bool,
		notified: Dictionary) -> Dictionary:
	var settings: Dictionary = org.get("settings", {})
	var bulk: bool = settings.get("装卸规则", "") == "大宗优先"
	var planned: bool = not org.slots.get("调度", {}).get("persons", []).is_empty()
	var best := {}
	var best_score := 0.0
	var keys: Array = state.buffers.keys()
	keys.sort()
	for key in keys:
		var amount := float(state.buffers[key]) - float(pending.get(key, 0.0))
		if amount <= 0.001:
			continue
		var goods := String(key).get_slice("|", 1)
		if not state.intake.get(goods, true):
			continue
		var category := String(DB.category_of(goods))
		var room: float = state.category_room(category) - float(reserved.get(category, 0.0))
		if room <= 0.001:
			continue
		var dest := _warehouse(state, category)
		if dest.is_empty():
			continue
		var distance := 1.0 / 0.6 if String(key).begins_with("矿洞|") and sat_warehouses(state) == 0 else 1.0
		var info := 1.0 if notified.get(key, true) else float(state.knobs.get("uninfo", 0.5))
		if info <= 0.0:
			continue
		var score := amount
		if not bulk:
			# 均运按各线累积的调度额度轮转，避免大堆持续产出饿死小堆。
			score = _credit(org, key, amount * plan_weight(state, org, goods, planned) * info / distance)
		if score <= best_score:
			continue
		best_score = score
		var cart: bool = cart_free and settings.get("载具", "") == "手推车" and minf(room, amount) > HAND_CAP
		best = {"org_id": org.id, "source": key, "goods": goods, "destination": dest,
			"amount": 0.0, "reserved": minf(minf(room, amount), CART_CAP if cart else HAND_CAP),
			"cart": cart, "phase": "pickup", "remaining": distance / info, "distance": distance}
	if not best.is_empty():
		if not bulk:
			org.haul_credit[best.source] = 0.0
		var cat := String(DB.category_of(best.goods))
		reserved[cat] = float(reserved.get(cat, 0.0)) + float(best.reserved)
		pending[best.source] = float(pending.get(best.source, 0.0)) + float(best.reserved)
	return best


static func _credit(org: Dictionary, key: String, value: float) -> float:
	if not org.has("haul_credit"):
		org["haul_credit"] = {}
	org.haul_credit[key] = float(org.haul_credit.get(key, 0.0)) + value
	return float(org.haul_credit[key])


static func _warehouse(state, category: String) -> String:
	for building in state.buildings_of_type("warehouse"):
		var accepts: Array = building.get("accepts", [])
		if building.get("operational", true) and (accepts.is_empty() or category in accepts):
			return String(building.id)
	return ""


static func _advance_trip(state, pid: String, job: Dictionary, dt: float, speed: float, flow: Dictionary) -> void:
	if speed <= 0:
		return
	var travel := minf(dt, float(job.remaining) / speed)
	job.remaining = maxf(0.0, float(job.remaining) - travel * speed)
	if job.cart:
		_wear(state, travel, flow)
	if float(job.remaining) > 0.000001:
		return
	if job.phase == "pickup":
		var available := float(state.buffers.get(job.source, 0.0))
		var load := minf(available, float(job.reserved))
		if load <= 0.0 or not state.intake.get(job.goods, true):
			cancel(state, pid)
			return
		state.buffers[job.source] = available - load
		job.amount = load
		job.reserved = load
		job.phase = "deliver"
		job.remaining = float(job.distance)
		if dt > travel:
			_advance_trip(state, pid, job, dt - travel, speed, flow)
	else:
		# 入库前再核一次。其它生产可能已用完当初的余量，未卸完的部分留在身上。
		var room: float = state.category_room(String(DB.category_of(job.goods)))
		var moved := minf(room, float(job.amount))
		if moved <= 0.0:
			return
		state.add_stock(job.goods, moved)
		# 只记本次真正卸下的部分，后续卸货另记；撤编退货不生成回执。
		state.recent_receipts.push_front({"goods": job.goods, "amount": moved, "cart": job.cart,
				"name": state.person(pid).get("name", pid), "at": state.hours})
		if state.recent_receipts.size() > 4:
			state.recent_receipts.pop_back()
		flow[job.goods] = float(flow.get(job.goods, 0.0)) + moved
		job.amount = float(job.amount) - moved
		job.reserved = job.amount
		if float(job.amount) <= 0:
			state.haul_jobs.erase(pid)


static func _wear(state, hours: float, flow: Dictionary) -> void:
	state.wear.cart = float(state.wear.get("cart", 0.0)) + hours
	while float(state.wear.cart) >= CART_LIFE:
		state.wear.cart -= CART_LIFE
		if state.stock("handcart") >= 1.0:
			state.add_stock("handcart", -1.0)
			flow["handcart"] = float(flow.get("handcart", 0.0)) - 1.0
			state.feed.append({"t": state.hours, "text": "一辆手推车损耗报废（木器坊可再产）", "level": "warn"})
