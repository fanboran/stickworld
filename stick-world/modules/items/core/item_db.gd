class_name ItemDB
extends Object
## 物品注册表（id → ItemDef）。当前真相源 = 内置 GDScript 定义。
##
## 为什么不是 .tres：excel 管线导出的 BalanceResource 是无类型 variables 字典
## 且 icon_path 全悬空；类型化导出落地后，把 _build_defs() 换成表装载即可迁移
## （设计文档 §2.2）。

## 图标目录：优先 AI 128px 成品（assets/icons/ai/<母题>_128.png），缺项回退旧 64px 成品；
## 武器/盾的实战模型贴图由 modules/units 的武器场景直接引用（weapon_*.tscn），与 UI 图标两不相干
const ICONS := "res://assets/icons/"
const AI_ICONS := "res://assets/icons/ai/"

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


## 按母题名优先加载 AI 128px 图标，缺失回退旧 64px 成品
static func _load_icon(icon_path: String) -> Texture2D:
	if icon_path.is_empty():
		return null
	var stem: String = icon_path.get_basename()
	for suffix in ["_64", "_128", "_256"]:
		if stem.ends_with(suffix):
			stem = stem.substr(0, stem.length() - suffix.length())
			break
	var ai_path := "%s%s_128.png" % [AI_ICONS, stem]
	if ResourceLoader.exists(ai_path):
		return load(ai_path) as Texture2D
	var fallback := ICONS + icon_path
	if ResourceLoader.exists(fallback):
		return load(fallback) as Texture2D
	return null


static func _def(id: String, name: String, cat: int, max_stack: int,
		icon_path: String = "", stats: Dictionary = {}, weapon_type: int = -1,
		two_handed: bool = false, desc: String = "", ammo_id: String = "") -> void:
	var d := ItemDef.new()
	d.id = StringName(id)
	d.display_name = name
	d.category = cat as ItemDef.Category
	d.max_stack = max_stack
	d.icon = _load_icon(icon_path)
	d.stats = stats
	d.weapon_type = weapon_type
	d.two_handed = two_handed
	d.ammo_id = StringName(ammo_id)
	d.description = desc
	_defs[d.id] = d


