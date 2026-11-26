extends RefCounted
## 城市生成·卡属性域（CityGen 的只读查询层）：把卡库里每张卡的**层数 / 材质 / 开间数 /
## 面宽**和《建筑规制与模块化拼接》（19）§四 的体量级区间摆在一起，供成街规则（§八）
## 与涌现式生成（§九）判断「这栋楼多大、算不算合规、和邻居像不像」。
##
## 数据来源与优先级：
##   · 卡库元数据（cards.json）优先——壳体卡自带 material / floors；
##   · 旧功能卡没有这两项，回退到本文件的推算表（墙高 ÷ 标准层高、屋顶材质族）。
## 面宽口径 = 画面宽（含出檐），与审计工位（tests/dev/audit_city_variety）同口径。
## 纯静态纯函数，不持状态。

## 1 格（32px）≈ 0.42 米（19 §三；火柴人 4 格 = 1.70 米）
const M_PER_CELL := 0.42
## 标准层高（建模 px）：`city_layout.py` DEFS 的 wall_h ÷ 本值 ≈ 层数
const STOREY_PX := 205.0
## 一个开间的典型宽（格）：民居开间 2.5~3.5 米 ÷ 0.42 ≈ 6~8 格，取中
const BAY_CELLS := 7.5

## 体量级区间（19 §四）：管线功能族 → [级 S, 面宽下限 米, 面宽上限 米]
## （与 tests/dev/audit_city_variety.gd 的 SIZE_CLASS 同表——改一处须同步另一处）
const SIZE_CLASS := {
	"shelter": [0, 3.0, 5.0], "waystation": [0, 3.0, 6.0],
	"cottage": [1, 7.0, 10.0], "hayloft": [1, 7.0, 10.0],
	"house": [2, 8.0, 13.0], "shop": [2, 8.0, 13.0], "rowhouse": [2, 8.0, 13.0],
	"townhouse": [2, 8.0, 13.0], "flower_shop": [2, 8.0, 13.0],
	"council_hall": [3, 13.0, 22.0], "smithy1": [3, 13.0, 22.0], "smithy2": [3, 13.0, 22.0],
	"smithy3": [3, 13.0, 22.0], "smithy4": [3, 13.0, 22.0], "bakery": [3, 13.0, 22.0],
	"tavern": [3, 13.0, 22.0], "inn_post": [3, 13.0, 22.0], "coach_house": [3, 13.0, 22.0],
	"warehouse": [3, 13.0, 22.0], "barn": [3, 13.0, 22.0], "granary": [3, 13.0, 22.0],
	"stable": [3, 13.0, 22.0], "windmill": [3, 13.0, 22.0], "guildhall": [3, 13.0, 22.0],
	"alchemy": [3, 13.0, 22.0],
	"town_hall": [4, 25.0, 60.0], "city_hall": [4, 25.0, 60.0], "academy": [4, 25.0, 60.0],
	"library": [4, 25.0, 60.0], "barracks": [4, 25.0, 60.0], "market_hall": [4, 25.0, 60.0],
	"cathedral": [4, 25.0, 60.0], "church": [4, 25.0, 60.0], "mint": [4, 25.0, 60.0],
	"observatory": [4, 25.0, 60.0], "theatre": [4, 25.0, 60.0], "bathhouse": [4, 25.0, 60.0],
	"governor_palace": [5, 60.0, 150.0], "imperial_palace": [5, 60.0, 150.0],
	"arena": [5, 60.0, 150.0],
}
## 城防与塔类、修道院：不以面宽论体量级（19 §四 未列；审计工位同口径不计）
const UNRANGED: Array = ["gatehouse", "tower", "belfry", "mage_tower", "lighthouse", "dock",
	"abbey"]
## 雷同判定穿过的卡（功能族）：审计工位把城防与塔类摘出前排序列后再比相邻——隔着
## 一座塔的两栋同卡照样算雷同，所以排序时它们不当「邻楼」，只当占位的竖向体量
const SEE_THROUGH: Array = ["gatehouse", "tower", "belfry", "mage_tower", "lighthouse", "dock"]

## 旧功能卡的层数：DEFS.wall_h ÷ STOREY_PX 四舍五入（`tools/blender_buildings/city_layout.py`）；
## 不在该表的按装配器：rowhouse 三层（ROWHOUSE_TIERS.storeys）、cathedral_w8 小礼拜堂 /
## w16 教堂（nave + 塔）、abbey 两层。店种立面变体卡（shop_*）同载体 shop。
const FLOORS_BY_DEF := {
	"cottage": 1, "house": 1, "townhouse": 2, "rowhouse": 3, "tavern": 2, "bakery": 2,
	"shop": 1, "guildhall": 2, "hayloft": 2, "smithy1": 1, "smithy2": 1, "smithy3": 1,
	"smithy4": 1, "tower": 2, "gatehouse": 1, "shelter": 1, "barn": 1, "stable": 1,
	"windmill": 1, "mage_tower": 3, "alchemy": 1, "library": 2, "barracks": 2,
	"warehouse": 1, "council_hall": 1, "town_hall": 2, "governor_palace": 3,
	"imperial_palace": 3, "belfry": 2, "mint": 2, "waystation": 1, "inn_post": 2,
	"coach_house": 1, "academy": 2, "observatory": 2, "flower_shop": 1,
}
const FLOORS_BY_CARD := {"cathedral_w8": 1, "cathedral_w16": 2, "abbey_w24": 2}

