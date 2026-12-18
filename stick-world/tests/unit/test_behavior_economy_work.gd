extends Node
## 单元测试：经济岗位行为（BehaviorEconomyWork，E7 生产可见性执行层）。
##
## 覆盖：
##   - 无效分派（工作点/归家点为零）立即结束，不挂死
##   - work：走向工作点（只消费 x，y 按地面线补齐）→ 到位锁动作动画（不逐帧重播）
##   - harvest：按工作循环节奏挥工具（play_attack）
##   - haul：到位后载货短驳（set_carrying + 两侧往返）
##   - rest：夜间走回家屋锚点后待机
##   - exit：解除载货/动作锁定并停车
## 夹具为零场景树桩实体（鸭子协议），behavior 直构直调，无 autoload 依赖。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const BehaviorEconomyWork := preload("res://modules/units/scripts/ai/behavior_economy_work.gd")

signal test_done(code: int)

var _runner: TestRunner
var _fixtures: Array[Node] = []


## 实体桩：移动/动画/载货/朝向观察面。
class FakeWorker extends CharacterBody2D:
	var ground_y: float = 810.0
	var move_dirs: Array = []
	var action_anims: Array = []
	var progress: Array = []
	var attacks: int = 0
	var carrying: bool = false
	var clears: int = 0
	var stops: int = 0
	var faces: Array = []

	func ai_move(dir: Vector2, _run: bool = false) -> void:
		move_dirs.append(dir)
	func ai_stop() -> void:
		stops += 1
	func set_action_anim(anim_name: String) -> void:
		action_anims.append(anim_name)
	func clear_action() -> void:
		clears += 1
	func set_action_progress(r: float) -> void:
		progress.append(r)
	func hide_action_progress() -> void:
		pass
	func set_carrying(v: bool) -> void:
		carrying = v
	func face_towards(pos: Vector2) -> void:
		faces.append(pos)
	func play_attack() -> void:
		attacks += 1


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("无效分派: 零工作点/零归家点立即结束", _test_invalid)
	_runner.add_test("work: 走向工作点 → 到位锁动作动画（一次）", _test_work_travel_and_lock)
	_runner.add_test("harvest: 工作循环挥工具", _test_harvest_cycle)
	_runner.add_test("haul: 到位后载货短驳", _test_haul_shuttle)
	_runner.add_test("rest: 夜间归家后待机", _test_rest_home)
	_runner.add_test("exit: 解除载货/动作并停车", _test_exit_cleanup)
	_runner.add_test("取货空手，送货载货，到库停止", _test_haul_route)
	_runner.run()
	for node in _fixtures:
		node.free()
	_fixtures.clear()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _make(entity: FakeWorker) -> Node:
	var b: Node = BehaviorEconomyWork.new()
	b.entity = entity
	_fixtures.append(b)
	_fixtures.append(entity)
	return b


func _test_invalid() -> void:
	var b1: Node = _make(FakeWorker.new())
	b1.enter("", {"phase": "work", "work_point": Vector2.ZERO})
	_runner.assert_true(b1.is_finished(), "work 零工作点 = 立即结束")
	var b2: Node = _make(FakeWorker.new())
	b2.enter("", {"phase": "rest", "home_point": Vector2.ZERO})
	_runner.assert_true(b2.is_finished(), "rest 零归家点 = 立即结束")


func _test_work_travel_and_lock() -> void:
	var e := FakeWorker.new()
	e.position = Vector2(0, 850)
	var b: Node = _make(e)
	b.enter("", {"phase": "work", "work_point": Vector2(120, 0),
			"home_point": Vector2(-80, 0), "building_x": 140.0, "anim": "build"})
	_runner.assert_false(b.is_finished(), "有效分派应进入执行")
	b.update(0.1)
	_runner.assert_gt(e.move_dirs.size(), 0, "应向工作点移动")
	if not e.move_dirs.is_empty():
		_runner.assert_gt(float((e.move_dirs[0] as Vector2).x), 0.0, "方向朝右（工作点 x=120）")
	# 传送到工作点（y = 地面线 810 + 40 = 850）→ 到位
	e.global_position = Vector2(120, 850)
	b.update(0.1)
	_runner.assert_true(b.has_arrived(), "到达工作点")
	b.update(0.1)
	_runner.assert_equal(e.action_anims.size(), 1, "到位锁一次动作动画")
	if not e.action_anims.is_empty():
		_runner.assert_equal(String(e.action_anims[0]), "build", "锻造动作 = build")
	b.update(0.1)
	b.update(0.1)
	_runner.assert_equal(e.action_anims.size(), 1, "后续帧不重播同名动作（防逐帧重入）")
	_runner.assert_gt(e.faces.size(), 0, "劳作时面向所属建筑")
	if not e.faces.is_empty():
		_runner.assert_approx(float((e.faces[0] as Vector2).x), 140.0, 0.01, "面向建筑中心 x")


