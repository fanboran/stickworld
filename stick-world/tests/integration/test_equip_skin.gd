extends Node
## 集成测试：装备皮肤落到生产实体链路（loadout / 玩家背包 → 2D rig）。
##
## 覆盖：
##   1. 个体 loadout 护甲三槽 → entity.set_loadout → 2D rig 护甲部件显隐（锁子 19/皮 11/布 5/裸 0）
##   2. 玩家接管：InventoryService 装备槽 → set_equip_skin（同一份 items 数据）
##   3. 接管结束：refresh_equip_skin 还原成实体自己的 loadout（玩家护甲外观不残留）
##
## 运行：godot --headless --path stick-world res://tests/integration/test_equip_skin.tscn
## 退出码：0 通过，1 失败

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const STICKMAN_SCENE: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
const InventoryServiceScript := preload("res://modules/inventory/scripts/inventory_service.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_run_tests_async()


func _run_tests_async() -> void:
	var entity: Node2D = STICKMAN_SCENE.instantiate()
	add_child(entity)
	var rig_ready: bool = await TestHelpers.await_condition(
			func() -> bool: return entity.get("rig") != null,
			5.0, "火柴人实体 rig 装配")
	_runner.assert_true(rig_ready, "实体应在 5s 内装配出 rig")
	if not rig_ready:
		print(_runner.summary())
		TestRunner.finish_process(self, 1)
		return
	var rig: Node2D = entity.get("rig")

	# ── 用例 1：裸装 ──
	_runner.begin_test("实体: 无 loadout 时无护甲部件")
	_runner.assert_equal(_visible_armor(rig), 0, "裸装可见护甲件 0")
	_runner.assert_equal(int(entity.call("get_equip_skin").get("head", 0)), 0, "spec head=0")
	_runner.end_test()

	# ── 用例 2：个体 loadout 三档 ──
	_runner.begin_test("实体: loadout 护甲 → 皮肤三档显隐")
	entity.call("set_loadout", {
		"armor_head": "arm_head_mail",
		"armor_chest": "arm_chest_mail",
		"armor_legs": "arm_legs_mail",
	})
	_runner.assert_equal(_visible_armor(rig), 19, "锁子全套 19 件")
	var spec: Dictionary = entity.call("get_equip_skin")
	_runner.assert_equal(int(spec["head"]), 3, "spec head=3")
	_runner.assert_equal(int(spec["chest"]), 3, "spec chest=3")
	_runner.assert_equal(int(spec["legs"]), 3, "spec legs=3")
	entity.call("set_loadout", {
		"armor_head": "arm_head_leather",
		"armor_chest": "arm_chest_leather",
		"armor_legs": "arm_legs_leather",
	})
	_runner.assert_equal(_visible_armor(rig), 11, "皮甲全套 11 件")
	entity.call("set_loadout", {
		"armor_head": "arm_head_cloth",
		"armor_chest": "arm_chest_cloth",
		"armor_legs": "arm_legs_cloth",
	})
	_runner.assert_equal(_visible_armor(rig), 5, "布甲全套 5 件")
	_runner.end_test()

	# ── 用例 3：玩家背包桥接 + 接管结束还原 ──
	_runner.begin_test("背包桥接: 接管穿锁子 → 脱离还原实体 loadout")
	# 实体自己的 loadout = 布甲（脱离后应还原成它）
	entity.call("set_loadout", {
		"armor_head": "arm_head_cloth",
		"armor_chest": "arm_chest_cloth",
		"armor_legs": "arm_legs_cloth",
	})
	var svc: Node = _runner.track_node(InventoryServiceScript.new())
	svc.inventory.equipment_changed.connect(svc._apply_equipment_to_entity)
	var entity_was_controlled: bool = bool(entity.get("user_controlled"))
	entity.set("user_controlled", true)
	svc._on_user_control_started(entity)
	for id: StringName in [&"arm_head_mail", &"arm_chest_mail", &"arm_legs_mail"]:
		svc.inventory.add_item(id, 1)
		_runner.assert_true(svc.inventory.equip_from_backpack(id), "玩家装备: " + String(id))
	_runner.assert_equal(int(entity.call("get_equip_skin").get("chest", 0)), 3, "接管期 chest=3")
	_runner.assert_equal(_visible_armor(rig), 19, "接管期可见 19 件")
	svc._on_user_control_ended(entity)
	entity.set("user_controlled", entity_was_controlled)
	_runner.assert_equal(int(entity.call("get_equip_skin").get("chest", 0)), 1,
			"脱离后还原实体 loadout（布甲 chest=1）")
	_runner.assert_equal(_visible_armor(rig), 5, "脱离后可见 5 件（布甲）")
	_runner.end_test()

	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## rig 当前可见护甲件数（读 rig 私有 _armor 表；工装/测试直读，无公共 API 需求）
func _visible_armor(rig: Node) -> int:
	var armor: Dictionary = rig.get("_armor")
	var n := 0
	for k in armor:
		if (armor[k]["cont"] as Node2D).visible:
			n += 1
	return n
