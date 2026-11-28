class_name SimConstructionEta
extends RefCounted
## 施工单步与工期估算子域（从 sim_construction 抽出，守行数棘轮）。
##
## **单步**：定活跃环节（未完成、依赖已完、已付料或付得起）→ 按工种并行出力推进一拍。
## 真推进（`advance_construction`，pay_now = true 真扣料）与估算（环节副本空推，
## pay_now = false 只查付不付得起）共用这一份公式——两处各写一遍必然漂移。
##
## **估算口径**（UI 的「约 N 时」与「停：<原因>」都读它）：
## - 只估队首：同时只推进队首一单，排队单返回 `ETA_QUEUED`；
## - 以 `STEP_HOURS` 整步空推，与真推进同一函数同一公式，差别只在环节接续的量化粒度
##   （环节完工后新环节从下一拍起算，与真推进一致）；
## - 材料只查真库存付不付得起、不预支：仓储 / 物流补料不在估算里，所以「现在付不起」
##   ＝这一单现在算不出来，返回 `ETA_BLOCKED`；
## - 任一拍毫无推进（活跃环节全是缺工种或等料）＝之后也不会再动，返回 `ETA_BLOCKED`；
## - 空推超过 `MAX_HOURS` 仍未完工也算不出来（防死循环；现实里没有这么长的单）。
##
## 估算在环节副本上走：不扣真库存、不改进度、不标已付（单测守着这三条）。

const SimOrgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const SimProduction := preload("res://modules/economy/scripts/sim/sim_production.gd")

## 估算步长（游戏小时）：整步空推。真推进按 api 的 0.25 时一拍，两者公式同源，
## 只差环节接续的量化粒度；显示时一律取整到小时，这点差看不出来。
const STEP_HOURS := 1.0
## 空推上限（游戏小时 = 30 天）：正常施工单以「时」计，超过它只可能是口径外的补料
const MAX_HOURS := 24.0 * 30.0
## 现在推不动的单（缺工种 / 等料）
const ETA_BLOCKED := -1.0
## 排队中的单（只估队首）
const ETA_QUEUED := -2.0
## 施工工种（顺序即出力结算序：木匠/瓦匠吃巧 cft、小工吃力气 str）
const TRADES: Array[String] = ["木匠", "瓦匠", "小工"]


# ─────────────────────────── 单步 ────────────────────────────

## 施工单推进一步。真推进与估算共用：pay_now = true 真扣料；false 只把付得起的环节当已付。
## 返回本步推进量（各环节 done 的净增之和；0 = 原地踏步）。
static func step(state, order: Dictionary, crews: Dictionary, dt: float, mult: float,
		pay_now: bool) -> float:
	var phases: Array = order.get("phases", [])
	# 环节开工：依赖没完 = 等前置；料不齐 = 等料（不阻塞其他环节）
	var active: Array = []
	for ph in phases:
		if float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0)):
			continue
		var deps_ok := true
		for dep in (ph.get("deps", []) as Array):
			if not phase_done(phases, String(dep)):
				deps_ok = false
				break
		if not deps_ok:
			continue
		if not bool(ph.get("paid", false)):
			var cost: Dictionary = ph.get("cost", {})
			if not state.can_pay(cost):
				ph["waiting"] = true
				continue
			if pay_now:
				state.pay(cost)
			ph["paid"] = true
			ph["waiting"] = false
		active.append(ph)

	# 按工种并行出力：对应工种无人 = 该环节干瞪眼（nostaff 供 UI 标红）
	var by_trade := {"木匠": [], "瓦匠": [], "小工": []}
	for ph2 in active:
		by_trade[String(ph2.get("trade", "小工"))].append(ph2)
	var gained := 0.0
	for trade in TRADES:
		var list: Array = by_trade[trade]
		var crew: Array = crews.get(trade, [])
		for ph3 in list:
			ph3["nostaff"] = crew.is_empty()
		if list.is_empty() or crew.is_empty():
			continue
		var attr_key := "str" if trade == "小工" else "cft"
		var out := float(crew.size()) * SimProduction.attr_mult(state, crew, attr_key) * mult * dt \
				/ float(list.size())
		for ph4 in list:
			var vol := float(ph4.get("vol", 0.0))
			var before := float(ph4.get("done", 0.0))
			ph4["done"] = before + out
			gained += minf(vol, float(ph4["done"])) - minf(vol, before)
	return gained


## 某环节是否做完（施工环节 DAG 的边；缺这道环节当作没这道前置）
static func phase_done(phases: Array, phase_id: String) -> bool:
	for ph in phases:
		if String(ph.get("id", "")) == phase_id:
			return float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0))
	return true


## 整单是否全完
static func all_done(phases: Array) -> bool:
	for ph in phases:
		if float(ph.get("done", 0.0)) < float(ph.get("vol", 0.0)):
			return false
	return true


static func done_sum(phases: Array) -> float:
	var total := 0.0
	for ph in phases:
		total += minf(float(ph.get("done", 0.0)), float(ph.get("vol", 0.0)))
	return total


# ─────────────────────────── 估算 ────────────────────────────

## 队首施工单预计还要多少游戏小时（含当前拍）。
## 返回 ETA_BLOCKED = 现在推不动（缺工种 / 等料 / 超上限），ETA_QUEUED = 排队中或无此单。
static func estimate_hours(state, order: Dictionary) -> float:
	if order.is_empty():
		return ETA_QUEUED
	if not _is_front(state, order):
		return ETA_QUEUED
	var phases: Array = order.get("phases", [])
	if phases.is_empty():
		return ETA_QUEUED
	if all_done(phases):
		return 0.0
	# 环节副本向前空推：真状态（库存 / 进度 / 付款标记）一点不动
	var sim := {"phases": phases.duplicate(true)}
	var crews := SimOrgs.collect_crews(state)
	var mult: float = state.work_mult()
	var hours := 0.0
	while hours < MAX_HOURS:
		if step(state, sim, crews, STEP_HOURS, mult, false) <= 0.000001:
			return ETA_BLOCKED
		hours += STEP_HOURS
		if all_done(sim["phases"]):
			return hours
	return ETA_BLOCKED


## 是不是队首这一单（只估队首：同时只推进队首一单）。按 id 认单——队列里的字典引用会被
## 页面重建换掉，按引用比对不稳。
static func _is_front(state, order: Dictionary) -> bool:
	var order_id := String(order.get("id", ""))
	for i in (state.build_orders as Array).size():
		if String((state.build_orders[i] as Dictionary).get("id", "")) == order_id:
			return i == 0
	return false
