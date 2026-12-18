extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：经济反馈服务——建造/组织/停摆/士兵/聚落信号转通知，含节流口径。
##
## 纯假件（FakeEcon 带信号，不碰真经济状态）；通知经 EventBus.ui_notification 观测。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ServiceScript := preload("res://modules/world/scripts/settlement/economy_feedback_service.gd")


class FakeEcon extends Node:
	signal building_completed(building_id: String, building_type: String)
	signal organization_ready(org_id: String, template: String)
	signal production_resumed(org_id: String)
	signal production_stalled(org_id: String, reason: String)
	signal soldier_ready(person_id: String)
	signal settlement_founded

	## 与经济 API 同名的名字查询出口（反馈服务只经 api 取中文名，不 preload 内部文件）
	func get_def_name(kind: String, id: String) -> String:
		if kind == "building" and id == "house":
			return "民居"
		if kind == "org" and id == "production_bureau":
			return "生产局"
		return id


var _runner: TestRunner
var _toasts: Array = []


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("建造完成 → 通知带建筑中文名", _test_build)
	_runner.add_test("组织就绪 → 通知带组织中文名", _test_org)
	_runner.add_test("生产停摆 → 同因节流、异因放行", _test_stall)
	_runner.add_test("士兵入列合并 / 聚落建立", _test_soldier_and_founded)
	_runner.add_test("多坊同时复工合并回执", _test_resume)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _make() -> Array:
	var fake := FakeEcon.new()
	var svc: Node = ServiceScript.new()
	add_child(svc)
	svc.setup_api(fake)
	_toasts.clear()
	if not EventBus.ui_notification.is_connected(_on_notify):
		EventBus.ui_notification.connect(_on_notify)
	return [fake, svc]


func _on_notify(title: String, body: String, _level: String) -> void:
	_toasts.append([title, body])


func _cleanup(env: Array) -> void:
	if EventBus.ui_notification.is_connected(_on_notify):
		EventBus.ui_notification.disconnect(_on_notify)
	(env[1] as Node).free()
	(env[0] as Node).free()


func _test_resume() -> void:
	var env := _make()
	env[0].production_resumed.emit("坊甲")
	env[0].production_resumed.emit("坊乙")
	_runner.assert_equal(_toasts, [["工坊复工", "坊甲"]], "合并窗口只即时通知首坊")
	env[1]._pending.resume.until = 0.0
	env[1]._process(0)
	_runner.assert_equal(_toasts.size(), 2, "窗口结束补报一次")
	_cleanup(env)


func _test_build() -> void:
	var env := _make()
	(env[0] as Node).building_completed.emit("b1", "house")
	_runner.assert_equal(_toasts.size(), 1, "一条通知")
	if _toasts.size() == 1:
		_runner.assert_equal(String(_toasts[0][0]), "建造完成", "标题")
		_runner.assert_true(String(_toasts[0][1]).contains("民居"),
				"正文含建筑中文名（实际：%s）" % _toasts[0][1])
	_cleanup(env)


func _test_org() -> void:
	var env := _make()
	(env[0] as Node).organization_ready.emit("o1", "production_bureau")
	_runner.assert_equal(_toasts.size(), 1, "一条通知")
	if _toasts.size() == 1:
		_runner.assert_equal(String(_toasts[0][0]), "组织就绪", "标题")
		_runner.assert_false(String(_toasts[0][1]).is_empty(), "正文非空")
	_cleanup(env)


func _test_stall() -> void:
	var env := _make()
	var fake: Node = env[0]
	fake.production_stalled.emit("org1", "缺原木")
	_runner.assert_equal(_toasts.size(), 1, "首次停摆一条")
	fake.production_stalled.emit("org1", "缺原木")
	_runner.assert_equal(_toasts.size(), 1, "同因 60s 内不重复")
	fake.production_stalled.emit("org1", "缺矿石")
	_runner.assert_equal(_toasts.size(), 2, "异因放行")
	_cleanup(env)


func _test_soldier_and_founded() -> void:
	var env := _make()
	var fake: Node = env[0]
	fake.soldier_ready.emit("p1")
	fake.soldier_ready.emit("p2")
	_runner.assert_equal(_toasts.size(), 1, "士兵首条即时、同窗口后续合并不刷屏")
	fake.settlement_founded.emit()
	_runner.assert_equal(_toasts.size(), 2, "聚落建立一条")
	if _toasts.size() == 2:
		_runner.assert_equal(String(_toasts[1][0]), "聚落建立", "标题")
	_cleanup(env)
