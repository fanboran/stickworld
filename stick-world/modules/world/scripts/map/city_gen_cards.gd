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
	"cathedral": [4, 25.0, 60.0], "chapel": [4, 25.0, 60.0], "church": [4, 25.0, 60.0],
	"mint": [4, 25.0, 60.0],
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

## ── 经济清单 → 卡（主街＝聚落真实拥有的建筑的投影，19 §九「楼是建出来的」）──────────
## 岗位投影表（settlement_work_planner.gd）：经济建筑类型 → 场景家族 → 管线族。主街给一座
## 经济建筑选卡时反查它——选出的卡所归的家族，与岗位投影给这座建筑配对用的家族是同一个，
## 工人走到岗位时面对的就是街上这栋楼（不另立一张「经济类型 → 卡」映射表）。
const WorkPlanner := preload("res://modules/world/scripts/settlement/settlement_work_planner.gd")

## 显式兜底表：正查落不到任何已烘卡的经济建筑类型 → 暂借的管线族名单（有序，同族序语义）。
## **每行写明缺哪张卡**；对应卡入库后正查自然命中、本行即失效——test_city_live 核对
## 「兜底表的键 ＝ 正查落不到卡的类型」，多了少了都判失败，不许静默不出楼。
const RUNTIME_FALLBACK := {
	# 岗位投影表给了场景家族，但卡库没出该族的卡（cards.json 无 smelter_* / woodshop_* /
	# charcoal_kiln_*）——暂借形制最接近的已烘族
	"smelter": ["smithy3"],          # 冶炼坊：缺 smelter 卡 → 石造锻炉（同属火工作坊）
	"woodshop": ["barn"],             # 木工房：缺 woodshop 卡 → 木构棚屋
	"charcoal_kiln": ["smithy1"],     # 炭窑：缺 charcoal_kiln 卡 → 茅草工棚
	# 岗位投影表未收录场景家族（该经济建筑没有场景物化面），也没有专属卡
	"lumber_camp": ["shelter"],       # 伐木小屋：缺 lumber_camp 卡 → 草棚
	"training_ground": ["barracks"],  # 训练场：缺 training_ground 卡 → 兵营
	"office": ["townhouse"],          # 办公楼：缺 office 卡 → 砖造街屋
	"armorer": ["smithy4"],           # 军械坊：缺 armorer 卡 → 砖造锻炉
}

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
		"guildhall", "chapel"],
	"market": ["shop", "tavern", "bakery", "flower_shop", "market_hall", "theatre",
		"bathhouse"],
	"craft": ["smithy1", "smithy2", "smithy3", "smithy4", "alchemy", "mint"],
	"living": ["house", "cottage", "hayloft", "rowhouse", "townhouse", "plaster_house"],
	"production": ["barn", "stable", "windmill", "inn_post", "coach_house", "granary",
		"arena"],
	"storage": ["warehouse", "shelter", "waystation", "dock"],
}

## 锻炉口（`_door_forge`）的等级跟材质：茅草 1、木 2、石 3，其余（砖）4。乱石琢石是砌石活，归石造锻炉
## smithy3——与石砖同一档，不另立一级（单块壳卡与组合卡共用这一张表）
const FORGE_LEVEL := {
	"thatch": "smithy1", "wood": "smithy2", "stone": "smithy3", "rubble": "smithy3",
}
## 乱石配方的功能族：乱石琢石在配方表里单列（`rubble_<原型>`，主导块写死 rubble），功能沿用各自的原型
## 乱石配方的功能族：乱石琢石在配方表里按原型单列（`rubble_<原型>`，主导块写死 rubble——民居 / 铁匠铺 / 仓库 /
## 市政厅 / 店面 / 酒馆 / 面包房 / 客栈），功能沿用各自的原型。卡名里的配方名不是族名，按这张表回到
## 原型族再去归族
const RECIPE_FAMILY := {
	"rubble_house": "house", "rubble_smithy": "smithy", "rubble_warehouse": "warehouse",
	"rubble_town_hall": "town_hall",
	"rubble_shop": "shop", "rubble_tavern": "tavern", "rubble_bakery": "bakery",
	"rubble_inn": "inn",
	# 阶梯山墙（红砖 + 白隅石）：形制变体回各自的功能原型族
	"brick_house_stepped": "house", "brick_guildhall_stepped": "guildhall",
}


## 卡名 → 管线功能族（去 `_wN`；店种立面变体 shop_books 等归 shop；组合卡
## shell_…_c_<配方>_… 的功能由配方名决定，见 combo_family；单块壳体卡
## shell_<材质>_f<层>_w<格>[_门脸] 的功能由开口决定，见 shell_family）
static func family(card: String) -> String:
	var base: String = card.rsplit("_w", true, 1)[0]
	if base.begins_with("shop_"):
		return "shop"
	if base.begins_with("shell_"):
		if card.contains("_c_"):
			return combo_family(card)
		return shell_family(card)
	return base


