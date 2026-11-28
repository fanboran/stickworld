extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：战斗线五类新武器的物品条目与开局发放（EU-8a）。
##
## 覆盖：
## ① 武器类型 0~4 与 7~11 每个类型在 ItemsAPI.WEAPON_ITEM_BY_TYPE 有条目，
##    条目的 weapon_type 与键互指、条目 id 两两不同（防映射撞车退化成剑）；
## ② 五个新条目：名称/重量/图标照口径，attack_mult / speed_mult 一律 1.0
##    （武器手感只在 weapon_stats.gd，不在物品层叠第二套），手弩耗箭矢且双手、
##    投石索 ammo_id 为空（免弹）；
## ③ 开局包五件各 1，快捷栏 1~6 不动、7~10 预指派战斧/战锤/长戟/手弩，
##    投石索留在背包里没有被指派；
## ④ 弹药数据面：WeaponMount 按武器类型从条目读 ammo_id（弩=箭矢 / 投石索=空）。
##
## 实体侧的落点断言（set_loadout → weapon_type 7 + 身份表 armor_pen、玩家背包
## wield(手弩) 射一箭扣箭矢）在 tests/integration/test_weapon_items_equip.gd——
## unit 层不实例化场景树实体，纯数据/纯逻辑套件留在批跑里。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptItemDB := preload("res://modules/items/core/item_db.gd")
const ScriptItemDef := preload("res://modules/items/core/item_def.gd")
const ScriptItemsAPI := preload("res://modules/items/api.gd")
const ScriptInventoryService := preload("res://modules/inventory/scripts/inventory_service.gd")
const ScriptPlayerInventory := preload("res://modules/inventory/scripts/player_inventory.gd")
const ScriptWeaponMount := preload("res://modules/units/scripts/entity/weapon_mount.gd")

## 五类新武器的口径（类型 → 条目 id / 名称 / 图标 / 重量；任务书 EU-8 口径）
const NEW_WEAPON_SPECS: Dictionary = {
	7: {"id": &"wpn_axe_001", "name": "战斧", "icon": "斧头_64.png", "weight": 6.0},
	8: {"id": &"wpn_hammer_001", "name": "战锤", "icon": "锻造锤_64.png", "weight": 7.0},
	9: {"id": &"wpn_halberd_001", "name": "长戟", "icon": "长戟_64.png", "weight": 7.0},
	10: {"id": &"wpn_crossbow_001", "name": "手弩", "icon": "弩_64.png", "weight": 4.0},
	11: {"id": &"wpn_sling_001", "name": "投石索", "icon": "弹弓_64.png", "weight": 1.0},
}
## 开放给玩家的武器类型（0~4 既有 + 7~11 新五类；MERIC=5 / NONE=6 无条目）
const OPEN_WEAPON_TYPES: Array[int] = [0, 1, 2, 3, 4, 7, 8, 9, 10, 11]

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("武器条目: 0~4 与 7~11 类型↔条目互指", _test_type_mapping)
	_runner.add_test("武器条目: 五件新武器的名称/重量/图标/乘子/弹药口径", _test_new_item_defs)
	_runner.add_test("开局发放: 五件随包 + 快捷栏 7~10 预指派", _test_starter_kit)
	_runner.add_test("弹药: 手弩指向箭矢、投石索免弹（WeaponMount 读取）", _test_ammo_contract)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ① 类型 ↔ 条目互指：每个开放类型的条目必须存在、类别是武器、条目自带的
## weapon_type 回指同一个键；同一条目不能被两个类型共用。
func _test_type_mapping() -> void:
	var seen: Dictionary = {}
	for wt in OPEN_WEAPON_TYPES:
		_runner.assert_true(ScriptItemsAPI.WEAPON_ITEM_BY_TYPE.has(wt),
				"武器类型 %d 没有物品条目映射" % wt)
		var id: StringName = ScriptItemsAPI.WEAPON_ITEM_BY_TYPE.get(wt, &"")
		_runner.assert_not_equal(id, &"", "武器类型 %d 的条目 id 不能为空" % wt)
		if id == &"":
			continue
		_runner.assert_false(seen.has(id),
				"武器类型 %d 与类型 %s 指向同一条目 %s" % [wt, str(seen.get(id)), id])
		seen[id] = wt
		var def: Variant = ScriptItemDB.get_def(id)
		_runner.assert_not_null(def, "武器类型 %d 的条目 %s 未注册" % [wt, id])
		if def == null:
			continue
		_runner.assert_equal(def.category, ScriptItemDef.Category.WEAPON,
				"条目 %s 的类别应为武器" % id)
		_runner.assert_equal(int(def.weapon_type), wt,
				"条目 %s 的 weapon_type 应回指类型 %d" % [id, wt])
	# 新五类的 id 与口径逐一相符（0~4 不在这里锁，历史条目保持原样）
	for wt in NEW_WEAPON_SPECS:
		_runner.assert_equal(ScriptItemsAPI.WEAPON_ITEM_BY_TYPE.get(wt, &""),
				NEW_WEAPON_SPECS[wt]["id"], "类型 %d 的条目 id 与口径不符" % wt)


