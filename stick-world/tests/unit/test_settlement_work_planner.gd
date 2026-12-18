extends Node
## 单元测试：聚落经济岗位分派规划（E7 生产可见性，SettlementWorkPlanner）。
##
## 覆盖：
##   - 场景家族识别：管线 def / 分区 / 运行时 def 三路（含仓储-住屋共用棚屋卡）
##   - 上班节律：7/19 端点 + 无时间初始化全天工作 + 与 town_life 常量一致
##   - work 分派：在编人员 → 同家族场景建筑工作点；士兵/无场景/无工作点不投影
##   - 同点多工人错位（分列分行，不重叠）
##   - rest 分派：夜间归家锚点按人序稳定分配
##   - 纯投影：规划不修改任何入参（产量仍归 economy tick）
##   - 兜底工作点：无 Marker 场景按占地宽度在占地内派生 2~4 点
##   - 动作映射：锻造/锯木 build、采集 harvest、搬运 haul、未知 build

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Planner := preload("res://modules/world/scripts/settlement/settlement_work_planner.gd")
const ProfessionRegistry := preload("res://modules/town_life/scripts/profession_registry.gd")

signal test_done(code: int)

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("家族: 管线 def 识别（铁匠/谷仓/药房/仓库/住屋/议事厅）", _test_classify_pipeline)
	_runner.add_test("家族: 仓储与住屋共用棚屋卡按分区分流", _test_classify_zone_split)
	_runner.add_test("家族: 运行时 def 兜底识别", _test_classify_runtime_def)
	_runner.add_test("节律: 7/19 端点 + 未初始化全天工作 + 与 town_life 同口径", _test_work_hour)
	_runner.add_test("work 分派: 在编人员绑定场景工作点", _test_plan_work)
	_runner.add_test("work 分派: 士兵/无场景/无工作点不投影（数值推进）", _test_plan_skips)
	_runner.add_test("work 分派: 同工作点多工人错位", _test_plan_lanes)
	_runner.add_test("rest 分派: 夜间归家锚点稳定分配", _test_plan_rest)
	_runner.add_test("纯投影: 规划不修改入参", _test_plan_pure)
	_runner.add_test("兜底工作点: 占地内派生 2~4 点", _test_fallback_points)
	_runner.add_test("动作映射: 模板 → build/harvest/haul", _test_anim_map)
	_runner.add_test("同类建筑持久身份", _test_stable_identity)
	_runner.add_test("运输队按在途单投影到街口和收货仓", _test_haul_projection)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 夹具 ────────────────────────────

func _person(pid: String, soldier: bool = false) -> Dictionary:
	return {"id": pid, "name": pid, "soldier": soldier, "org_id": "", "slot": "", "entity_id": ""}


func _org(oid: String, template: String, building_id: String,
		slots: Dictionary, name: String = "") -> Dictionary:
	return {
		"id": oid, "template": template, "name": name if not name.is_empty() else template,
		"building_id": building_id, "slots": slots, "steps": [],
	}


func _slot(fn: String, persons: Array) -> Dictionary:
	return {"def": {"fn": fn, "n": 4}, "persons": persons, "institution": ""}


func _scene(scene_id: String, family: String, x: float, points: Array) -> Dictionary:
	return {"scene_id": scene_id, "family": family, "x": x, "work_points": points}


# ─────────────────────────── 用例 ────────────────────────────

func _test_classify_pipeline() -> void:
	_runner.assert_equal(Planner.classify_scene_building("smithy_lv1", "smithy1", "craft"), "smithy",
			"管线 smithy1 → 铁匠")
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "barn", "production"), "sawmill",
			"管线 barn → 锯木（谷仓语义）")
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "alchemy", "craft"), "alchemy",
			"管线 alchemy → 药房")
	_runner.assert_equal(Planner.classify_scene_building("warehouse", "warehouse", "storage"), "warehouse",
			"管线 warehouse → 仓库")
	_runner.assert_equal(Planner.classify_scene_building("timber_cottage", "house", "living"), "house",
			"管线 house → 住屋")
	_runner.assert_equal(Planner.classify_scene_building("grand_hall", "guildhall", "core"), "hall",
			"管线 guildhall → 议事厅")


func _test_classify_zone_split() -> void:
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "shelter", "storage"), "warehouse",
			"storage 分区的 shelter = 仓棚")
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "shelter", "living"), "house",
			"living 分区的 shelter = 住棚")
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "hayloft", "storage"), "warehouse",
			"storage 分区的 hayloft = 仓棚")
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "hayloft", "living"), "house",
			"living 分区的 hayloft = 住棚")