func _test_harvest_cycle() -> void:
	var e := FakeWorker.new()
	e.position = Vector2(120, 850)
	var b: Node = _make(e)
	b.enter("", {"phase": "work", "work_point": Vector2(120, 0), "anim": "harvest"})
	b.update(0.1)
	_runner.assert_true(b.has_arrived(), "已在工作点")
	b.update(0.1)
	b.update(2.05)
	_runner.assert_equal(e.attacks, 1, "一个工作循环挥一次工具")
	b.update(2.05)
	_runner.assert_equal(e.attacks, 2, "下个循环再挥一次")


func _test_haul_shuttle() -> void:
	var e := FakeWorker.new()
	e.position = Vector2(120, 850)
	var b: Node = _make(e)
	b.enter("", {"phase": "work", "work_point": Vector2(120, 0), "anim": "haul"})
	_runner.assert_true(e.carrying, "搬运分派进入载货姿态")
	b.update(0.1)
	# 第一腿目标 = 工作点左移 36（x=84），从 120 出发应向左
	_runner.assert_gt(e.move_dirs.size(), 0, "搬运短驳应移动")
	if not e.move_dirs.is_empty():
		_runner.assert_lt(float((e.move_dirs[e.move_dirs.size() - 1] as Vector2).x), 0.0,
				"首腿朝工作点左侧（x=84）")
	e.global_position = Vector2(84, 850)
	b.update(0.1)       # 本腿到位
	b.update(0.1)       # 腿内停留计时
	b.update(2.05)      # 换腿
	b.update(0.1)       # 下一腿开始移动
	# 换腿：目标 = 工作点右移 36（x=156），方向应朝右
	_runner.assert_gt(e.move_dirs.size(), 1, "换腿后继续移动")
	if e.move_dirs.size() > 1:
		_runner.assert_gt(float((e.move_dirs[e.move_dirs.size() - 1] as Vector2).x), 0.0,
				"第二腿朝工作点右侧（x=156）")


func _test_rest_home() -> void:
	var e := FakeWorker.new()
	e.position = Vector2(0, 850)
	var b: Node = _make(e)
	b.enter("", {"phase": "rest", "home_point": Vector2(-100, 0)})
	_runner.assert_equal(b.get_phase(), "rest", "阶段 = rest")
	b.update(0.1)
	_runner.assert_gt(e.move_dirs.size(), 0, "应朝归家点移动")
	if not e.move_dirs.is_empty():
		_runner.assert_lt(float((e.move_dirs[0] as Vector2).x), 0.0, "归家方向朝左（home x=-100）")
	e.global_position = Vector2(-100, 850)
	b.update(0.1)
	_runner.assert_true(b.has_arrived(), "到家")
	_runner.assert_gt(e.stops, 0, "到家停车待机")


func _test_exit_cleanup() -> void:
	var e := FakeWorker.new()
	e.position = Vector2(120, 850)
	var b: Node = _make(e)
	b.enter("", {"phase": "work", "work_point": Vector2(120, 0), "anim": "haul"})
	_runner.assert_true(e.carrying, "进入时载货")
	b.exit("idle")
	_runner.assert_false(e.carrying, "退出解除载货")
	_runner.assert_gt(e.clears, 0, "退出解除动作锁定")
	_runner.assert_gt(e.stops, 0, "退出停车")


func _test_haul_route() -> void:
	var e := FakeWorker.new()
	e.position = Vector2(120, 850)
	var b := _make(e)
	b.enter("", {"work_point": Vector2(30, 850), "anim": "haul", "haul_phase": "pickup"})
	b.update(0.1)
	_runner.assert_false(e.carrying, "未取货时空手")
	_runner.assert_lt(e.move_dirs.back().x, 0.0, "走向交接点")
	b.exit("economy_work")
	b.enter("", {"work_point": Vector2(240, 850), "anim": "haul", "haul_phase": "deliver"})
	b.update(0.1)
	_runner.assert_true(e.carrying, "取货后载货")
	_runner.assert_gt(e.move_dirs.back().x, 0.0, "走向仓库")
	e.position = Vector2(240, 850)
	var steps := e.move_dirs.size()
	b.update(0.1)
	b.update(3.0)
	_runner.assert_true(b.has_arrived() and e.move_dirs.size() == steps, "到库后等待结算")
