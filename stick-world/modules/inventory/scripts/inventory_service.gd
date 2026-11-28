class_name InventoryService
extends Node
## 背包服务 —— 玩家背包持有者 + 装备→实体桥接（模块对外的运行时中枢）。
##
## 职责（设计文档 docs/设计/系统/14-背包与装备系统.md §2.3）：
##   1. 持有唯一的玩家 PlayerInventory（背包跟着玩家走，不跟火柴人）
##   2. 监听装备变化 → 写入当前接管实体（weapon_type / 盾 / 各槽护甲聚合 /
##      武器 stats 乘子——attack_mult/speed_mult 经 weapon_mount 乘子字段生效）
##   3. 接管边界：接管记录实体原武器状态，脱离恢复（NPC 不感知背包）
##   4. 消耗品使用效果（绷带治疗 → 接管实体）
##   5. 初始装备发放 + 存档序列化（world_state 表 module_name="inventory"，
##      game_saving/game_loaded 信号直写——WorldState 同款契约）
## SystemSetup 装配后挂 GameRoot 下。

## 徒手武器类型（对齐 WeaponMount.WeaponType.NONE=6；本地常量防跨模块
## class_name 依赖成环——units 侧经 RegionStorage 依赖本模块的物品域）
const WEAPON_TYPE_NONE: int = 6

## 开局装备（发放后自动穿上；9 槽里先穿布甲三大件 + 布靴）
const STARTER_EQUIP: Array[StringName] = [
	&"wpn_sword_001", &"shd_wood_001",
	&"arm_head_cloth", &"arm_chest_cloth", &"arm_legs_cloth",
	&"arm_feet_cloth",
]
## 开局背包（原型全武器开放原则：与玩家全能换装的自由度等价；
## 弓/弩耗弹——配一叠箭让远程从开局即可用，战场掉落是后续补箭来源）。
## 斧/锤/戟/弩/投石索五件战斗线武器随包各一（身份数值在 weapon_stats.gd）。
## 护甲皮/锁子两套随包（开局穿布甲）：原型期让各档外观都可试穿验证，
## 数值增量与布甲同源（armor_tier + 减伤/移速字段），非并行状态。
## 肩/手/脚/背四槽的件随包各一：这四槽还没有经济产线（军械坊只出胸甲，
## 见 docs/技术/架构/数据与契约/装备材质与生产链契约.md），开局发放是
## 玩家拿到它们的唯一渠道——否则 9 槽里有 4 槽在游戏里永远空着。
const STARTER_PACK: Array = [
	[&"wpn_spear_001", 1], [&"wpn_bow_001", 1], [&"wpn_pickaxe_001", 1],
	[&"wpn_staff_001", 1], [&"ammo_arrow_001", 50], [&"con_bandage", 5],
	[&"wpn_axe_001", 1], [&"wpn_hammer_001", 1], [&"wpn_halberd_001", 1],
	[&"wpn_crossbow_001", 1], [&"wpn_sling_001", 1],
	[&"arm_head_leather", 1], [&"arm_chest_leather", 1], [&"arm_legs_leather", 1],
	[&"arm_head_mail", 1], [&"arm_chest_mail", 1], [&"arm_legs_mail", 1],
	[&"arm_shoulder_leather", 1], [&"arm_hands_leather", 1], [&"arm_feet_leather", 1],
	[&"arm_back_leather", 1], [&"arm_head_cloth_hood", 1], [&"arm_shoulder_cloth_cape", 1],
	[&"arm_back_leather_quiver", 1],
]
## 开局 Hotbar 预指派（1-6：五武器+绷带；7-10：战斧/战锤/长戟/手弩——
## 投石索留在背包，由玩家自己指派）
const STARTER_HOTBAR: Array[StringName] = [
	&"wpn_sword_001", &"wpn_spear_001", &"wpn_bow_001",
	&"wpn_pickaxe_001", &"wpn_staff_001", &"con_bandage",
	&"wpn_axe_001", &"wpn_hammer_001", &"wpn_halberd_001", &"wpn_crossbow_001",
]

var inventory: PlayerInventory = null

