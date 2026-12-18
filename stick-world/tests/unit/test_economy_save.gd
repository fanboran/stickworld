extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：EconomyAPI 存档行（world_state/settlement_economy）读写。
## 用假 DB 注入，不碰真 SQLite/autoload。

@warning_ignore("shadowed_global_identifier")
const Transfer := preload("res://modules/economy/ui/settlement_transfer.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ApiScript := preload("res://modules/economy/api.gd")


class FakeDB extends RefCounted:
	var saved_data: String = ""
	var query_result: Array = []
	var error_message: String = ""

	func query_with_bindings(sql: String, _params: Array) -> bool:
		if "SELECT" in sql:
			query_result = [{"data": saved_data}] if not saved_data.is_empty() else []
		return true

	func insert_row(_table: String, row: Dictionary) -> bool:
		saved_data = String(row.get("data", ""))
		return true


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("经济存档: 写行→改状态→读回恢复", _test_save_load)
	_runner.add_test("经济存档: 无行时保持当前状态", _test_missing_row)
	_runner.add_test("运输存读：预约、独占、送达与守恒", _test_freight)
	_runner.add_test("运输中断：库满、撤岗、旧档覆盖", _test_interrupt)
	_runner.add_test("运输限制：人力、车损与收货关闭", _test_limits)
	_runner.add_test("库存空仓：送达后锯解刨光，读档续作", _test_sawmill_supply)
	_runner.add_test("运输队并发与替补", _test_reassignment)
	_runner.add_test("实时时钟：跨夜接货后才发复工，读档不重放", _test_clock_recovery)
	_runner.add_test("同量运货：徒手和推车的趟数与耗时", _test_trip_comparison)
	_runner.add_test("改派：过期拒绝与退货守恒", _test_transfer)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_save_load() -> void:
	var db := FakeDB.new()
	var api: Node = ApiScript.new()
	api.save_db_override = db
	api.setup(1234)
	var before := float(api.get_stocks().get("log", 0.0))
	_runner.assert_gt(before, 0.0, "开局有原木")
	api._on_game_saving(0)
	_runner.assert_false(db.saved_data.is_empty(), "写出 settlement_economy 行")
	api.state.add_stock("log", 99.0)
	api._on_game_loaded(0)
	_runner.assert_approx(float(api.get_stocks().get("log", 0.0)), before, 0.01,
			"读档恢复原木存量")
	api.free()


func _test_missing_row() -> void:
	var db := FakeDB.new()
	var api: Node = ApiScript.new()
	api.save_db_override = db
	api.setup(4321)
	api.state.add_stock("log", 5.0)
	var current := float(api.get_stocks().get("log", 0.0))
	api._on_game_loaded(1)  # 无行
	_runner.assert_approx(float(api.get_stocks().get("log", 0.0)), current, 0.01,
			"无存档行不覆盖当前状态")
	api.free()


func _freight_fixture(amount: float, count: int) -> Node:
	var api: Node = ApiScript.new()
	api.save_db_override = FakeDB.new()
	api.setup(1234)
	var team := Orgs.add_org_raw(api.state, "transport_team")
	var idle: Array = api.state.idle_people()
	Orgs.put_person(api.state, team.id, "库管", idle[0].id)
	for i in count:
		idle[i+1].attrs.str = 5
		_runner.assert_true(Orgs.put_person(api.state, team.id, "搬运", idle[i+1].id), "搬运者入职")
	team.settings["载具"] = "手推车"
	api.state.stocks.handcart = 1.0
	api.state.intake.log = true
	api.state.buffers["树林|log"] = amount
	return api


func _step(api: Node, dt: float) -> void:
	SimLogistics.advance_haul(api.state, dt, 1.0, {}, {})


func _test_freight() -> void:
	var api := _freight_fixture(58, 2)
	var initial: float = api.state.stock("log")
	_step(api, 0.25)
	var jobs: Dictionary = api.get_haul_jobs()
	_runner.assert_equal(jobs.size(), 2, "一辆车不能阻止第二人徒手接单")
	_runner.assert_equal(jobs.values().filter(func(j): return j.cart).size(), 1, "一车一人")
	_runner.assert_equal(api.get_buffers()["树林|log"], 58.0, "空手出发仅预留")
	jobs.clear()
	_runner.assert_equal(api.get_haul_jobs().size(), 2, "表现层不能改模拟")
	_step(api, 0.75)
	_runner.assert_approx(api.get_buffers()["树林|log"], 0, 0.001, "货源只扣一次")
	_runner.assert_approx(api.state.stock("log"), initial, 0.001, "未入库不能消费")
	var onboard := 0.0
	for j in api.get_haul_jobs().values():
		onboard += float(j.amount)
		_runner.assert_equal(j.amount, 50.0 if j.cart else 8.0, "大单分车，余量徒手")
	_runner.assert_approx(onboard, 58, 0.001, "全量在途")
	var pid := String(api.get_haul_jobs().keys()[0])
	var digest: String = api.state.snapshot_hash()
	api.bind_entity(pid, "987654")
	_runner.assert_equal(api.state.snapshot_hash(), digest, "场景对象号不影响模拟哈希")
	api._on_game_saving(0)
	_runner.assert_equal(api.get_person(pid).entity_id, "987654", "保存不解绑活人")
	var ids: Array = api.get_haul_jobs().keys()
	_step(api, 1.0)
	var final_stock: float = api.state.stock("log")
	api._on_game_loaded(0)
	_runner.assert_equal(api.get_person(pid).entity_id, "", "读档后不沿用进程内对象号")
	_runner.assert_equal(api.get_haul_jobs().keys(), ids, "读档找回原搬运者")
	_runner.assert_approx(api.state.stock("log"), initial, 0.001, "读档没有提前交货")
	_step(api, 1.0)
	_runner.assert_approx(api.state.stock("log"), final_stock, 0.001, "继续推进一致")
	_runner.assert_approx(final_stock, initial + 58, 0.001, "实际入账")
	_runner.assert_true(api.get_haul_jobs().is_empty(), "交货释放预约")
	api.free()


func _test_interrupt() -> void:
	var api := _freight_fixture(75, 2)
	var state = api.state
	state.knobs.capacity = state.category_total("basic") + 12
	_step(api, 1.0)
	_runner.assert_equal(state.haul_jobs.size(), 1, "库容只预留一次")
	_runner.assert_approx(state.buffers["树林|log"], 63, 0.001, "按余量提货")
	state.add_stock("log", 10)
	_step(api, 1.0)
	_runner.assert_approx(state.haul_jobs.values()[0].amount, 10, 0.001, "并发入库后只卸空位")
	api._on_game_saving(0)
	Orgs.pull_persons(state, state.haul_jobs.values()[0].org_id, "搬运")
	_runner.assert_approx(state.buffers["树林|log"], 73, 0.001, "撤岗仅退回未卸数量")
	_runner.assert_true(state.haul_jobs.is_empty(), "清空搬运登记")
	var legacy: Dictionary = api.to_dict().duplicate(true)
	legacy.erase("economy_version")
	legacy.erase("haul_jobs")
	api._on_game_loaded(0)
	_runner.assert_equal(state.haul_jobs.size(), 1, "中途存档保留待卸数量")
	api.from_dict(legacy)
	_runner.assert_true(state.haul_jobs.is_empty(), "旧档覆盖时清空新档在途数据")
	_runner.assert_approx(state.buffers["树林|log"], 73, 0.001, "旧档只保留原堆")
	api.free()


func _test_limits() -> void:
	var api := _freight_fixture(25, 1)
	api.state.stocks.handcart = 0
	_step(api, 1.0)
	_runner.assert_approx(api.state.buffers["树林|log"], 15, 0.001, "徒手一趟十根")
	_step(api, 1.0)
	api.state.stocks.handcart = 1
	api.state.wear.cart = 239.5
	_step(api, 0.25)
	api.state.intake.log = false
	_step(api, 0.75)
	_runner.assert_approx(api.state.buffers["树林|log"], 15, 0.001, "提货前收货关则释放原堆")
	_runner.assert_true(api.get_haul_jobs().is_empty(), "取消释放车")
	_runner.assert_approx(api.state.stock("handcart"), 0, 0.001, "仅实际行车磨损")
	api.free()


func _mill_fixture() -> Node:
	var api := _freight_fixture(8, 1)
	var s = api.state
	s.stocks.log = 0.0
	s.stocks.timber = 0.0
	s.stocks.plank = 0.0
	s.buildings.sawmill = [{"id": "mill", "type": "sawmill", "storeys": 1,
		"interior": {"锯架": true, "刨台": true}, "org_id": "", "operational": true}]
	var mill := Orgs.add_org_raw(s, "sawmill_shop")
	var pool: Array = s.idle_people()
	_runner.assert_true(api.put_person(mill.id, "锯解", pool[0].id), "任命锯工")
	_runner.assert_true(api.put_person(mill.id, "刨光", pool[1].id), "任命刨工")
	return api


func _test_sawmill_supply() -> void:
	var api := _mill_fixture()
	var s = api.state
	for i in 7:
		api.advance(0.25)
	_runner.assert_approx(s.stock("plank") + s.stock("timber"), 0, 0.001, "在途原木不能提前加工")
	_runner.assert_approx(s.haul_jobs.values()[0].amount, 8, 0.001, "小单徒手补给")
	_runner.assert_false(s.haul_jobs.values()[0].cart, "小单不占车")
	api._on_game_saving(0)
	for i in 16:
		api.advance(0.25)
	var boards: float = s.stock("plank")
	_runner.assert_gt(boards, 0.0, "原木入库后锯解刨光")
	_runner.assert_lt(s.stock("log"), 8.0, "工序消耗已卸货原木")
	api._on_game_loaded(0)
	for i in 16:
		api.advance(0.25)
	_runner.assert_approx(s.stock("plank"), boards, 0.001, "读档后同一工坊继续生产")
	api.free()


func _test_reassignment() -> void:
	var api := _freight_fixture(60, 2)
	_step(api, 1.0)
	var jobs: Dictionary = api.get_haul_jobs()
	_runner.assert_equal(jobs.size(), 2, "同拍装货不会重复扣预留")
	var pid := String(jobs.keys()[0])
	var team := String(jobs[pid].org_id)
	var returned := float(jobs[pid].amount)
	api.remove_person(pid)
	_runner.assert_false(api.get_haul_jobs().has(pid), "人员消失回收在途单")
	_runner.assert_approx(api.state.buffers["树林|log"], returned, 0.001, "人员消失退回原堆")
	_runner.assert_false(api.state.org(team).slots["搬运"].persons.has(pid), "撤销编制")
	api.disband_org(team)
	_runner.assert_true(api.get_haul_jobs().is_empty(), "解散时回收其余委托")
	_runner.assert_approx(api.state.buffers["树林|log"], 60, 0.001, "完成回收且没有重复退款")
	api.free()


func _test_clock_recovery() -> void:
	var api := _mill_fixture()
	var mill: Dictionary = api.state.first_org_of_template("sawmill_shop")
	var events := []
	api.production_resumed.connect(func(oid: String) -> void: events.append(oid))
	var old_time := WorldState.game_time
	add_child(api)
	api.set_process(false)
	WorldState.game_time = 23.0
	api._process(0)
	WorldState.game_time = 0.75
	api._process(0)
	_runner.assert_true(events.is_empty(), "取货和运输不能算复工")
	_runner.assert_approx(api.state.stock("plank"), 0, 0.001, "在途无成品")
	api._on_game_saving(0)
	WorldState.game_time = 1.25
	api._process(0)
	var activity: Dictionary = api.state.factory_activity.get(mill.id, {})
	_runner.assert_gt(activity.get("rates", {}).get("timber", 0.0), 0, "同拍消耗的木材仍记毛产量")
	_runner.assert_gt(activity.get("rates", {}).get("plank", 0.0), 0, "独立记录成品")
	_runner.assert_equal(api.state.recent_receipts.size(), 1, "一笔实收")
	_runner.assert_equal(events, [mill.id], "跨夜多步复工只通知一次")
	_runner.assert_gt(api.state.stock("plank"), 0, "真实时钟推进工序")
	api._on_game_loaded(0)
	_runner.assert_equal(events.size(), 1, "载入不重放")
	_runner.assert_true(api.state.factory_activity.is_empty(), "读档清空未来产率")
	_runner.assert_true(api.state.recent_receipts.is_empty(), "读档清空未来回执")
	api.advance(0.25)
	_runner.assert_equal(events.size(), 2, "从停摆状态恢复仍能通知")
	api._on_game_saving(0)
	api._on_game_loaded(0)
	api.advance(0.25)
	_runner.assert_equal(events.size(), 2, "运行中载入不会假复工")
	WorldState.game_time = old_time
	api.free()


func _test_trip_comparison() -> void:
	for cart in [false, true]:
		var api := _freight_fixture(50, 1)
		api.state.stocks.handcart = 1 if cart else 0
		var initial: float = api.state.stock("log")
		var trips := 0
		var ticks := 0
		while ticks < 48 and api.state.stock("log") < initial + 50:
			var before: float = api.state.stock("log")
			_step(api, 0.25)
			ticks += 1
			if api.state.stock("log") > before:
				trips += 1
		_runner.assert_equal(api.state.recent_receipts.size(), 1 if cart else 4, "回执窗口有界")
		_runner.assert_equal(trips, 1 if cart else 5, "一人同路线，车只增加运量")
		_runner.assert_equal(ticks, 8 if cart else 40, "每趟耗时相同")
		_runner.assert_approx(api.state.stock("log") - initial, 50, 0.001, "同量送达")
		api.free()


func _test_transfer() -> void:
	var api := _freight_fixture(18, 1)
	var team: Dictionary = api.state.first_org_of_template("transport_team")
	var pid: String = team.slots["搬运"].persons[0]
	var before := Transfer.preview(api, pid, team.id, "调度")
	_runner.assert_true(before.last, "改派会留下空岗")
	_runner.assert_true(Transfer.preview(api, pid, team.id, "搬运").is_empty(), "同岗不能自调")
	_step(api, 1.0)
	_runner.assert_false(Transfer.confirm(api, before), "出现新运单后须重选")
	var move := Transfer.preview(api, pid, team.id, "调度")
	_runner.assert_approx(move.amount, 18, 0.001, "显示未卸货量")
	_runner.assert_true(Transfer.confirm(api, move), "按预览改派")
	_runner.assert_false(Transfer.confirm(api, move), "原预览不能再用")
	_runner.assert_true(team.slots["搬运"].persons.is_empty(), "原岗空出")
	_runner.assert_equal(team.slots["调度"].persons, [pid], "新岗只出现一次")
	_runner.assert_true(api.state.haul_jobs.is_empty(), "无残单")
	_runner.assert_approx(api.state.buffers["树林|log"], 18, 0.001, "货物退回")
	_runner.assert_true(api.state.recent_receipts.is_empty(), "退货不算入库")
	api.free()
