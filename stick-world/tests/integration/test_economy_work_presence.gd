extends Node
## 集成测试：经济岗位 → 场景实体投影（E7 生产可见性接线）。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_economy_work_presence.tscn
##
## 覆盖（真 economy api + 真 Building + 真 AIController/行为状态机，桩实体只做
## 移动/动画鸭子协议）：
##   - 经济在编工人拿到 economy_work 命令（work 阶段），工作点落在建筑工作位带内
##   - 投影不推进产量：sync 前后库存/经济运行小时不变（不双算）
##   - 夜间切 rest：同一实体订单改归家点（阶段切换同签名重发）
##   - 离岗/撤槽：订单撤销、行为回 idle（不残留岗位命令）
##
## 说明：没有 GameRoot —— 用 FakeRoot/FakeMap 提供 get_current_map/
## get_plan_buildings/get_npc_spawn_points 的鸭子面；economy 走真模块 API。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const EconomyApiScript := preload("res://modules/economy/api.gd")
const WorkforceScript := preload("res://modules/world/scripts/settlement/settlement_workforce.gd")
const SmithyScene := preload("res://modules/building_gen/buildings/smithy_lv1.tscn")
const ScriptBuilding := preload("res://modules/building_gen/scripts/building.gd")
const ScriptAIController := preload("res://modules/units/scripts/ai/ai_controller.gd")

signal test_done(code: int)

var _runner: TestRunner
var _case_root: Node = null
var _api: Node = null
var _map: Node2D = null
var _root: Node2D = null
var _workforce: Node = null
var _worker: CharacterBody2D = null
var _ai: Node = null
var _building: Node2D = null
var _person_id: String = ""
var _org_id: String = ""
var _slot: String = ""
var _saved_game_time: float = 0.0


## GameRoot 鸭子面：只提供 get_current_map（workforce/bridge 的唯一依赖）。
class FakeRoot extends Node2D:
	var map: Node2D = null
	func get_current_map() -> Node2D:
		return map


## HD-2D 街图鸭子面：地面线/落脚点/CityGen plan（无 plan 时按运行时 def 识别）。
class FakeMap extends Node2D:
	var ground_y: float = 810.0
	var ground_bottom: float = 1080.0
	var map_left: float = -2160.0
	var map_right: float = 2160.0
	var building_host: Node2D = null
	func get_npc_spawn_points() -> Array:
		return [Vector2(0, 850), Vector2(240, 850)]
	func get_plan_buildings() -> Array:
		return []


## 工人桩：移动/动画/战斗查询鸭子协议；AI 用真 AIController（全行为注册）。
class FakeWorker extends CharacterBody2D:
	var ground_y: float = 810.0
	var move_dirs: Array = []
	var action_anims: Array = []
	var carrying: bool = false
	var _ai: Node = null

	func get_ai_controller() -> Node:
		return _ai
	func is_user_controlled() -> bool:
		return false
	func get_battle_instance() -> Node:
		return null
	func ai_move(dir: Vector2, _run: bool = false) -> void:
		move_dirs.append(dir)
	func ai_stop() -> void:
		pass
	func set_action_anim(anim_name: String) -> void:
		action_anims.append(anim_name)
	func clear_action() -> void:
		pass
	func set_action_progress(_r: float) -> void:
		pass
	func hide_action_progress() -> void:
		pass
	func set_carrying(v: bool) -> void:
		carrying = v
	func face_towards(_pos: Vector2) -> void:
		pass
	func play_attack() -> void:
		pass


func _ready() -> void:
	_runner = TestRunner.new()
	_saved_game_time = WorldState.game_time
	_runner.add_test("岗位投影: 在编工人收到 economy_work 命令（work 阶段）", _test_work_order)
	_runner.add_test("不双算: sync 不改变经济库存/小时", _test_no_double_count)
	_runner.add_test("夜间: 同一工人订单切归家点（rest）", _test_night_rest)
	_runner.add_test("离岗: 撤槽后订单撤销、行为回 idle", _test_revoke_on_pull)
	_runner.run()
	print(_runner.summary())
	_cleanup()
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 夹具 ────────────────────────────

func _setup_fixture() -> bool:
	_cleanup()
	_saved_game_time = WorldState.game_time
	_case_root = Node.new()
	_case_root.name = "EconomyWorkCase"
	add_child(_case_root)
	# 地图 + 建筑宿主 + 真铁匠铺实体
	_map = FakeMap.new()
	_map.name = "FakeMap"
	_case_root.add_child(_map)
	var host := Node2D.new()
	host.name = "BuildingHost"
	_map.add_child(host)
	_map.building_host = host
	_building = SmithyScene.instantiate() as Node2D
	host.add_child(_building)
	_building.global_position = Vector2(0, 400)
	_building.set_state(ScriptBuilding.State.OPERATIONAL)
	# 经济：完全体样板（含锻造坊建筑 + 满编锻造坊组织）；关 _process——
	# 本测只验投影接线，不让游戏时钟把经济 tick 推进（库存对比才可钉）
	_api = EconomyApiScript.new()
	_api.name = "EconomyApiIt"
	_case_root.add_child(_api)
	_api.setup(20261123, "tribal")
	_api.load_demo()
	_api.set_process(false)
	# 取锻造坊组织的一个在编槽位，给其中一人绑桩实体
	var forge: Dictionary = {}
	for oid_v: Variant in _api.get_order():
		var o: Dictionary = _api.get_org(String(oid_v))
		if String(o.get("template", "")) == "smithy_shop":
			forge = o
			break
	if forge.is_empty():
		return false
	_org_id = String(forge.get("id", ""))
	var slots: Dictionary = forge.get("slots", {})
	for fn_v: Variant in slots:
		var persons: Array = (slots[fn_v] as Dictionary).get("persons", [])
		if persons.is_empty():
			continue
		_person_id = String(persons[0])
		_slot = String(fn_v)
		break
	if _person_id.is_empty():
		return false
	# 工人桩 + 真 AIController
	var worker := FakeWorker.new()
	worker.name = "Worker"
	_map.add_child(worker)
	worker.global_position = Vector2(-300, 850)
	_worker = worker
	_ai = ScriptAIController.new()
	worker.add_child(_ai)
	worker._ai = _ai
	_api.bind_entity(_person_id, str(worker.get_instance_id()))
	# workforce 挂在 FakeRoot 上（group 查 economy）
	var root := FakeRoot.new()
	root.name = "FakeRoot"
	root.map = _map
	_case_root.add_child(root)
	_root = root
	_workforce = Node.new()
	_workforce.set_script(WorkforceScript)
	_workforce.name = "SettlementWorkforce"
	_case_root.add_child(_workforce)
	_workforce.setup(_root)
	return true


