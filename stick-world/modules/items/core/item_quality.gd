class_name ItemQuality
extends Object
## 装备品质三档 —— 普通 / 精良 / 上乘（设计：docs/设计/系统/14-背包与装备系统.md §2.7）。
##
## 品质是**运行时实例**属性（ItemStack.qual），不是 ItemDef 模板属性：同一个
## def（如铁剑）可以同时存在 普通/精良/上乘 三件，容器按 (def_id, qual) 分条。
## 品质只属于装备（武器/盾/护甲）；材料/消耗品/弹药恒为 1（不产生品质分条）。
##
## 数值口径（加法制，docs/技术/架构/武器装备与个人库存.md §4.1）：
##   武器：有效伤害 = 基础伤害 × attack_mult × quality_mult
##         quality_mult = 1.0 / 1.1 / 1.2（每档 +10% 基础伤害，档内线性不连乘）
##   护甲：单件减伤 = materials.damage_reduction + 0.01 × (qual-1)
##         （每档 +1 个百分点，与材料档基础值相加；全身各件总和封顶 ARMOR_REDUCTION_CAP）
## 上限由材料档（ItemDef.stats 的 attack_mult/damage_reduction/armor_tier）
## 提供基础值、品质只在其上叠加线性档位，二者共同决定最终值。

## 品质枚举值（与 ItemStack.qual 同域）
const NORMAL: int = 1
const FINE: int = 2
const MASTER: int = 3
const MIN: int = NORMAL
const MAX: int = MASTER

## 品质名（通用描述性称谓，禁雅名/稀有度术语）
const NAMES: Dictionary = {
	NORMAL: "普通",
	FINE: "精良",
	MASTER: "上乘",
}

## 武器品质系数步长（每档 +10% 基础伤害）
const WEAPON_DAMAGE_STEP: float = 0.10
## 护甲品质减伤步长（每档 +1 个百分点）
const ARMOR_REDUCTION_STEP: float = 0.01
## 护甲减伤硬上限（防未来词条堆穿）：头/胸/腿三大件上乘锁子 0.52 仍留余量，
## 部位化小件叠加与板甲由它兜住。
const ARMOR_REDUCTION_CAP: float = 0.60


## 夹取到合法品质档（非法值回落普通；读旧档/外部数据的安全入口）
static func normalize(qual: int) -> int:
	return clampi(qual, MIN, MAX)


## 品质只属于装备：非装备/def 缺失一律按普通处理（不产生分条）
static func of_def(def: ItemDef, qual: int) -> int:
	if def == null or not def.is_equipment():
		return NORMAL
	return normalize(qual)


## 品质名（正常返回 普通/精良/上乘）
static func name_of(qual: int) -> String:
	return String(NAMES.get(normalize(qual), NAMES[NORMAL]))


## 武器品质系数：1.0 / 1.1 / 1.2（加法制——档位增量等距线性，不参与连乘滚雪球）
static func weapon_damage_mult(qual: int) -> float:
	return 1.0 + WEAPON_DAMAGE_STEP * float(normalize(qual) - 1)


## 武器伤害倍率（武器档 attack_mult × 品质系数）：玩家侧装备落地
## （weapon_mount.equip_attack_mult）与界面属性对比共用，公式只此一处。
## 下限 0.05 防归零。非武器 def = 1.0。
static func weapon_attack_mult(def: ItemDef, qual: int) -> float:
	if def == null:
		return 1.0
	return maxf(0.05, def.stat("attack_mult", 1.0)) * weapon_damage_mult(qual)


## 武器攻速倍率（武器档 speed_mult；有效冷却 ÷ 该值）。非武器 def = 1.0。
static func weapon_speed_mult(def: ItemDef) -> float:
	if def == null:
		return 1.0
	return maxf(0.05, def.stat("speed_mult", 1.0))


## 单件护甲减伤（材料基础值 + 品质加值）
static func armor_reduction_for(def: ItemDef, qual: int) -> float:
	if def == null:
		return 0.0
	return def.stat("damage_reduction", 0.0) \
			+ ARMOR_REDUCTION_STEP * float(normalize(qual) - 1)


## 多件护甲减伤总和（封顶 ARMOR_REDUCTION_CAP）；pieces = [{def, qual}] 数组
static func armor_reduction_sum(pieces: Array) -> float:
	var total := 0.0
	for piece in pieces:
		if piece is Dictionary:
			total += armor_reduction_for(piece.get("def"), int(piece.get("qual", NORMAL)))
	return minf(ARMOR_REDUCTION_CAP, total)
