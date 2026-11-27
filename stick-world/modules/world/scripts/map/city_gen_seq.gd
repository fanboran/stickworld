extends RefCounted
## 城市生成·主街序列规划域（city_gen 管线第 1~3.7 段，由 CityGen.generate 编排）。
## 职责：档位配置解析 → 分区侧位配平 → 各区建筑队列 → 两侧序列拼接
## （浮动建筑插位 / 杂物占格 / 刻意空档 / 前排 2 层补额）。
## 纯静态纯函数：入参状态、出参结果，rng 显式传参（种子驱动，确定性契约）。
## 属主常量：TIERS / ZONE_POOLS / FLOAT_DEFS / TALL2_* / GAP_*。
## 选池受成街规则约束（《建筑规制与模块化拼接》19 §八~九，规则属主 city_gen_street.gd）：
## 同一张卡全排至多 StreetRules.CARD_COPIES_MAX 张，区队列 / 浮动建筑 / 2 层补额三处
## 共用这一份额度——排序那边只管把同卡隔开，这里管不让它多出来。

const StreetRules := preload("res://modules/world/scripts/map/city_gen_street.gd")

## 八档链（§一）。zones 的分区栋数是该档的**上限**（同名卡去重后只会更少）。
## 游戏内按档位表铺的是村B 与 L1 聚落：村B = townlet，l1_settlement_00/06 = town，
## 其余 L1 聚落 = city（hd2d_street_map.gd 的 SETTLEMENT_TIERS 是唯一入口）；玩家主街
## 不按档位铺——街上的楼是聚落经济清单的投影（city_gen_live.gd），只取 townlet 档的
## 街具规则与背景剪影档；hamlet/village/burgh/capital/metropolis 只有出图工位可达。
## zones: 各分区建筑数；admin: 行政阶梯候选（§二，按档升级——取第一张已烘卡：
## hamlet~townlet 议事小屋 → town 镇政厅 → burgh/city 城市政厅（脊上钟楼）→
## capital 总督府 → metropolis 帝国宫殿）；furniture: 街具数（街具组已删、
## 字段暂留不用）。
const TIERS := {
	"hamlet": {"cells": 80, "n": 10, "admin": ["council_hall_w8"],
		"furniture": 4, "zones": {"market": 1, "craft": 1, "living": 3, "production": 1, "storage": 1}},
	"village": {"cells": 96, "n": 14, "admin": ["council_hall_w8"],
		"furniture": 7, "zones": {"market": 2, "craft": 2, "living": 4, "production": 2, "storage": 1}},
	"townlet": {"cells": 112, "n": 16, "admin": ["council_hall_w8"],
		"furniture": 8, "zones": {"market": 2, "craft": 3, "living": 5, "production": 2, "storage": 1}},
	"town": {"cells": 128, "n": 18, "admin": ["town_hall_w12"],
		"furniture": 10, "zones": {"market": 3, "craft": 3, "living": 5, "production": 3, "storage": 1}},
	"burgh": {"cells": 160, "n": 22, "admin": ["town_hall_w16", "town_hall_w12"],
		"furniture": 12, "zones": {"market": 4, "craft": 4, "living": 6, "production": 3, "storage": 2}},
	"city": {"cells": 192, "n": 26, "admin": ["town_hall_w16", "guildhall_w16"],
		"furniture": 13, "zones": {"market": 5, "craft": 4, "living": 8, "production": 4, "storage": 2}},
	"capital": {"cells": 256, "n": 40, "admin": ["governor_palace_w16", "town_hall_w16"],
		"furniture": 18, "zones": {"market": 9, "craft": 8, "living": 14, "production": 6, "storage": 3}},
	"metropolis": {"cells": 384, "n": 60, "admin": ["imperial_palace_w16", "governor_palace_w16"],
		"furniture": 24, "zones": {"market": 13, "craft": 13, "living": 20, "production": 8, "storage": 6}},
}