func _cleanup() -> void:
	if _case_root != null and is_instance_valid(_case_root):
		remove_child(_case_root)
		_case_root.free()
	_case_root = null
	_api = null
	_map = null
	_root = null
	_workforce = null
	_worker = null
	_ai = null
	_building = null
	_person_id = ""
	_org_id = ""
	_slot = ""
	WorldState.game_time = _saved_game_time


# ─────────────────────────── 用例 ────────────────────────────

func _test_work_order() -> void:
	if not _setup_fixture():
		_runner.assert_true(false, "夹具装配失败（锻造坊组织/在编人员缺失）")
		return
	WorldState.game_time = 10.0
	_workforce.sync_now()
	var plan: Dictionary = _workforce.get_last_plan()
	_runner.assert_true(plan.has(_person_id), "在编工人应有岗位分派")
	var assignment: Dictionary = plan.get(_person_id, {})
	_runner.assert_equal(String(assignment.get("phase", "")), "work", "上班时段 = work")
	_runner.assert_equal(String(assignment.get("anim", "")), "build", "锻造动作 = build")
	var wp: Vector2 = assignment.get("work_point", Vector2.ZERO)
	# 铁匠铺场景 5 个 marker（Anvil/Forge/Bellows/Quench/Grind），
	# Interior ×0.75 艺术缩放后世界 x 落在建筑占地内
	_runner.assert_true(wp.x >= _building.global_position.x - 1.0
			and wp.x <= _building.global_position.x + float(_building.get("width")) * 24.0 + 1.0,
			"工作点落在建筑占地内（x=%.1f）" % wp.x)
	_runner.assert_true(_ai.has_order(), "实体应收到命令覆盖")
	_runner.assert_equal(String(_ai.get_ordered_behavior()), "economy_work", "命令行为 = economy_work")
	_runner.assert_equal(_ai.get_state_machine().get_current_behavior_name(), "economy_work",
			"状态机应切到经济岗位行为")
	var params: Dictionary = _ai.get_ordered_params()
	_runner.assert_equal(String(params.get("phase", "")), "work", "订单参数 phase=work")
	_runner.assert_approx(float(params.get("building_x", 0.0)),
			_building.global_position.x + float(_building.get("width")) * 24.0 * 0.5, 0.5,
			"面向所属建筑中心")


func _test_no_double_count() -> void:
	if _case_root == null:
		_runner.assert_true(false, "前置夹具缺失（前序用例未装配）")
		return
	var stocks_before := var_to_str(_api.get_stocks())
	var hours_before: float = float(_api.get_hours())
	_workforce.sync_now()
	_runner.assert_equal(var_to_str(_api.get_stocks()), stocks_before, "投影不写库存（产量归经济 tick）")
	_runner.assert_approx(float(_api.get_hours()), hours_before, 0.0001, "投影不推进经济小时")


func _test_night_rest() -> void:
	if _case_root == null:
		_runner.assert_true(false, "前置夹具缺失")
		return
	WorldState.game_time = 22.0
	_workforce.sync_now()
	var plan: Dictionary = _workforce.get_last_plan()
	var assignment: Dictionary = plan.get(_person_id, {})
	_runner.assert_equal(String(assignment.get("phase", "")), "rest", "夜间 = rest")
	var home: Vector2 = assignment.get("home_point", Vector2.ZERO)
	_runner.assert_true(home != Vector2.ZERO, "夜间归家点非零")
	var params: Dictionary = _ai.get_ordered_params()
	_runner.assert_equal(String(params.get("phase", "")), "rest", "订单参数同步切 rest")
	_runner.assert_true((params.get("home_point", Vector2.ZERO) as Vector2) != Vector2.ZERO,
			"订单携带归家点")


func _test_revoke_on_pull() -> void:
	if _case_root == null:
		_runner.assert_true(false, "前置夹具缺失")
		return
	_api.pull_persons(_org_id, _slot)
	_workforce.sync_now()
	_runner.assert_false(_workforce.get_last_plan().has(_person_id), "撤槽后不再分派")
	_runner.assert_equal(_workforce.get_order_count(), 0, "订单表清空")
	_runner.assert_false(_ai.has_order(), "实体命令已撤")
	_runner.assert_equal(_ai.get_state_machine().get_current_behavior_name(), "idle",
			"岗位行为让出决策层（回 idle）")