## 容器窗口 / 建筑菜单（模块自装配时注册；模块外只经 InventoryAPI 入口打开，
## 不再全树 find_child 屏幕节点）
var _container_screen: Node = null
var _building_menu_screen: Node = null

var _game_root: Node = null
## 当前桥接的接管实体（null = 未接管，装备变化只改数据不落地）
var _entity: Node = null
## User Control 前的实体武器状态（脱离时恢复）
var _orig_weapon_type: int = -1
var _orig_shield_enabled: bool = true
## User Control 前的实体装备数值（脱离时恢复——NPC 自己的品质/护甲不被玩家覆盖）
var _orig_equip_attack_mult: float = 1.0
var _orig_equip_speed_mult: float = 1.0
var _orig_armor_reduction: float = 0.0
var _orig_armor_speed: float = 1.0

# SQL 白名单（world_state 表与 WorldState 同契约；模块数据通道）
const _SQL_SELECT := "SELECT data FROM world_state WHERE slot_id = ? AND module_name = 'inventory'"
const _SQL_DELETE := "DELETE FROM world_state WHERE slot_id = ? AND module_name = 'inventory'"


func _init() -> void:
	inventory = PlayerInventory.new()


func setup(game_root: Node) -> void:
	_game_root = game_root
	inventory.equipment_changed.connect(_apply_equipment_to_entity)
	inventory.item_used.connect(_on_item_used)
	# bag→inventory_changed 转发桥（原在 PlayerInventory._init 以 lambda 自连，
	# 与 bag 成 RefCounted 引用环致进程退出泄漏；挂在树节点上环断在生命周期）
	inventory.bag.contents_changed.connect(_on_bag_contents_changed)
	if EventBus != null:
		EventBus.user_control_started.connect(_on_user_control_started)
		EventBus.user_control_ended.connect(_on_user_control_ended)
		if EventBus.has_signal("game_saving"):
			EventBus.game_saving.connect(_on_game_saving)
		if EventBus.has_signal("game_loaded"):
			EventBus.game_loaded.connect(_on_game_loaded)
	grant_starter_kit()


# ─────────────────────────────── 屏幕注册与打开 ────────────────────────────────

## 注册容器窗口（modules/inventory/setup.gd 装配时调用）。
func set_container_screen(screen: Node) -> void:
	_container_screen = screen


## 注册建筑交互菜单（modules/inventory/setup.gd 装配时调用）。
func set_building_menu_screen(screen: Node) -> void:
	_building_menu_screen = screen


## 打开容器双栏界面（翻包/村仓共用）。未装配屏幕或屏幕未就绪 → false。
func open_container_screen(container: ItemContainer, title: String) -> bool:
	if container == null:
		return false
	if _container_screen == null or not is_instance_valid(_container_screen):
		return false
	if not _container_screen.has_method("open_with"):
		return false
	_container_screen.open_with(container, title)
	return true


## 打开建筑交互菜单（actions 数据驱动）。未装配屏幕或屏幕未就绪 → false。
func open_building_menu(building_name: String, actions: Array) -> bool:
	if _building_menu_screen == null or not is_instance_valid(_building_menu_screen):
		return false
	if not _building_menu_screen.has_method("open_with"):
		return false
	_building_menu_screen.open_with(building_name, actions)
	return true


# ─────────────────────────────── 对外操作 ────────────────────────────────

## 数字键 1-9/0 / Hotbar 点击使用指派格（武器=换装，消耗品=使用需接管实体承接）。
## 返回发生动作的物品 id（空 StringName = 无事发生）
func use_hotbar_slot(index: int) -> StringName:
	var id: StringName = inventory.hotbar[index] if index >= 0 and index < PlayerInventory.HOTBAR_SIZE else &""
	if id == &"":
		return &""
	var def: ItemDef = ItemDB.get_def(id)
	# 消耗品需要接管实体承接治疗效果；武器换装随时可行
	if def != null and def.category == ItemDef.Category.CONSUMABLE \
			and (_entity == null or not is_instance_valid(_entity)):
		return &""
	return inventory.use_hotbar_slot(index)


