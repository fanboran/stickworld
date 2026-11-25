class_name SimGearQuality
extends RefCounted
## 装备品质台账（经济产线 → 出库实例化）——品质三档的制造端真相源。
##
## 经济台账 stocks 是 `{goods_id: float}`，按货物记账、不区分个体（设计：
## docs/技术/架构/武器装备与个人库存.md §3.5）。品质单独记在本台账
## `state.gear_quality = {goods_id: {"1": 件数, "2": 件数, "3": 件数}}`
## （浮点，随产出累计），出库瞬间（征募/守军投影/掉落生成）按台账戳到
## 物品条目/个体 loadout——仓库里同 def 不同 qual 可并存。
##
## 产线品质规则（材料配比 + 工序质量，只用既有可消费数据，不新造资源种类）：
##   score = 工序手艺系数(cft) - 1.0
##         + 0.08 × 完整工序链（≥2 道 WIP 链且全槽在编）
##         + 0.08 × 精料路线（锻造坊「铁锭优先」且锻打槽在编——铁锭 vs 铁水）
##   score < 0.06 → 1 普通；< 0.16 → 2 精良；否则 3 上乘
## 直觉：同样是铁剑，全工序开满、用精铁锭、匠人手艺高的那批出上乘；
## 缺工序/用铁水的批次出普通。木器坊（弓/盾）无 WIP 链与精料路线，品质
## 只由匠人手艺决定。
##
## 台账与 stocks 的漂移自愈：任何其他通道消耗铁剑（建造/军械磨损等）不会
## 逐笔通知本台账，故 take/clamp 前按当前库存把台账总量裁到 ≤ 库存，多出的
## 部分从低品质开始抹掉（保上乘）。台账只是"出库品质分布"的近似记录，
## 不参与经济结算。

const ItemsApi := preload("res://modules/items/api.gd")
const SimProductionScript := preload("res://modules/economy/scripts/sim/sim_production.gd")

## 品质档字符串键（JSON 往返后数字键统一变字符串；台账内部只用字符串键）
const QUAL_KEYS: Array[String] = ["1", "2", "3"]

## 完整工序链加值
const FULL_CHAIN_BONUS: float = 0.08
## 精料路线加值
const REFINED_BONUS: float = 0.08
## 精良门槛 / 上乘门槛（score 从手艺系数 -1.0 起算）
const FINE_THRESHOLD: float = 0.06
const MASTER_THRESHOLD: float = 0.16


## 是否产线装备货物（铁剑/铁矛/木弓/木盾）
static func is_gear(goods_id: String) -> bool:
	return ItemsApi.item_id_for_goods(goods_id) != &""


## 产出记账：SimFactory 每道工序 out_city 出装备时调用（amount 可为浮点，
## 分多拍累计；出库时按整件取）。
static func note_produced(state, org_data: Dictionary, step: Dictionary,
		persons: Array, goods_id: String, amount: float) -> void:
	if amount <= 0.0 or not is_gear(goods_id):
		return
	var qual: int = quality_of_production(state, org_data, step, persons)
	var bag: Dictionary = _bucket(state, goods_id)
	bag[str(qual)] = float(bag.get(str(qual), 0.0)) + amount
	_clamp(state, goods_id)


## 本批产出的品质档（纯规则，单测可直调）
static func quality_of_production(state, org_data: Dictionary, step: Dictionary,
		persons: Array) -> int:
	var craft: float = SimProductionScript.attr_mult(state, persons, "cft")
	var score: float = craft - 1.0
	var chain: Array = _chain_steps(org_data, String(step.get("name", "")))
	if chain.size() >= 2 and _chain_staffed(org_data, chain):
		score += FULL_CHAIN_BONUS
	if _refined_route(org_data):
		score += REFINED_BONUS
	if score >= MASTER_THRESHOLD:
		return ItemQuality.MASTER
	if score >= FINE_THRESHOLD:
		return ItemQuality.FINE
	return ItemQuality.NORMAL


## 出库取一件：返回该件品质（1~3）。台账无货/库存无货 → 普通（旧档/自举本金）。
## 先扣低品质档（普通先出库，上乘留库）。
static func take_one(state, goods_id: String) -> int:
	if not is_gear(goods_id):
		return ItemQuality.NORMAL
	_clamp(state, goods_id)
	var bag: Dictionary = _bucket(state, goods_id)
	for key in QUAL_KEYS:
		if float(bag.get(key, 0.0)) >= 1.0 - 0.0001:
			bag[key] = float(bag[key]) - 1.0
			if float(bag[key]) <= 0.0001:
				bag.erase(key)
			return int(key)
	# 碎量（多拍累计未满整件）：按档位从低到高拼出 1 件，返回首个被扣档
	var need: float = 1.0
	var first: int = ItemQuality.NORMAL
	for key in QUAL_KEYS:
		var have: float = float(bag.get(key, 0.0))
		if have <= 0.0001:
			continue
		if first == ItemQuality.NORMAL:
			first = int(key)
		var cut: float = minf(have, need)
		need -= cut
		bag[key] = have - cut
		if float(bag[key]) <= 0.0001:
			bag.erase(key)
		if need <= 0.0001:
			break
	return first