func _test_classify_runtime_def() -> void:
	_runner.assert_equal(Planner.classify_scene_building("smithy_lv4", "", ""), "smithy",
			"运行时 def smithy_lv4 → 铁匠")
	_runner.assert_equal(Planner.classify_scene_building("stone_warehouse", "", ""), "warehouse",
			"运行时 def stone_warehouse → 仓库")
	_runner.assert_equal(Planner.classify_scene_building("placeholder", "", ""), "house",
			"运行时 def placeholder → 住屋")
	_runner.assert_equal(Planner.classify_scene_building("grand_hall", "", ""), "hall",
			"运行时 def grand_hall → 议事厅")
	_runner.assert_equal(Planner.classify_scene_building("wall_tier1", "", ""), "",
			"无岗位语义（城墙）→ 空")


func _test_work_hour() -> void:
	_runner.assert_true(Planner.is_work_hour(7.0, true), "7:00 含头")
	_runner.assert_true(Planner.is_work_hour(18.99, true), "18:59 在岗")
	_runner.assert_false(Planner.is_work_hour(19.0, true), "19:00 不含尾")
	_runner.assert_false(Planner.is_work_hour(3.0, true), "凌晨休息")
	_runner.assert_true(Planner.is_work_hour(31.5, true), "跨天取模 7:30 在岗")
	_runner.assert_true(Planner.is_work_hour(3.0, false), "无时间初始化 = 全天工作")
	_runner.assert_approx(Planner.WORK_HOUR_START, ProfessionRegistry.WORK_HOUR_START, 0.001,
			"上班起点与 town_life 同口径")
	_runner.assert_approx(Planner.WORK_HOUR_END, ProfessionRegistry.WORK_HOUR_END, 0.001,
			"收工点与 town_life 同口径")


