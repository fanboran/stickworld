extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：GarrisonSpawner 账面守军→场景实体投影（C3 纯管道）。
## 运行：godot --headless --path . --script res://tests/lib/unit_suite_main.gd -- res://tests/unit/test_garrison_spawner.gd
## 假地图/假单位注入，不实例化真实 StickmanEntity。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Spawner := preload("res://modules/combat/scripts/battle/garrison_spawner.gd")


class FakeWeapon extends Node:
	var weapon_type: int = -1


class FakeUnit extends Node2D:
	var faction_id: int = 0
	var stickman_def_id: String = ""
	var weapon_mount: FakeWeapon = null

	func _init() -> void:
		weapon_mount = FakeWeapon.new()
		add_child(weapon_mount)


class FakeMap extends Node2D:
	var spawned: Array = []

	func spawn_entity(_scene: PackedScene, pos: Vector2, def_id: String = "") -> Node2D:
		var u := FakeUnit.new()
		u.stickman_def_id = def_id
		u.position = pos
		add_child(u)
		spawned.append({"unit": u, "pos": pos, "def_id": def_id})
		return u


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("守军: 编成投影（数量/兵种/阵营/守军标记）", _test_projection)
	_runner.add_test("守军: 武器按 profile 映射", _test_weapons)
	_runner.add_test("守军: 行列布阵与中心对齐", _test_formation)
	_runner.add_test("守军: 空编成零生成/未知 profile 跳过", _test_empty_and_unknown)
	_runner.add_test("守军: max_units 上限（投影裁剪，固定序）", _test_max_units)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_projection() -> void:
	var map := FakeMap.new()
	_runner.track_node(map)
	var units: Array = Spawner.spawn(map, {"stm_sword_001": 3, "stm_spear_001": 2, "stm_bow_001": 1},
			Vector2(500, 400), {"scene": PackedScene.new()})
	_runner.assert_equal(units.size(), 6, "总兵力 6")
	_runner.assert_equal(map.spawned.size(), 6, "地图生成 6 个实体")
	_runner.assert_equal(String(map.spawned[0]["def_id"]), "stm_sword_001", "先剑后矛后弓（固定序）")
	_runner.assert_equal(String(map.spawned[3]["def_id"]), "stm_spear_001", "第 4 个转矛")
	_runner.assert_equal(String(map.spawned[5]["def_id"]), "stm_bow_001", "第 6 个为弓")
	for entry in map.spawned:
		var u: FakeUnit = entry["unit"]
		_runner.assert_equal(u.faction_id, 1, "默认敌方阵营")
		_runner.assert_true(u.has_meta("garrison_unit"), "守军来源标记")


func _test_weapons() -> void:
	var map := FakeMap.new()
	_runner.track_node(map)
	Spawner.spawn(map, {"stm_sword_001": 1, "stm_spear_001": 1, "stm_bow_001": 1}, Vector2.ZERO, {"scene": PackedScene.new()})
	_runner.assert_equal(map.spawned[0]["unit"].weapon_mount.weapon_type, 0, "剑=SWORD")
	_runner.assert_equal(map.spawned[1]["unit"].weapon_mount.weapon_type, 1, "矛=SPEAR")
	_runner.assert_equal(map.spawned[2]["unit"].weapon_mount.weapon_type, 2, "弓=BOW")


func _test_formation() -> void:
	var map := FakeMap.new()
	_runner.track_node(map)
	# 4 人、2 列、列距 50、行距 20、center=true：首行从 x=500-25=475 起
	Spawner.spawn(map, {"stm_sword_001": 4}, Vector2(500, 400),
			{"columns": 2, "gap_x": 50.0, "row_gap": 20.0, "center": true, "scene": PackedScene.new()})
	_runner.assert_approx(map.spawned[0]["pos"].x, 475.0, 0.01, "首列 x 中心对齐")
	_runner.assert_approx(map.spawned[0]["pos"].y, 400.0, 0.01, "首行 y=origin")
	_runner.assert_approx(map.spawned[1]["pos"].x, 525.0, 0.01, "第二列 +50")
	_runner.assert_approx(map.spawned[2]["pos"].y, 380.0, 0.01, "第二行 -20")
	_runner.assert_approx(map.spawned[3]["pos"].x, 525.0, 0.01, "第二行第二列")


func _test_empty_and_unknown() -> void:
	var map := FakeMap.new()
	_runner.track_node(map)
	_runner.assert_equal(Spawner.spawn(map, {}, Vector2.ZERO).size(), 0, "空编成零生成")
	var units: Array = Spawner.spawn(map, {"stm_sword_001": 1, "no_such_profile": 5}, Vector2.ZERO, {"scene": PackedScene.new()})
	_runner.assert_equal(units.size(), 1, "未知 profile 跳过，不造实体")


## 投影上限：FOCUS 守城攻方可能多城合计 48，按 max_units 裁到一屏规模；
## 裁剪顺序 = PROFILE_ORDER（先剑后矛后弓），且中心对齐按实际生成数算宽度。
func _test_max_units() -> void:
	var map := FakeMap.new()
	_runner.track_node(map)
	var units: Array = Spawner.spawn(map,
			{"stm_sword_001": 3, "stm_spear_001": 3, "stm_bow_001": 3},
			Vector2(500, 400),
			{"columns": 3, "gap_x": 50.0, "max_units": 5, "scene": PackedScene.new()})
	_runner.assert_equal(units.size(), 5, "上限 5 人")
	_runner.assert_equal(map.spawned.size(), 5, "地图只生成 5 个实体")
	_runner.assert_equal(String(map.spawned[0]["def_id"]), "stm_sword_001", "固定序先剑")
	_runner.assert_equal(String(map.spawned[2]["def_id"]), "stm_sword_001", "剑 3 人用满")
	_runner.assert_equal(String(map.spawned[3]["def_id"]), "stm_spear_001", "第 4 人转矛")
	_runner.assert_approx(map.spawned[0]["pos"].x, 450.0, 0.01, "中心对齐按实生成数（5 人 3 列）")