## 滚轮切换武器（接管态滚轮语义，09 文档 §二）：循环下一个武器指派格并换装
func cycle_weapon(dir: int) -> StringName:
	return inventory.hotbar_cycle_weapon(dir)


## 背包内容变化 → inventory_changed 转发（UI 刷新锚点）
func _on_bag_contents_changed() -> void:
	inventory.inventory_changed.emit()


# ─────────────────────────────── 接管边界 ────────────────────────────────

func _on_user_control_started(entity: Node) -> void:
	_entity = entity
	var wm: Node = _get_weapon_mount(entity)
	if wm != null:
		_orig_weapon_type = int(wm.weapon_type)
		_orig_shield_enabled = bool(wm.shield_enabled)
		if "equip_attack_mult" in wm:
			_orig_equip_attack_mult = float(wm.equip_attack_mult)
		if "equip_speed_mult" in wm:
			_orig_equip_speed_mult = float(wm.equip_speed_mult)
		# 弹药容器注入（弓耗弹）：玩家接管期间武器射击从玩家背包扣弹
		#（weapon_mount.ammo_source；NPC 个体弹药=E-4，脱离即收回）
		if "ammo_source" in wm:
			wm.ammo_source = inventory.bag
	if entity != null and is_instance_valid(entity) and "armor_damage_reduction" in entity:
		_orig_armor_reduction = float(entity.armor_damage_reduction)
		_orig_armor_speed = float(entity.armor_speed_factor)
	_apply_equipment_to_entity()


func _on_user_control_ended(entity: Node) -> void:
	# 恢复实体原武器状态（背包装备只属于玩家）
	var wm: Node = _get_weapon_mount(entity)
	if wm != null:
		if "ammo_source" in wm:
			wm.ammo_source = null
		if _orig_weapon_type >= 0:
			wm.equipped_shield = false
			wm.shield_enabled = _orig_shield_enabled
			wm.weapon_type = _orig_weapon_type
			# 装备乘子一并复位（NPC 回自己的品质/兵种基准数值）
			if "equip_attack_mult" in wm:
				wm.equip_attack_mult = _orig_equip_attack_mult
			if "equip_speed_mult" in wm:
				wm.equip_speed_mult = _orig_equip_speed_mult
	if entity != null and is_instance_valid(entity) and "armor_speed_factor" in entity:
		entity.armor_speed_factor = _orig_armor_speed
		entity.armor_damage_reduction = _orig_armor_reduction
	# 装备皮肤还原成实体自己的 loadout（玩家背包的护甲外观不留给 NPC）
	if entity != null and is_instance_valid(entity) and entity.has_method("refresh_equip_skin"):
		entity.refresh_equip_skin()
	_entity = null


## 装备落地：主手武器 → weapon_type + stats 乘子；副手盾 → equipped_shield；
## 各护甲槽 → 减伤率 + 移速乘子（PlayerInventory 逐槽聚合，写实体字段，
## DamagePipeline/移速链消费）；护甲外观 → 皮肤 spec
func _apply_equipment_to_entity() -> void:
	if _entity == null or not is_instance_valid(_entity):
		return
	var wm: Node = _get_weapon_mount(_entity)
	if wm != null:
		var weapon: ItemStack = inventory.get_main_weapon()
		var wdef: ItemDef = weapon.def() if weapon != null and not weapon.is_empty() else null
		if wdef != null:
			wm.weapon_type = wdef.weapon_type
			# 武器伤害倍率 = 武器档 attack_mult × 品质系数（加法制：品质每档 +10%
			# 基础伤害，与 attack_mult 各乘一次，不参与跨件连乘——不动基础值，
			# battle_sim 校准锚点零影响，接管实体专属）。公式单点在
			# ItemQuality.weapon_attack_mult / weapon_speed_mult，界面属性对比同源。
			if "equip_attack_mult" in wm:
				wm.equip_attack_mult = ItemQuality.weapon_attack_mult(wdef, weapon.qual)
			if "equip_speed_mult" in wm:
				wm.equip_speed_mult = ItemQuality.weapon_speed_mult(wdef)
		else:
			wm.weapon_type = WEAPON_TYPE_NONE
			if "equip_attack_mult" in wm:
				wm.equip_attack_mult = 1.0
			if "equip_speed_mult" in wm:
				wm.equip_speed_mult = 1.0
		# User Control 期间兵种默认盾让位装备语义（否则矛兵卸盾后模型还在）；
		# 脱离时 _on_user_control_ended 恢复原 shield_enabled
		wm.shield_enabled = false
		wm.equipped_shield = inventory.has_shield()
	if "armor_speed_factor" in _entity:
		_entity.armor_speed_factor = inventory.armor_speed_factor()
		_entity.armor_damage_reduction = inventory.armor_damage_reduction()
	# 护甲外观：装备槽 → 皮肤 spec（2D rig 直接落地；HD-2D 宿主逐帧镜像
	# get_equip_skin）。同一份背包数据驱动数值与外观，无并行状态。
	if _entity.has_method("set_equip_skin"):
		_entity.set_equip_skin(inventory.equip_visual())