## 组合卡（`shell_<材质段>_c_<配方>_v<变体>_w<格>_<开口>`）的功能族由配方名决定：
## 配方名取 `_c_` 之后到 `_v` 之前（town_hall 自带下划线，不能按下划线切）。
## 铁匠铺沿用单块壳卡的材质定档（混材取底料）；客栈配方 inn 借驿站族 inn_post
## （体量区间 / 物化映射 / 仓储语义都挂在它名下）；乱石配方回到各自的原型族（RECIPE_FAMILY，
## 回到铁匠铺后照样按材质定档）；其余配方名就是族名。
static func combo_family(card: String) -> String:
	var recipe: String = card.get_slice("_c_", 1).split("_v", true, 1)[0]
	recipe = str(RECIPE_FAMILY.get(recipe, recipe))
	if recipe == "smithy":
		var mat: String = card.split("_")[1].split("-")[0]
		return str(FORGE_LEVEL.get(mat, "smithy4"))
	if recipe == "inn":
		return "inn_post"
	return recipe


## 壳体卡的功能族由开口决定：门+窗＝住屋（茅草是小宅 cottage，其余材质是民宅 house），
## 锻炉口＝铁匠铺（等级跟材质，见 FORGE_LEVEL），大门＝仓库，敞口＝店面。
static func shell_family(card: String) -> String:
	var mat: String = card.split("_")[1]
	if card.ends_with("_door_forge"):
		return str(FORGE_LEVEL.get(mat, "smithy4"))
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


# ─────────────────────────────── 经济清单 → 卡 ────────────────────────────────
## 词表有三层，别混：
##   · 经济建筑类型（economy buildings.json：town_hall / house / smithy / sawmill…）——清单条目 type；
##   · 管线功能族（卡名去 `_wN`：smithy1~4 / house / council_hall…）——plan 条目 def；
##   · building_gen 场景 def（grand_hall / timber_cottage / placeholder…）——物化实体的 def_id。
## 本段只管前两层；「管线族 → 场景 def」是 building_gen/api.gd 的 `_PIPELINE_DEF_MAP`
## （物化链在用，本段不动它）。

## 某管线族的已烘卡（卡宽表 = 已烘卡名集合），按卡名排序保证任何读取路径下同序
static func family_cards(fam: String, widths: Dictionary) -> Array:
	var out: Array = []
	for card: String in widths.keys():
		if family(card) == fam:
			out.append(card)
	out.sort()
	return out


## 经济建筑类型 → 候选管线族：正查岗位投影表（ECON_TYPE_FAMILY 场景家族 → PIPELINE_FAMILY
## 反查，族序＝表里的书写序）；正查的族里一张已烘卡都没有时转显式兜底表 RUNTIME_FALLBACK
static func runtime_families(runtime_type: String, widths: Dictionary = {}) -> Array:
	var own: Array = []
	var scene := str(WorkPlanner.ECON_TYPE_FAMILY.get(runtime_type, ""))
	if not scene.is_empty():
		for pd: String in WorkPlanner.PIPELINE_FAMILY:
			if str(WorkPlanner.PIPELINE_FAMILY[pd]) == scene:
				own.append(pd)
	if not widths.is_empty():
		for fam: String in own:
			if not family_cards(fam, widths).is_empty():
				return own
	return (RUNTIME_FALLBACK.get(runtime_type, []) as Array).duplicate()


## 这座经济建筑的卡是否出自它自己的族。false = 走了兜底表（或连兜底都没有）：外观借卡，
## plan 条目的 def 仍记经济类型本名——不被岗位投影错配到被借的那个家族（借兵营卡的训练场
## 不是兵营）
static func runtime_uses_fallback(runtime_type: String, widths: Dictionary) -> bool:
	var fams: Array = runtime_families(runtime_type, widths)
	return fams.is_empty() or fams == (RUNTIME_FALLBACK.get(runtime_type, []) as Array)


