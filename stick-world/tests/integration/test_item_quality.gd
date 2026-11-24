extends Node
## 集成测试：装备品质三档闭环（拾取 → 装备 → 战斗数值生效 → 接管还原）。
##
## 覆盖：
##   1. 地面掉落物带品质 → 拾取入包分条（同 def 普通/上乘并存）
##   2. 玩家装备上乘武器/护甲 → weapon_mount 伤害乘子与实体护甲减伤生效
##   3. NPC 个体 loadout 品质 → 武器品质系数 + 护甲品质加值落地
##   4. 接管结束 → 还原 NPC 自己的品质/护甲数值（玩家装备不残留）
##
## 运行：godot --headless --path stick-world res://tests/integration/test_item_quality.tscn
## 退出码：0 通过，1 失败

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const STICKMAN_SCENE: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
const InventoryServiceScript := preload("res://modules/inventory/scripts/inventory_service.gd")
const GroundItemScript := preload("res://modules/units/scripts/entity/ground_item.gd")
const ItemQualityScript := preload("res://modules/items/core/item_quality.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_run_tests_async()


func _run_tests_async() -> void:
	var entity: Node2D = STICKMAN_SCENE.instantiate()
	add_child(entity)
	var ready_ok: bool = await TestHelpers.await_condition(
			func() -> bool: return entity.get("rig") != null \
					and entity.get("weapon_mount") != null,
			5.0, "火柴人实体 rig/武器挂点装配")
	_runner.assert_true(ready_ok, "实体应在 5s 内装配出 rig 与武器挂点")
	if not ready_ok:
		print(_runner.summary())
		TestRunner.finish_process(self, 1)
		return
	var wm: Node = entity.get("weapon_mount")

	# 服务随测试节点生命周期（跨用例共享背包；不 track——track 每用例结束即释放）
	var svc: Node = InventoryServiceScript.new()
	add_child(svc)
	svc.inventory.equipment_changed.connect(svc._apply_equipment_to_entity)
	var inv = svc.inventory

	# ── 用例 1：掉落物带品质 → 拾取入包分条 ──
	_runner.begin_test("拾取: 上乘铁剑入包与普通铁剑并存")
	var drop: Node2D = GroundItemScript.new()
	add_child(drop)
	drop.setup(&"wpn_sword_001", 1, 3)
	var taken: int = drop.take_all(inv.bag)
	_runner.assert_equal(taken, 1, "拾取 1 件")
	_runner.assert_equal(inv.count_of(&"wpn_sword_001", 3), 1, "背包有上乘铁剑")
	inv.add_item(&"wpn_sword_001", 1, 1)
	_runner.assert_equal(inv.count_of(&"wpn_sword_001"), 2, "同 def 共 2 件")
	_runner.assert_equal(inv.bag.entry_count(), 2, "同 def 不同品质分两条目")
	_runner.end_test()

	# ── 用例 2：NPC loadout 品质落地（接管前建档 = 生产真实时序）──
	_runner.begin_test("NPC loadout: 品质/护甲数值落地")
	entity.call("set_loadout", {
		"main_hand": "wpn_spear_001", "main_hand_qual": 3,
		"armor_chest": "arm_chest_mail", "armor_chest_qual": 2,
	})
	_runner.assert_equal(int(wm.weapon_type), 1, "主手覆盖为长矛")
	_runner.assert_approx(float(wm.equip_attack_mult), 1.2, 0.0001,
			"NPC 上乘长矛 → 品质系数 ×1.2")
	_runner.assert_approx(float(entity.armor_damage_reduction), 0.19, 0.0001,
			"NPC 精良锁子胸 0.18+0.01")
	_runner.end_test()

	# ── 用例 3：玩家装备上乘 → 数值生效 ──
	_runner.begin_test("装备: 上乘武器/护甲数值生效")
	var was_controlled: bool = bool(entity.get("user_controlled"))
	entity.set("user_controlled", true)
	svc._on_user_control_started(entity)
	_runner.assert_true(inv.equip_from_backpack(&"wpn_sword_001", 3), "装备上乘铁剑")
	_runner.assert_approx(float(wm.equip_attack_mult), 1.2 * 1.2, 0.0001,
			"上乘铁剑 = attack_mult 1.2 × 品质 1.2")
	_runner.assert_approx(wm.effective_damage(), float(wm.damage) * 1.44, 0.0001,
			"有效伤害吃到品质系数")
	inv.add_item(&"arm_chest_mail", 1, 3)
	inv.equip_from_backpack(&"arm_chest_mail", 3)
	_runner.assert_approx(float(entity.armor_damage_reduction), 0.20, 0.0001,
			"上乘锁子胸 0.18+0.02")
	_runner.end_test()

	# ── 用例 4：接管结束还原 NPC 数值 ──
	_runner.begin_test("接管结束: 还原 NPC 自己的品质/护甲")
	svc._on_user_control_ended(entity)
	entity.set("user_controlled", was_controlled)
	_runner.assert_approx(float(wm.equip_attack_mult), 1.2, 0.0001,
			"玩家上乘武器不残留（回 NPC 长矛品质）")
	_runner.assert_equal(int(wm.weapon_type), 1, "武器类型还原成长矛")
	_runner.assert_approx(float(entity.armor_damage_reduction), 0.19, 0.0001,
			"护甲减伤还原成 NPC 精良锁子胸")
	_runner.end_test()

	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
