extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：建筑详情剖视图的设备态与未建层虚影（O5）。
##
## 设备块态色只经 `settlement_city_model.step_state / step_state_color`：停摆（缺原料等）
## 描红边、填充压暗；运转不描红；歇线（target）压暗不描红（决策不是故障）。
## 未建层虚影：行数取「已建层数」与「层数上限」的较大者，虚影层数 = 上限 − 已建，
## 上限已满 0 层；加层在办那一层是施工态（pending），其余是虚线空层。
## 夹具用完全体样板（smithy 缺铁水停摆 / house 1 层、上限 3）。
##
## 运行：进 `tests/batch_runner.gd` 的 UNIT_SCRIPTS（`bash tests/run_unit.sh`）。

const TestRunner := preload("res://tests/core/test_runner.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Ghosts := preload("res://modules/economy/ui/settlement_cutaway_ghosts.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("设备态: 停摆取工序态色（缺原料＝红边、填充压暗）", _test_stall_color)
	_runner.add_test("设备态: 运转不描红，陈设不出态色", _test_running_color)
	_runner.add_test("设备态: 歇线压暗不描红", _test_rest_color)
	_runner.add_test("设备态: 同设备多道工序取第一道，悬停接态文案", _test_multi_step)
	_runner.add_test("设备态: 同设备多道工序按「设备有没有在动」聚合", _test_multi_step_aggregate)
	_runner.add_test("未建层虚影: 层数上限 − 已建，上限已满 0 层", _test_ghost_rows)
	_runner.add_test("未建层虚影: 加层在办那层＝施工态", _test_ghost_pending)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _api_demo() -> Node:
	var api: Node = ApiScript.new()
	_runner.track_node(api)
	add_child(api)
	api.load_demo()
	return api


# ───────────────────────── 设备态 ─────────────────────────

func _test_stall_color() -> void:
	var api := _api_demo()
	var smithy: Dictionary = api.state.first_org_of_template("smithy_shop")
	var st: Dictionary = Ghosts.step_of_equip(smithy, "铁砧")
	_runner.assert_equal(String(st.get("name", "")), "锻打", "铁砧的第一道工序是锻打")
	var code := Ghosts.device_code(api, smithy, "铁砧")
	_runner.assert_equal(code, "no_input", "锻打缺铁水＝缺原料")
	_runner.assert_equal(Ghosts.device_border(code), CityModel.step_state_color(code),
			"停摆描边色＝step_state_color")
	_runner.assert_equal(Ghosts.device_border(code), StickTokens.DANGER, "缺原料描红")
	var tone := StickTokens.content_color(&"wood")
	_runner.assert_not_equal(Ghosts.device_fill(code, tone), tone, "停摆填充压暗")


func _test_running_color() -> void:
	var api := _api_demo()
	var saw: Dictionary = api.state.first_org_of_template("sawmill_shop")
	var code := Ghosts.device_code(api, saw, "锯架")
	_runner.assert_equal(code, "running", "锯解设备在、人在编、原木有＝运转")
	_runner.assert_equal(Ghosts.device_border(code), Color.TRANSPARENT, "运转不描边（更不描红）")
	_runner.assert_not_equal(Ghosts.device_border(code), StickTokens.DANGER, "运转不描红")
	var tone := StickTokens.content_color(&"wood")
	_runner.assert_equal(Ghosts.device_fill(code, tone), tone, "运转填充保持本体色")
	_runner.assert_equal(Ghosts.device_code(api, saw, "办公桌椅"), "", "陈设没有工序态")
	_runner.assert_equal(Ghosts.device_border(""), Color.TRANSPARENT, "陈设不描红")


func _test_rest_color() -> void:
	_runner.assert_equal(Ghosts.device_border("target"), Color.TRANSPARENT, "歇线不描红（决策不是故障）")
	_runner.assert_not_equal(Ghosts.device_border("target"), StickTokens.DANGER, "歇线不是红")
	_runner.assert_equal(CityModel.step_state_color("target"), StickTokens.TEXT_DIM, "歇线态色=淡字")
	var tone := StickTokens.content_color(&"stone")
	_runner.assert_not_equal(Ghosts.device_fill("target", tone), tone, "歇线也压暗")


func _test_multi_step() -> void:
	var api := _api_demo()
	var smithy: Dictionary = api.state.first_org_of_template("smithy_shop")
	# 样板锻造坊：铁砧同时是「锻打」与「制矛」的设备——悬停报效果按 steps 序取第一道
	var st: Dictionary = Ghosts.step_of_equip(smithy, "铁砧")
	_runner.assert_equal(String(st.get("name", "")), "锻打", "共用设备取第一道工序")
	_runner.assert_equal(Ghosts.device_code(api, smithy, "熔炉"), "no_input", "熔炉同样缺原料")
	_runner.assert_true(Ghosts.state_note("no_input").contains("缺原料"), "悬停接一句态文案")
	_runner.assert_true(Ghosts.state_note("running").contains("运转中"), "运转也有态文案")
	_runner.assert_equal(Ghosts.state_note(""), "", "陈设不接态文案")


func _test_multi_step_aggregate() -> void:
	var api := _api_demo()
	var smithy: Dictionary = api.state.first_org_of_template("smithy_shop")
	var names: Array = []
	for st in Ghosts.steps_of_equip(smithy, "铁砧"):
		names.append(String((st as Dictionary).get("name", "")))
	_runner.assert_true(names.size() >= 2 and names[0] == "锻打" and names[1] == "制矛",
			"铁砧带多道工序，头两道是锻打 / 制矛（实得 %s）" % str(names))
	# 都不在转：取第一道停摆工序的原因（锻打缺铁水＝缺原料，描红），点过去也定位到这道
	var before: String = Ghosts.device_code(api, smithy, "铁砧")
	_runner.assert_true(Ghosts.is_stall(before), "都不在转时设备停摆（实得 %s）" % before)
	_runner.assert_equal(String(Ghosts.focus_step_of_equip(api, smithy, "铁砧").get("name", "")), "锻打",
			"停摆时点设备定位到停摆的那道工序")
	# 把锻打的人挪到制矛、给足制矛的料：锻打停（槽位空置）但制矛在转 → 设备在出活，不标红
	var smith_pid: String = String(Orgs.slot_persons(smithy, "锻打")[0])
	(smithy.slots as Dictionary)["锻打"]["persons"] = []
	(smithy.slots as Dictionary)["制矛"]["persons"] = [smith_pid]
	var stocks: Dictionary = api.get_stocks()
	stocks["iron_ingot"] = 3.0
	stocks["timber"] = 3.0
	var after: String = Ghosts.device_code(api, smithy, "铁砧")
	_runner.assert_equal(after, "running", "一道在转就算设备在动（锻打停、制矛转 → 运转）")
	_runner.assert_equal(Ghosts.device_border(after), Color.TRANSPARENT, "设备在动不描红")


# ───────────────────────── 未建层虚影 ─────────────────────────

func _test_ghost_rows() -> void:
	var api := _api_demo()
	var inst: Dictionary = api.state.building("house", 0)
	var cap := CityModel.floor_cap(CityModel.DB.get_building("house"))
	_runner.assert_equal(int(inst.get("storeys", 1)), 1, "样板民居建了 1 层")
	_runner.assert_equal(cap, 3, "木板房层数上限 3")
	_runner.assert_equal(Ghosts.ghost_count(api, "house", 0), 2, "虚影层数 = 上限 − 已建")
	var rows: Array = Ghosts.rows(api, "house", 0)
	_runner.assert_equal(rows.size(), 3, "行数取已建与上限的较大者")
	_runner.assert_equal(String(rows[0]["kind"]), "ghost", "顶行是未建层")
	_runner.assert_equal(String(rows[0]["label"]), "3 层 · 未建", "层名列写「N 层 · 未建」")
	_runner.assert_equal(String(rows[2]["kind"]), "built", "底行是已建地面层")
	_runner.assert_equal(String(rows[2]["label"]), "地面层", "地面层名不变")
	# 上限已满的楼不出虚影（茅草棚 1/1）
	_runner.assert_equal(Ghosts.ghost_count(api, "sawmill", 0), 0, "上限已满 0 层虚影")
	_runner.assert_equal(Ghosts.rows(api, "sawmill", 0).size(), 1, "上限已满只画已建层")


func _test_ghost_pending() -> void:
	var api := _api_demo()
	api.state.add_stock("beam", 10.0)
	api.state.add_stock("plank", 20.0)
	_runner.assert_true(api.queue_floor("house", 0), "料够时加层能开工")
	_runner.assert_equal(Ghosts.ghost_count(api, "house", 0), 2,
			"加层在办不改变未建层数（施工层也是未建层）")
	var pending := 0
	var label := ""
	for r in Ghosts.rows(api, "house", 0):
		if String(r["kind"]) == "pending":
			pending += 1
			label = String(r["label"])
	_runner.assert_equal(pending, 1, "加层在办那一层是施工态")
	_runner.assert_true(label.begins_with("加层施工 "), "施工层写「加层施工 N%%」（%s）" % label)
