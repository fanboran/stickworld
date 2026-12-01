extends RefCounted
## 城市生成·前排需求域（city_gen 管线第 1~3 段，由 CityGen.generate 编排）。
## 职责：档位配置解析 → 分区侧位配平 → 各区建筑队列 → **需求序列**（街序的卡名列表）。
##
## 需求 = 这一档真正需要的功能建筑（区队列 + 浮动建筑 + 行政厅），按街序从最左到
## 最右排列。**只出功能建筑**：不补装饰、不补空档、不按 2 层配额复制凑数——街上有多
## 少栋由需求决定，街长再由楼排完的跨度决定（生成器契约见 city_gen_layout）。
## 数量上限 `INGAME_FRONT_CAP` 是需求上限（不是长度目标），超了从两翼外侧丢楼。
## 经济 / 人口需求表接 `CityGen.generate(front_demand=...)` 同一个接口；本域只提供
## 档位默认需求（NPC 城 / 村B / 出图工位）。
##
## 纯静态纯函数：入参状态、出参结果，rng 显式传参（种子驱动，确定性契约）。
## 属主常量在 city_gen_seq_tables.gd（子域助手，同目录）：TIERS / ZONE_POOLS /
## FLOAT_DEFS / INGAME_FRONT_CAP / TALL2_*——本文件原样转出，调用方名字不变。
## 选池受成街规则约束（《建筑规制与模块化拼接》19 §八~九，规则属主 city_gen_street.gd）：
## 同一张卡每区至多 StreetRules.CARD_COPIES_MAX 张，区队列共用这一份额度。

const StreetRules := preload("res://modules/world/scripts/map/city_gen_street.gd")
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")

const Tables := preload("res://modules/world/scripts/map/city_gen_seq_tables.gd")

## 属主在 city_gen_seq_tables（纯数据 + is_tall2）；这里原样转出，调用方（city_gen / 套件）名字不变。
const TIERS := Tables.TIERS
const ZONE_POOLS := Tables.ZONE_POOLS
const FLOAT_DEFS := Tables.FLOAT_DEFS
const INGAME_FRONT_CAP := Tables.INGAME_FRONT_CAP
const PASSAGE_SLOT := Tables.PASSAGE_SLOT
const TALL2_DEFS := Tables.TALL2_DEFS


## 2 层街屋判定（实现在 tables，见那里的口径）；行数棘轮拆表后这里只留转出。
static func is_tall2(card: String, meta: Dictionary = {}) -> bool:
	return Tables.is_tall2(card, meta)


## 档位配置解析（表属主在 city_gen_seq_tables；缺档回退 townlet，
## 编排层 city_gen.gd 经此取 prof/pools，不直查常量）。
static func resolve_profile(tier: String) -> Dictionary:
	return {"prof": TIERS.get(tier, TIERS["townlet"]),
			"pools": ZONE_POOLS.get(tier, ZONE_POOLS["townlet"])}


## 步骤 1+2：分区侧位配平 + 各区建筑队列。
## 返回 {"sides": {zone: -1/0/1}, "queues": {zone: Array[String def]}}。
static func _step_zone_queues(prof: Dictionary, pools: Dictionary,
		widths: Dictionary, rng: RandomNumberGenerator, meta: Dictionary = {}) -> Dictionary:
	# ── 1. 分区 → 侧位（随机序 + 轻量配平，非镜像）────────────────────
	# 洗牌必须走 rng（种子驱动）——Array.shuffle() 用全局随机源，会让
	# 同种子每次进城街区侧位重排，"确定性种子→多局尽量一致"契约即破。
	var zones: Array = ["market", "craft", "living", "production", "storage"]
	_shuffle_rng(zones, rng)
	var sides: Dictionary = {}
	var load := {-1: 0.0, 1: 0.0}
	for z: String in zones:
		var n: int = int(prof["zones"].get(z, 0))
		if n <= 0:
			sides[z] = 0
			continue
		var zload := 0.0
		for i in n:
			zload += float(widths.get(str(pools[z][i % pools[z].size()]), 8.0))
		var s := -1 if float(load[-1]) <= float(load[1]) else 1
		sides[z] = s
		load[s] = float(load[s]) + zload

	# ── 2. 各区塞够建筑（未烘卡过滤 + 同卡限量）
	# 池长于配额 → 先洗牌再取前 n 张（按池内重复数加权的不放回抽样：同档不同
	# seed 的楼群配比各异）；池不长于配额 → 按书写序循环。同名卡每区只取一张，
	# 2 层卡（TALL2_DEFS）每区至多 2 张；同一张卡全排至多 StreetRules.CARD_COPIES_MAX
	# 张——跨区共用的卡共用额度，先到的区先用。行政卡占满额度：街心那一栋全排唯一，
	# 两侧首楼与它必不同卡。落选的名额不补、不顺延——分区配额是需求上限，栋数不靠
	# 重复同名卡凑。
	var used: Dictionary = {}   # 卡 → 全排已取张数
	for a: String in prof["admin"]:
		if widths.has(a):
			used[a] = StreetRules.CARD_COPIES_MAX
			break
	var queues: Dictionary = {}
	for z: String in zones:
		var defs: Array = []
		var n: int = int(prof["zones"].get(z, 0))
		var src: Array = pools[z]
		if src.size() > n:
			src = src.duplicate()
			_shuffle_rng(src, rng)
		for i in n:
			var d: String = str(src[i % src.size()])
			var zone_cap: int = 2 if is_tall2(d, meta) else 1
			if not widths.has(d) or defs.count(d) >= zone_cap \
					or int(used.get(d, 0)) >= StreetRules.CARD_COPIES_MAX:
				continue
			defs.append(d)
			used[d] = int(used.get(d, 0)) + 1
		if defs.is_empty():
			defs.append("house_w8")   # 池全未烘兜底（民居通用填充件）
		_shuffle_rng(defs, rng)
		queues[z] = defs
	return {"sides": sides, "queues": queues}