## 分区 def 池（按级别窗口表《聚落等级与建筑分级》§三取**已烘卡**；运行时按
## card_widths 过滤，未烘的自动跳过——资产侧补烘后即生效，生成器无需改码）。
##
## 写法 = 带权名单：同一张卡重复书写即加权。池长于配额时先洗牌再取前 n 张
## （同档不同 seed 的楼群配比各异）。**同名卡每区只取一张，2 层卡每区至多 2 张；
## 同一张卡全排（两侧合计）至多 2 张**——跨区共用的卡（rowhouse 在市场带与居住带、
## inn_post 在生产带与仓储带）共用全排额度。落选的名额不补不顺延：街不用重复的楼
## 凑长，楼不够多样时宁可街短。
##
## 窗口要点：
##   · 铁匠 3 级封顶：smithy1=Lv1（hamlet~townlet）→ smithy2/3=Lv2（village~city）
##     → smithy4=Lv3（burgh 起）；高档池不再混入同族低级 def；
##   · 上限低族进城消亡：shelter 止于 townlet、hayloft 止于 village、cottage 止于 town；
##   · 民居按层数律升档：hamlet/village 单层茅草-木骨 → townlet 起混入 3 层街屋
##     → town 以 cottage/house 为主并增街屋 → burgh/city 起混入 16 格宽档街屋
##     （rowhouse/townhouse[16]，大城市 2~3 层为主）；村舍 cottage 窗口至 town；
##   · 驿站阶梯：waystation（hamlet~）→ inn_post（town~）→ coach_house（burgh~）；
##   · 仓库 city 起；花店 town 起；行会厅 town 起进市场带（行政位另由 admin 承担；
##     首府/首都换 16 格档）；
##   · 店种立面变体卡（载体 shop[8]，卡内 dress）：肉铺 village 起、裁缝铺/木匠铺
##     townlet 起、书店/珠宝行 town 起（珠宝行为下限高族）、兵器铺/药剂店 burgh 起。
##     店种卡**只进市场带**：店面是纯视觉卡（不物化），而工匠带配额是铁匠/药剂坊
##     的功能实体位（物化成工位宿主）——店面卡占掉工匠带名额，对应工人就没有
##     岗位落点。
##   · 池里新增映射表外的 def（纯视觉）须同步登记 test_city_gen_tiers 的
##     VISUAL_ONLY_DEFS，该套件按此守物化链。
##   · 池里换卡口径：重复格局（不只是名单长度）决定去重后的前排栋数——一换一要连「几张同卡」一起保持，不能把一份重复卡换成两张不同的卡。
const ZONE_POOLS := {
	"hamlet": {
		"core": ["council_hall_w8"],
		"market": ["shop_w8", "shell_thatch_f1_w18_open_stall"],
		"craft": ["shell_thatch_f1_w18_door_forge"],
		"living": ["cottage_w6", "cottage_w8", "house_w8", "house_w16",
			"shell_thatch_f1_w18", "shell_thatch_f1_w20", "shell_thatch_f1_w24"],
		"production": ["barn_w12"],
		"storage": ["shelter_w6"],
	},
	"village": {
		"core": ["council_hall_w8"],
		"market": ["shop_w8", "shop_butchery_w8", "tavern_w12"],
		"craft": ["shell_wood_f2_w18_door_forge", "smithy1_w8"],
		"living": ["house_w16", "house_w8", "house_w8", "cottage_w6", "cottage_w8", "hayloft_w8",
			"shell_thatch_f1_w20", "shell_wood_f1_w18", "shell_wood_f1_w24"],
		"production": ["barn_w12", "windmill_w6", "stable_w12"],
		"storage": ["hayloft_w8", "shelter_w6"],
	},
	"townlet": {
		"core": ["council_hall_w8"],
		"market": ["shop_w8", "shop_butchery_w8", "shop_tailor_w8", "tavern_w12", "bakery_w8",
			"shop_carpenter_w8"],
		"craft": ["shell_wood_f2_w18_door_forge", "smithy1_w8", "alchemy_w8"],
		"living": ["shell_wood_f2_w24", "shell_wood_f1_w20", "townhouse_w12", "rowhouse_w12",
			"cottage_w6", "cottage_w8", "hayloft_w8"],
		"production": ["barn_w12", "stable_w12", "inn_post_w12", "windmill_w6"],
		"storage": ["hayloft_w8", "shelter_w6", "waystation_w8"],
	},
	"town": {
		"core": ["town_hall_w12"],
		"market": ["shop_w8", "shop_books_w8", "shop_jeweller_w8", "bakery_w8", "tavern_w12",
			"flower_shop_w8", "rowhouse_w12", "shop_carpenter_w8", "shell_thatch_f1_w18_open_stall"],
		"craft": ["shell_wood_f2_w18_door_forge", "smithy3_w8", "alchemy_w8"],
		"living": ["townhouse_w12", "rowhouse_w12", "shell_wood_f2_w24", "shell_wood_f3_w20",
			"townhouse_w12", "rowhouse_w12", "cottage_w8"],
		"production": ["inn_post_w12", "barn_w12", "stable_w12", "windmill_w6"],
		"storage": ["waystation_w8"],
	},
	"burgh": {
		"core": ["town_hall_w16"],
		"market": ["rowhouse_w12", "tavern_w12", "bakery_w8", "shop_weapons_w8",
			"shop_apothecary_w8", "shop_books_w8", "flower_shop_w8", "guildhall_w12",
			"shop_carpenter_w8"],
		"craft": ["shell_stone_f2_w24_door_forge", "shell_brick_f3_w24_door_forge", "alchemy_w8",
			"smithy2_w8"],
		"living": ["townhouse_w12", "rowhouse_w12", "house_w16", "house_w8", "townhouse_w12",
			"rowhouse_w12", "rowhouse_w16", "shell_wood_f3_w24", "shell_stone_f2_w24",
			"shell_stone_f3_w20"],
		"production": ["inn_post_w12", "barn_w12", "stable_w12", "coach_house_w12", "windmill_w6"],
		"storage": ["waystation_w8", "inn_post_w12"],
	},
	"city": {
		"core": ["town_hall_w16"],
		"market": ["rowhouse_w12", "tavern_w12", "bakery_w8", "shop_weapons_w8",
			"shop_apothecary_w8", "shop_jeweller_w8", "shop_tailor_w8", "flower_shop_w8",
			"guildhall_w12", "flower_shop_w12", "rowhouse_w16", "shop_carpenter_w8"],
		"craft": ["smithy4_w12", "smithy3_w8", "alchemy_w8", "smithy2_w8"],
		"living": ["townhouse_w12", "rowhouse_w12", "shell_brick_f3_w24", "rowhouse_w16",
			"townhouse_w12", "townhouse_w16", "shell_stone_f3_w24", "shell_brick_f3_w24"],
		"production": ["barn_w12", "stable_w12", "coach_house_w12", "inn_post_w12", "windmill_w6"],
		"storage": ["shell_stone_f2_w24_gate", "inn_post_w12", "waystation_w8"],
	},
	"capital": {
		"core": ["governor_palace_w16"],
		"market": ["rowhouse_w16", "bakery_w8", "tavern_w12", "rowhouse_w12", "shop_books_w8",
			"shop_jeweller_w8", "shop_weapons_w8", "shop_apothecary_w8", "shop_tailor_w8",
			"shop_butchery_w8", "guildhall_w16", "flower_shop_w12", "tavern_w12", "bakery_w8",
			"shop_carpenter_w8"],
		"craft": ["smithy4_w12", "smithy3_w8", "alchemy_w8", "coach_house_w12", "smithy4_w12",
			"alchemy_w8", "coach_house_w16", "smithy3_w8"],
		"living": ["townhouse_w12", "rowhouse_w16", "townhouse_w16", "rowhouse_w12", "house_w16",
			"rowhouse_w16", "townhouse_w12", "rowhouse_w12", "townhouse_w16", "house_w16",
			"rowhouse_w12", "townhouse_w12",
			"shell_brick_f3_w24", "shell_brick_f4_w20", "shell_stone_f4_w24"],
		"production": ["coach_house_w16", "stable_w12", "barn_w12", "inn_post_w16",
			"coach_house_w12", "stable_w12"],
		"storage": ["shell_stone_f2_w24_gate", "inn_post_w12", "waystation_w8",
			"shell_brick_f3_w24_gate"],
	},
	"metropolis": {
		"core": ["imperial_palace_w16"],
		"market": ["rowhouse_w16", "tavern_w12", "flower_shop_w8", "rowhouse_w12", "bakery_w8",
			"guildhall_w16", "tavern_w12", "flower_shop_w12", "rowhouse_w16", "shop_books_w8",
			"shop_jeweller_w8", "rowhouse_w12", "shop_weapons_w8", "shop_apothecary_w8",
			"shop_tailor_w8", "shop_butchery_w8", "tavern_w12", "shop_carpenter_w8"],
		"craft": ["smithy4_w12", "alchemy_w8", "smithy4_w12", "alchemy_w8", "coach_house_w16",
			"smithy4_w12", "barracks_w12", "coach_house_w16"],
		"living": ["townhouse_w12", "rowhouse_w16", "townhouse_w16", "rowhouse_w12", "townhouse_w12",
			"rowhouse_w16", "townhouse_w12", "rowhouse_w12", "townhouse_w16", "rowhouse_w12",
			"townhouse_w12", "rowhouse_w16", "house_w16", "rowhouse_w12", "townhouse_w16",
			"rowhouse_w12", "townhouse_w12", "rowhouse_w16", "townhouse_w12", "house_w16",
			"shell_brick_f4_w24", "shell_brick_f5_w20", "shell_stone_f4_w24"],
		"production": ["barn_w12", "stable_w12", "coach_house_w16", "inn_post_w12", "inn_post_w16",
			"stable_w12", "coach_house_w16"],
		"storage": ["shell_brick_f3_w24_gate", "inn_post_w16", "shell_stone_f2_w24_gate",
			"waystation_w8", "warehouse_w16"],
	},
}

