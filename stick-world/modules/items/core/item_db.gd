class_name ItemDB
extends Object
## 物品注册表（id → ItemDef）。当前真相源 = 内置 GDScript 定义。
##
## 为什么不是 .tres：excel 管线导出的 BalanceResource 是无类型 variables 字典
## 且 icon_path 全悬空；类型化导出落地后，把 _build_defs() 换成表装载即可迁移
## （设计文档 §2.2）。

## 图标目录（图标管线成品，母题中文名命名）；武器/盾的实战模型贴图由
## modules/units 的武器场景直接引用（weapon_*.tscn），与 UI 图标两不相干
const ICONS := "res://assets/icons/"

static var _defs: Dictionary = {}
static var _loaded: bool = false


static func get_def(id: StringName) -> ItemDef:
	_ensure_loaded()
	return _defs.get(id, null)


static func all_ids() -> Array:
	_ensure_loaded()
	return _defs.keys()


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_build_defs()


static func _def(id: String, name: String, cat: int, max_stack: int,
		icon_path: String = "", stats: Dictionary = {}, weapon_type: int = -1,
		two_handed: bool = false, desc: String = "", ammo_id: String = "") -> void:
	var d := ItemDef.new()
	d.id = StringName(id)
	d.display_name = name
	d.category = cat as ItemDef.Category
	d.max_stack = max_stack
	if not icon_path.is_empty():
		d.icon = load(ICONS + icon_path)
	d.stats = stats
	d.weapon_type = weapon_type
	d.two_handed = two_handed
	d.ammo_id = StringName(ammo_id)
	d.description = desc
	_defs[d.id] = d


