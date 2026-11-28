extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：施工单与筹建任务的时间预期（O4）。
##
## 施工：`SimConstruction.estimate_hours` / `EconomyAPI.build_eta` 的折合小时数。手算口径与真
## 推进同一公式——每拍出力 = 人数 × attr_mult(全员属性均值) × 倍率 × 拍长 ÷ 同工种活跃环节数，
## attr_mult = 0.7 + 0.06 × 均值；估算以 1 时整步从环节副本向前空推，完工那一拍计入。
## 这几个数全部能手算，不从 sim 里反推——估算若改回常数（变异验证）这里必红。
## 筹建：视图模型 `settlement_model.task_remaining` = need − progress，随真拍递减。
##
## 夹具自己搭：清掉 setup 出来的组织与人口，注入属性已知的施工队与手写施工单（环节数组与
## `SimConstruction.plan_of` 同形状）。
## 运行：进 `tests/batch_runner.gd` 的 UNIT_SCRIPTS（`bash tests/run_unit.sh`）。

const TestRunner := preload("res://tests/core/test_runner.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const Construction := preload("res://modules/economy/scripts/sim/sim_construction.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")

## 基准属性：不参与本用例的属性一律 5（只有被点名的属性影响手算值）
const BASE_ATTR := 5

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("施工预计: 单环节单工种 = 工作量 ÷ 出力（手算 2 时）", _test_single_phase)
	_runner.add_test("施工预计: 同工种两环节先平摊、做完一道后独占（手算 6 时）", _test_split_phases)
	_runner.add_test("施工预计: 依赖链——前置做完才起算（手算 7 时）", _test_dep_chain)
	_runner.add_test("施工预计: 缺工种 / 付不起料 = 推不动（-1），且估算不扣料不标已付", _test_blocked)
	_runner.add_test("施工预计: 只估队首——排队单与查不到的单都是 -2", _test_queue_only)
	_runner.add_test("筹建剩余: need − progress 随拍递减，时长文案向上取整、两天以上写天", _test_org_task_remaining)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _api_new(seed_value: int = 20261124) -> Node:
	var api: Node = ApiScript.new()
	_runner.track_node(api)
	add_child(api)
	api.setup(seed_value)
	return api


## 夹具：一支属性已知的施工队（state.orgs / people / order 全由这里给定）。
## 槽名即 collect_crews 认的 木作 / 泥瓦 / 小工；每组给属性值数组（木作·泥瓦吃 cft，小工吃 str）。
func _api_with_crew(carpenters: Array, masons: Array, laborers: Array) -> Node:
	var api := _api_new()
	# 组织与人口完全由夹具给定：清掉 setup 出来的聚落（本套件只量施工 / 筹建，不跑别的 sim 子域）
	api.state.orgs = {}
	api.state.order = []
	api.state.people = []
	api.state.org_tasks = []
	api.state.build_orders = []
	var slots := {}
	for fn in ["大匠", "木作", "泥瓦", "小工"]:
		slots[fn] = {"def": {}, "persons": [], "institution": ""}
	api.state.orgs["crew"] = {"id": "crew", "template": "construction_crew", "name": "工程队",
			"building_id": "", "settings": {}, "slots": slots, "steps": []}
	api.state.order = ["crew"]
	var n := 0
	for pair in [["木作", carpenters, "cft"], ["泥瓦", masons, "cft"], ["小工", laborers, "str"]]:
		var slot_name := String(pair[0])
		var attr_key := String(pair[2])
		for attr in (pair[1] as Array):
			n += 1
			var attrs := {"str": BASE_ATTR, "int": BASE_ATTR, "agi": BASE_ATTR, "cft": BASE_ATTR,
					"cmd": BASE_ATTR}
			attrs[attr_key] = int(attr)
			var pid := "p%02d" % n
			api.state.people.append({"id": pid, "name": "工%d" % n, "attrs": attrs, "skills": [],
					"org_id": "crew", "slot": slot_name})
			(api.state.orgs["crew"]["slots"] as Dictionary)[slot_name]["persons"].append(pid)
	return api


## 手写施工单：phases = [{id, trade, vol, cost?, deps?}]，字段补齐成 plan_of 的形状。
func _order(order_id: String, phases: Array) -> Dictionary:
	var out: Array = []
	var vol := 0.0
	for ph in phases:
		var d: Dictionary = ph
		vol += float(d.get("vol", 0.0))
		out.append({"id": String(d.get("id", "")), "name": String(d.get("id", "")),
				"trade": String(d.get("trade", "小工")), "vol": float(d.get("vol", 0.0)),
				"cost": (d.get("cost", {}) as Dictionary).duplicate(true),
				"deps": (d.get("deps", []) as Array).duplicate(),
				"done": 0.0, "paid": false, "waiting": false, "nostaff": false})
	return {"id": order_id, "kind": "shell", "type": "house", "item": "", "idx": 0, "side": "右",
			"storeys": 1, "vol": vol, "done": 0.0, "phases": out}


# ───────────────────────── 施工预计 ─────────────────────────

func _test_single_phase() -> void:
	var api := _api_with_crew([10], [], [])
	var order := _order("t1", [{"id": "立架", "trade": "木匠", "vol": 2.0}])
	api.state.build_orders.append(order)
	# 手算：1 人 cft 10 → attr_mult = 0.7 + 0.06 × 10 = 1.3；2 ÷ 1.3 = 1.54 → 第 2 拍完工
	_runner.assert_approx(Construction.estimate_hours(api.state, order), 2.0, 0.001,
			"单环节单工种：2 工作量 ÷ 1.3 出力 = 2 时")
	_runner.assert_approx(api.build_eta("t1"), 2.0, 0.001, "api.build_eta 与直调同一口径")
	_runner.assert_equal(CityModel.order_eta_text(api, order), "约 2 时", "UI 文案：小时数向上取整成「约 N 时」")
	# 估算不动真状态：环节进度仍是 0
	_runner.assert_approx(float(order["phases"][0]["done"]), 0.0, 0.001, "估算在环节副本上走，真进度不动")


func _test_split_phases() -> void:
	var api := _api_with_crew([10], [], [])
	var order := _order("t1", [
			{"id": "立架", "trade": "木匠", "vol": 2.0},
			{"id": "铺椽", "trade": "木匠", "vol": 4.0}])
	api.state.build_orders.append(order)
	# 手算：两环节同工种平摊 1.3 ÷ 2 = 0.65/拍；立架第 4 拍做完（2.6 ≥ 2），此后铺椽独占：
	# 2.6 → 3.9（第 5 拍）→ 5.2（第 6 拍）≥ 4 → 共 6 时
	_runner.assert_approx(Construction.estimate_hours(api.state, order), 6.0, 0.001,
			"同工种两环节：先各 0.65/拍，做完一道后独占 1.3/拍 → 6 时")


func _test_dep_chain() -> void:
	var api := _api_with_crew([10], [], [5, 5])
	var order := _order("t1", [
			{"id": "备料", "trade": "小工", "vol": 3.0},
			{"id": "立架", "trade": "木匠", "vol": 6.0, "deps": ["备料"]}])
	api.state.build_orders.append(order)
	# 手算：小工 2 人 str 5 → attr_mult = 1.0，出力 2.0/拍 → 备料 3 在第 2 拍完（4.0 ≥ 3）；
	# 立架第 3 拍起算（1.3/拍）：1.3 / 2.6 / 3.9 / 5.2（<6）/ 6.5（第 5 拍）→ 2 + 5 = 7 时
	_runner.assert_approx(Construction.estimate_hours(api.state, order), 7.0, 0.001,
			"依赖链：备料 2 拍 + 立架 5 拍 = 7 时")


func _test_blocked() -> void:
	# 木匠环节但木作槽空（泥瓦有人也不顶用）：一拍也推不动
	var api := _api_with_crew([], [10], [])
	var order := _order("t1", [{"id": "立架", "trade": "木匠", "vol": 2.0}])
	api.state.build_orders.append(order)
	_runner.assert_equal(api.build_eta("t1"), Construction.ETA_BLOCKED, "缺工种＝现在推不动（-1）")
	_runner.assert_equal(CityModel.order_eta_text(api, order), "停：立架缺工种",
			"UI 文案：-1 翻成「停：<环节>缺工种」（红字，队列条与工地块共用）")
	# 等料：料单付不起同样算不出来；补料后能算，且估算不扣料、不把环节标成已付
	var api2 := _api_with_crew([10], [], [])
	api2.state.stocks["log"] = 0.0
	var order2 := _order("t2", [{"id": "立架", "trade": "木匠", "vol": 2.0, "cost": {"log": 2}}])
	api2.state.build_orders.append(order2)
	_runner.assert_equal(api2.build_eta("t2"), Construction.ETA_BLOCKED, "付不起料＝现在算不出来（-1）")
	api2.state.stocks["log"] = 5.0
	_runner.assert_approx(api2.build_eta("t2"), 2.0, 0.001, "料齐后能算（-1 不是永久态）")
	_runner.assert_approx(float(api2.state.stocks.get("log", 0.0)), 5.0, 0.001, "估算不扣真库存")
	_runner.assert_false(bool(order2["phases"][0]["paid"]), "估算不把环节标成已付")


func _test_queue_only() -> void:
	var api := _api_with_crew([10], [], [])
	var first := _order("t1", [{"id": "立架", "trade": "木匠", "vol": 2.0}])
	var second := _order("t2", [{"id": "立架", "trade": "木匠", "vol": 2.0}])
	api.state.build_orders.append(first)
	api.state.build_orders.append(second)
	_runner.assert_approx(api.build_eta("t1"), 2.0, 0.001, "队首照常估算")
	_runner.assert_equal(api.build_eta("t2"), Construction.ETA_QUEUED, "排队单只估队首（-2）")
	_runner.assert_equal(CityModel.order_eta_text(api, second), "", "UI 文案：排队单不出时间预期")
	_runner.assert_equal(api.build_eta("没有这单"), Construction.ETA_QUEUED, "查不到的单按排队算（-2）")


# ───────────────────────── 筹建剩余 ─────────────────────────

func _test_org_task_remaining() -> void:
	var api := _api_new()
	api.put_best("o001", "生产")
	api.start_org_task("o001", "生产", "production_bureau")
	var task := Model.task_on(api, "o001", "生产")
	_runner.assert_approx(Model.task_remaining(task), 3.0, 0.001, "筹建剩余 = need 3 − progress 0 = 3 时")
	api.advance(0.25)
	task = Model.task_on(api, "o001", "生产")
	_runner.assert_approx(Model.task_remaining(task), 2.75, 0.001, "一拍（0.25 时）后剩 2.75 时")
	api.advance(1.0)
	task = Model.task_on(api, "o001", "生产")
	_runner.assert_approx(Model.task_remaining(task), 1.75, 0.001, "再走 1 时 → 剩 1.75 时")
	_runner.assert_equal(Model.hours_label(2.75), "3 时", "时长文案向上取整（宁说多不说少）")
	_runner.assert_equal(Model.hours_label(0.2), "1 时", "不足 1 时写 1 时")
	_runner.assert_equal(Model.hours_label(48.0), "48 时", "两天以内仍写时")
	_runner.assert_equal(Model.hours_label(73.0), "4 天", "超过两天改写成天（向上取整）")
