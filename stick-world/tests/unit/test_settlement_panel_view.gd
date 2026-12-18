extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：聚落管理面板的视图层规则——页签门控 / 构筑候选拒因 / 结构指纹 / 组织分列 /
## 城建视图模型（材质定层一致性、工序态、环节态、剖视布局、街带布局）/ 页签条过渡。
##
## 运行：进 tests/batch_runner.gd 的 UNIT_SCRIPTS（`bash tests/run_unit.sh`）。
## 视图层全是只读纯函数，喂真 EconomyAPI（经济内核状态）；页签条的过渡与命中
## 单独起一个控件直测（驱动 _process 与 _gui_input，不依赖出帧）。

const TestRunner := preload("res://tests/core/test_runner.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const TabStrip := preload("res://modules/economy/ui/settlement_tab_strip.gd")
const StickIconsScript := preload("res://modules/ui_global/scripts/theme/stick_icons.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("面板门控: 开局四页全锁且示因点名槽位", _test_gate_locked)
	_runner.add_test("面板门控: 槽在编才解锁，空机构不算在岗", _test_gate_staffed)
	_runner.add_test("面板门控: 设计岗=工程队大匠在编", _test_gate_designer)
	_runner.add_test("面板候选拒因: 先放人后构筑 → 明面前提 → 资源 → 在办", _test_candidate_blocked)
	_runner.add_test("面板结构指纹: 结构变才变，数值变不变", _test_structure_key)
	_runner.add_test("面板组织分列: 列=嵌套深度，列内按父卡槽序", _test_org_columns)
	_runner.add_test("面板芯片聚合: 同名在编并成一颗", _test_person_chips)
	_runner.add_test("面板两步确认: 首次布防再点执行", _test_two_step)
	_runner.add_test("材质定层: 表内每型的层数=材质上限", _test_material_floors)
	_runner.add_test("工序态: 缺设备/槽位空置/缺原料/运转逐道可辨", _test_step_state)
	_runner.add_test("环节态: 队首逐环节（在跑/等料/缺工种/待前置/排队）", _test_phase_state)
	_runner.add_test("剖视布局: 逐层从左到右贪心，人点站设备前", _test_cutaway)
	_runner.add_test("街带布局: 厅在排上，施工块排翼端，卫星区只收仓库", _test_strip_layout)
	_runner.add_test("开工拒因: 与 SimConstruction.build_blocked 同一真相源", _test_blocked)
	_runner.add_test("页签条: 锁页点不出切页，解锁度逐帧收敛", _test_tab_strip)
	_runner.add_test("图标注册表: AI 128 选图、旗帜原 64、缓存与 goods", _test_stick_icons)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _api_new(seed_value: int = 20261124) -> Node:
	var api: Node = ApiScript.new()
	_runner.track_node(api)
	add_child(api)
	api.setup(seed_value)
	return api


func _api_demo() -> Node:
	var api: Node = ApiScript.new()
	_runner.track_node(api)
	add_child(api)
	api.load_demo()
	return api


func _slot_index(api: Node, btype: String, building_id: String) -> int:
	var list: Array = api.state.buildings_of_type(btype)
	for i in list.size():
		if String(list[i].get("id", "")) == building_id:
			return i
	return -1


# ───────────────────────── 门控 ─────────────────────────

func _test_gate_locked() -> void:
	var api := _api_new()
	for tab_id in ["prod", "build", "haul", "intel"]:
		var s: Dictionary = Gate.tab_state(api, tab_id)
		_runner.assert_false(bool(s["unlocked"]), "%s 开局应锁" % tab_id)
		_runner.assert_true(String(s["reason"]).contains("槽"), "%s 锁页要点名槽位" % tab_id)
	_runner.assert_true(bool(Gate.tab_state(api, "org")["unlocked"]), "组织页常开")
	_runner.assert_true(String(Gate.tab_state(api, "haul")["reason"]) == "「运输」槽无人在编", "运输页点名运输槽无人在编")
	_runner.assert_true(String(Gate.tab_state(api, "build")["reason"]) == "无「建造」槽", "建造页：开局无建造槽要指路")
	_runner.assert_equal((Gate.all_tab_states(api) as Array).size(), Gate.TABS.size(), "每页签一条状态")


func _test_gate_staffed() -> void:
	var api := _api_new()
	api.put_best("o001", "生产")
	_runner.assert_true(bool(Gate.tab_state(api, "prod")["unlocked"]), "生产槽有人即解锁")
	_runner.assert_true(String(Gate.tab_state(api, "prod")["who"]).length() > 0, "解锁态要报谁在编")
	api.start_org_task("o001", "生产", "production_bureau")
	api.advance(3.1)
	var dept: Dictionary = api.get_org("o002")
	_runner.assert_equal(String(dept.get("template", "")), "production_bureau", "读条成编制")
	_runner.assert_true(bool(Gate.tab_state(api, "prod")["unlocked"]), "只带主管的机构＝只放一个人，仍算在岗")
	_runner.assert_true(String(Gate.slot_who(api, api.get_org("o001"), "生产")).begins_with("机构："), "在编一览报机构")
	# 把主管也撤走：空机构不算在岗
	api.pull_persons("o002", "采集")
	_runner.assert_false(bool(Gate.tab_state(api, "prod")["unlocked"]), "入驻机构空编不算在岗")
	_runner.assert_true(String(Gate.tab_state(api, "prod")["reason"]).contains("空编"), "锁页示因要说清是机构空编")
	_runner.assert_false(bool(Gate.tab_state(api, "build")["unlocked"]), "生产局「建造」槽也空着")
	api.put_best("o002", "建造")
	_runner.assert_true(bool(Gate.tab_state(api, "prod")["unlocked"]), "机构子树有在编即履职")
	_runner.assert_true(bool(Gate.tab_state(api, "build")["unlocked"]), "任一「建造」槽在编即解锁建造页")


func _test_gate_designer() -> void:
	var api := _api_demo()
	_runner.assert_true(Gate.has_designer(api), "样板工程队大匠在编")
	var crew := Gate.first_crew(api)
	_runner.assert_true(String(api.get_org(crew).get("template", "")) == "construction_crew", "取到的是工程队")
	api.pull_persons(crew, "大匠")
	_runner.assert_false(Gate.has_designer(api), "撤走大匠＝设计岗空置")
	api.disband_org(crew)
	_runner.assert_equal(Gate.first_crew(api), "", "没有工程队时给空串")


# ───────────────────────── 构筑 / 指纹 / 分列 ─────────────────────────

func _test_candidate_blocked() -> void:
	var api := _api_new()
	var root: Dictionary = api.get_org("o001")
	var tpl: Dictionary = Model.DB.get_org("production_bureau")
	_runner.assert_true(String(Model.candidate_blocked(api, root, "生产", tpl)).contains("先任命"), "空槽挡下并示因")
	api.put_best("o001", "生产")
	_runner.assert_equal(Model.candidate_blocked(api, root, "生产", tpl), "", "放人后可筹建")
	_runner.assert_equal(Model.candidate_warning(api, tpl), "", "生产局不依附建筑")
	_runner.assert_true(String(Model.candidate_blocked(api, root, "军事", Model.DB.get_org("standing_army"))).contains("资源不足"),
			"军事槽有人（动员官），卡在成军资费")
	# 明面前提：在编没人会识字时科研院建不了
	api.put_best("o001", "教育")
	for p in api.get_people():
		p["skills"] = []
	_runner.assert_true(String(Model.candidate_blocked(api, root, "教育", Model.DB.get_org("research_academy"))).contains("明面前提"),
			"硬前提排在资费前")
	api.start_org_task("o001", "生产", "production_bureau")
	_runner.assert_true(String(Model.candidate_blocked(api, root, "生产", tpl)).contains("在办"), "同槽不重复在办")


func _test_structure_key() -> void:
	var api := _api_new()
	var base := Model.structure_key(api, "org")
	_runner.assert_equal(Model.structure_key(api, "org"), base, "无变化指纹不变")
	api.advance(0.2)
	_runner.assert_equal(Model.structure_key(api, "org"), base, "只走了时钟指纹不变（数值走活绑定）")
	api.put_best("o001", "生产")
	var after_place := Model.structure_key(api, "org")
	_runner.assert_not_equal(after_place, base, "放人是结构变化")
	api.start_org_task("o001", "生产", "production_bureau")
	var after_task := Model.structure_key(api, "org")
	_runner.assert_not_equal(after_task, after_place, "筹建单入列是结构变化")
	api.advance(1.0)
	_runner.assert_equal(Model.structure_key(api, "org"), after_task, "读条推进不改指纹")
	_runner.assert_not_equal(Model.structure_key(api, "build"), Model.structure_key(api, "org"), "页签进指纹")


func _test_org_columns() -> void:
	var api := _api_demo()
	var cols: Array = Model.org_columns(api)
	_runner.assert_true(cols.size() >= 4, "样板至少四层深度")
	_runner.assert_equal(String((cols[0][0] as Dictionary).get("id", "")), "o001", "根在第 0 列")
	var col1: Array = cols[1]
	var names: Array = []
	for o in col1:
		names.append(String((o as Dictionary).get("template", "")))
	_runner.assert_true(names.has("production_bureau") and names.has("transport_team"), "一级子节点在第 1 列")
	var slot_order: Array = (api.get_org("o001").get("slots", {}) as Dictionary).keys()
	_runner.assert_lt(float(slot_order.find("生产")), float(slot_order.find("运输")), "前提：父卡里生产槽排在运输槽前")
	_runner.assert_lt(float(names.find("production_bureau")), float(names.find("transport_team")), "列内按父卡槽序")
	# 二级：制造中心入驻在生产局的「制造」槽 → 第 2 列，且排在采集中心（「采集」槽）之后
	var col2: Array = []
	for o2 in cols[2]:
		col2.append(String((o2 as Dictionary).get("template", "")))
	_runner.assert_lt(float(col2.find("gathering_center")), float(col2.find("manufacturing_center")), "二级同样按父卡槽序")


func _test_person_chips() -> void:
	var api := _api_demo()
	var saw: Dictionary = api.state.first_org_of_template("sawmill_shop")
	var chips: Array = Model.person_chips(api, Model.SimOrgsScript.slot_persons(saw, "锯解"))
	_runner.assert_equal(chips.size(), 1, "三名村民并成一颗")
	_runner.assert_true(String((chips[0] as Dictionary)["label"]).contains("×3"), "聚合写作 村民×3")
	_runner.assert_equal(String((chips[0] as Dictionary)["tip"]).split("\n").size(), 3, "悬停见三份个体档")
	_runner.assert_equal(Model.person_chips(api, []).size(), 0, "空槽无芯片")
	_runner.assert_equal(Model.req_locked(api, api.state.first_org_of_template("lumber_team"), "探测"), "",
			"样板伐木小屋装了办公桌椅：探测槽可用")
	_runner.assert_true(String(Model.req_locked(api, api.get_org("o001"), "探测")) == "", "没有设备前提的槽不锁")


func _test_two_step() -> void:
	var script := GDScript.new()
	script.source_code = "extends Node\nvar armed := {}\n"
	script.reload()
	var host: Node = script.new()
	_runner.track_node(host)
	_runner.assert_false(Model.two_step(host, "k", Callable()), "首次布防")
	_runner.assert_true(Model.two_step(host, "k", Callable()), "布防期内再点执行")
	_runner.assert_false(Model.two_step(host, "k", Callable()), "执行后撤防，再点又是布防")
	host.armed["stale"] = Time.get_ticks_msec() - Model.ARM_MS - 10
	_runner.assert_false(Model.two_step(host, "stale", Callable()), "过期的布防不算数，重新布防")


# ───────────────────────── 城建视图模型 ─────────────────────────

## 未登 material 的建筑行（数据表待补）：UI 经 CityModel.material_of 回退（棚→茅草 / 其余→木板）
## 照常显示；行里补上 material 后必须从这张名单移除（下方断言会点名）。
const NO_MATERIAL_YET: Array[String] = ["armorer"]


func _test_material_floors() -> void:
	var caps := {"thatch": 1, "wood": 3, "stone": 4, "brick": 5}
	for key in caps:
		_runner.assert_equal(int(CityModel.MATERIALS[key]["floors"]), int(caps[key]), "材质定层 %s" % key)
	for def_v in CityModel.DB.all_buildings():
		var def: Dictionary = def_v
		var btype := String(def.get("id", ""))
		_runner.assert_equal(CityModel.floor_cap(def), int(def.get("floors", 0)), "%s：材质上限与表内 floors 一致" % btype)
		_runner.assert_true(CityModel.MATERIALS.has(CityModel.material_of(def)), "%s 解析得出已登记材质" % btype)
		if not String(def.get("material", "")).is_empty():
			_runner.assert_true(CityModel.MATERIALS.has(String(def["material"])), "%s 登记的材质在材质表内" % btype)
	for btype in NO_MATERIAL_YET:
		_runner.assert_true(String(CityModel.DB.get_building(btype).get("material", "")).is_empty(),
				"%s 已补 material——从 NO_MATERIAL_YET 移除" % btype)
	_runner.assert_true(CityModel.shell_id(CityModel.DB.get_building("house")) == "shell_wood_f3_w4", "壳体卡标识：材质×层数×宽度")
	_runner.assert_equal(CityModel.material_of(CityModel.DB.get_building("sawmill")), "thatch", "锯木坊是茅草棚")
	_runner.assert_equal(CityModel.material_of(CityModel.DB.get_building("house")), "wood", "民居是木板房")


func _test_step_state() -> void:
	var api := _api_demo()
	var saw: Dictionary = api.state.first_org_of_template("sawmill_shop")
	var saw_id := String(saw.get("id", ""))
	var steps: Array = saw.get("steps", [])
	_runner.assert_equal(CityModel.step_state(api, saw, steps[0]), "running", "样板锯解：设备在、三人在编")
	_runner.assert_equal(CityModel.step_state(api, saw, steps[1]), "no_equip", "制梁槽：先报缺设备（设备是开工的机器）")
	api.pull_persons(saw_id, "锯解")
	_runner.assert_equal(CityModel.step_state(api, saw, steps[0]), "no_worker", "设备在、人撤走→槽位空置")
	api.put_best(saw_id, "制梁")
	_runner.assert_equal(CityModel.step_state(api, saw, steps[1]), "no_equip", "有人但仍缺制梁台")
	var smithy: Dictionary = api.state.first_org_of_template("smithy_shop")
	_runner.assert_equal(CityModel.step_state(api, smithy, (smithy.get("steps", []) as Array)[1]), "no_input",
			"锻打：没铁水也没铁锭→缺原料")
	saw["building_id"] = ""
	_runner.assert_equal(CityModel.step_state(api, saw, steps[0]), "no_building", "未驻建筑最先报")
	_runner.assert_equal(String(CityModel.STEP_STATE.get("no_equip", "")), "缺设备", "工序态有文案")
	for code in CityModel.STEP_STATE:
		_runner.assert_true(CityModel.step_state_color(String(code)) is Color, "每个工序态有色")


func _test_phase_state() -> void:
	var api := _api_demo()
	api.queue_shell("house", "左")
	var order: Dictionary = api.get_build_orders()[0]
	var phases: Array = order.get("phases", [])
	_runner.assert_equal(CityModel.phase_state(api, order, phases, phases[0]), "run", "队首备料在跑")
	_runner.assert_equal(CityModel.phase_state(api, order, phases, phases[2]), "wait", "地基等前置")
	api.queue_shell("house", "右")
	var second: Dictionary = api.get_build_orders()[1]
	_runner.assert_equal(CityModel.phase_state(api, second, second.get("phases", []), (second.get("phases", []) as Array)[0]),
			"queue", "只推进队首，第二单整单排队")
	# 三个工种的人全撤走（匠班是机构入驻，人班组的槽里）：已开工未完的环节报缺工种
	for oid in api.get_order():
		var o: Dictionary = api.get_org(String(oid))
		for fn in ["班组长", "木匠", "瓦匠", "小工"]:
			if (o.get("slots", {}) as Dictionary).has(fn):
				api.pull_persons(String(oid), fn)
	_runner.assert_equal(CityModel.phase_state(api, order, phases, phases[0]), "crew", "无工种在编＝环节缺人")
	# 有人有料时确实会完：另起一份样板推进 8 时
	var api2 := _api_demo()
	api2.queue_shell("house", "左")
	api2.advance(8.0)
	var done := 0
	if not api2.get_build_orders().is_empty():
		for ph in api2.get_build_orders()[0].get("phases", []):
			if CityModel.phase_state(api2, api2.get_build_orders()[0], api2.get_build_orders()[0].get("phases", []), ph) == "done":
				done += 1
		_runner.assert_gt(float(done), 0.0, "推进后有环节完成")
	else:
		_runner.assert_true(true, "8 时内整单落成出队")


func _test_cutaway() -> void:
	var api := _api_demo()
	var smithy: Dictionary = api.state.first_org_of_template("smithy_shop")
	var bid := String(smithy.get("building_id", ""))
	var btype := String(api.state.building_by_id(bid).get("type", ""))
	var idx := _slot_index(api, btype, bid)
	var layout: Array = CityModel.cutaway_layout(api, btype, idx)
	_runner.assert_equal(layout.size(), 5, "样板锻造坊装了五件")
	var cursor := 0
	for e in layout:
		_runner.assert_equal(int(e["x0"]), cursor, "逐格顺排不重叠")
		cursor += int(e["w"])
		_runner.assert_equal(int(e["floor"]), 0, "放得下就留地面层")
	_runner.assert_true(CityModel.interior_used(api, btype, idx) == cursor, "已用格=布局总宽")
	var dots: Array = CityModel.work_dots(api, btype, idx, layout)
	var filled := 0
	var hollow := 0
	for d in dots:
		if bool(d["filled"]):
			filled += 1
			_runner.assert_gt(float(d["cx"]), 0.0, "工序岗站在设备格上")
		else:
			hollow += 1
	_runner.assert_equal(filled, 4, "熔炼/锻打/淬火/开刃四人在设备前")
	_runner.assert_equal(hollow, 1, "风箱岗不是工序岗：散层内")
	# 在途安装单也占格（虚影）：给民居排一张床铺安装单
	var house: Dictionary = api.state.building("house", 0)
	api.dismantle("house", 0, "床铺")
	api.install_equipment("house", 0, "床铺")
	var pending: Array = CityModel.cutaway_layout(api, "house", 0)
	_runner.assert_equal(pending.size(), 1, "在途安装单在剖视里占位")
	_runner.assert_true(bool(pending[0]["pending"]), "标为未落成")


func _test_strip_layout() -> void:
	var api := _api_new()
	var layout: Dictionary = CityModel.strip_layout(api)
	var cells: Array = layout["cells"]
	_runner.assert_equal(cells.size(), 2, "开局：仓库 + 市政厅")
	var hall_pos := -1
	var wh_pos := -1
	for i in cells.size():
		if String((cells[i] as Dictionary).get("kind", "")) == "hall":
			hall_pos = i
		else:
			wh_pos = i
	_runner.assert_true((wh_pos < hall_pos) == ((api.state.city_left as Array).size() == 1), "仓库画在它落的那一翼")
	api.queue_shell("house", "左")
	var after: Dictionary = CityModel.strip_layout(api)
	_runner.assert_equal(String(((after["cells"] as Array)[0] as Dictionary).get("kind", "")), "pending", "左翼施工块排在最外端")
	api.queue_shell("house", "右")
	var both: Array = CityModel.strip_layout(api)["cells"]
	_runner.assert_equal(String((both[both.size() - 1] as Dictionary).get("kind", "")), "pending", "右翼施工块排在最外端")
	_runner.assert_true(CityModel.anchor_valid("warehouse", "矿卫"), "卫星区收仓库")
	_runner.assert_false(CityModel.anchor_valid("house", "矿卫"), "卫星区不收民居")
	_runner.assert_equal((CityModel.anchors() as Array).size(), 3, "三个扩建位")


func _test_blocked() -> void:
	var api := _api_demo()
	_runner.assert_true(CityModel.blocked(api, "floor", "sawmill", "", 0).contains("上限"), "茅草棚上限 1 层")
	var cases := [["shell", "house", "", -1], ["floor", "house", "", 0], ["interior", "house", "床铺", 0],
			["interior", "sawmill", "锯架", 0]]
	for c in cases:
		_runner.assert_equal(CityModel.blocked(api, String(c[0]), String(c[1]), String(c[2]), int(c[3])),
				SimConstruction.build_blocked(api.state, String(c[0]), String(c[1]), String(c[2]), int(c[3])),
				"%s：拒因与开工校验同源" % String(c[0]))
	api.state.add_stock("beam", 10.0)
	_runner.assert_equal(CityModel.blocked(api, "floor", "house", "", 0), "", "垫料后可加层")
	_runner.assert_equal(CityModel.blocked(api, "interior", "sawmill", "锯架", 0), "已装", "已装的不能再装")


# ───────────────────────── 页签条 ─────────────────────────

func _test_tab_strip() -> void:
	var api := _api_new()
	var strip: Control = TabStrip.new()
	strip.name = "TabStrip"
	_runner.track_node(strip)
	add_child(strip)
	var states := Gate.all_tab_states(api)
	strip.set_states(states)
	var locked_seen := []
	var selected_seen := []
	strip.locked_pressed.connect(func(id: String) -> void: locked_seen.append(id))
	strip.tab_selected.connect(func(id: String) -> void: selected_seen.append(id))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(TabStrip.TAB_W * 1.0 + 20.0, 18.0)   # 第 2 页签＝生产（锁）
	strip._gui_input(press)
	_runner.assert_equal(locked_seen.size(), 1, "点锁页发 locked_pressed")
	_runner.assert_true(selected_seen.is_empty(), "锁页点不出切页")
	_runner.assert_true(String(strip._get_tooltip(press.position)).contains("「生产」槽无人在编"), "悬停示因出状态词")
	_runner.assert_true(String(strip._get_tooltip(press.position)).contains("去组织页「生产」槽"), "悬停给去任命的去处")
	# 放人 → 生产页解锁：解锁度从 0 起步，逐帧收敛到 1；解锁沿起一次扫光
	api.put_best("o001", "生产")
	strip.set_states(Gate.all_tab_states(api))
	_runner.assert_true(float(strip._mix[1]) < 0.05, "解锁沿刚发生：解锁度还在起点（不闪跳）")
	_runner.assert_gt(float(strip._flash[1]), 0.9, "解锁沿起扫光")
	for i in 60:
		strip._process(1.0 / 60.0)
	_runner.assert_approx(float(strip._mix[1]), 1.0, 0.01, "约一秒内收敛到解锁态")
	_runner.assert_approx(float(strip._mix[2]), 0.0, 0.001, "建造页仍锁")
	strip._gui_input(press)
	_runner.assert_equal(selected_seen, ["prod"], "解锁后点击切到生产页")
	_runner.assert_equal(strip.current_tab(), "prod")
	# 撤人 → 上锁：走渐变（慢一拍），有限时间内回到锁态
	api.pull_persons("o001", "生产")
	strip.set_states(Gate.all_tab_states(api))
	strip._process(1.0 / 60.0)
	_runner.assert_gt(float(strip._mix[1]), 0.5, "上锁是渐变，不当帧跳到锁态")
	for i in 120:
		strip._process(1.0 / 60.0)
	_runner.assert_approx(float(strip._mix[1]), 0.0, 0.01, "上锁渐变收敛")


# ───────────────────────── 图标注册表 ─────────────────────────

func _test_stick_icons() -> void:
	for motif in [&"齿轮", &"原木", &"木板"]:
		var ai_icon: Texture2D = StickIconsScript.tex(motif)
		_runner.assert_equal(ai_icon.resource_path, "res://assets/icons/ai/%s_128.png" % motif,
				"%s 走 AI 128 成品" % motif)

	var flag_icon: Texture2D = StickIconsScript.tex(&"旗帜")
	_runner.assert_equal(flag_icon.resource_path, "res://assets/icons/旗帜_64.png", "未选入 AI 批次的旗帜走原 64 成品")

	var gear_first: Texture2D = StickIconsScript.tex(&"齿轮")
	var gear_again: Texture2D = StickIconsScript.tex(&"齿轮")
	_runner.assert_true(gear_again == gear_first, "重复取齿轮命中同一缓存贴图")

	_runner.assert_equal(StickIconsScript.goods(&"log"), &"原木", "goods log 映射到原木母题")
	var unknown_goods: Variant = StickIconsScript.goods(&"unknown_goods")
	_runner.assert_equal(unknown_goods, &"", "未知 goods 返回空 StringName")
	_runner.assert_equal(typeof(unknown_goods), TYPE_STRING_NAME, "未知 goods 的空值仍是 StringName 类型")
