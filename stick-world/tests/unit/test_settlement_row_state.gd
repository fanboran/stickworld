extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：聚落面板槽位行的行情（settlement_row_state）与面板文案口径——状态文案
## 首行/次行归属、机构子树在编、厂内半成品中文名、料单缺口、指令默认档、壳体文案。
##
## 运行：进 tests/batch_runner.gd 的 UNIT_SCRIPTS（`bash tests/run_unit.sh`）。
## 全是只读纯函数，喂真 EconomyAPI（经济内核状态）。

const TestRunner := preload("res://tests/core/test_runner.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const RowState := preload("res://modules/economy/ui/settlement_row_state.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("槽行行情: 状态文案整句放得下上首行，窄列挪次行", _test_state_line)
	_runner.add_test("槽行行情: 机构自己 0 人、下辖有人＝下辖在编 N", _test_subtree_staffed)
	_runner.add_test("配方文案: 厂内半成品取中文名，内部标识不进画面", _test_wip_names)
	_runner.add_test("料单缺口: 只报缺的那几项，付得起＝空", _test_shortage)
	_runner.add_test("指令现值: 设置缺键取 sim 默认档", _test_setting_default)
	_runner.add_test("壳体文案: 材质×层数×宽度读经济 def", _test_shell_text)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _api_new(seed_value: int = 20261124) -> Node:
	var api: Node = ApiScript.new()
	_runner.track_node(api)
	add_child(api)
	api.setup(seed_value)
	return api


func _step_of(template: String, step_name: String) -> Dictionary:
	for st in (Model.DB.get_org(template).get("steps", []) as Array):
		if String((st as Dictionary).get("name", "")) == step_name:
			return st
	return {}


# ───────────────────────── 槽行行情 ─────────────────────────

func _test_state_line() -> void:
	var api := _api_new()
	var root: Dictionary = api.get_org("o001")
	var state := RowState.state(api, root, "生产", -1)
	_runner.assert_true(String(state["text"]).begins_with("先放人 → 可构筑 生产局"), "空槽状态＝先放人后构筑提示")
	# 宽列：整句上首行，空槽单行
	var wide := RowState.first_line(api, root, "生产", 320.0)
	_runner.assert_true(RowState.state_first(state, wide), "宽列：整句上首行")
	_runner.assert_false(RowState.needs_second(api, root, "生产", -1, 320.0), "宽列空槽不出次行")
	# 窄列：整句放不下 → 挪次行行首，行出次行（不出「先…」碎字）
	var narrow := RowState.first_line(api, root, "生产", 120.0)
	_runner.assert_false(RowState.state_first(state, narrow), "窄列：整句放不下首行")
	_runner.assert_true(RowState.state_deferred(state, narrow), "窄列：状态文案挪次行")
	_runner.assert_true(RowState.needs_second(api, root, "生产", -1, 120.0), "窄列空槽出次行")
	# 有人：次行恒有（人员芯片）；普通槽不再有状态文案
	api.put_best("o001", "生产")
	_runner.assert_true(RowState.needs_second(api, root, "生产", -1, 320.0), "有人恒出次行")
	_runner.assert_true(String(RowState.state(api, root, "生产", -1).get("text", "")).is_empty(),
			"有人的普通职能槽无状态文案")
	# 工序行恒出次行（设备与半成品常驻次行）
	var demo := _api_new()
	demo.load_demo()
	var saw: Dictionary = demo.state.first_org_of_template("sawmill_shop")
	_runner.assert_true(RowState.needs_second(demo, saw, "锯解", 0, 320.0), "工序行恒出次行")
	_runner.assert_equal(String(RowState.step_of(saw, 0).get("name", "")), "锯解", "工序定义按 steps 下标取")
	_runner.assert_true(RowState.step_of(saw, 99).is_empty(), "越界下标＝空")


func _test_subtree_staffed() -> void:
	var api := _api_new()
	api.put_best("o001", "生产")
	api.start_org_task("o001", "生产", "production_bureau")
	api.advance(3.1)
	var root: Dictionary = api.get_org("o001")
	var dept: Dictionary = api.get_org("o002")
	_runner.assert_equal(String(RowState.state(api, root, "生产", -1)["text"]), "在编 1",
			"机构自己在编＝在编 N（首位在编者转任主管）")
	# 再往下构筑一层：经办人转任采集中心主管，生产局自己 0 人、下辖有人
	api.start_org_task("o002", "采集", "gathering_center")
	api.advance(3.1)
	_runner.assert_equal(api.state.members_of(dept), 0, "前提：生产局自己 0 人")
	_runner.assert_true(Gate.subtree_members(api, "o002") >= 1, "子树有在编")
	var state := RowState.state(api, root, "生产", -1)
	_runner.assert_true(String(state["text"]).begins_with("下辖在编 "), "报子树在编数，不出「在编 0」")
	_runner.assert_true((state["color"] as Color).is_equal_approx(StickTokens.SUCCESS), "子树在履职＝绿")


# ───────────────────────── 文案口径 ─────────────────────────

func _test_wip_names() -> void:
	_runner.assert_equal(Model.step_recipe(_step_of("smithy_shop", "锻打")), "铁水/1铁锭→毛坯", "半成品走中文名")
	_runner.assert_equal(Model.step_recipe(_step_of("smithy_shop", "开刃")), "淬火件→1铁剑", "末道配方")
	_runner.assert_equal(Model.wip_name("refined_herb"), "净药材", "厂内半成品名表")
	for org_v in Model.DB.all_orgs():
		for st in ((org_v as Dictionary).get("steps", []) as Array):
			var recipe := Model.step_recipe(st)
			var org_id := String((org_v as Dictionary).get("id", ""))
			_runner.assert_false(recipe.contains("_"), "%s 配方不漏内部标识：%s" % [org_id, recipe])
			for key in ["wip", "wip_in"]:
				var wip_id := String((st as Dictionary).get(key, ""))
				if not wip_id.is_empty():
					_runner.assert_true(Model.wip_name(wip_id) == Model.DB.goods_name(wip_id)
							or Model.WIP_NAMES.has(wip_id), "半成品 %s 有中文名" % wip_id)


func _test_shortage() -> void:
	var api := _api_new()
	# 开局库存：原木 30 / 铁矿石 0
	_runner.assert_equal(Model.shortage_text(api, {"log": 10.0}), "", "付得起＝空")
	_runner.assert_equal(Model.shortage_text(api, {"log": 33.0, "iron_ore": 2.0}), "缺 3原木 2铁矿", "只报缺的那几项")


func _test_setting_default() -> void:
	var team := {"template": "transport_team", "settings": {"载具": "手推车"}}
	_runner.assert_equal(Model.setting_of(team, "载具", ["人力搬运", "手推车"]), "手推车", "设置有键取设置")
	_runner.assert_equal(Model.setting_of(team, "装卸规则", ["均匀分运", "大宗优先"]), "均匀分运", "缺键取 sim 默认档")
	var bare := {"template": "lumber_team", "settings": {}}
	_runner.assert_equal(Model.setting_of(bare, "出材偏好", ["优先木材", "优先木板"]), "优先木材", "无默认档取首选项")


func _test_shell_text() -> void:
	var house: Dictionary = CityModel.DB.get_building("house")
	_runner.assert_equal(CityModel.shell_text(house), "占4格·屋·木板房·上限3层", "民居壳体：宽度×形制×材质×层数上限")
	_runner.assert_equal(CityModel.shell_id(house), "shell_wood_f3_w4", "壳体卡标识 = shell_<材质>_f<层数>_w<宽度>")
	_runner.assert_equal(CityModel.shell_text(CityModel.DB.get_building("sawmill")), "占8格·棚·茅草棚·上限1层", "茅草棚")
	var re := RegEx.new()
	re.compile("^shell_(thatch|wood|stone|brick)_f[1-5]_w[0-9]+$")
	for def_v in CityModel.DB.all_buildings():
		var shell_id := CityModel.shell_id(def_v)
		_runner.assert_true(re.search(shell_id) != null, "%s 壳体卡标识合乎卡库命名：%s" % [
				String((def_v as Dictionary).get("id", "")), shell_id])