## 浮动建筑（不属分区，随机插位）：教堂（Lv1 礼拜堂 cathedral[8] → town 起 Lv3
## cathedral[16]）/ 修道院 / 法师塔（平行不占级）/ 城防塔。游戏内三档的名单是
## 既有口径，不按窗口往里加市政/科研/宗教/宫殿类——这类体量等级等《建筑规制与
## 模块化拼接》定档后再接；burgh/capital/metropolis 只有出图工位可达（学院/
## 铸币厂/观星台/钟楼/兵营的窗口首现只在那里成立）。
## 同名重复书写 = 该档放 2 座（如首府两座学院、首都两座法师塔）。
const FLOAT_DEFS := {
	"hamlet": ["cathedral_w8", "tower_w6"],
	"village": ["abbey_w24", "cathedral_w8", "mage_tower_w8", "tower_w6"],
	"townlet": ["abbey_w24", "cathedral_w8", "mage_tower_w8", "tower_w6"],
	"town": ["cathedral_w16", "mage_tower_w8", "tower_w6"],
	"burgh": ["cathedral_w16", "mage_tower_w8", "tower_w6", "barracks_w12", "library_w12"],
	"city": ["cathedral_w16", "mage_tower_w8", "tower_w6", "library_w12"],
	"capital": ["cathedral_w16", "mage_tower_w8", "tower_w6", "academy_w12", "academy_w16",
		"mint_w12", "belfry_w6", "observatory_w8"],
	"metropolis": ["cathedral_w16", "abbey_w24", "mage_tower_w8", "mage_tower_w8", "tower_w6",
		"academy_w12", "academy_w16", "mint_w12", "mint_w16", "belfry_w6", "observatory_w8"],
}