static func _build_defs() -> void:
	# 图标 = 图标管线成品（母题中文名_64.png）；全物品接线，无贴图走简笔兜底
	# ── 武器（weapon_type 对齐 WeaponMount.WeaponType；MERIC 祭司专用不开放）──
	#    战斗身份（冷却/破甲/横扫/击退/眩晕/弹道）住在 weapon_stats.gd；战斗线
	#    新条目（7~11）的 attack_mult / speed_mult 一律 1.0，不在物品层叠第二套手感。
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
	# ── 战斗线五类武器（weapon_type 7~11；身份表 = weapon_stats.gd，数值差异
	#    全由它承担。弹药口径：弩耗箭矢（与弓同一种、不新开产线），投石索免弹
	#    （石块随地可取）。弩双手 = 不能持盾，与弓同规则）──
	_def("wpn_axe_001", "战斧", ItemDef.Category.WEAPON, 1, "斧头_64.png",
			{"attack_mult": 1.0, "speed_mult": 1.0, "weight": 6}, 7, false,
			"慢劈破甲。一斧无视六成护甲，代价是挥得慢。")
	_def("wpn_hammer_001", "战锤", ItemDef.Category.WEAPON, 1, "锻造锤_64.png",
			{"attack_mult": 1.0, "speed_mult": 1.0, "weight": 7}, 8, false,
			"重砸眩晕。砸中的人长时间发懵，还会被撞飞进后排。")
	_def("wpn_halberd_001", "长戟", ItemDef.Category.WEAPON, 1, "长戟_64.png",
			{"attack_mult": 1.0, "speed_mult": 1.0, "weight": 7}, 9, false,
			"长柄横扫。一记横扫同时割倒身前三个人。")
	_def("wpn_crossbow_001", "手弩", ItemDef.Category.WEAPON, 1, "弩_64.png",
			{"attack_mult": 1.0, "speed_mult": 1.0, "weight": 4}, 10, true,
			"双手武器。平射三连穿，无视大部分护甲，装填慢；每箭消耗一支箭矢，射空不能射，装备时无法持盾。",
			"ammo_arrow_001")
	_def("wpn_sling_001", "投石索", ItemDef.Category.WEAPON, 1, "弹弓_64.png",
			{"attack_mult": 1.0, "speed_mult": 1.0, "weight": 1}, 11, false,
			"短程抛石。石头随地可取，击退最重，专把人撞进人堆。")
	# ── 盾 ──
	_def("shd_wood_001", "木盾", ItemDef.Category.SHIELD, 1, "圆盾_64.png",
			{"weight": 6}, -1, false,
			"左手圆盾。按住右键举盾格挡正面来袭。")
	# ── 护甲（9 槽里的 7 个护甲槽；damage_reduction 单件减伤率 / speed_penalty
	#    移速乘子）──
	#    id = arm_<slot>_<material>[_<variant>]
	#      slot     = head shoulder chest hands legs feet back
	#      material = 四档材质词，与跨线契约《装备材质与生产链》§一 一一对应：
	#                 cloth 布 ← 主材 cloth / leather 皮 ← leather /
	#                 mail 锁子 ← iron_ingot / plate 板 ← iron_plate（没有第五种）
	#      variant  = 同槽的备选件后缀（hood / cape / robe / quiver）
	#    外观与减伤分开配置：
	#      armor_tier  外观材质档 1 布 / 2 皮 / 3 锁子 / 4 板——皮肤分档的单一
	#                  真相源，视觉层只读本字段（ItemsAPI.armor_visual_tier），
	#                  不按 def_id 猜材质。纯外观件（披风/背包/箭袋）也填，决定取色
	#      armor_kind  同槽的备选件形态（1 = 备选，缺省 0 = 默认件）
	#    减伤口径：头/胸/腿三大件是既有的平衡锚点（布 0.13 / 皮 0.26 / 锁子 0.46；
	#    板甲三件 0.66 顶到封顶 0.6）。部位化新增的小件（肩/手/脚）只加边际防护
	#    ——皮 +0.04、锁子 +0.07；上乘全套锁子 0.65 同样由 ItemQuality 的封顶兜住。
	#    小件数值为占位梯度，待战斗线校准。
	#    产出：只有 chest 四档进了经济产线（军械坊，见 ItemsAPI.GEAR_ITEM_BY_GOODS）；
	#    其余槽位暂无产线，原型期靠开局发放可得（InventoryService.STARTER_PACK）。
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
	# ── 板（档 4，军械坊铆接位出品；军械坊货物 plate_armor 的实例化目标）──
	# 减伤/重量沿布0.05→皮0.10→锁0.18梯度外推
	_def("arm_chest_plate", "板甲", ItemDef.Category.ARMOR_CHEST, 1, "甲片_64.png",
			{"damage_reduction": 0.26, "speed_penalty": 0.90, "weight": 9, "armor_tier": 4})
	# ── 部位化补位（chest 四档之外的槽 × 材质；暂无产线，开局发放可得）──
	# 头/腿板甲档沿各自 布→皮→锁 梯度按胸甲的 锁→板 比例外推。
	_def("arm_head_plate", "铁盔", ItemDef.Category.ARMOR_HEAD, 1, "头盔_64.png",
			{"damage_reduction": 0.20, "speed_penalty": 0.94, "weight": 5, "armor_tier": 4})
	_def("arm_legs_plate", "板甲护腿", ItemDef.Category.ARMOR_LEGS, 1, "",
			{"damage_reduction": 0.20, "speed_penalty": 0.93, "weight": 6, "armor_tier": 4})
	_def("arm_shoulder_cloth", "布护肩", ItemDef.Category.ARMOR_SHOULDER, 1, "",
			{"damage_reduction": 0.01, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1})
	_def("arm_shoulder_leather", "皮护肩", ItemDef.Category.ARMOR_SHOULDER, 1, "",
			{"damage_reduction": 0.02, "speed_penalty": 0.99, "weight": 2, "armor_tier": 2})
	_def("arm_shoulder_mail", "锁子护肩", ItemDef.Category.ARMOR_SHOULDER, 1, "",
			{"damage_reduction": 0.03, "speed_penalty": 0.98, "weight": 3, "armor_tier": 3})
	_def("arm_shoulder_plate", "板甲护肩", ItemDef.Category.ARMOR_SHOULDER, 1, "",
			{"damage_reduction": 0.04, "speed_penalty": 0.97, "weight": 4, "armor_tier": 4})
	_def("arm_hands_cloth", "布护腕", ItemDef.Category.ARMOR_HANDS, 1, "",
			{"damage_reduction": 0.01, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1})
	_def("arm_hands_leather", "皮护腕", ItemDef.Category.ARMOR_HANDS, 1, "",
			{"damage_reduction": 0.01, "speed_penalty": 1.0, "weight": 1, "armor_tier": 2})
	_def("arm_hands_mail", "锁子护腕", ItemDef.Category.ARMOR_HANDS, 1, "",
			{"damage_reduction": 0.02, "speed_penalty": 0.99, "weight": 1, "armor_tier": 3})
	_def("arm_hands_plate", "板甲护手", ItemDef.Category.ARMOR_HANDS, 1, "",
			{"damage_reduction": 0.03, "speed_penalty": 0.98, "weight": 2, "armor_tier": 4})
	_def("arm_feet_cloth", "布靴", ItemDef.Category.ARMOR_FEET, 1, "",
			{"damage_reduction": 0.01, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1})
	_def("arm_feet_leather", "皮靴", ItemDef.Category.ARMOR_FEET, 1, "",
			{"damage_reduction": 0.01, "speed_penalty": 1.0, "weight": 1, "armor_tier": 2})
	_def("arm_feet_mail", "锁子靴", ItemDef.Category.ARMOR_FEET, 1, "",
			{"damage_reduction": 0.02, "speed_penalty": 0.99, "weight": 2, "armor_tier": 3})
	_def("arm_feet_plate", "板甲靴", ItemDef.Category.ARMOR_FEET, 1, "",
			{"damage_reduction": 0.03, "speed_penalty": 0.98, "weight": 3, "armor_tier": 4})
	# 背部件纯外观（不减伤；品质只点亮缀色）
	_def("arm_back_cloth", "布背包", ItemDef.Category.BACK, 1, "背包_64.png",
			{"damage_reduction": 0.0, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1})
	_def("arm_back_leather", "皮背包", ItemDef.Category.BACK, 1, "背包_64.png",
			{"damage_reduction": 0.0, "speed_penalty": 1.0, "weight": 2, "armor_tier": 2})
	# ── 同槽备选件（armor_kind = 1：与该槽默认件互斥，一件占一槽）──
	_def("arm_head_cloth_hood", "兜帽", ItemDef.Category.ARMOR_HEAD, 1, "布头巾_64.png",
			{"damage_reduction": 0.02, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1,
			"armor_kind": 1},
			-1, false, "布兜帽。与头盔同占头部，换成它就是另一副打扮。")
	_def("arm_chest_cloth_robe", "布罩袍", ItemDef.Category.ARMOR_CHEST, 1, "布衣_64.png",
			{"damage_reduction": 0.05, "speed_penalty": 1.0, "weight": 2, "armor_tier": 1,
			"armor_kind": 1},
			-1, false, "垂到膝上的布袍，腰间束带。")
	_def("arm_shoulder_cloth_cape", "布披风", ItemDef.Category.ARMOR_SHOULDER, 1, "",
			{"damage_reduction": 0.0, "speed_penalty": 1.0, "weight": 1, "armor_tier": 1,
			"armor_kind": 1},
			-1, false, "披在肩后的布披风。不挡刀，只是好看。")
	_def("arm_back_leather_quiver", "箭袋", ItemDef.Category.BACK, 1, "箭矢_64.png",
			{"damage_reduction": 0.0, "speed_penalty": 1.0, "weight": 1, "armor_tier": 2,
			"armor_kind": 1},
			-1, false, "背在身后的箭袋，露出一束箭羽。")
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
	_def("mat_wood", "木材", ItemDef.Category.MATERIAL, 50, "木材_64.png",
			{"weight": 2}, -1, false, "建筑与冶炼的基础材料。")
	_def("mat_iron_ingot", "铁锭", ItemDef.Category.MATERIAL, 30, "铁锭_64.png",
			{"weight": 3}, -1, false, "冶炼成型的铁，锻造的原料。")
	_def("mat_silk", "丝绸", ItemDef.Category.MATERIAL, 20, "布_64.png",
			{"weight": 1}, -1, false, "轻软华贵的高档织物。")
