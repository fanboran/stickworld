extends RefCounted
## 城市生成·主街序列规划域（city_gen 管线第 1~3.7 段，由 CityGen.generate 编排）。
## 职责：档位配置解析 → 分区侧位配平 → 各区建筑队列 → 两侧序列拼接
## （浮动建筑插位 / 杂物占格 / 刻意空档 / 前排 2 层补额）。
## 纯静态纯函数：入参状态、出参结果，rng 显式传参（种子驱动，确定性契约）。
## 属主常量在 city_gen_seq_tables.gd（子域助手，同目录）：TIERS / ZONE_POOLS /
## FLOAT_DEFS / TALL2_* / GAP_*——本文件原样转出，调用方名字不变。
## 选池受成街规则约束（《建筑规制与模块化拼接》19 §八~九，规则属主 city_gen_street.gd）：
## 同一张卡全排至多 StreetRules.CARD_COPIES_MAX 张，区队列 / 浮动建筑 / 2 层补额三处
## 共用这一份额度——排序那边只管把同卡隔开，这里管不让它多出来。

const StreetRules := preload("res://modules/world/scripts/map/city_gen_street.gd")

const Tables := preload("res://modules/world/scripts/map/city_gen_seq_tables.gd")

## 属主在 city_gen_seq_tables（纯数据 + is_tall2）；这里原样转出，调用方（city_gen / 套件）名字不变。
const TIERS := Tables.TIERS
const ZONE_POOLS := Tables.ZONE_POOLS
const FLOAT_DEFS := Tables.FLOAT_DEFS
const GAP_SLOT := Tables.GAP_SLOT
const GAP_SLOT_WIDE := Tables.GAP_SLOT_WIDE
const GAP_SLOT_CHANCE := Tables.GAP_SLOT_CHANCE
const GAP_SLOT_WIDE_CHANCE := Tables.GAP_SLOT_WIDE_CHANCE
const TALL2_DEFS := Tables.TALL2_DEFS
const TALL2_QUOTA := Tables.TALL2_QUOTA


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
	# 两侧首楼与它必不同卡。落选的名额不补、不顺延——分区配额是上限，栋数不靠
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


## 全排已取卡数（区队列合计；行政卡记满额——与 _step_zone_queues 同一口径）：
## 浮动建筑与 2 层补额插入前查它，别把同卡加到 CARD_COPIES_MAX 张以上
static func _row_usage(tier: String, widths: Dictionary, queues: Dictionary) -> Dictionary:
	var used: Dictionary = {}
	for z: String in queues:
		for d: String in queues[z]:
			used[d] = int(used.get(d, 0)) + 1
	for a: String in TIERS.get(tier, TIERS["townlet"])["admin"]:
		if widths.has(a):
			used[a] = StreetRules.CARD_COPIES_MAX
			break
	return used