static func _build_defs() -> void:
	# 图标 = 图标管线成品（母题中文名_64.png）；全物品接线，无贴图走简笔兜底
	# ── 武器（weapon_type 对齐 WeaponMount.WeaponType；MERIC 祭司专用不开放）──
	_def("wpn_sword_001", "铁剑", ItemDef.Category.WEAPON, 1, "短剑_64.png",
			{"attack_mult": 1.2, "speed_mult": 0.9, "weight": 5}, 0, false,
			"制式铁剑。挥砍均衡，士兵的可靠伙伴。")
	_def("wpn_spear_001", "长矛", ItemDef.Category.WEAPON, 1, "长矛_64.png",
			{"attack_mult": 1.0, "speed_mult": 0.95, "weight": 6}, 1, false,
			"长柄矛。距离优势明显，列阵时是铜墙铁壁。")
	_def("wpn_bow_001", "短弓", ItemDef.Category.WEAPON, 1, "弓箭_64.png",
			{"attack_mult": 0.8, "speed_mult": 1.0, "weight": 2, "spawn_ammo": 20},
			2, true,
			"双手武器。抛物线越顶抛射，装备时无法持盾。每箭消耗一支箭矢，射空不能射。",
			"ammo_arrow_001")
	_def("wpn_pickaxe_001", "铁镐", ItemDef.Category.WEAPON, 1, "十字镐_64.png",
			{"attack_mult": 0.6, "speed_mult": 1.0, "weight": 4}, 3, false,
			"采矿镐。敲石头顺手，敲人勉强。")
	_def("wpn_staff_001", "学徒法杖", ItemDef.Category.WEAPON, 1, "法杖_64.png",
			{"attack_mult": 1.0, "speed_mult": 0.8, "weight": 3}, 4, false,
			"施法媒介。不可格挡的魔法飞弹。")
	# ── 盾 ──
	_def("shd_wood_001", "木盾", ItemDef.Category.SHIELD, 1, "圆盾_64.png",
			{"weight": 6}, -1, false,
			"左手圆盾。按住右键举盾格挡正面来袭。")
	# ── 护甲（damage_reduction 单件减伤率 / speed_penalty 移速乘子 /
	#    armor_tier 外观材质档：1 布 / 2 皮 / 3 锁子——皮肤分档的单一真相源，
	#    视觉层只读本字段（ItemsAPI.armor_visual_tier），不按 def_id 猜材质）──
	_def("arm_head_cloth", "布头巾", ItemDef.Category.ARMOR_HEAD, 1, "布头巾_64.png",
			{"damage_reduction": 0.04, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1})
	_def("arm_chest_cloth", "布衣", ItemDef.Category.ARMOR_CHEST, 1, "布衣_64.png",
			{"damage_reduction": 0.05, "speed_penalty": 1.0, "weight": 2, "armor_tier": 1})
	_def("arm_legs_cloth", "布腿带", ItemDef.Category.ARMOR_LEGS, 1, "布腿带_64.png",
			{"damage_reduction": 0.04, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1})
	_def("arm_head_leather", "皮盔", ItemDef.Category.ARMOR_HEAD, 1, "皮盔_64.png",
			{"damage_reduction": 0.08, "speed_penalty": 0.99, "weight": 2, "armor_tier": 2})
	_def("arm_chest_leather", "皮甲", ItemDef.Category.ARMOR_CHEST, 1, "皮甲_64.png",
			{"damage_reduction": 0.10, "speed_penalty": 0.98, "weight": 3, "armor_tier": 2})
	_def("arm_legs_leather", "皮护胫", ItemDef.Category.ARMOR_LEGS, 1, "皮护胫_64.png",
			{"damage_reduction": 0.08, "speed_penalty": 0.99, "weight": 2, "armor_tier": 2})
	_def("arm_head_mail", "锁子头罩", ItemDef.Category.ARMOR_HEAD, 1, "锁子头罩_64.png",
			{"damage_reduction": 0.14, "speed_penalty": 0.96, "weight": 4, "armor_tier": 3})
	_def("arm_chest_mail", "锁子甲", ItemDef.Category.ARMOR_CHEST, 1, "锁子甲_64.png",
			{"damage_reduction": 0.18, "speed_penalty": 0.94, "weight": 6, "armor_tier": 3})
	_def("arm_legs_mail", "锁子护腿", ItemDef.Category.ARMOR_LEGS, 1, "锁子护腿_64.png",
			{"damage_reduction": 0.14, "speed_penalty": 0.96, "weight": 4, "armor_tier": 3})
	# ── 板（tier 4，军械坊铆接位出品；军械坊货物 plate_armor 的实例化目标）──
	# 减伤/重量沿布0.05→皮0.10→锁0.18梯度外推；暂无成品图标走简笔兜底
	_def("arm_chest_plate", "板甲", ItemDef.Category.ARMOR_CHEST, 1, "",
			{"damage_reduction": 0.26, "speed_penalty": 0.90, "weight": 9, "armor_tier": 4})
	# ── 消耗品 ──
	_def("con_bandage", "绷带", ItemDef.Category.CONSUMABLE, 99, "绷带_64.png",
			{"heal_amount": 30.0}, -1, false,
			"简单包扎，回复 30 点生命。数字键或点击 Hotbar 使用。")
	# ── 货币（玩家行囊里的现钱；经济账本 coin 是聚落公账，死亡惩罚等通道
	#    把公账扣出的部分散落成可拾取铜币。图标复用金币管线成品）
	_def("con_coin", "铜币", ItemDef.Category.MATERIAL, 9999, "金币_64.png",
			{"weight": 0.01}, -1, false,
			"通用货币。雇佣、交易与死亡散落都用它；聚落公账另有经济面板账本。")
	# ── 弹药（"弹药进 items 域"首个样板，蓝图《武器装备与个人库存》§4.2：
	#    箭为堆叠弹药物品，弓 def.ammo_id 指向本条；投矛/法术消耗沿同一通道。
	#    图标 = 战斗箭矢贴图斜置转制（assets/icons 程序转档，不跨模块引用））
	_def("ammo_arrow_001", "箭矢", ItemDef.Category.AMMO, 50, "箭矢_64.png",
			{"weight": 0.1}, -1, false,
			"弓用箭矢，一叠五十支。战场翻检掉落物或搜刮箭手尸体补箭。")
	# ── 矿物（背包可携带的采出物；堆叠限量——石材多、钻石稀缺。
	# 建造材料（木板等）不进背包：搬运占用双手（InteractionController
	# 的 carrying 机制），走区域仓库/工地交付链路）
	_def("mat_stone", "石料", ItemDef.Category.MATERIAL, 50, "石料_64.png",
			{"weight": 2}, -1, false, "采出的普通石材。")
	_def("mat_iron", "铁矿石", ItemDef.Category.MATERIAL, 30, "矿石_64.png",
			{"weight": 3}, -1, false, "含铁的矿石，冶炼的原料。")
	_def("mat_gold", "金砂", ItemDef.Category.MATERIAL, 20, "金砂_64.png",
			{"weight": 3}, -1, false, "闪亮的天然金，硬通货。")
	_def("mat_diamond", "钻石", ItemDef.Category.MATERIAL, 10, "钻石_64.png",
			{"weight": 1}, -1, false, "稀有晶体，价值连城。")
	# ── 资源品（与 resources.resource_id 一一映射，见 items/api.gd
	#    RESOURCE_BY_ITEM——村仓 RegionStorage 桥的双语词典。堆叠上限=玩家
	#    背包携带口径；村仓大宗仓储经容器 stack_overrides 放大）
	_def("mat_wood", "木材", ItemDef.Category.MATERIAL, 50, "",
			{"weight": 2}, -1, false, "建筑与冶炼的基础材料。")
	_def("mat_iron_ingot", "铁锭", ItemDef.Category.MATERIAL, 30, "",
			{"weight": 3}, -1, false, "冶炼成型的铁，锻造的原料。")
	_def("mat_silk", "丝绸", ItemDef.Category.MATERIAL, 20, "",
			{"weight": 1}, -1, false, "轻软华贵的高档织物。")