## 经济建筑类型 → 卡。同一栋楼（同 type / instance_id / 层数 / 邻楼 / 选池）每次都选到同一张：
## 随机源只吃 hash(instance_id)。
##   · 候选族 = runtime_families 给的族；候选卡再过一层 pool（该档 ZONE_POOLS 六区卡名合并
##     去重，空 = 全库现行行为）——**组合卡只从档位选池上街**；池里一张候选都不剩时退回
##     全库该族的功能卡与单块壳体卡（卡名不含 `_c_`）；
##   · 外观层数 want = floors + hash(instance_id) % 2（层数起伏，同座楼稳定）；加一层时
##     want 同步加一，只会换成更高的卡。行政族（场景家族 hall）不抖，want = floors；
##   · 候选 = 各候选族里已烘、层数最接近 want 的卡（壳体卡层数在 cards.json，旧功能卡走
##     attrs 的推算表）——行政阶梯正是这样按层数走（1 层议事小屋 → 2 层镇政厅 → 更高是公馆）；
##   · 「类型名本身是其中一个族、且本族有层数恰好相等的卡时只在本族里挑」：限池取卡时只
##     保留给行政族（2 层市政厅不该抽成同层数的行会厅），其余类型跨候选族取；pool 空
##     （现行口径）时任何类型都先试本族，与改前的选卡结果逐张一致；
##   · avoid = 内侧邻楼的卡，按相似度分级：同卡 0 ／ 同材质同层 1 ／ 同材质或同层 2 ／
##     都不同 3，取最高的非空档随机（19 §九 相邻不得同材质同层数同开间——组合卡只有
##     材质与层数可比，分级比 twins 严一档，邻楼不同款才稳妥）；都躲不开才撞卡。
## 落不到任何卡时退民居通用件并告警（兜底表也缺卡的极端情形）——不许静默不出楼。
static func card_for_runtime(runtime_type: String, instance_id: String, floors: int,
		avoid: Array = [], widths: Dictionary = {}, meta: Dictionary = {},
		pool: Array = []) -> String:
	if widths.is_empty() or meta.is_empty():
		# 延迟 load 取表（不用 const preload：city_gen 经排布域 preload 本文件，常量互引成环）
		var gen: GDScript = load("res://modules/world/scripts/map/city_gen.gd")
		if widths.is_empty():
			widths = gen.card_widths()
		if meta.is_empty():
			meta = gen.card_meta()
	var is_hall: bool = str(WorkPlanner.ECON_TYPE_FAMILY.get(runtime_type, "")) == "hall"
	var want := maxi(floors, 1)
	if not is_hall:
		want += hash(instance_id) % 2
	var fams: Array = runtime_families(runtime_type, widths)
	if (is_hall or pool.is_empty()) and runtime_type in fams:
		var exact: Array = []
		for card: String in family_cards(runtime_type, widths):
			if int(attrs(card, meta.get(card, {}))["floors"]) == want:
				exact.append(card)
		if not exact.is_empty():
			fams = [runtime_type]
	var cands: Array = _pool_candidates(fams, widths, pool)
	var best := INF
	var pick: Array = []
	for card: String in cands:
		var d: int = absi(int(attrs(card, meta.get(card, {}))["floors"]) - want)
		if d < best:
			best = d
			pick = [card]
		elif d == best:
			pick.append(card)
	if pick.is_empty():
		var last := "house_w8" if widths.has("house_w8") \
				else (str(widths.keys()[0]) if not widths.is_empty() else "")
		push_warning("[CityGen] 经济建筑 %s 落不到任何卡（兜底表亦缺），退通用件 %s" % [runtime_type, last])
		return last
	# 相似度分级（档号越小越像邻楼）；多张 avoid 时取最像的那一档（最低档）
	var tiers: Array = [[], [], [], []]   # 0 同卡 ｜ 1 同材质同层 ｜ 2 同材质或同层 ｜ 3 都不同
	for card: String in pick:
		var a := attrs(card, meta.get(card, {}))
		var rank := 3
		for nb: String in avoid:
			if card == nb:
				rank = 0
				break
			var b := attrs(nb, meta.get(nb, {}))
			var same_mat: bool = a["material"] == b["material"]
			var same_floor: bool = int(a["floors"]) == int(b["floors"])
			if same_mat and same_floor:
				rank = mini(rank, 1)
			elif same_mat or same_floor:
				rank = mini(rank, 2)
		tiers[rank].append(card)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(instance_id)
	for i in range(tiers.size() - 1, -1, -1):
		var tier: Array = tiers[i]
		if not tier.is_empty():
			return str(tier[rng.randi_range(0, tier.size() - 1)])
	return ""


## 候选卡 = 各候选族的已烘卡 ∩ 该档选池（pool 空 = 全库）。池里一张候选都不剩时退回
## 全库该族的功能卡与单块壳体卡（卡名不含 `_c_`）——组合卡只从档位选池上街。
static func _pool_candidates(fams: Array, widths: Dictionary, pool: Array) -> Array:
	var all: Array = []
	for fam: String in fams:
		all.append_array(family_cards(fam, widths))
	if pool.is_empty():
		return all
	var names: Dictionary = {}
	for c: Variant in pool:
		names[str(c)] = true
	var out: Array = []
	for card: String in all:
		if names.has(card):
			out.append(card)
	if not out.is_empty():
		return out
	for card: String in all:
		if not card.contains("_c_"):
			out.append(card)
	return out
