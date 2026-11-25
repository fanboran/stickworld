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


## 武器类型 → 玩家可用武器 def（对齐 WeaponMount.WeaponType 枚举序 0-5；
## MERIC=5 祭司专用不开放装备故无映射。死亡遗物生成/兵种武器物品化消费）
const WEAPON_ITEM_BY_TYPE: Dictionary = {
	0: &"wpn_sword_001",
	1: &"wpn_spear_001",
	2: &"wpn_bow_001",
	3: &"wpn_pickaxe_001",
	4: &"wpn_staff_001",
}

## 经济产线装备货物 → ItemDef（跨域唯一翻译表）：经济台账按货物 float 记账、
## 不区分个体品质；出库实例化（征募/守军投影/掉落生成）时经本表落到物品条目，
## 品质由产线质量台账在该瞬间戳记（见 docs/技术/架构/武器装备与个人库存.md §3.5）。
const GEAR_ITEM_BY_GOODS: Dictionary = {
	&"iron_sword": &"wpn_sword_001",
	&"iron_spear": &"wpn_spear_001",
	&"wood_bow": &"wpn_bow_001",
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


## 护甲外观材质档（ItemDef.stats["armor_tier"] 的键与语义）：
## 0 = 无护甲 / 1 布 / 2 皮 / 3 锁子。视觉层（火柴人皮肤）只读此档，
## 不按 def_id 猜材质——新增护甲条目只需在 ItemDB 填同一键即自动接皮肤。
const ARMOR_TIER_KEY := "armor_tier"
## 无护甲档位
const ARMOR_TIER_NONE := 0


## 物品 def 的护甲外观档（非护甲/未填返回 0；def 不存在安全回退 0）
static func armor_visual_tier(def_id: StringName) -> int:
	if def_id == &"":
		return ARMOR_TIER_NONE
	var d: ItemDef = ItemDB.get_def(def_id)
	if d == null:
		return ARMOR_TIER_NONE
	return clampi(int(d.stat(ARMOR_TIER_KEY, 0.0)), 0, 4)