## 旧功能卡的材质族（19 §5.6 / 正交设计 §二 的四族：thatch / wood / stone / brick）：
## 按 DEFS 的 roof_mat 归族——thatch→thatch；plank/shingle/cone→wood；slate→stone；
## tile/copper→brick（砖瓦）。石白石墙+金饰的皇宫归 stone。
const MATERIAL_BY_DEF := {
	"cottage": "thatch", "house": "thatch", "hayloft": "thatch", "shop": "thatch",
	"shelter": "thatch", "smithy1": "thatch", "stable": "thatch",
	"smithy2": "wood", "barn": "wood", "council_hall": "wood", "waystation": "wood",
	"belfry": "wood",
	"smithy3": "stone", "tower": "stone", "gatehouse": "stone", "windmill": "stone",
	"mage_tower": "stone", "library": "stone", "academy": "stone", "observatory": "stone",
	"coach_house": "stone", "cathedral": "stone", "abbey": "stone", "imperial_palace": "stone",
	"townhouse": "brick", "rowhouse": "brick", "tavern": "brick", "bakery": "brick",
	"guildhall": "brick", "smithy4": "brick", "alchemy": "brick", "barracks": "brick",
	"warehouse": "brick", "town_hall": "brick", "governor_palace": "brick", "mint": "brick",
	"inn_post": "brick", "flower_shop": "brick",
}

## 功能族 → 分区（成街规则按分区定街区性质；背景排也按分区取池）
const ZONE_OF := {
	"core": ["council_hall", "town_hall", "city_hall", "governor_palace", "imperial_palace",
		"guildhall"],
	"market": ["shop", "tavern", "bakery", "flower_shop", "market_hall", "theatre",
		"bathhouse"],
	"craft": ["smithy1", "smithy2", "smithy3", "smithy4", "alchemy", "mint"],
	"living": ["house", "cottage", "hayloft", "rowhouse", "townhouse", "plaster_house"],
	"production": ["barn", "stable", "windmill", "inn_post", "coach_house", "granary",
		"arena"],
	"storage": ["warehouse", "shelter", "waystation", "dock"],
}


## 卡名 → 管线功能族（去 `_wN`；店种立面变体 shop_books 等归 shop；壳体卡
## shell_<材质>_f<层>_w<格>[_门脸] 的功能由开口决定，见 shell_family）
static func family(card: String) -> String:
	var base: String = card.rsplit("_w", true, 1)[0]
	if base.begins_with("shop_"):
		return "shop"
	if base.begins_with("shell_"):
		return shell_family(card)
	return base


## 壳体卡的功能族由开口决定：门+窗＝住屋（茅草是小宅 cottage，其余材质是民宅 house），
## 锻炉口＝铁匠铺（等级跟材质：茅草 1、木 2、石 3、砖 4），大门＝仓库，敞口＝店面。
static func shell_family(card: String) -> String:
	var mat: String = card.split("_")[1]
	if card.ends_with("_door_forge"):
		return {"thatch": "smithy1", "wood": "smithy2", "stone": "smithy3"}.get(mat, "smithy4")
	if card.ends_with("_gate"):
		return "warehouse"
	if card.ends_with("_open_stall"):
		return "shop"
	return "cottage" if mat == "thatch" else "house"


## 分区（未知功能族按居住处理）
static func zone_of(fam: String) -> String:
	for z: String in ZONE_OF:
		if fam in ZONE_OF[z]:
			return z
	return "living"


## 面宽（米）= 画面宽（格）× 0.42
static func width_m(meta: Dictionary) -> float:
	return float(meta.get("units", [0.0, 0.0])[0]) / 32.0 * M_PER_CELL


## 落进本族体量级区间（无区间的塔类恒为 true）
static func size_ok(card: String, meta: Dictionary) -> bool:
	var cls: Variant = SIZE_CLASS.get(family(card))
	if cls == null:
		return true
	var wm := width_m(meta)
	return wm >= float(cls[1]) and wm <= float(cls[2])


## 是否为退界留广场的大型公建（19 §8.1：S4、S5 门前留广场）——体量级 ≥ 4 且面宽
## 落进本族区间；卡库还没出宽体公建时恒为 false，间距按普通楼走
static func is_plaza(card: String, meta: Dictionary) -> bool:
	var cls: Variant = SIZE_CLASS.get(family(card))
	return cls != null and int(cls[0]) >= 4 and size_ok(card, meta)


## 这张卡算不算「邻楼」：雷同判定穿过的卡（SEE_THROUGH）返回空串
static func neighbor_key(card: String) -> String:
	return "" if family(card) in SEE_THROUGH else card


## 卡属性：{floors, material, bays, width_m, nominal}。卡库元数据优先，旧卡回退推算表；
## 卡库里没有的卡名（未烘）给保守值。
static func attrs(card: String, meta: Dictionary) -> Dictionary:
	var fam := family(card)
	var m: Dictionary = meta if not meta.is_empty() else {}
	var fl: Variant = m.get("floors", 0)
	var floors_v: int = int(fl) if fl != null and int(fl) > 0 \
		else int(FLOORS_BY_CARD.get(card, FLOORS_BY_DEF.get(fam, 1)))
	var mat: Variant = m.get("material", "")
	var nominal: int = int(m.get("cells", 0))
	if nominal <= 0 and card.contains("_w"):
		nominal = maxi(1, int(card.rsplit("_w", true, 1)[1].to_int()))
	return {
		"floors": floors_v,
		"material": str(mat) if str(mat) != "" else str(MATERIAL_BY_DEF.get(fam, "wood")),
		"bays": maxi(1, int(roundf(float(nominal) / BAY_CELLS))),
		"width_m": width_m(m),
		"nominal": nominal,
	}


## 两栋相邻楼是否「同材质同层数同开间数」（19 §九 的硬约束）
static func twins(a: Dictionary, b: Dictionary) -> bool:
	return a["material"] == b["material"] and a["floors"] == b["floors"] \
		and a["bays"] == b["bays"]