## 台账总量（测试/调试查询；只读，不创建空桶）
static func total_of(state, goods_id: String) -> float:
	var bag: Dictionary = _read_bucket(state, goods_id)
	var total: float = 0.0
	for key in bag:
		total += float(bag[key])
	return total


## 台账按品质分布快照（qual → 件数；测试/调试查询）
static func distribution(state, goods_id: String) -> Dictionary:
	var out: Dictionary = {}
	var bag: Dictionary = _read_bucket(state, goods_id)
	for key in QUAL_KEYS:
		var n: float = float(bag.get(key, 0.0))
		if n > 0.0001:
			out[int(key)] = n
	return out


# ─────────────────────────────── 内部 ────────────────────────────────

## 台账桶（缺省建空；state 由 SettlementState/new 提供——写路径专用）
static func _bucket(state, goods_id: String) -> Dictionary:
	if not (state.gear_quality as Dictionary).has(goods_id):
		state.gear_quality[goods_id] = {}
	return state.gear_quality[goods_id]


## 只读桶查询（无记录返回空字典，不落空键）
static func _read_bucket(state, goods_id: String) -> Dictionary:
	return (state.gear_quality as Dictionary).get(goods_id, {})


## 台账总量不得超过当前库存：多出的部分从低品质开始抹掉（保上乘）。
static func _clamp(state, goods_id: String) -> void:
	if not (state.gear_quality as Dictionary).has(goods_id):
		return
	var bag: Dictionary = state.gear_quality[goods_id]
	var excess: float = total_of(state, goods_id) - float(state.stock(goods_id))
	while excess > 0.0001:
		var cut_any: bool = false
		for key in QUAL_KEYS:
			var have: float = float(bag.get(key, 0.0))
			if have <= 0.0001:
				continue
			var cut: float = minf(have, excess)
			bag[key] = have - cut
			excess -= cut
			cut_any = true
			if float(bag[key]) <= 0.0001:
				bag.erase(key)
			if excess <= 0.0001:
				break
		if not cut_any:
			break
	if bag.is_empty():
		state.gear_quality.erase(goods_id)


## 目标工序的 WIP 链（含自身；按 org.steps 顺序向前追溯 wip_in ↔ 前道 wip）
static func _chain_steps(org_data: Dictionary, step_name: String) -> Array:
	var steps: Array = org_data.get("steps", [])
	var idx: int = -1
	for i in steps.size():
		if String((steps[i] as Dictionary).get("name", "")) == step_name:
			idx = i
			break
	if idx < 0:
		return []
	var chain: Array = [steps[idx]]
	var i: int = idx
	while i > 0:
		var wip_in := String((steps[i] as Dictionary).get("wip_in", ""))
		if wip_in.is_empty():
			break
		var prev: Dictionary = steps[i - 1]
		if String(prev.get("wip", "")) != wip_in:
			break
		chain.append(prev)
		i -= 1
	return chain


## 工序链是否全槽在编（链上每道工序的同名槽都有人）
static func _chain_staffed(org_data: Dictionary, chain: Array) -> bool:
	for st in chain:
		if not _step_staffed(org_data, String((st as Dictionary).get("name", ""))):
			return false
	return true


static func _step_staffed(org_data: Dictionary, step_name: String) -> bool:
	var slot: Dictionary = (org_data.get("slots", {}) as Dictionary).get(step_name, {})
	return not (slot.get("persons", []) as Array).is_empty()


## 精料路线：锻造坊有「锻打」精料替代（alt_city）且设置为铁锭优先、锻打槽在编
static func _refined_route(org_data: Dictionary) -> bool:
	if String(org_data.get("settings", {}).get("锻打原料", "")) != "铁锭优先":
		return false
	for st in org_data.get("steps", []):
		var d: Dictionary = st
		if String(d.get("name", "")) != "锻打":
			continue
		if (d.get("alt_city", {}) as Dictionary).is_empty():
			return false
		return _step_staffed(org_data, "锻打")
	return false
