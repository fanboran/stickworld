extends Node
## 集成测试：五类新武器的实体落点（EU-8a 的集成断言）。
##
## 覆盖：
##   1. 实体 set_loadout({main_hand: 战斧}) → weapon_mount.weapon_type == 7，
##      重挂后身份表 weapon_stats.gd 生效（armor_pen == 0.6）；
##   2. 玩家背包 wield(手弩) → 实体 weapon_type == 10、弹药指向箭矢，
##      出一箭（weapon_ranged 的耗弹入口 spend_ammo）箭矢 50 → 49；
##   3. 玩家背包 wield(投石索) → weapon_type == 11、ammo_id 为空，
##      has_ammo() 恒真且出弹不扣箭矢。
##
## 为什么不留 unit 层：本条要真实 StickmanEntity 的武器挂点与延迟重挂
## （weapon_type setter 在树内才 call_deferred _reload_weapons，身份表在重挂
## 尾部落载）；unit 层纪律是不进场景树实体，故拆到 integration。
##
## 运行：godot --headless --path stick-world res://tests/integration/test_weapon_items_equip.tscn -- --fresh-start
## 退出码：0 通过，1 失败

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const STICKMAN_SCENE: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
const InventoryServiceScript := preload("res://modules/inventory/scripts/inventory_service.gd")
## 身份表（"斧就是慢而重"的真相源）：期望值从表读，不写死与表不符的数
const ScriptWeaponStats := preload("res://modules/units/scripts/entity/weapon_stats.gd")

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

	# ── 用例 1：set_loadout 战斧 → 类型 7 + 身份表生效 ──
	_runner.begin_test("set_loadout: 战斧 → weapon_type 7 且身份表破甲落载")
	entity.call("set_loadout", {"main_hand": "wpn_axe_001"})
	_runner.assert_equal(int(wm.weapon_type), 7, "主手覆盖为战斧（AXE=7）")
	var identity_ok: bool = await TestHelpers.await_condition(
			func() -> bool: return is_equal_approx(float(wm.armor_pen), 0.6),
			2.0, "战斧身份表破甲落载")
	_runner.assert_true(identity_ok, "重挂后身份表应把 armor_pen 落成 0.6")
	_runner.assert_approx(float(wm.armor_pen),
			float(ScriptWeaponStats.get_stats(7)["armor_pen"]), 0.0001,
			"破甲值应与 weapon_stats.gd 的斧身份行一致")
	_runner.end_test()

	# ── 用例 2/3：玩家背包换装 → 实体武器与耗弹 ──
	var svc: Node = InventoryServiceScript.new()
	add_child(svc)
	# 不跑 setup()（会发开局包），只接装备变化→实体的落点（test_item_quality 同款夹具）
	svc.inventory.equipment_changed.connect(svc._apply_equipment_to_entity)
	svc._on_user_control_started(entity)
	var inv = svc.inventory
	inv.add_item(&"ammo_arrow_001", 50)

	_runner.begin_test("wield(手弩): 换装到 CROSSBOW=10，出一箭箭矢 −1")
	inv.add_item(&"wpn_crossbow_001", 1)
	_runner.assert_true(inv.wield(&"wpn_crossbow_001"), "背包里的手弩可换装")
	_runner.assert_equal(int(wm.weapon_type), 10, "换上手弩 → CROSSBOW=10")
	_runner.assert_equal(wm.current_ammo_id(), &"ammo_arrow_001", "手弩弹药指向箭矢")
	_runner.assert_true(wm.has_ammo(), "有箭可射")
	# spend_ammo 是 weapon_ranged 两个 fire 函数的耗弹入口（射一箭的同一调用）
	_runner.assert_true(wm.spend_ammo(), "出箭扣 1 发")
	_runner.assert_equal(inv.count_of(&"ammo_arrow_001"), 49, "箭矢 50→49")
	_runner.end_test()

	_runner.begin_test("wield(投石索): 换装到 SLING=11，免弹不扣箭矢")
	inv.add_item(&"wpn_sling_001", 1)
	_runner.assert_true(inv.wield(&"wpn_sling_001"), "背包里的投石索可换装")
	_runner.assert_equal(int(wm.weapon_type), 11, "换上投石索 → SLING=11")
	_runner.assert_equal(wm.current_ammo_id(), &"", "投石索 ammo_id 为空")
	_runner.assert_true(wm.has_ammo(), "免弹武器恒可射")
	_runner.assert_true(wm.spend_ammo(), "免弹武器不扣弹")
	_runner.assert_equal(inv.count_of(&"ammo_arrow_001"), 49, "箭矢不因投石索减少")
	_runner.end_test()

	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