# ─────────────────────────────── 消耗品效果 ────────────────────────────────

## 物品使用效果分派（当前仅治疗类）
func _on_item_used(def_id: StringName) -> void:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null:
		return
	match def.category:
		ItemDef.Category.CONSUMABLE:
			_apply_heal(def)


## 治疗类消耗品：回复接管实体生命（StatusEffects 正向入口，不走 DamagePipeline）
func _apply_heal(def: ItemDef) -> void:
	var amount: float = def.stat("heal_amount", 0.0)
	if amount <= 0.0 or _entity == null or not is_instance_valid(_entity):
		return
	var health: Node = _entity.get_node_or_null("HealthComponent") \
			if _entity.has_method("get_node_or_null") else null
	if health != null and health.has_method("heal"):
		health.heal(amount)


# ─────────────────────────────── 初始物品 / 序列化 ────────────────────────────────

## 开局发放：先装备基础套装，背包再放全武器 + 绷带，Hotbar 预指派
func grant_starter_kit() -> void:
	for id in STARTER_EQUIP:
		inventory.add_item(id, 1)
		inventory.equip_from_backpack(id)
	for pair in STARTER_PACK:
		inventory.add_item(pair[0], int(pair[1]))
	for i in mini(STARTER_HOTBAR.size(), PlayerInventory.HOTBAR_SIZE):
		inventory.hotbar_assign(i, STARTER_HOTBAR[i])


## 存档回调：背包/装备/Hotbar 指派写 world_state 表（module_name="inventory"）
func _on_game_saving(_slot_index: int) -> void:
	var db = SaveManager.get_db() if SaveManager and SaveManager.has_method("get_db") else null
	var slot_id: int = SaveManager.get_current_slot() if SaveManager and SaveManager.has_method("get_current_slot") else -1
	if db == null or slot_id < 0:
		return
	db.query_with_bindings(_SQL_DELETE, [slot_id])
	if not db.insert_row("world_state", {
		"slot_id": slot_id,
		"module_name": "inventory",
		"data": JSON.stringify(inventory.to_dict()),
	}):
		push_error("[InventoryService] 背包存档写入失败 slot=%d: %s" % [slot_id, str(db.error_message)])


## 读档回调：从 world_state 表恢复（无行=新档，保持开局发放结果）
func _on_game_loaded(slot_index: int) -> void:
	var db = SaveManager.get_db() if SaveManager and SaveManager.has_method("get_db") else null
	if db == null:
		return
	var rows: Array = []
	if db.query_with_bindings(_SQL_SELECT, [slot_index]):
		rows = db.query_result
	if rows.is_empty():
		return
	var parsed = JSON.parse_string(str(rows[0]["data"]))
	if typeof(parsed) == TYPE_DICTIONARY:
		inventory.from_dict(parsed)


func to_dict() -> Dictionary:
	return inventory.to_dict()


func from_dict(d: Dictionary) -> void:
	inventory.from_dict(d)


# ─────────────────────────────── 内部 ────────────────────────────────

func _get_weapon_mount(entity: Node) -> Node:
	if entity == null or not is_instance_valid(entity):
		return null
	return entity.get_node_or_null("WeaponMount")