## 一格/两格空位：小概率塞入建筑序列的占格空档（不出任何卡）——街景偶尔
## 出现刻意的整格留白（创始人：较小概率随机出现，偶尔两格宽）。
## 识别端在排布域（city_gen_layout 第 4 段按同名字面量比对）：留白落在哪两栋楼
## 之间，那对楼的目标间距就以此为下限——街面的开合由成街规则的间距分布给，
## 留白只兜底不让那对楼贴死。
const GAP_SLOT := "_gap"
const GAP_SLOT_WIDE := "_gap2"
const GAP_SLOT_CHANCE := 0.09
const GAP_SLOT_WIDE_CHANCE := 0.03

## 前排 2 层卡白名单（已烘、立面节奏用；档位可得性由各区池守级别窗口——
## 只对池内已出现的 def 复制补位，不越级引进新 def）。千篇一律一层楼的
## 解法：按档配额保前排 2 层占比（townlet 2 / town 5 / burgh 8 / city 9 /
## capital 14 / metropolis 18，hamlet/village 村貌不上配额）。
## 配额是上限不是指标：补位的卡同受「全排同卡 ≤ 2 张」约束，额度用尽即止。
const TALL2_DEFS := ["tavern", "townhouse", "rowhouse", "inn_post",
	"coach_house", "academy", "mint", "barracks", "library", "guildhall"]
const TALL2_QUOTA := {"townlet": 2, "town": 5, "burgh": 8, "city": 9,
	"capital": 14, "metropolis": 18}


## 档位配置解析（TIERS/ZONE_POOLS 属主在本文件；缺档回退 townlet，
## 编排层 city_gen.gd 经此取 prof/pools，不直查常量）。
static func resolve_profile(tier: String) -> Dictionary:
	return {"prof": TIERS.get(tier, TIERS["townlet"]),
			"pools": ZONE_POOLS.get(tier, ZONE_POOLS["townlet"])}


## 步骤 1+2：分区侧位配平 + 各区建筑队列。
## 返回 {"sides": {zone: -1/0/1}, "queues": {zone: Array[String def]}}。
static func _step_zone_queues(prof: Dictionary, pools: Dictionary,
		widths: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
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
			var zone_cap: int = 2 if TALL2_DEFS.has(d.rsplit("_w", true, 1)[0]) else 1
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
		queues: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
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
				if TALL2_DEFS.has(str(d).rsplit("_w", true, 1)[0]):
					n_tall += 1
		used = _row_usage(tier, widths, queues)
		var guard := 0
		while n_tall < quota and guard < 64:
			guard += 1
			var placed := false
			for z: String in queues:
				for d: String in queues[z]:
					if TALL2_DEFS.has(d.rsplit("_w", true, 1)[0]) \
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