## 步骤 3：需求序列（街序：最左 → 最右的卡名列表）。
## 组成 = 左翼（由外向内）+ 行政厅 + 右翼（由内向外），两翼各自过成街规则排序
## （相邻不同卡 / 层数台阶 / 不同宽），浮动建筑（教堂 / 法师塔 / 兵营等不属分区
## 的地标）随机侧插位。**不补装饰、不补空档、不按配额复制补位**。
## 数量超过该档需求上限时从较长一翼的外侧丢楼（上限是约束不是目标）。
## widths/meta 缺省时延迟取卡库（不用 const preload：city_gen 预载本文件，常量互引成环）。
static func demand_for_tier(tier: String, seed_v: int = 0, widths: Dictionary = {},
		meta: Dictionary = {}) -> Array:
	if widths.is_empty() or meta.is_empty():
		var gen: GDScript = load("res://modules/world/scripts/map/city_gen.gd")
		if widths.is_empty():
			widths = gen.card_widths()
		if meta.is_empty():
			meta = gen.card_meta()
	var conf := resolve_profile(tier)
	var prof: Dictionary = conf["prof"]
	var pools: Dictionary = conf["pools"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var zq: Dictionary = _step_zone_queues(prof, pools, widths, rng, meta)
	var sides: Dictionary = zq["sides"]
	var queues: Dictionary = zq["queues"]

	# 各区队列按侧位拼两翼（区队列整体进同一侧；侧位 0 的随机分一侧）
	var wings := {-1: [], 1: []}
	for z: String in queues:
		var s := int(sides.get(z, 0))
		if s == 0:
			s = -1 if rng.randf() < 0.5 else 1
		for d: String in queues[z]:
			(wings[s] as Array).append({"card": d, "zone": z})

	# 行政厅：当级候选的第一张已烘卡（§二）；占全排同卡额度，两侧首楼与它必不同卡
	var admin := ""
	for d: String in prof["admin"]:
		if widths.has(d):
			admin = d
			break

	# 浮动建筑：不属分区的地标，随机侧随机插位（同名重复书写 = 该档放 2 座）
	var float_count: Dictionary = {}
	if admin != "":
		float_count[admin] = StreetRules.CARD_COPIES_MAX
	for d: String in FLOAT_DEFS.get(tier, []):
		if not widths.has(d):
			continue
		if int(float_count.get(d, 0)) >= StreetRules.CARD_COPIES_MAX:
			continue
		float_count[d] = int(float_count.get(d, 0)) + 1
		var fs: int = -1 if rng.randf() < 0.5 else 1
		(wings[fs] as Array).insert(rng.randi_range(0, (wings[fs] as Array).size()),
				{"card": d, "zone": "float"})

	# 需求上限：超了从较长一翼的外侧丢楼（wing 内序 = 街心 → 外，外侧是尾部）
	var cap := int(INGAME_FRONT_CAP.get(tier, 0))
	if cap > 0:
		var budget: int = cap - (1 if admin != "" else 0)
		var left: Array = wings[-1]
		var right: Array = wings[1]
		while left.size() + right.size() > budget:
			if left.size() >= right.size() and not left.is_empty():
				left.pop_back()
			elif not right.is_empty():
				right.pop_back()
			else:
				break

	# 两翼各自过成街规则排序（段内重排；prev = 街心行政卡，首楼不与它同卡）
	var attrs_of := func(card: String) -> Dictionary:
		return Cards.attrs(card, meta.get(card, {}))
	var left_o: Array = StreetRules.order(wings[-1], attrs_of, admin)
	var right_o: Array = StreetRules.order(wings[1], attrs_of, admin)

	# 街序：左翼由外向内（order 是街心 → 外，反转）+ 行政厅 + 右翼由内向外
	var demand: Array = []
	for i in range(left_o.size() - 1, -1, -1):
		demand.append(str(left_o[i]["card"]))
	if admin != "":
		demand.append(admin)
	for it: Dictionary in right_o:
		demand.append(str(it["card"]))
	return demand


## 种子驱动洗牌（Fisher-Yates）：替代 Array.shuffle()——后者用全局随机源，
## 不吃 rng.seed，会破坏生成器的确定性契约
static func _shuffle_rng(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