## ② 新条目字段：图标能 load、重量照口径、attack_mult / speed_mult = 1.0，
## 弩耗箭矢 + 双手、投石索免弹；斧/锤/戟不耗弹、不双手。
func _test_new_item_defs() -> void:
	for wt in NEW_WEAPON_SPECS:
		var spec: Dictionary = NEW_WEAPON_SPECS[wt]
		var id: StringName = spec["id"]
		var def: Variant = ScriptItemDB.get_def(id)
		_runner.assert_not_null(def, "新武器条目 %s 未注册" % id)
		if def == null:
			continue
		_runner.assert_equal(def.display_name, spec["name"], "条目 %s 的名称" % id)
		_runner.assert_equal(def.category, ScriptItemDef.Category.WEAPON,
				"条目 %s 的类别应为武器" % id)
		_runner.assert_equal(def.max_stack, 1, "装备类条目 %s 不可堆叠" % id)
		_runner.assert_false(String(def.description).is_empty(), "条目 %s 缺描述文案" % id)
		# 图标：条目贴图已挂上，且图标库路径可 load（64 档存在）
		_runner.assert_not_null(def.icon, "条目 %s 的 icon 未加载" % id)
		if def.icon != null:
			_runner.assert_gt(float(def.icon.get_width()), 0.0, "条目 %s 的图标宽度异常" % id)
		var icon_tex: Texture2D = load(ScriptItemDB.ICONS + str(spec["icon"])) as Texture2D
		_runner.assert_not_null(icon_tex, "图标 %s 不可加载" % spec["icon"])
		# 武器手感只在身份表：条目不叠第二套 attack/speed 乘子
		_runner.assert_approx(float(def.stat("attack_mult", -1.0)), 1.0, 0.0001,
				"条目 %s 的 attack_mult 应为 1.0（手感归 weapon_stats）" % id)
		_runner.assert_approx(float(def.stat("speed_mult", -1.0)), 1.0, 0.0001,
				"条目 %s 的 speed_mult 应为 1.0（手感归 weapon_stats）" % id)
		_runner.assert_approx(float(def.stat("weight", -1.0)), float(spec["weight"]), 0.0001,
				"条目 %s 的重量与口径不符" % id)
		var wt_int: int = int(wt)
		if wt_int == 10:  # 手弩：耗箭矢 + 双手
			_runner.assert_equal(def.ammo_id, &"ammo_arrow_001", "手弩的弹药应为箭矢")
			_runner.assert_true(def.two_handed, "手弩是双手武器（不能持盾）")
		elif wt_int == 11:  # 投石索：免弹
			_runner.assert_equal(def.ammo_id, &"", "投石索 ammo_id 应为空（免弹）")
			_runner.assert_false(def.two_handed, "投石索不是双手武器")
		else:  # 斧/锤/戟：近战免弹、单手
			_runner.assert_equal(def.ammo_id, &"", "近战武器 %s 不应耗弹" % id)
			_runner.assert_false(def.two_handed, "近战武器 %s 不应是双手" % id)


## ③ 开局发放：五件各 1；快捷栏 1~6 不动，7~10 = 斧/锤/戟/弩；投石索不被指派。
func _test_starter_kit() -> void:
	var service: Node = ScriptInventoryService.new()
	service.grant_starter_kit()
	var inv: ScriptPlayerInventory = service.inventory
	for wt in NEW_WEAPON_SPECS:
		var id: StringName = NEW_WEAPON_SPECS[wt]["id"]
		_runner.assert_equal(inv.count_of(id), 1, "开局包应各发一件 %s" % id)
	# 1~6 既有指派不动（口径：新武器只追加在 7 格之后）
	var legacy: Array[StringName] = [
		&"wpn_sword_001", &"wpn_spear_001", &"wpn_bow_001",
		&"wpn_pickaxe_001", &"wpn_staff_001", &"con_bandage",
	]
	for i in legacy.size():
		_runner.assert_equal(inv.hotbar[i], legacy[i], "快捷栏 %d 格应保持 %s" % [i + 1, legacy[i]])
	# 7~10 预指派四件
	var preassigned: Array[StringName] = [
		&"wpn_axe_001", &"wpn_hammer_001", &"wpn_halberd_001", &"wpn_crossbow_001",
	]
	for i in preassigned.size():
		_runner.assert_equal(inv.hotbar[6 + i], preassigned[i],
				"快捷栏 %d 格应预指派 %s" % [7 + i, preassigned[i]])
	# 投石索留在背包：快捷栏任何格都不应出现它
	var sling_assigned: bool = false
	for i in ScriptPlayerInventory.HOTBAR_SIZE:
		if inv.hotbar[i] == &"wpn_sling_001":
			sling_assigned = true
	_runner.assert_false(sling_assigned, "投石索不应被预指派（留给玩家自己指派）")
	_runner.assert_equal(inv.count_of(&"wpn_sling_001"), 1, "投石索在背包里")
	service.free()


## ④ 弹药数据面：WeaponMount 经 ItemsAPI 从条目读 ammo_id。
## 耗弹细节（玩家背包一箭 −1）在集成套件里跑真实实体/背包链。
func _test_ammo_contract() -> void:
	var wm: Node = ScriptWeaponMount.new()
	wm.weapon_type = 10  # CROSSBOW（不进树，setter 不触发重挂）
	_runner.assert_equal(wm.current_ammo_id(), &"ammo_arrow_001", "手弩弹药指向箭矢")
	_runner.assert_true(wm.has_ammo(), "无弹药源（NPC 口径）恒可射")
	_runner.assert_true(wm.spend_ammo(), "无源不扣弹")
	wm.weapon_type = 11  # SLING
	_runner.assert_equal(wm.current_ammo_id(), &"", "投石索免弹")
	_runner.assert_true(wm.has_ammo(), "免弹武器恒可射")
	_runner.assert_true(wm.spend_ammo(), "免弹武器不扣弹")
	wm.free()
