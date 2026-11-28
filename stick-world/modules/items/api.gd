class_name ItemsAPI
extends Object
## items 域对外契约（L1 基础设施：零模块依赖，模块间通信只经本文件）。
##
## 物品定义（ItemDef/ItemDB）、容器（ItemContainer）、转移（ItemTransfer）
## 是全项目公共底座；库存场景（玩家背包 inventory 模块 / 区域仓储桥
## RegionStorage / 尸体遗物）都是消费者，不各自造库存结构。
##
## 本文件只放跨域契约：资源品映射（resources.resource_id ↔ ItemDef.id）。
## 定义/容器/转移的 API 直接用各 class_name（纯数据层无装配态）。

## 资源品映射：ItemDef.id → resources.resource_id（村仓 RegionStorage 桥消费：
## 物品语义（离散件/容器）↔ 经济语义（float 台账/供需价格）两层的翻译表）
const RESOURCE_BY_ITEM: Dictionary = {
	&"mat_wood": &"res_wood",
	&"mat_stone": &"res_stone",
	&"mat_iron": &"res_metal_ore",
	&"mat_iron_ingot": &"res_iron_ingot",
	&"mat_silk": &"res_silk",
}


## 物品 def 对应的经济资源 id（非资源品返回空 StringName）
static func resource_id_for(def_id: StringName) -> StringName:
	return RESOURCE_BY_ITEM.get(def_id, &"")


## 经济资源 id 对应的物品 def（无映射返回空 StringName）
static func item_id_for(resource_id: StringName) -> StringName:
	for key in RESOURCE_BY_ITEM:
		if RESOURCE_BY_ITEM[key] == resource_id:
			return key
	return &""


## 武器类型 → 玩家可用武器 def（对齐 WeaponMount.WeaponType 枚举序 0-4 / 7-11；
## MERIC=5 祭司专用不开放装备、NONE=6 徒手，故无映射。死亡遗物生成/兵种武器
## 物品化/个体 loadout 回填消费）
const WEAPON_ITEM_BY_TYPE: Dictionary = {
	0: &"wpn_sword_001",
	1: &"wpn_spear_001",
	2: &"wpn_bow_001",
	3: &"wpn_pickaxe_001",
	4: &"wpn_staff_001",
	7: &"wpn_axe_001",
	8: &"wpn_hammer_001",
	9: &"wpn_halberd_001",
	10: &"wpn_crossbow_001",
	11: &"wpn_sling_001",
}

## 经济产线装备货物 → ItemDef（跨域唯一翻译表）：经济台账按货物 float 记账、
## 不区分个体品质；出库实例化（征募/守军投影/掉落生成）时经本表落到物品条目，
## 品质由产线质量台账在该瞬间戳记（见 docs/技术/架构/武器装备与个人库存.md §3.5）。
const GEAR_ITEM_BY_GOODS: Dictionary = {
	&"iron_sword": &"wpn_sword_001",
	&"iron_spear": &"wpn_spear_001",
	&"wood_bow": &"wpn_bow_001",
	# 战斗线五类新武器（EU-8b 产线货物）：斧/锤/戟出锻造坊，弩/投石索出木器坊。
	# 货物是经济台账的 float 记账单位，条目是个体实例化的落点；补在这里后
	# 品质台账（SimGearQuality.is_gear）与库存页自动认新货物。
	&"iron_axe": &"wpn_axe_001",
	&"iron_hammer": &"wpn_hammer_001",
	&"iron_halberd": &"wpn_halberd_001",
	&"wood_crossbow": &"wpn_crossbow_001",
	&"rope_sling": &"wpn_sling_001",
	&"wood_shield": &"shd_wood_001",
	# 护甲四档（军械坊出品）：货物 → 胸甲条目，材质档经 ItemDef.stats["armor_tier"]
	# 绑定（1 布/2 皮/3 锁子/4 板），词表见 docs/技术/架构/数据与契约/装备材质与生产链契约.md
	&"cloth_robe": &"arm_chest_cloth",
	&"leather_vest": &"arm_chest_leather",
	&"chain_mail": &"arm_chest_mail",
	&"plate_armor": &"arm_chest_plate",
}


## 装备货物 id → 物品 def（非装备货物返回空 StringName）
static func item_id_for_goods(goods_id: Variant) -> StringName:
	for key in GEAR_ITEM_BY_GOODS:
		if String(key) == String(goods_id):
			return GEAR_ITEM_BY_GOODS[key]
	return &""


## 装备物品 def → 经济货物 id（非产线装备返回空 StringName）
static func goods_id_for_item(def_id: Variant) -> StringName:
	for key in GEAR_ITEM_BY_GOODS:
		if String(GEAR_ITEM_BY_GOODS[key]) == String(def_id):
			return key
	return &""


## 经济货物 id → WeaponMount 武器类型（经 ItemDef.weapon_type 取；该字段是
## 武器身份的单一真相源，货物侧只翻译不改写）。非武器货物（材料/盾/护甲）、
## 未登记货物、空 id 一律返回 -1——调用方按各自兜底处理（出库口 = 0 剑/默认档案）。
## 三处旧硬翻（兵役桥 / 守军投影 / 守城投影）都走这里，新增武器货物不必再改分支。
static func weapon_type_for_goods(goods_id: Variant) -> int:
	var def_id: StringName = item_id_for_goods(goods_id)
	if def_id == &"":
		return -1
	var d: ItemDef = ItemDB.get_def(def_id)
	if d == null or d.category != ItemDef.Category.WEAPON:
		return -1
	return int(d.weapon_type)