## 步骤 3~3.7：两侧序列拼接 + 浮动建筑随机插位（未烘过滤）+ 杂物占格/
## 刻意空档 + 前排 2 层配额补位。
## 返回 {"seq": {-1/1: PackedStringArray}, "clutter": {杂物def: true}}。
static func _step_build_sequences(tier: String, pools: Dictionary,
		widths: Dictionary, prop_set: Dictionary, sides: Dictionary,
		queues: Dictionary, rng: RandomNumberGenerator, meta: Dictionary = {}) -> Dictionary:
	# ── 3. 两侧序列拼接 + 浮动建筑随机插位（未烘过滤）─────────────────
	var seq := {-1: PackedStringArray(), 1: PackedStringArray()}
	# queues 键序 = 步骤 1 的分区洗牌序（Dictionary 保插入序），与原实现遍历
	# zones 数组逐位同序，rng 调用序列不变
	for z: String in queues:
		var target: int = int(sides[z])
		if target == 0:
			target = -1 if rng.randf() < 0.5 else 1
		for d: String in queues[z]:
			seq[target].append(d)
	var float_list: Array = []
	for d: String in FLOAT_DEFS.get(tier, []):
		float_list.append(d)
	for d: String in ZONE_POOLS.get(tier, {}).get("float_extra", []):
		if widths.has(d):
			float_list.append(d)
	# 全排同卡额度：浮动建筑先查后插（浮动卡不进分区池，正常只有名单里写了两次的
	# 同名卡才会触到额度）
	var used := _row_usage(tier, widths, queues)
	for d: String in float_list:
		if not widths.has(d):
			continue
		if int(used.get(d, 0)) >= StreetRules.CARD_COPIES_MAX:
			continue
		used[d] = int(used.get(d, 0)) + 1
		var side2: int = -1 if rng.randf() < 0.5 else 1
		var at: int = rng.randi_range(0, seq[side2].size())
		seq[side2].insert(at, d)

	# ── 3.5 建筑间杂物（占格件，创始人定案）：与建筑同 Z 的杂物默认占水平
	#     格——塞入所属分区侧序列的随机位置段，随建筑一起整格排布推挤；
	#     随机插入位让空档分布不均（偶尔空一格自然出现）。未烘卡跳过。
	#     2026-09-16 创始人定案"小件全撤"：杂物缩回仓储/生产两带（箱桶麻袋
	#     /草垛柴堆料槽——都是撑得起两格以上槽位的体量件），盆/筐/花箱等
	#     又矮又小的不上街。
	var clutter_defs := {
		"storage": ["crate", "barrel", "sack_stack"],
		"production": ["haystack", "log_pile", "trough"],
	}
	var clutter_per_zone: int = 1 if tier in ["hamlet", "village", "townlet"] else 2
	var clutter_all: Dictionary = {}
	for z: String in clutter_defs:
		var side3: int = int(sides.get(z, 0))
		if side3 == 0:
			side3 = -1 if rng.randf() < 0.5 else 1
		var lst: Array = (clutter_defs[z] as Array).duplicate()
		_shuffle_rng(lst, rng)
		var taken := 0
		for d: String in lst:
			if taken >= clutter_per_zone:
				break
			if not prop_set.is_empty() and not prop_set.has(d):
				continue
			clutter_all[d] = true
			seq[side3].insert(rng.randi_range(0, seq[side3].size()), d)
			taken += 1
	# 一格/两格空位：从尾向头插（插入不扰动未遍历下标），每位置小概率出空档
	for gap_side: int in [-1, 1]:
		var gi2: int = int(seq[gap_side].size()) - 1
		while gi2 >= 0:
			var r: float = rng.randf()
			if r < GAP_SLOT_WIDE_CHANCE:
				seq[gap_side].insert(gi2, GAP_SLOT_WIDE)
			elif r < GAP_SLOT_WIDE_CHANCE + GAP_SLOT_CHANCE:
				seq[gap_side].insert(gi2, GAP_SLOT)
			gi2 -= 1

	# ── 3.7 前排 2 层配额（创始人：主街别千篇一律一层楼）：配额按档取
	#     （TALL2_QUOTA），缺额从已有 2 层卡的区队列复制补位——只补还有全排额度
	#     的卡（每张最多补到第 2 张），逐张轮着补到配额为止；额度用尽时差多少
	#     就差多少，配额是上限不是指标。池内无 2 层卡（hamlet/village）不动。
	var quota: int = int(TALL2_QUOTA.get(tier, 0))
	if quota > 0:
		var n_tall := 0
		for s: int in [-1, 1]:
			for d: String in seq[s]:
				if is_tall2(str(d), meta):
					n_tall += 1
		used = _row_usage(tier, widths, queues)
		var guard := 0
		while n_tall < quota and guard < 64:
			guard += 1
			var placed := false
			for z: String in queues:
				for d: String in queues[z]:
					if is_tall2(d, meta) \
							and int(used.get(d, 0)) < StreetRules.CARD_COPIES_MAX:
						var side4: int = int(sides.get(z, -1))
						if side4 == 0:
							continue
						seq[side4].append(d)
						used[d] = int(used.get(d, 0)) + 1
						n_tall += 1
						placed = true
						break
				if placed:
					break
			if not placed:
				break
	return {"seq": seq, "clutter": clutter_all}


## 种子驱动洗牌（Fisher-Yates）：替代 Array.shuffle()——后者用全局随机源，
## 不吃 rng.seed，会破坏生成器的确定性契约
static func _shuffle_rng(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
