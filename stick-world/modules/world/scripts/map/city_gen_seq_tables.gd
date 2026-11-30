# -*- coding: utf-8 -*-
"""城市生成·主街序列规划的**属主数据表**（纯数据 + 一条取数口径）。

从 `city_gen_seq.gd` 拆出的子域（行数棘轮）：八档链 `TIERS`、分区选池 `ZONE_POOLS`、浮动建筑
`FLOAT_DEFS`、刻意留白桩 `GAP_*`、前排 2 层街屋 `TALL2_*` 与判定 `is_tall2`。表在那边改，编排与
步骤仍在 `city_gen_seq.gd`——它把这里的常量原样转出，调用方名字不变。
"""

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")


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
##   · 镇档起乱石琢石为主流（C9）：townlet / town / burgh / city 的 living / market / craft 池里石砌（乱石琢石族的
##     壳卡与组合卡）占半数以上，其余是半木粉墙 / 红砖白隅石；茅草只留在 townlet 及以下。铁匠档位跟着窗口走——
##     townlet 仍是木匠铺 Lv1，town 起换乱石锻炉（smithy3）。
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
		"market": [
			"shell_rubble_c_rubble_shop_v18_w21_door_win", "shop_butchery_w8", "shop_tailor_w8",
			"shell_rubble_c_rubble_tavern_v4_w31_door_win",
			"shell_rubble_c_rubble_bakery_v2_w31_door_win", "shop_carpenter_w8",
		],
		"craft": ["shell_wood_f2_w18_door_forge", "smithy1_w8", "alchemy_w8"],
		"living": [
			"shell_rubble_f2_w24", "shell_rubble_f1_w20", "townhouse_w12",
			"shell_rubble_c_rubble_house_v15_w30_door_win",
			"shell_rubble_c_rubble_house_v19_w24_door_win", "cottage_w8", "shell_wood_f2_w24",
		],
		"production": ["barn_w12", "stable_w12", "inn_post_w12", "windmill_w6"],
		"storage": ["hayloft_w8", "shelter_w6", "waystation_w8"],
	},
	"town": {
		"core": ["town_hall_w12"],
		"market": [
			"shell_rubble_c_rubble_shop_v18_w21_door_win", "shop_books_w8", "shop_jeweller_w8",
			"shell_rubble_c_rubble_bakery_v1_w36_door_win",
			"shell_rubble_c_rubble_tavern_v0_w40_door_win", "flower_shop_w8",
			"shell_rubble_c_rubble_shop_v7_w24_door_win", "shop_carpenter_w8",
			"shell_rubble_c_rubble_shop_v12_w29_door_win",
		],
		"craft": [
			"shell_rubble_f1_w24_door_forge", "smithy3_w8", "alchemy_w8",
		],
		"living": [
			"townhouse_w12", "shell_rubble_c_rubble_house_v15_w30_door_win", "shell_rubble_f2_w24",
			"shell_rubble_f3_w20", "townhouse_w12", "shell_rubble_c_rubble_house_v7_w29_door_win",
			"shell_rubble_c_rubble_house_v4_w21_door_win",
		],
		"production": ["inn_post_w12", "barn_w12", "stable_w12", "windmill_w6"],
		"storage": ["waystation_w8"],
	},
	"burgh": {
		"core": ["town_hall_w16"],
		"market": [
			"rowhouse_w12", "shell_rubble_c_rubble_tavern_v13_w47_door_win",
			"shell_rubble_c_rubble_bakery_v14_w47_door_win",
			"shell_rubble_c_rubble_shop_v11_w30_door_win", "shop_apothecary_w8", "shop_books_w8",
			"flower_shop_w8", "guildhall_w12", "shell_rubble_c_rubble_shop_v18_w21_door_win",
		],
		"craft": [
			"shell_rubble_f1_w24_door_forge", "shell_brick_f3_w24_door_forge", "alchemy_w8",
			"shell_rubble_c_rubble_smithy_v2_w35_door_forge",
		],
		"living": [
			"townhouse_w12", "rowhouse_w12", "shell_rubble_c_rubble_house_v7_w29_door_win",
			"shell_rubble_c_rubble_house_v4_w21_door_win", "townhouse_w12",
			"shell_rubble_c_rubble_house_v15_w30_door_win", "rowhouse_w16", "shell_rubble_f3_w24",
			"shell_rubble_f2_w24", "shell_stone_f3_w20",
		],
		"production": ["inn_post_w12", "barn_w12", "stable_w12", "coach_house_w12", "windmill_w6"],
		"storage": ["waystation_w8", "inn_post_w12"],
	},
	"city": {
		"core": ["town_hall_w16"],
		"market": [
			"shell_rubble_c_rubble_shop_v18_w21_door_win", "shell_rubble_c_rubble_tavern_v0_w40_door_win",
			"shell_rubble_c_rubble_bakery_v1_w36_door_win", "shop_weapons_w8", "shop_apothecary_w8",
			"shop_jeweller_w8", "shop_tailor_w8", "flower_shop_w8", "guildhall_w12", "flower_shop_w12",
			"shell_rubble_c_rubble_shop_v7_w24_door_win", "shell_rubble_c_rubble_shop_v12_w29_door_win",
		],
		"craft": [
			"smithy4_w12", "shell_rubble_f1_w24_door_forge", "alchemy_w8",
			"shell_rubble_c_rubble_smithy_v5_w40_door_forge",
		],
		"living": [
			"townhouse_w12", "shell_rubble_c_rubble_house_v7_w29_door_win", "shell_brick_f3_w24",
			"shell_rubble_c_rubble_house_v4_w21_door_win", "townhouse_w12",
			"shell_rubble_c_rubble_house_v15_w30_door_win", "shell_rubble_f3_w24", "shell_brick_f3_w24",
		],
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

## 「2 层街屋」口径（前排 2 层配额与连排复制额度共用）：旧功能卡按 `TALL2_DEFS` 的 def；
## 组合卡与壳体卡按卡库层数（`Cards.attrs` 的 floors ≥ 2）——乱石民居 / 商业的组合卡就是城镇的
## 2~3 层街屋，「前排别千篇一律一层楼」这条不能只认旧卡。没给 meta（纯函数测试）时只认白名单。
static func is_tall2(card: String, meta: Dictionary = {}) -> bool:
	if TALL2_DEFS.has(card.rsplit("_w", true, 1)[0]):
		return true
	if meta.is_empty():
		return false
	return int(Cards.attrs(card, meta.get(card, {}))["floors"]) >= 2
const TALL2_QUOTA := {"townlet": 2, "town": 5, "burgh": 8, "city": 9,
	"capital": 14, "metropolis": 18}


