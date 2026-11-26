class_name ItemDef
extends Resource
## 物品静态定义（背包与装备系统，docs/设计/系统/14-背包与装备系统.md §2.2）。
##
## 定义"一件物品是什么"；运行时数量归 ItemStack。当前真相源是 ItemDB 内置
## 注册表（GDScript 定义），excel 管线支持类型化导出后迁 .tres。

## 物品大类（决定可装备槽位与 UI 行为）。
## 既有段序号不得移位（存档/档案/容器排序按整数比较）；新类别只追加在尾部。
enum Category {
	WEAPON,       ## 武器 → 主手（two_handed 占副手）
	SHIELD,       ## 盾 → 副手
	ARMOR_HEAD,   ## 头部护甲
	ARMOR_CHEST,  ## 胸部护甲
	ARMOR_LEGS,   ## 腿部护甲
	CONSUMABLE,   ## 消耗品（Hotbar 数字键使用）
	MATERIAL,     ## 材料（仅堆叠存放）
	AMMO,         ## 弹药（远程武器耗弹；仅堆叠存放，不占装备槽）
	ARMOR_SHOULDER, ## 肩部（护肩/披风）
	ARMOR_HANDS,    ## 手部（护腕/护手）
	ARMOR_FEET,     ## 脚部（靴）
	BACK,           ## 背部（背包/箭袋）
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var category: Category = Category.MATERIAL
## 图标（null 时 UI 按 category 程序绘简笔占位，零美术资产依赖）
@export var icon: Texture2D = null
## 最大堆叠数（装备类 = 1 不可堆叠；消耗品/材料 99）
@export var max_stack: int = 1
## WEAPON 专用：映射 WeaponMount.WeaponType（-1 = 非武器）
@export var weapon_type: int = -1
## WEAPON 专用：双手武器（弓）——装入主手时锁定副手，盾自动卸回背包
@export var two_handed: bool = false
## WEAPON 专用：弹药 def_id（远程武器射击消耗；空 = 免弹——数据开关，
## 蓝图《武器装备与个人库存》§4.2）。AMMO 类物品自身恒空（弹药不耗弹药）
@export var ammo_id: StringName = &""
## 数值参数（键语义沿用 excel weapons/armors 表：attack_mult / speed_mult /
## damage_reduction / speed_penalty / heal_amount…）。武器侧只入数据不应用
## （战斗数值由 BalanceConfig 校准管，见设计文档 §2.4）。
## 护甲条目的两个独立键：外观与减伤分开配置——
##   armor_tier        外观材质档 1 布 / 2 皮 / 3 锁子 / 4 板（视觉层只读它；
##                     词表见 docs/技术/架构/数据与契约/装备材质与生产链契约.md）
##   armor_kind        同槽的备选件形态（1 = 兜帽 / 披风 / 罩袍 / 箭袋这类与默认件
##                     互斥的另一种件；缺省 0 = 该槽默认件：头盔 / 护肩 / 胸甲 / 背包）
##   damage_reduction  单件减伤率（与外观无关：披风/背包/箭袋为 0）
@export var stats: Dictionary = {}
@export var description: String = ""


## 是否装备类（占独立装备槽，不可堆叠）
func is_equipment() -> bool:
	return category in [Category.WEAPON, Category.SHIELD,
			Category.ARMOR_HEAD, Category.ARMOR_CHEST, Category.ARMOR_LEGS,
			Category.ARMOR_SHOULDER, Category.ARMOR_HANDS, Category.ARMOR_FEET,
			Category.BACK]


## 装备槽位名（玩家背包槽 / 个体装备记录键 / 界面纸娃娃共用的槽位词汇；
## 空 StringName = 不可装备）。槽位名单一出处：加新可装备类别只改这里。
func equip_slot() -> StringName:
	match category:
		Category.WEAPON:
			return &"main_hand"
		Category.SHIELD:
			return &"off_hand"
		Category.ARMOR_HEAD:
			return &"head"
		Category.ARMOR_SHOULDER:
			return &"shoulder"
		Category.ARMOR_CHEST:
			return &"chest"
		Category.ARMOR_HANDS:
			return &"hands"
		Category.ARMOR_LEGS:
			return &"legs"
		Category.ARMOR_FEET:
			return &"feet"
		Category.BACK:
			return &"back"
	return &""


## 数值安全读取（stats 缺键/类型不符回退默认）
func stat(key: String, fallback: float) -> float:
	var v: Variant = stats.get(key)
	return float(v) if (v is float or v is int) else fallback