func _test_plan_work() -> void:
	var people := [_person("p1"), _person("p3")]
	var orgs := {"o1": _org("o1", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p1", "p3"])})}
	var buildings := {"smithy": [{"id": "b1"}, {"id": "b2"}]}
	var scenes := [
		_scene("s1", "smithy", 100.0, [Vector2(80, 0), Vector2(180, 0)]),
		_scene("s2", "smithy", 400.0, [Vector2(380, 0)]),
	]
	var plan: Dictionary = Planner.plan(people, orgs, ["o1"], buildings, scenes,
			[Vector2(600, 0)], true)
	_runner.assert_equal(plan.size(), 2, "两名在编工人各一条分派")
	var a1: Dictionary = plan.get("p1", {})
	var a3: Dictionary = plan.get("p3", {})
	_runner.assert_equal(String(a1.get("phase", "")), "work", "上班时段 = work")
	_runner.assert_equal(String(a1.get("anim", "")), "build", "锻造坊动作 = build")
	_runner.assert_equal(String(a1.get("scene_id", "")), "s1", "经济第 0 座 → 场景同家族第 0 座")
	_runner.assert_approx(float((a1.get("work_point", Vector2.ZERO) as Vector2).x), 80.0, 0.01,
			"第 0 人取第 0 个工作点")
	_runner.assert_approx(float((a3.get("work_point", Vector2.ZERO) as Vector2).x), 180.0, 0.01,
			"第 1 人取第 1 个工作点")
	_runner.assert_approx(float(a1.get("building_x", 0.0)), 100.0, 0.01, "建筑中心 x 随分派")


func _test_plan_skips() -> void:
	var people := [_person("p1", true), _person("p2")]
	var orgs := {
		"o1": _org("o1", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p1"])}),
		"o2": _org("o2", "sawmill_shop", "b2", {"锯解": _slot("锯解", ["p2"])}),
	}
	var buildings := {"smithy": [{"id": "b1"}], "sawmill": [{"id": "b2"}]}
	var scenes := [_scene("s1", "smithy", 100.0, [Vector2(80, 0)])]  # 无锯木场景
	var plan: Dictionary = Planner.plan(people, orgs, ["o1", "o2"], buildings, scenes,
			[Vector2(600, 0)], true)
	_runner.assert_false(plan.has("p1"), "士兵不入可视岗位（战场归战斗 AI）")
	_runner.assert_false(plan.has("p2"), "无同家族场景建筑 = 数值推进，不投影")


func _test_plan_lanes() -> void:
	var people := [_person("p1"), _person("p2"), _person("p3")]
	var orgs := {"o1": _org("o1", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p1", "p2", "p3"])})}
	var buildings := {"smithy": [{"id": "b1"}]}
	var scenes := [_scene("s1", "smithy", 100.0, [Vector2(100, 0)])]
	var plan: Dictionary = Planner.plan(people, orgs, ["o1"], buildings, scenes,
			[Vector2(600, 0)], true)
	var xs: Array = []
	for pid in ["p1", "p2", "p3"]:
		var row: Dictionary = plan.get(pid, {})
		xs.append(float((row.get("work_point", Vector2.ZERO) as Vector2).x))
	_runner.assert_equal(xs.size(), 3, "三人都有分派")
	_runner.assert_false(is_equal_approx(float(xs[0]), float(xs[1])), "同点第 2 人横向错位")
	_runner.assert_false(is_equal_approx(float(xs[1]), float(xs[2])), "同点第 3 人横向错位")


func _test_plan_rest() -> void:
	var people := [_person("p1"), _person("p2")]
	var orgs := {"o1": _org("o1", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p1", "p2"])})}
	var buildings := {"smithy": [{"id": "b1"}]}
	var scenes := [_scene("s1", "smithy", 100.0, [Vector2(80, 0)])]
	var homes := [Vector2(500, 850), Vector2(700, 850)]
	var plan: Dictionary = Planner.plan(people, orgs, ["o1"], buildings, scenes, homes, false)
	var a1: Dictionary = plan.get("p1", {})
	var a2: Dictionary = plan.get("p2", {})
	_runner.assert_equal(String(a1.get("phase", "")), "rest", "夜间 = rest")
	_runner.assert_equal(var_to_str(a1.get("home_point", Vector2.ZERO)), var_to_str(Vector2(500, 850)),
			"p1 按人序归第 0 个锚点")
	_runner.assert_equal(var_to_str(a2.get("home_point", Vector2.ZERO)), var_to_str(Vector2(700, 850)),
			"p2 归第 1 个锚点")
	_runner.assert_true((a1.get("work_point", Vector2.ONE) as Vector2) == Vector2.ZERO,
			"休息分派不带工作点")


func _test_plan_pure() -> void:
	var people := [_person("p1")]
	var orgs := {"o1": _org("o1", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p1"])})}
	var buildings := {"smithy": [{"id": "b1"}]}
	var scenes := [_scene("s1", "smithy", 100.0, [Vector2(80, 0)])]
	var homes := [Vector2(500, 850)]
	var people_before := people.duplicate(true)
	var orgs_before := orgs.duplicate(true)
	var buildings_before := buildings.duplicate(true)
	var scenes_before := scenes.duplicate(true)
	var homes_before := homes.duplicate(true)
	Planner.plan(people, orgs, ["o1"], buildings, scenes, homes, true)
	_runner.assert_equal(var_to_str(people), var_to_str(people_before), "people 未被修改")
	_runner.assert_equal(var_to_str(orgs), var_to_str(orgs_before), "orgs 未被修改")
	_runner.assert_equal(var_to_str(buildings), var_to_str(buildings_before), "buildings 未被修改")
	_runner.assert_equal(var_to_str(scenes), var_to_str(scenes_before), "场景快照未被修改")
	_runner.assert_equal(var_to_str(homes), var_to_str(homes_before), "归家锚点未被修改")


func _test_fallback_points() -> void:
	var narrow: Array = Planner.fallback_work_point_xs(0.0, 4)
	_runner.assert_equal(narrow.size(), 2, "4 格窄楼 2 个工作点")
	_runner.assert_gt(float(narrow[0]), 0.0, "工作点在建筑内（左内缩）")
	_runner.assert_lt(float(narrow[1]), 4.0 * 24.0, "工作点在建筑内（右内缩）")
	var wide: Array = Planner.fallback_work_point_xs(240.0, 16)
	_runner.assert_equal(wide.size(), 4, "16 格宽楼 4 个工作点")
	for x_v: Variant in wide:
		var x: float = float(x_v)
		_runner.assert_true(x >= 240.0 + 24.0 and x <= 240.0 + 15.0 * 24.0,
				"工作点落在占地内（世界 x=%.1f）" % x)


func _test_anim_map() -> void:
	_runner.assert_equal(Planner.anim_for("smithy_shop", "锻打"), "build", "锻造 = build")
	_runner.assert_equal(Planner.anim_for("sawmill_shop", "锯解"), "build", "锯木 = build")
	_runner.assert_equal(Planner.anim_for("lumber_team", "伐木"), "harvest", "伐木 = harvest")
	_runner.assert_equal(Planner.anim_for("transport_team", "搬运"), "haul", "搬运 = haul")
	_runner.assert_equal(Planner.anim_for("unknown_template", "任意"), "build", "未知模板 = build")


func _test_stable_identity() -> void:
	var people := [_person("p1"), _person("p2")]
	var orgs := {
		"o1": _org("o1", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p1"])}),
		"o2": _org("o2", "smithy_shop", "b2", {"锻打": _slot("锻打", ["p2"])}),
	}
	var buildings := {"smithy": [{"id": "b1"}, {"id": "b2"}]}
	var scene_b2: Dictionary = _scene("s2", "smithy", 100.0, [Vector2(80, 0)])
	scene_b2["instance_id"] = "b2"
	var scene_b1: Dictionary = _scene("s1", "smithy", 400.0, [Vector2(380, 0)])
	scene_b1["instance_id"] = "b1"
	var plan: Dictionary = Planner.plan(people, orgs, ["o1", "o2"], buildings,
			[scene_b2, scene_b1], [Vector2(600, 0)], true)
	_runner.assert_equal(plan.size(), 2, "两栋同家族建筑均分派")
	var a1: Dictionary = plan.get("p1", {})
	var a2: Dictionary = plan.get("p2", {})
	_runner.assert_equal(String(a1.get("scene_id", "")), "s1", "同家族逆序：b1 按 instance_id 分到 s1")
	_runner.assert_equal(String(a2.get("scene_id", "")), "s2", "同家族逆序：b2 按 instance_id 分到 s2")
	_runner.assert_equal(float(a1.get("building_x", 0.0)), 400.0,
			"b1 跟自身场景中心 x，而非按家族座序借位")

	var missing_people := [_person("p3")]
	var missing_orgs := {
		"o3": _org("o3", "smithy_shop", "b9", {"锻打": _slot("锻打", ["p3"])}),
	}
	var missing_buildings := {"smithy": [{"id": "b9"}]}
	var missing_scene: Dictionary = _scene("s9", "smithy", 100.0, [Vector2(80, 0)])
	missing_scene["instance_id"] = "b1"
	var missing_plan: Dictionary = Planner.plan(missing_people, missing_orgs, ["o3"],
			missing_buildings, [missing_scene], [Vector2(600, 0)], true)
	_runner.assert_true(not missing_plan.has("p3"), "缺匹配不借别栋：b9 无匹配场景则不分派")

	var dup_people := [_person("p4")]
	var dup_orgs := {
		"o4": _org("o4", "smithy_shop", "b1", {"锻打": _slot("锻打", ["p4"])}),
	}
	var dup_buildings := {"smithy": [{"id": "b1"}]}
	var dup_a: Dictionary = _scene("sd1", "smithy", 100.0, [Vector2(80, 0)])
	dup_a["instance_id"] = "b1"
	var dup_b: Dictionary = _scene("sd2", "smithy", 400.0, [Vector2(380, 0)])
	dup_b["instance_id"] = "b1"
	var dup_plan: Dictionary = Planner.plan(dup_people, dup_orgs, ["o4"], dup_buildings,
			[dup_a, dup_b], [Vector2(600, 0)], true)
	_runner.assert_true(not dup_plan.has("p4"), "重复 instance_id 有歧义：不选择任一栋、不分派")


func _test_haul_projection() -> void:
	var org := _org("o1", "transport_team", "", {"搬运": _slot("搬运", ["p1"])})
	var depot := _scene("warehouse1", "warehouse", 800, [Vector2(805, 850)])
	depot["instance_id"] = "w1"
	var street := [depot, _scene("house1", "house", 50, [])]
	var trip := {"org_id": "o1", "destination": "w1", "source": "树林|log",
		"goods": "log", "amount": 0, "cart": true, "phase": "pickup"}
	var plan := Planner.plan([_person("p1")], {"o1": org}, ["o1"], {}, street, [], true, {"p1": trip})
	_runner.assert_equal(plan.get("p1", {}).get("work_point"), Vector2(50, 850), "先到街口")
	trip.phase = "deliver"
	trip.amount = 25
	plan = Planner.plan([_person("p1")], {"o1": org}, ["o1"], {}, street, [], false, {"p1": trip})
	_runner.assert_equal(plan.get("p1", {}).get("work_point"), Vector2(805, 850), "跨晚班继续送货")
	_runner.assert_equal(plan.get("p1", {}).get("amount"), 25, "携带实际货量")
