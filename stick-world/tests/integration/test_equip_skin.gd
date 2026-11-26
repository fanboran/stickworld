extends Node
## 集成测试：装备皮肤落到生产实体链路（loadout / 玩家背包 → 2D rig）。
##
## 覆盖：
##   1. 个体 loadout 护甲 → entity.set_loadout → 2D rig 护甲部件显隐（三件套：锁子 12/皮 8/布 5/裸 0；
##      七槽皮甲 17；兜帽换下皮盔 18）与 spec 槽键
##   2. 玩家接管：InventoryService 9 个装备槽 → set_equip_skin + 减伤/移速写回实体
##      （同一份 items 数据：外观与数值同源）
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
	_runner.assert_equal(_visible_armor(rig), 12, "锁子三件 12 件（开面盔 2 + 胸甲 2 + 腿甲 8）")
	var spec: Dictionary = entity.call("get_equip_skin")
	_runner.assert_equal(int(spec["head"]), 3, "spec head=3")
	_runner.assert_equal(int(spec["chest"]), 3, "spec chest=3")
	_runner.assert_equal(int(spec["legs"]), 3, "spec legs=3")
	entity.call("set_loadout", {
		"armor_head": "arm_head_leather",
		"armor_chest": "arm_chest_leather",
		"armor_legs": "arm_legs_leather",
	})
	_runner.assert_equal(_visible_armor(rig), 8, "皮甲三件 8 件（皮帽 1 + 胸甲 1 + 腿甲 6）")
	entity.call("set_loadout", {
		"armor_head": "arm_head_cloth",
		"armor_chest": "arm_chest_cloth",
		"armor_legs": "arm_legs_cloth",
	})
	_runner.assert_equal(_visible_armor(rig), 5, "布甲三件 5 件")
	# 七槽：肩/手/脚/背各穿一件皮甲 → 各槽的件跟着出（护肩 1 + 护腕 2 + 靴 4 + 背包 2）
	entity.call("set_loadout", {
		"armor_head": "arm_head_leather", "armor_chest": "arm_chest_leather",
		"armor_legs": "arm_legs_leather", "armor_shoulder": "arm_shoulder_leather",
		"armor_hands": "arm_hands_leather", "armor_feet": "arm_feet_leather",
		"armor_back": "arm_back_leather",
	})
	_runner.assert_equal(_visible_armor(rig), 17, "七槽皮甲 17 件")
	var seven: Dictionary = entity.call("get_equip_skin")
	for slot: String in ["shoulder", "hands", "feet", "back"]:
		_runner.assert_equal(int(seven[slot]), 2, "spec %s=2" % slot)
	# 同槽备选件互斥：兜帽换下皮盔（皮帽隐、兜帽两件出）
	entity.call("set_loadout", {
		"armor_head": "arm_head_cloth_hood", "armor_chest": "arm_chest_leather",
		"armor_legs": "arm_legs_leather", "armor_shoulder": "arm_shoulder_leather",
		"armor_hands": "arm_hands_leather", "armor_feet": "arm_feet_leather",
		"armor_back": "arm_back_leather",
	})
	_runner.assert_equal(_visible_armor(rig), 18, "兜帽换下皮盔 18 件（皮帽 1 → 兜帽 2）")
	_runner.assert_equal(int(entity.call("get_equip_skin")["head_kind"]), 1, "spec head_kind=1")
	_runner.end_test()

	# ── 用例 3：玩家背包桥接（9 槽）+ 接管结束还原 ──
	_runner.begin_test("背包桥接: 接管穿 9 槽 → 脱离还原实体 loadout")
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
	_runner.assert_equal(_visible_armor(rig), 12, "接管期可见 12 件")
	# 部位化四槽经玩家背包穿上：外观与减伤/移速同时落到接管实体
	for id: StringName in [&"arm_shoulder_leather", &"arm_hands_mail", &"arm_feet_leather",
			&"arm_back_leather"]:
		svc.inventory.add_item(id, 1)
		_runner.assert_true(svc.inventory.equip_from_backpack(id), "玩家装备: " + String(id))
	var nine: Dictionary = entity.call("get_equip_skin")
	_runner.assert_equal(int(nine.get("shoulder", -1)), 2, "接管期 shoulder=2（皮护肩）")
	_runner.assert_equal(int(nine.get("hands", -1)), 3, "接管期 hands=3（锁子护腕）")
	_runner.assert_equal(int(nine.get("feet", -1)), 2, "接管期 feet=2（皮靴）")
	_runner.assert_equal(int(nine.get("back", -1)), 2, "接管期 back=2（皮背包）")
	# 12 + 护肩 1 + 护腕 2 + 护手 2（锁子档起有）+ 靴 4 + 背包 2
	_runner.assert_equal(_visible_armor(rig), 23, "接管期 9 槽可见 23 件")
	# 锁子三大件 0.46 + 皮护肩 0.02 + 锁子护腕 0.02 + 皮靴 0.01（背包纯外观不计）
	_runner.assert_approx(float(entity.get("armor_damage_reduction")), 0.51, 0.0001,
			"接管期实体减伤 = 9 槽逐件聚合")
	_runner.assert_approx(float(entity.get("armor_speed_factor")),
			0.96 * 0.94 * 0.96 * 0.99 * 0.99, 0.0001, "接管期实体移速 = 各槽连乘")
	svc._on_user_control_ended(entity)
	entity.set("user_controlled", entity_was_controlled)
	_runner.assert_equal(int(entity.call("get_equip_skin").get("chest", 0)), 1,
			"脱离后还原实体 loadout（布甲 chest=1）")
	_runner.assert_equal(_visible_armor(rig), 5, "脱离后可见 5 件（布甲）")
	var back: Dictionary = entity.call("get_equip_skin")
	for slot: String in ["shoulder", "hands", "feet", "back"]:
		_runner.assert_equal(int(back.get(slot, -1)), 0, "脱离后 %s 还原为无" % slot)
	_runner.assert_approx(float(entity.get("armor_damage_reduction")), 0.13, 0.0001,
			"脱离后实体减伤还原（布甲三件）")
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