## 护甲外观材质档（ItemDef.stats["armor_tier"] 的键与语义）：
## 0 = 无护甲 / 1 布 / 2 皮 / 3 锁子 / 4 板。视觉层（火柴人皮肤）只读此档，
## 不按 def_id 猜材质——新增护甲条目只需在 ItemDB 填同一键即自动接皮肤。
## 材质词与档位绑定见 docs/技术/架构/数据与契约/装备材质与生产链契约.md。
## 外观与减伤分开配置：披风/背包/箭袋这类纯外观件也填材质档（决定取色），
## damage_reduction 另填（它们为 0）。
const ARMOR_TIER_KEY := "armor_tier"
## 无护甲档位
const ARMOR_TIER_NONE := 0
## 板甲档（材质档上限）
const ARMOR_TIER_PLATE := 4
## 材质档的中文词（下标 = 档位；0 = 无护甲，不取名）。词表 = 跨线契约
## 《装备材质与生产链》§一 的四档 布/皮/锁子/板——界面列表、属性对比、提示
## 一律从这里取词，不在各处手写材质名。
const ARMOR_TIER_NAMES: Array[String] = ["", "布", "皮", "锁子", "板"]

## 护甲外观形态键（ItemDef.stats["armor_kind"]）：同槽同材质的另一种件。
##   0 = 该槽默认件（头盔线 / 护肩 / 胸甲 / 背包）
##   1 = 备选件（兜帽 / 披风 / 罩袍 / 箭袋——同槽只能穿一件，形态互斥）
## 皮肤层按槽读 <槽>_kind；非外观件槽（主手/副手）无此键。
const ARMOR_KIND_KEY := "armor_kind"
## 默认形态
const ARMOR_KIND_DEFAULT := 0
## 备选形态
const ARMOR_KIND_ALT := 1

## 有外观件的装备槽（个体装备记录 loadout 的 armor_<槽> 键；顺序 = 头到脚，
## 与皮肤层槽序同词同序）。主手/副手是武器/盾贴图行，不在此列。
## items 是 L1 零出向，不能 preload stick_rig 核对——两处相等由
## tests/unit/test_equip_skin.gd 钉死。
const ARMOR_SLOTS: Array[String] = ["head", "shoulder", "chest", "hands", "legs", "feet", "back"]


## 物品 def 的护甲外观档（非护甲/未填返回 0；def 不存在安全回退 0）
static func armor_visual_tier(def_id: StringName) -> int:
	if def_id == &"":
		return ARMOR_TIER_NONE
	var d: ItemDef = ItemDB.get_def(def_id)
	if d == null:
		return ARMOR_TIER_NONE
	return clampi(int(d.stat(ARMOR_TIER_KEY, 0.0)), 0, ARMOR_TIER_PLATE)


## 材质档中文名（越界夹到 0~4；无护甲档返回空串）
static func armor_tier_name(tier: int) -> String:
	return ARMOR_TIER_NAMES[clampi(tier, ARMOR_TIER_NONE, ARMOR_TIER_PLATE)]


## 物品 def 的护甲外观形态（非护甲/未填返回 0 默认；def 不存在回退 0）
static func armor_visual_kind(def_id: StringName) -> int:
	if def_id == &"":
		return ARMOR_KIND_DEFAULT
	var d: ItemDef = ItemDB.get_def(def_id)
	if d == null:
		return ARMOR_KIND_DEFAULT
	return clampi(int(d.stat(ARMOR_KIND_KEY, 0.0)), 0, ARMOR_KIND_ALT)


## 单件装备 → 皮肤 spec 片段：{<槽>: 材质档, <槽>_kind: 形态, <槽>_qual: 品质}。
## 槽 = ItemDef.equip_slot()（物品决定自己画在哪）；只写带 armor_tier 的件，
## 武器/盾/材料/未知 def = 空字典。qual 只在 ≥ 精良时写（普通 = 皮肤层缺省）。
## 返回的是原始字典，视觉层入口统一归一化（stick_rig normalize_spec）。
static func armor_skin(def_id: StringName, qual: int = ItemQuality.NORMAL) -> Dictionary:
	var out: Dictionary = {}
	var tier := armor_visual_tier(def_id)
	if tier <= ARMOR_TIER_NONE:
		return out
	var slot: StringName = ItemDB.get_def(def_id).equip_slot()
	if slot == &"":
		return out
	out[String(slot)] = tier
	var kind := armor_visual_kind(def_id)
	if kind != ARMOR_KIND_DEFAULT:
		out[String(slot) + "_kind"] = kind
	var q := ItemQuality.normalize(qual)
	if q > ItemQuality.NORMAL:
		out[String(slot) + "_qual"] = q
	return out


## 多件装备 → 皮肤 spec（各件片段合并）。pieces 每项 = ItemStack / def_id /
## {"id": def_id, "qual": 品质} 三种任一；空条目、未知 def 自动跳过。
## 同槽出现多件时后者覆盖前者（调用侧保证一槽一件）。
static func skin_spec(pieces: Array) -> Dictionary:
	var out: Dictionary = {}
	for piece: Variant in pieces:
		var def_id: StringName = &""
		var qual: int = ItemQuality.NORMAL
		if piece is ItemStack:
			if not (piece as ItemStack).is_empty():
				def_id = (piece as ItemStack).def_id
				qual = (piece as ItemStack).qual
		elif piece is Dictionary:
			def_id = StringName(str(piece.get("id", "")))
			qual = int(piece.get("qual", ItemQuality.NORMAL))
		elif piece is String or piece is StringName:
			def_id = StringName(piece)
		out.merge(armor_skin(def_id, qual), true)
	return out
