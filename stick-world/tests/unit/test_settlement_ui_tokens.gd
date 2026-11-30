extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：聚落管理面板的字号与密度合规（设计语言 §1.3 / §1.5 / §三 落到可跑断言）。
##
## 对一个开着完全体样板经济（EconomyAPI.load_demo）的 SettlementPanel，五个页签连同各页的
## 展开态（选中槽的操作条 / 右栏控制面板 / 筹建在办 / 建筑详情 / 选定扩建位 / 加层明细）各建一遍，
## 逐态检查，每条把违例的节点路径与数字列进失败信息：
##   ① 字号下限——可见 Label 与自绘文字一律 ≥ FONT_HINT（面板内不出 TINY 档）
##   ② 正文类字号——节点名末段 Title / Name / Value 的可见 Label ≥ FONT_BODY，卡片题走伪粗；
##      窗口标题 ≥ FONT_TITLE
##   ③ 按钮——可见按钮字号 ≥ FONT_BODY（危险钮 ≥ FONT_HUD）、高度 ≥ TypeFace.BTN_H、
##      文案不以省略号结尾且整句放得进按钮（量文字宽对内衬宽，不比字符串）
##   ④ 文字不出框——可见 Label 的文字排出来不超出自身矩形（单行量宽、换行段量高：
##      被裁、被省略、溢出压邻都算）
##   ⑤ 文字不相叠——页内任意两段文字（Label / 按钮文案 / 自绘文字）的行盒不相交
##   ⑥ 控件不出界——可见控件不超出所在卡片（SketchPanel）与所在父容器；滚动区里滚出去的
##      不算（按滚动容器的可滚方向豁免，禁滚方向溢出照报）
##   ⑦ 行高——槽位行 / 卡头 / 名册行 / 施工队列条 ≥ ROW_H
##   ⑧ 阶梯——settlement_type.SIZES 与 settlement_draw.FS_* 就是 StickTokens 的四档、
##      BTN_H = 危险钮字行高 + 上下 PAD_Y、modules/economy/ui/ 源码里没有 FONT_TINY
## 自绘文字（槽位行 / 卡头 / 芯片 / 页签 / 街带 / 剖视图）不是 Label，量不到字号——经
## settlement_draw 的审计钩子登记（Draw.audit，只有本单测打开）：每画一笔文字登记它的行盒、
## 字号与文案，进 ①③⑤ 同一套检查。headless 下 _draw 照常执行，所以不出图也量得到。
## 建造页另有两条版式红线与两条行为红线（各自成一条用例，开同一个样板面板切到建造页量）：
##   ⑨ 街景条每栋楼块宽 ≥ 110 且名行放得进块面——块宽按占格数缩时民居只有三十几像素，
##      楼名放不下、鼠标点不中；
##   ⑩ 页面区底部留白不超过页面高的 8%——下半页只摆一张导览卡时整页四成是空的；
##   ⑪ 停摆楼的详情：题下状态行写整句停摆原因（红字）——点开红框的楼第一眼看到它为什么停；
##   ⑫ 下一步清单：办得动的行给「建」且不置灰，办不动的整行置灰、不给按钮、行里写明缺什么。
## 类引用一律显式 preload（tests/README 禁区：不依赖 class_name 全局注册）。

const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const UIKit := preload("res://core/ui_framework/ui_kit.gd")
const Tokens := preload("res://modules/ui_global/scripts/theme/stick_tokens.gd")
const StickTheme := preload("res://modules/ui_global/scripts/theme/stick_theme.gd")
const SketchFonts := preload("res://modules/ui_global/scripts/sketch/sketch_fonts.gd")
const SketchPane := preload("res://modules/ui_global/scripts/sketch/sketch_panel.gd")
const SketchBtn := preload("res://modules/ui_global/scripts/sketch/sketch_button.gd")
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")
const TabStrip := preload("res://modules/economy/ui/settlement_tab_strip.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const OrgView := preload("res://modules/economy/ui/settlement_view_org.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const CityOverview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const CityRow := preload("res://modules/economy/ui/settlement_city_row.gd")
const NextRows := preload("res://modules/economy/ui/settlement_next_rows.gd")
const StockView := preload("res://modules/economy/ui/settlement_view_stock.gd")
const Notes := preload("res://modules/economy/ui/settlement_empty_notes.gd")
const SketchSep := preload("res://modules/ui_global/scripts/sketch/sketch_separator.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const UI_DIR := "res://modules/economy/ui/"

## 页签 id → 用例名里的页名
const TAB_LABEL := {"org": "组织", "prod": "生产", "build": "建造", "haul": "运输", "intel": "情报"}
## 正文类 Label 的节点名末段（读得最多的字：卡片题 / 名称 / 数值）
const BODY_NAME_ENDS: Array[String] = ["Title", "Name", "Value"]
## 规则清单（顺序即输出序；键 = 违例字典的键）
const RULES := [
	["font_floor", "① 字号低于 FONT_HINT"],
	["body_font", "② 正文类 / 窗口标题字号不足"],
	["button", "③ 按钮字号 / 高度 / 文案"],
	["text_fit", "④ 文字超出自身矩形（被裁 / 省略 / 溢出）"],
	["overlap", "⑤ 两段文字相叠"],
	["bounds", "⑥ 控件超出所在卡片 / 父容器"],
	["row_h", "⑦ 行高低于 ROW_H"],
]
## 清单行的节点名前缀（行高须 ≥ ROW_H）：槽位行 / 工序行 / 卡头 / 待业行 / 施工队列条 / 加层六环节行 /
## 采集行 / 运输页读数行（分类容量 / 库存 / 场地堆 / 半成品 / 载具磨损）/ 情报页题行与读数行 /
## 建造页左栏「现有建筑」行与右栏「下一步能建」行（呈报流是消息行，按正文字号行高 24，不在此列）
const ROW_NAMES: Array[String] = ["Slot_", "Step_", "Head_", "LineHead_", "Idle_", "QueueBar", "Phase_",
	"Gather_", "Cat_", "Good_", "Buf_", "Wip_", "Intakes", "Wear", "Chain", "Population", "Skills",
	"Candidate", "Snap_", "Order_", "Bld_", "Next_"]
## 矩形比较的容差（亚像素布局）
const EPS := 0.5
const NO_SELECTION := {"org": "", "slot": "", "building_type": "", "building_idx": -1}
const NO_UI_STATE := {"city_menu": "", "placing_type": "", "floor_open": false}
## ⑨ 街景条楼块宽度下限（像素）：楼名（正文字号）+ 层数放得进块面、鼠标点得中的一栋楼
const CITY_BLOCK_MIN_W := 110.0
## ⑨ 楼块左右内衬合计（块面里字的可用宽 = 块宽 − 它）：街景条块面的描边与留边
const CITY_BLOCK_PAD_X := 6.0
## ⑩ 页面区底部留白上限（占页面区高的比例）
const CITY_BLANK_MAX := 0.08

var _runner: TestRunner
var _api: Node = null
var _panel: Control = null
## 本步只查这张子树（锁页蒙版盖着页面时只查蒙版：盖在下面的页面文字本就被遮住）
var _scope: Control = null
var _settle_frames := 0
var _settle_sig_prev := ""
var _audit_count_prev := -1
var _audit_stable_frames := 0


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("字号阶梯: 四档 = StickTokens，按钮高 = 字行高 + 上下 PAD_Y，目录内无 FONT_TINY", _test_ladder)
	for sc in _scenarios():
		var scenario: Dictionary = sc
		_runner.add_test(String(scenario["name"]), _run_scenario.bind(scenario), true)
	_runner.add_test("建造页版式: 街景条每栋楼块宽 ≥ 110，名行（楼名 / 座次 / 层数）放得进块面",
			_test_city_blocks, true)
	_runner.add_test("建造页版式: 总览态页面区底部留白不超过页面高的 8%", _test_city_blank, true)
	_runner.add_test("建造页行为: 停摆楼的详情在题下写整句停摆原因", _test_stall_line, true)
	_runner.add_test("建造页行为: 下一步清单——办得动的给「建」，办不动的整行置灰并写明缺什么", _test_next_rows, true)
	_runner.add_test("空态注脚: 状态词按表 / 常驻行不出整句 / 去向钮文字随去处", _test_empty_notes)
	_runner.add_test("锁页文案: 状态词 / 原句进悬停 / 去处 / 遮罩三件 / 页签两行 / 行内提示不出整句",
			_test_lock_texts, true)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 场景清单：每个场景一套夹具（demo = 完全体样板；fresh = 开局聚落）+ 一串按序执行的步。
## 步 = {label, do}；do 改选中 / 页面自有状态 / 经济状态，后项可依赖前项。
func _scenarios() -> Array:
	var back := func() -> void:
		_panel.selection = NO_SELECTION.duplicate()
		_panel.ui_state = NO_UI_STATE.duplicate()
		_panel.request_refresh()
	return [
		{"name": "样板·组织页: 字号 / 按钮 / 文字不出框不相叠 / 控件不出界 / 行高（六个态）", "fixture": "demo",
			"steps": [
				{"label": "组织页·默认", "do": _go("org")},
				{"label": "组织页·选中机构槽（入驻即履职提示）", "do": func() -> void: _panel.select_org("o001", "军事")},
				{"label": "组织页·选中在编槽（点名任命 / 撤下）",
					"do": func() -> void: _panel.select_org(_first_of("sawmill_shop"), "锯解")},
				{"label": "组织页·选中空槽（无候选）",
					"do": func() -> void: _panel.select_org(_first_of("lumber_team"), "探测")},
				{"label": "组织页·筹建在办（读条 + 作废筹建）", "do": _task_on_lumber},
				{"label": "组织页·选中根组织（右栏控制面板）", "do": func() -> void: _panel.select_org("o001", "")},
			]},
		{"name": "样板·生产页: 字号 / 按钮 / 文字不出框不相叠 / 控件不出界 / 行高（两个态）", "fixture": "demo",
			"steps": [
				{"label": "生产页·默认", "do": _go("prod")},
				{"label": "生产页·选中工序行", "do": func() -> void: _panel.select_org(_first_of("sawmill_shop"), "制梁")},
			]},
		{"name": "样板·建造页: 字号 / 按钮 / 文字不出框不相叠 / 控件不出界 / 行高（六个态）", "fixture": "demo",
			"steps": [
				{"label": "建造页·导览", "do": _go("build")},
				{"label": "建造页·在办施工（队列条「约 N 时」+ 街带工地块）", "do": func() -> void:
					# 时间预期是队列条与工地块上新增的一段字：让它进⑤文字不相叠 / ④不出框的同一套检查
					_api.queue_shell("house", "右")
					_runner.assert_false(_api.get_build_orders().is_empty(), "夹具：应有一张在办施工单")
					back.call()
					_panel.set_tab("build")},
				{"label": "建造页·建筑详情（剖视图 / 软装 / 产线配置）", "do": func() -> void:
					back.call()
					_panel.selection = {"org": "", "slot": "", "building_type": "sawmill", "building_idx": 0}
					_panel.request_refresh()},
				{"label": "建造页·停摆楼的详情（题下状态行）", "do": func() -> void:
					var stalled: Array = CityOverview.stalled_buildings(_api)
					_runner.assert_false(stalled.is_empty(), "夹具：样板里应有停摆的楼")
					if stalled.is_empty():
						return
					back.call()
					_panel.selection = {"org": "", "slot": "", "building_type": String(stalled[0]["type"]),
						"building_idx": int(stalled[0]["idx"])}
					_panel.request_refresh()},
				{"label": "建造页·选定扩建位（右栏的新楼落到这一翼）", "do": func() -> void:
					back.call()
					_panel.ui_state["city_menu"] = "右"
					_panel.request_refresh()},
				{"label": "建造页·加层明细展开", "do": func() -> void:
					# 六环节要木梁 / 木板，样板库里木梁为 0——先垫料，入口才可点开
					_api.state.add_stock("beam", 10.0)
					_api.state.add_stock("plank", 20.0)
					back.call()
					_panel.selection = {"org": "", "slot": "", "building_type": "house", "building_idx": 0}
					_panel.ui_state["floor_open"] = true
					_panel.request_refresh()},
			]},
		{"name": "样板·运输页: 字号 / 按钮 / 文字不出框不相叠 / 控件不出界", "fixture": "demo",
			"steps": [{"label": "运输页·默认", "do": _go("haul")}]},
		{"name": "样板·情报页: 字号 / 按钮 / 文字不出框不相叠 / 控件不出界", "fixture": "demo",
			"steps": [{"label": "情报页·默认", "do": _go("intel")}]},
		# 开局聚落：单列（列宽顶到上限）、页签多数上锁——新手第一眼看到的形态
		{"name": "开局·组织页操作条 / 筹建读条 / 锁页蒙版: 同七条规则", "fixture": "fresh",
			"steps": [
				{"label": "开局·组织页·默认", "do": _go("org")},
				{"label": "开局·组织页·选中「生产」槽（点名任命 / 撤下 / 筹建生产局）", "do": func() -> void:
					_api.put_best("o001", "生产")
					_panel.select_org("o001", "生产")},
				{"label": "开局·组织页·筹建在办（作废筹建 + 读条）", "do": func() -> void:
					_api.start_org_task("o001", "生产", "production_bureau")
					_runner.assert_false(Model.task_on(_api, "o001", "生产").is_empty(), "夹具：生产槽应挂上一张筹建单")
					_panel.request_refresh()},
				{"label": "开局·生产页·建成生产局", "do": func() -> void:
					_api.advance(3.2)
					_panel.select_org("", "")
					_panel.set_tab("prod")},
				{"label": "开局·生产页·在编撤空后的锁页蒙版", "do": func() -> void:
					_api.pull_persons("o002", "采集")
					_runner.assert_true(bool(Gate.tab_state(_api, "prod").get("unlocked", true)) == false,
							"夹具：撤空后生产页应上锁")
					_panel.request_refresh()
					_scope = _panel.find_child("Veil", true, false) as Control},
			]},
		# 空态注脚：只派「运输」「情报」槽的人（两页解锁、运输队 / 情报局都还没有）——
		# 每块一行「状态词 + 去向钮」（整句进悬停），也得过不出框 / 不相叠 / 不出界
		{"name": "开局·运输页 / 情报页空态注脚: 同七条规则", "fixture": "fresh",
			"steps": [
				{"label": "开局·运输页空态（产地堆 0 / 半成品空 / 无运输队）", "do": func() -> void:
					_api.put_best("o001", "运输")
					_go("haul").call()
					_check_haul_notes()},
				{"label": "开局·情报页空态（十六线都还没有组织）", "do": func() -> void:
					_api.put_best("o001", "情报")
					_go("intel").call()
					var n := _panel.find_child("Empty_lines", true, false) as Control
					_runner.assert_true(n != null and n.is_visible_in_tree(), "夹具：情报页应出「各线全空」注脚")},
			]},
	]


## 运输页三块空板的注脚：要真的挂着「状态词 + 去向钮」，合计放得进右栏（卡内宽 = SIDE_W − 内衬 32）。
## 注脚把整栏一起撑宽时 ⑥（控件不出界）量不出（卡片与父栏同步变宽），所以这里按最小宽直接守。
func _check_haul_notes() -> void:
	for id in ["buffers", "wip", "team"]:
		var n := _panel.find_child("Empty_" + String(id), true, false) as Control
		_runner.assert_true(n != null and n.is_visible_in_tree(), "夹具：运输页应出「%s」空态注脚" % id)
		if n == null:
			continue
		var state := n.find_child("State", true, false) as Label
		var go := n.find_child("Go", true, false) as Button
		_runner.assert_true(state != null and not state.text.is_empty(), "夹具：「%s」注脚应出状态词" % id)
		_runner.assert_true(go != null and go.is_visible_in_tree(), "夹具：「%s」注脚应出去向钮" % id)
		var w: float = n.get_combined_minimum_size().x
		_runner.assert_true(w <= StockView.SIDE_W - 32.0 + EPS,
				"夹具：空态注脚（状态词 + 去向钮）要放进右栏（%s 实测 %d px > 卡内 %d px）" % [
						id, int(w), int(StockView.SIDE_W - 32.0)])


## 空态注脚：六个 id 的状态词按表；常驻行只出「状态词 + 去向钮」，整句只在悬停里；
## 去向钮文字随去处（页＝页名 / 槽＝槽名）与 _link 的结果一一对应。
## fresh 夹具（四页上锁）：六个落点都退到组织页的槽；锁页回落是 _link 的现成行为。
func _test_empty_notes() -> void:
	var api: Node = _runner.track_node(ApiScript.new())
	add_child(api)
	api.setup(20261124)
	var host: Control = _runner.track_node(Control.new())
	add_child(host)
	var stub := PanelStub.new()
	stub.api = api
	var ids: Array[String] = [Notes.BUFFERS, Notes.WIP, Notes.TEAM, Notes.GATHER, Notes.FACTORY, Notes.LINES]
	var want := {
		Notes.BUFFERS: ["空", "去生产", "建造页还没开"],
		Notes.WIP: ["无工序在转", "去生产", "生产页还没开"],
		Notes.TEAM: ["未成编", "去运输", "筹建 运输队"],
		Notes.GATHER: ["无人在编", "去生产", "生产局"],
		Notes.FACTORY: ["未建", "去生产", "厂房"],
		Notes.LINES: ["各线无组织", "去生产", "从「生产」槽起筹建"],
	}
	for id in ids:
		var note: Control = Notes.attach(host, stub, id)
		Notes.sync(note, api, id, true)
		var state := note.find_child("State", true, false) as Label
		var go := note.find_child("Go", true, false) as Button
		var row := want[id] as Array
		_runner.assert_true(note.is_visible_in_tree() and state != null and state.is_visible_in_tree(),
				"夹具：%s 注脚应可见并带状态词" % id)
		if state == null or go == null:
			continue
		_runner.assert_true(state.text == String(row[0]),
				"%s 状态词应是「%s」，实得「%s」" % [id, row[0], state.text])
		_runner.assert_true(go.visible and go.text == String(row[1]),
				"%s 去向钮应是「%s」，实得「%s」" % [id, row[1], go.text])
		_runner.assert_true(go.tooltip_text.contains(String(row[2])),
				"%s 去向钮悬停应含原句关键词「%s」，实得「%s」" % [id, row[2], go.tooltip_text])
		# 常驻行只出状态词 + 钮：整句里的「——」不该上界面
		var shown := [state.text]
		if go.visible:
			shown.append(go.text)
		for frag in shown:
			_runner.assert_true(not String(frag).contains("——"),
					"%s 常驻行不该出整句（「%s」里有「——」）" % [id, frag])
	# 落点为空（目标页未解锁且无槽可退）＝不出钮，整句改挂状态词。
	# 现成 _link 在锁页时会退到组织页的槽，落点为空的分支由这里直接驱动回填手势验。
	var b: Control = host.find_child("Empty_" + String(Notes.BUFFERS), true, false) as Control
	Notes._fill(b, "空", "场地堆还空着——去「建造」页再建一座伐木小屋 / 矿洞 / 耕地", {})
	var b_state := b.find_child("State", true, false) as Label
	var b_go := b.find_child("Go", true, false) as Button
	_runner.assert_true(b_go != null and not b_go.visible, "落点为空时不出去向钮")
	_runner.assert_true(b_state != null and b_state.text == "空" and b_state.tooltip_text.contains("伐木小屋"),
			"落点为空时状态词照出、整句改挂它的悬停")


## 锁页文案（三处同一口径）：状态词上界面、原整句进悬停、去处给「去任命」。
## 三种情形逐一：有槽无人在编 / 全树无槽 / 入驻机构空编；再验页签悬停两行、
## 遮罩三件（Title=页名 · Reason=状态词 · Go=去任命）、行内提示只出状态词。
func _test_lock_texts() -> void:
	var api: Node = _runner.track_node(ApiScript.new())
	add_child(api)
	api.setup(20261124)
	# ① 有槽无人在编：状态词只点名槽，组织名留在原整句（why）
	var prod: Dictionary = Gate.tab_state(api, "prod")
	_runner.assert_equal(String(prod["reason"]), "「生产」槽无人在编", "有槽无人：状态词点名槽")
	_runner.assert_true(String(prod["why"]).contains("聚落「生产」槽无人在编"), "原整句（含组织名）进 why")
	_runner.assert_equal(prod["dest"], {"org": "o001", "slot": "生产"}, "dest = 第一个带该槽的组织")
	# ② 全树无槽：状态词点明缺哪个槽，去处退根组织生产槽（筹建生产局补槽）
	var build: Dictionary = Gate.tab_state(api, "build")
	_runner.assert_equal(String(build["reason"]), "无「建造」槽", "无槽：状态词点明缺哪个槽")
	_runner.assert_true(String(build["why"]).contains("尚无「建造」槽"), "原整句（含 TABS.hint）进 why")
	_runner.assert_equal(build["dest"], {"org": "o001", "slot": "生产"}, "无槽退根组织生产槽")
	_runner.assert_equal(Gate.slot_dest(api, ""), {}, "常开页没有锁页去处")
	# ③ 入驻机构空编：状态词用机构名（「生产局空编」），不再写整句
	api.put_best("o001", "生产")
	api.start_org_task("o001", "生产", "production_bureau")
	api.advance(3.1)
	api.pull_persons("o002", "采集")
	var empty: Dictionary = Gate.tab_state(api, "prod")
	_runner.assert_equal(String(empty["reason"]), "生产局空编", "机构空编：状态词用机构名")
	_runner.assert_true(String(empty["why"]).contains("入驻机构空编"), "原整句进 why")
	_runner.assert_false(bool(empty["unlocked"]), "空编仍锁")
	# ④ 页签悬停：锁页恰两行（状态词 / 去组织页哪个槽）
	var strip: Control = TabStrip.new()
	_runner.track_node(strip)
	add_child(strip)
	strip.set_states(Gate.all_tab_states(api))
	var tip := String(strip._get_tooltip(Vector2(TabStrip.TAB_W * 1.0 + 20.0, 18.0)))
	_runner.assert_equal(tip, "生产局空编\n去组织页「生产」槽", "锁页悬停两行：状态词 + 去处")
	# ⑤ 遮罩三件与行内提示：当前页在编撤空 → 盖锁卡；点锁页签 → 状态词提示。
	# 面板 setup 按 economy_api 组取第一枚（不是 fake 的 meta）：上一步的 api 先退出该组。
	api.remove_from_group("economy_api")
	_api = _runner.track_node(ApiScript.new())
	add_child(_api)
	_api.setup(20261124)
	_api.put_best("o001", "生产")
	var fake: Node = _runner.track_node(Node.new())
	add_child(fake)
	fake.set_meta("api", _api)
	_panel = _runner.track_node(UIKit.full_rect(PanelScript, "SettlementPanel"))
	add_child(_panel)
	_panel.theme = StickTheme.create()
	_panel.setup(fake)
	_panel.open()
	_panel.set_tab("prod")
	await get_tree().process_frame
	_api.pull_persons("o001", "生产")
	_panel.request_refresh()
	var veil := _panel.find_child("Veil", true, false) as Control
	var veil_title := veil.find_child("Title", true, false) as Label
	var veil_reason := veil.find_child("Reason", true, false) as Label
	var veil_go := veil.find_child("Go", true, false) as Button
	_runner.assert_true(veil.visible, "当前页在编撤空后盖锁页蒙版")
	_runner.assert_equal(veil_title.text, "生产", "遮罩题 = 页名")
	_runner.assert_equal(veil_reason.text, "「生产」槽无人在编", "遮罩理由 = 状态词")
	_runner.assert_equal(veil_go.text, "去任命", "遮罩钮 = 去任命")
	_runner.assert_true(veil_go.tooltip_text.contains("在编即解锁"), "遮罩钮悬停含「在编即解锁」")
	_runner.assert_true(veil_go.tooltip_text.contains("无人在编"), "遮罩钮悬停含原整句")
	_panel.set_tab("prod")
	var notice := _panel.find_child("Notice", true, false) as Label
	_runner.assert_equal(notice.text, "「生产」槽无人在编", "点锁页签的行内提示只出状态词")
	_runner.assert_false(notice.text.contains("——"), "行内提示不出整句（无「——」）")
	_runner.assert_true(notice.tooltip_text.contains("无人在编"), "原整句进行内提示的悬停")
	# 点遮罩「去任命」＝切组织页并选中该槽
	veil_go.pressed.emit()
	await get_tree().process_frame
	_runner.assert_equal(_panel.current_tab_id(), "org", "去任命＝切到组织页")
	_runner.assert_equal(String(_panel.selection.get("org", "")), "o001", "去任命选中根组织")
	_runner.assert_equal(String(_panel.selection.get("slot", "")), "生产", "去任命选中生产槽")


## 回到某页的干净态（清选中与页面自有状态后切页）
func _go(tab_id: String) -> Callable:

	return func() -> void:
		_panel.selection = NO_SELECTION.duplicate()
		_panel.ui_state = NO_UI_STATE.duplicate()
		_panel.set_tab(tab_id)


## 伐木队「木材信息」槽：空 → 先任命 → 筹建林务所（无资费），读条挂在次行、撤下钮转「作废筹建」
func _task_on_lumber() -> void:
	var lumber := _first_of("lumber_team")
	_api.put_best(lumber, "木材信息")
	_api.start_org_task(lumber, "木材信息", "forestry_office")
	_runner.assert_false(Model.task_on(_api, lumber, "木材信息").is_empty(), "夹具：木材信息槽应挂上一张筹建单")
	_panel.select_org(lumber, "木材信息")


func _run_scenario(scenario: Dictionary) -> void:
	if String(scenario["fixture"]) == "demo":
		_open_demo()
	else:
		_open_fresh()
	var steps: Array = scenario["steps"]
	var body_named_total := 0
	for step_v in steps:
		var step: Dictionary = step_v
		_scope = null
		(step["do"] as Callable).call()
		var label := String(step["label"])
		var v: Dictionary = await _violations(label)
		if step_v == steps[0]:
			_check_skin(label)
		for rule in RULES:
			var bad: Array = v[String(rule[0])]
			_runner.assert_true(bad.is_empty(), "%s：%s 违例 %d 处：%s" % [
					label, String(rule[1]), bad.size(), "；".join(PackedStringArray(bad))])
		body_named_total += int(v["body_named"])
		# 夹具守卫：整页检查时都要量到自绘文字（面板任何一页都有芯片 / 行内文字），否则 ①③⑤ 是空转；
		# 只查锁页蒙版的那一步除外（蒙版里只有引擎控件）
		if _scope == null:
			_runner.assert_true(int(v["drawn"]) >= 3, "%s：自绘文字应 ≥ 3 段，实得 %d" % [label, int(v["drawn"])])
	# 夹具守卫：整个场景量到过正文类 Label（Title / Name / Value），否则 ② 是空转
	_runner.assert_true(body_named_total >= 2, "%s：正文类 Label（Title/Name/Value）合计应 ≥ 2，实得 %d" % [
			String(scenario["name"]), body_named_total])


## 夹具守卫：面板标签用的是手写体（皮肤与游戏内同源）——量字宽 / 行高的尺子要和玩家看到的是同一把；
## 皮肤没挂上时标签会退回引擎兜底字体（更宽更高），量出来的结论不作数。
func _check_skin(step_label: String) -> void:
	var hand: Font = SketchFonts.hand()
	_runner.assert_true(hand != null, "%s：StickHand 字体应可加载" % step_label)
	if hand == null:
		return
	var sample: Label = null
	var all: Array = []
	_collect(_panel, all)
	# 取一枚没显式设字体的正文 / 辅助标签（卡片题 / 组织名这类伪粗字是逐枚显式设的，不随面板皮肤走）
	for n in all:
		var l := n as Label
		if n is Label and l.is_visible_in_tree() and not String(l.text).is_empty() 				and not l.has_theme_font_override("font"):
			sample = l
			break
	_runner.assert_true(sample != null, "%s：面板里应找得到一枚带字的正文标签" % step_label)
	if sample != null:
		# 卡片题 / 窗口标题走伪粗（手写体的 FontVariation，同样算手写体）
		var font: Font = sample.get_theme_font("font")
		_runner.assert_true(font == hand or font == SketchFonts.bold(), "%s：标签字体应是手写体（实得 %s）——皮肤没挂上" % [
				step_label, font.resource_path if not font.resource_path.is_empty() else font.get_class()])


# ───────────────────────── 夹具 ─────────────────────────

## 造一个开着的聚落面板（与出图台同一条装配路：UIKit.full_rect → setup → open）。
## fresh = 开局聚落（固定种子：只有根组织一张卡，生产 / 建造 / 运输 / 情报四页上锁）；
## 否则 = 完全体样板经济（EconomyAPI.load_demo）。
func _open_panel(fresh: bool) -> void:
	_api = _runner.track_node(ApiScript.new())
	add_child(_api)
	if fresh:
		_api.setup(20261124)
	else:
		_api.load_demo()
	var fake: Node = _runner.track_node(Node.new())
	add_child(fake)
	fake.set_meta("api", _api)
	_panel = _runner.track_node(UIKit.full_rect(PanelScript, "SettlementPanel"))
	add_child(_panel)
	# 皮肤与游戏内同源（UIRoot 给全树挂 StickTheme）：标签的字宽 / 行高按手写体量，不用引擎兜底字体
	_panel.theme = StickTheme.create()
	_panel.setup(fake)
	_panel.open()


func _open_demo() -> void:
	_open_panel(false)


func _open_fresh() -> void:
	_open_panel(true)


func _first_of(template: String) -> String:
	for oid in _api.get_order():
		if String(_api.get_org(String(oid)).get("template", "")) == template:
			return String(oid)
	return ""


## 等布局落定：全部后代控件的矩形签名连续两次轮询不变，且至少过了 4 帧（容器至少排一遍）。
func _settle(timeout_sec: float = 4.0) -> bool:
	_settle_frames = 0
	_settle_sig_prev = ""
	return await TestHelpers.await_condition(_settled, timeout_sec, "面板布局落定")


func _settled() -> bool:
	_settle_frames += 1
	var sig := _layout_signature()
	var stable := _settle_frames >= 4 and sig == _settle_sig_prev
	_settle_sig_prev = sig
	return stable


func _layout_signature() -> String:
	if _panel == null:
		return "none"
	var out := PackedStringArray()
	for c in _panel.find_children("*", "Control", true, false):
		if (c as Control).is_visible_in_tree():
			out.append("%s@%s" % [String((c as Node).name), str((c as Control).get_global_rect())])
	return "|".join(out)


# ───────────────────────── 遍历与几何 ─────────────────────────

func _collect(root: Node, out: Array) -> void:
	for child in root.get_children():
		out.append(child)
		_collect(child, out)


## n 是否在 root 的子树内（含 root 自己）
func _under(n: Node, root: Node) -> bool:
	var p := n
	while p != null:
		if p == root:
			return true
		p = p.get_parent()
	return false


## 相对面板内容区（Body）的节点路径（失败信息用）；不在内容区下的照实写全。
func _path(n: Node) -> String:
	var p := String(n.get_path())
	var base := String(_panel._body.get_path()) + "/"
	return p.substr(base.length()) if p.begins_with(base) else p


## 控件的内容区（自身矩形去掉 stylebox 内衬）
func _inner_rect(c: Control, sb: StyleBox) -> Rect2:
	var r := Rect2(Vector2.ZERO, c.size)
	if sb != null:
		r = Rect2(Vector2(sb.get_margin(SIDE_LEFT), sb.get_margin(SIDE_TOP)),
				c.size - Vector2(sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT),
						sb.get_margin(SIDE_TOP) + sb.get_margin(SIDE_BOTTOM)))
	return Rect2(r.position, Vector2(maxf(r.size.x, 0.0), maxf(r.size.y, 0.0)))


## 在滚动区里滚出去了（按可滚方向豁免）：最近的 ScrollContainer 祖先在可滚方向上没把它框住。
func _scrolled_out(c: Control, r: Rect2) -> bool:
	var p := c.get_parent()
	while p != null and p != _panel:
		if p is ScrollContainer:
			var sr := (p as ScrollContainer).get_global_rect()
			if (p as ScrollContainer).vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED \
					and (r.position.y < sr.position.y - EPS or r.end.y > sr.end.y + EPS):
				return true
			if (p as ScrollContainer).horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED \
					and (r.position.x < sr.position.x - EPS or r.end.x > sr.end.x + EPS):
				return true
			return false
		p = p.get_parent()
	return false


## 最近的 SketchPanel 祖先（卡片；窗口骨架自己也是一张 SketchPanel，所以总有）
func _card_of(c: Node) -> Control:
	var p := c.get_parent()
	while p != null:
		if p is SketchPane:
			return p
		p = p.get_parent()
	return _panel


## Label 的文字行盒（全局坐标）：单行不换行＝按对齐落在内衬里的一行；换行段＝整块内衬。
func _label_text_rect(l: Label) -> Rect2:
	var inner := _inner_rect(l, l.get_theme_stylebox("normal"))
	if l.text.is_empty():
		return Rect2()
	var font: Font = l.get_theme_font("font")
	var fs: int = l.get_theme_font_size("font_size")
	var r := inner
	if l.autowrap_mode == TextServer.AUTOWRAP_OFF and not l.text.contains("\n"):
		var need := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		r.size = need
		match l.horizontal_alignment:
			HORIZONTAL_ALIGNMENT_CENTER:
				r.position.x = inner.get_center().x - need.x * 0.5
			HORIZONTAL_ALIGNMENT_RIGHT:
				r.position.x = inner.end.x - need.x
			_:
				r.position.x = inner.position.x
		match l.vertical_alignment:
			VERTICAL_ALIGNMENT_CENTER:
				r.position.y = inner.get_center().y - need.y * 0.5
			VERTICAL_ALIGNMENT_BOTTOM:
				r.position.y = inner.end.y - need.y
			_:
				r.position.y = inner.position.y
	if l.clip_text:
		r = r.intersection(Rect2(Vector2.ZERO, l.size))
	return Rect2(l.get_global_position() + r.position, r.size)


## Label 的文字排出来放不放得进自身矩形；放不进返回一句原因，放得进返回空串。
func _label_overflow(l: Label) -> String:
	if l.text.is_empty():
		return ""
	var inner := _inner_rect(l, l.get_theme_stylebox("normal"))
	var font: Font = l.get_theme_font("font")
	var fs: int = l.get_theme_font_size("font_size")
	if l.autowrap_mode == TextServer.AUTOWRAP_OFF and not l.text.contains("\n"):
		var need := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		if need.x > inner.size.x + EPS or need.y > inner.size.y + EPS:
			return "「%s」要 %.0f×%.0f，占 %.0f×%.0f%s" % [l.text, need.x, need.y, inner.size.x, inner.size.y,
					"（clip_text，会被裁 / 省略）" if l.clip_text else ""]
		return ""
	# 换行段：拿 Label 自己按当前宽度排出来的最小高度比（换行断点与显示同源）
	var min_h := l.get_combined_minimum_size().y - (l.size.y - inner.size.y)
	if min_h > inner.size.y + EPS:
		return "「%s」换行后要高 %.0f，占 %.0f" % [l.text.left(16), min_h, inner.size.y]
	return ""


## 按钮文案的行盒（全局坐标）：居中文字按钮取内衬正中；下拉（OptionButton）左对齐
## （它的 stylebox 右内衬已含箭头位，内衬宽就是文字可用的宽）。
func _button_text_rect(b: Button) -> Rect2:
	var inner := _inner_rect(b, b.get_theme_stylebox("normal"))
	if b.text.is_empty():
		return Rect2()
	var font: Font = b.get_theme_font("font")
	var fs: int = b.get_theme_font_size("font_size")
	var need := font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	if b is OptionButton:
		return Rect2(b.get_global_position() + inner.position, Vector2(minf(need.x, inner.size.x), need.y))
	return Rect2(b.get_global_position() + inner.get_center() - need * 0.5, need)


## 按钮文案放不放得进内衬；放不进返回一句原因。
func _button_overflow(b: Button) -> String:
	if b.text.is_empty():
		return ""
	var inner := _inner_rect(b, b.get_theme_stylebox("normal"))
	var font: Font = b.get_theme_font("font")
	var need := font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size"))
	if need.x > inner.size.x + EPS or need.y > inner.size.y + EPS:
		return "「%s」要宽 %.0f，内衬宽 %.0f" % [b.text, need.x, inner.size.x]
	return ""


func _audit_stable() -> bool:
	var n := Draw.audit.size()
	_audit_stable_frames = _audit_stable_frames + 1 if n == _audit_count_prev else 0
	_audit_count_prev = n
	return n > 0 and _audit_stable_frames >= 2


# ───────────────────────── 逐步检查 ─────────────────────────

## 当前态的全部违例：{规则键: [违例句…]}，另带 body_named（正文类 Label 数）与 drawn（自绘文字段数）。
## _scope 非空时只查它的子树（锁页蒙版），否则查整个面板。
func _violations(step_label: String) -> Dictionary:
	var out := {"body_named": 0, "drawn": 0}
	for rule in RULES:
		out[String(rule[0])] = []
	var settled: bool = await _settle()
	var page: Control = _panel.find_child("Page", true, false) as Control
	var root: Node = _scope if _scope != null else _panel
	_runner.assert_true(settled and root != null and page != null and page.get_child_count() > 0,
			"%s：页面应建出内容且布局落定（Page 子节点 %d）" % [step_label,
			page.get_child_count() if page != null else -1])
	if root == null or page == null or page.get_child_count() == 0:
		return out

	# ── 自绘文字审计：清空 → 全部重画 → 等登记条数落定 → 收回 ──
	Draw.audit_on = false
	Draw.audit.clear()
	_audit_count_prev = -1
	_audit_stable_frames = 0
	var all: Array = []
	_collect(root, all)
	Draw.audit_on = true
	for n in all:
		if n is CanvasItem and (n as CanvasItem).is_visible_in_tree():
			(n as CanvasItem).queue_redraw()
	await TestHelpers.await_condition(_audit_stable, 4.0, "自绘文字审计落定")
	Draw.audit_on = false
	var seen := {}
	var drawn: Array = []   # [{item, rect(全局), size, text}]
	for e_v in Draw.audit:
		var e: Dictionary = e_v
		var item: CanvasItem = e["item"]
		if not is_instance_valid(item) or not item.is_visible_in_tree() or not _under(item, root):
			continue
		var key := "%d|%s|%s" % [item.get_instance_id(), String(e["text"]), str(e["rect"])]
		if seen.has(key):
			continue
		seen[key] = true
		var xf: Transform2D = item.get_global_transform()
		var r: Rect2 = e["rect"]
		drawn.append({"item": item, "rect": Rect2(xf * r.position, r.size), "size": int(e["size"]),
				"text": String(e["text"])})
	Draw.audit.clear()
	out["drawn"] = drawn.size()

	# ── 文字段（Label / 按钮 / 自绘）汇总，供 ⑤ 两两比 ──
	var texts: Array = []   # [{rect, who}]
	var body_named := 0
	# 窗口标题（StickWindow._title_label）≥ FONT_TITLE
	var title: Label = _panel._title_label
	if _scope == null and title != null and title.get_theme_font_size("font_size") < Tokens.FONT_TITLE:
		(out["body_font"] as Array).append("%s（窗口标题，font_size=%d < %d）" % [_path(title),
				title.get_theme_font_size("font_size"), Tokens.FONT_TITLE])
	for n in all:
		if not (n is Control) or not (n as Control).is_visible_in_tree():
			continue
		var c := n as Control
		var r := c.get_global_rect()
		if r.size.x < 0.5 or r.size.y < 0.5:
			continue
		var gone := _scrolled_out(c, r)
		var p := String(n.name)
		var path := _path(n)
		# ⑥ 控件不出界
		if not gone:
			var card := _card_of(n)
			if not card.get_global_rect().grow(EPS).encloses(r):
				(out["bounds"] as Array).append("%s 超出所在卡片 %s（控件 %s，卡片 %s）" % [path, String(card.name),
						str(r), str(card.get_global_rect())])
			var par: Node = n.get_parent()
			if par is Container and par != _panel:
				var pr := (par as Control).get_global_rect()
				# 组织页分列：选中槽展开操作条不得把列撑过列宽上限（否则相邻列被挤走、横向滚动跳）
				if String(par.name) == "Cols" and r.size.x > OrgView.COL_MAX + EPS:
					(out["bounds"] as Array).append("%s 列宽 %.0f 超过上限 COL_MAX %.0f" % [path, r.size.x,
							OrgView.COL_MAX])
				if par is ScrollContainer:
					# 滚动容器：只在禁滚方向上要求框住（可滚方向的溢出就是「滚出去」）
					if (par as ScrollContainer).horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED \
							and (r.position.x < pr.position.x - EPS or r.end.x > pr.end.x + EPS):
						(out["bounds"] as Array).append("%s 横向溢出 %s（该方向不滚动）" % [path, String(par.name)])
					if (par as ScrollContainer).vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED \
							and (r.position.y < pr.position.y - EPS or r.end.y > pr.end.y + EPS):
						(out["bounds"] as Array).append("%s 纵向溢出 %s（该方向不滚动）" % [path, String(par.name)])
				elif not pr.grow(EPS).encloses(r):
					(out["bounds"] as Array).append("%s 超出父容器 %s（控件 %s，容器 %s）" % [path, String(par.name),
							str(r), str(pr)])
		# ⑦ 行高
		for row_name in ROW_NAMES:
			if p.begins_with(String(row_name)):
				if r.size.y < Tokens.ROW_H - EPS:
					(out["row_h"] as Array).append("%s 高 %.0f < %d" % [path, r.size.y, Tokens.ROW_H])
				break
		if gone:
			continue
		# ①②④ Label
		if n is Label:
			var l := n as Label
			var fs: int = l.get_theme_font_size("font_size")
			if fs < Tokens.FONT_HINT:
				(out["font_floor"] as Array).append("%s（font_size=%d < %d）" % [path, fs, Tokens.FONT_HINT])
			var named := false
			for ending in BODY_NAME_ENDS:
				if p.ends_with(ending):
					named = true
			if named:
				body_named += 1
				if fs < Tokens.FONT_BODY:
					(out["body_font"] as Array).append("%s（正文类末段 %s，font_size=%d < %d）" % [
							path, p, fs, Tokens.FONT_BODY])
				if p.ends_with("Title") and l.get_theme_font("font") != SketchFonts.bold():
					(out["body_font"] as Array).append("%s（卡片题没走伪粗）" % path)
			if not l.text.is_empty():
				var why := _label_overflow(l)
				if not why.is_empty():
					(out["text_fit"] as Array).append("%s %s" % [path, why])
				texts.append({"rect": _label_text_rect(l), "who": path})
		# ③ 按钮
		elif n is Button:
			var b := n as Button
			var fs2: int = b.get_theme_font_size("font_size")
			var floor := Tokens.FONT_BODY
			if n is SketchBtn and (n as SketchBtn).kind == SketchBtn.Kind.DANGER:
				floor = Tokens.FONT_HUD
			if fs2 < floor:
				(out["button"] as Array).append("%s（字号 %d < %d）" % [path, fs2, floor])
			if r.size.y < TypeFace.BTN_H - EPS:
				(out["button"] as Array).append("%s（高 %.0f < BTN_H %.0f）" % [path, r.size.y, TypeFace.BTN_H])
			if not b.text.is_empty():
				if b.text.ends_with("…") or b.text.ends_with(Draw.ELLIPSIS):
					(out["button"] as Array).append("%s（文案被省略号截断「%s」）" % [path, b.text])
				var why2 := _button_overflow(b)
				if not why2.is_empty():
					(out["button"] as Array).append("%s %s" % [path, why2])
				texts.append({"rect": _button_text_rect(b), "who": path})
	out["body_named"] = body_named
	# 自绘文字：① 字号 / 省略号 / 出控件界
	for d_v in drawn:
		var d: Dictionary = d_v
		var item: CanvasItem = d["item"]
		if _scrolled_out(item, (item as Control).get_global_rect()):
			continue
		var who := "自绘 %s「%s」" % [_path(item), String(d["text"])]
		if int(d["size"]) < Tokens.FONT_HINT:
			(out["font_floor"] as Array).append("%s（字号 %d < %d）" % [who, int(d["size"]), Tokens.FONT_HINT])
		if String(d["text"]).ends_with(Draw.ELLIPSIS):
			(out["button"] as Array).append("%s 被省略号截断" % who)
		if item is Control and not (item as Control).get_global_rect().grow(1.5).encloses(d["rect"]):
			(out["text_fit"] as Array).append("%s 画出控件外 %s（控件 %s）" % [who, str(d["rect"]),
					str((item as Control).get_global_rect())])
		texts.append({"rect": d["rect"], "who": who})
	# ⑤ 两两不相叠
	for i in texts.size():
		var a: Dictionary = texts[i]
		if (a["rect"] as Rect2).size == Vector2.ZERO:
			continue
		for j in range(i + 1, texts.size()):
			var b: Dictionary = texts[j]
			if (b["rect"] as Rect2).size == Vector2.ZERO:
				continue
			var hit: Rect2 = (a["rect"] as Rect2).intersection(b["rect"])
			if hit.size.x > 1.0 and hit.size.y > 1.0:
				(out["overlap"] as Array).append("%s × %s（相交 %s）" % [String(a["who"]), String(b["who"]), str(hit)])
	return out


# ───────────────────────── ⑧ 阶梯 ─────────────────────────

func _test_ladder() -> void:
	var want: Array = [Tokens.FONT_TITLE, Tokens.FONT_HUD, Tokens.FONT_BODY, Tokens.FONT_HINT]
	_runner.assert_equal(TypeFace.SIZES, want, "settlement_type.SIZES = 面板标题/卡片标题/正文/辅助四档 Token")
	_runner.assert_equal([Draw.FS_TITLE, Draw.FS_CARD, Draw.FS_BODY, Draw.FS_AUX], want,
			"settlement_draw.FS_* 与 SIZES 同值（自绘与引擎控件同一阶梯）")
	_runner.assert_equal(TypeFace.BTN_FS, Tokens.FONT_BODY, "按钮字号 = FONT_BODY")
	_runner.assert_equal(TypeFace.DANGER_FS, Tokens.FONT_HUD, "危险按钮字号 = FONT_HUD")
	# 按钮高 = 字的行高 + 上下 PAD_Y：面板内按钮同高，取最大的按钮字号（危险钮）定高
	var hand: Font = SketchFonts.hand()
	_runner.assert_true(hand != null, "StickHand 字体应可加载")
	if hand != null:
		var pad := float(Tokens.PAD_Y) * 2.0
		var want_h: float = ceilf(hand.get_height(TypeFace.DANGER_FS)) + pad
		_runner.assert_equal(TypeFace.BTN_H, want_h, "BTN_H = 危险钮字行高 + 上下 PAD_Y")
		_runner.assert_true(TypeFace.BTN_H >= hand.get_height(TypeFace.BTN_FS) + pad - EPS,
				"普通按钮也满足 行高 + 上下 PAD_Y")
	_runner.assert_true(Tokens.FONT_TINY < Tokens.FONT_HINT, "前提：TINY 档确实比 HINT 小一档")
	# 目录内源码不再出现 FONT_TINY（面板最小字号 = FONT_HINT）
	var files: Array[String] = []
	var dir := DirAccess.open(UI_DIR)
	_runner.assert_true(dir != null, "面板目录应可读：%s" % UI_DIR)
	if dir != null:
		for f in dir.get_files():
			if f.ends_with(".gd"):
				files.append(String(f))
	_runner.assert_true(files.size() >= 20, "面板目录应有一批 .gd（实得 %d）" % files.size())
	var offenders: Array[String] = []
	for f in files:
		var src := FileAccess.get_file_as_string(UI_DIR + f)
		if src.contains("FONT_TINY"):
			offenders.append(f)
	_runner.assert_true(offenders.is_empty(), "modules/economy/ui/ 里不得再写 FONT_TINY：%s" % ", ".join(offenders))

# ───────────────────────── ⑨⑩ 建造页版式 ─────────────────────────

## 开一个样板经济的面板并切到建造页的干净总览态（无选中、无扩建位在选）；返回布局是否落定。
func _open_city() -> bool:
	_open_demo()
	_panel.selection = NO_SELECTION.duplicate()
	_panel.ui_state = NO_UI_STATE.duplicate()
	_panel.set_tab("build")
	return await _settle()


## ⑨ 街景条：逐块量 `CityStrip._geo.hits`（街景条每次重画登记的命中区 {rect, entry, texts}）。
## texts = 该块名行实际画出的 [文字, 字号] 列表——按手写体量宽，整行放不进块面内宽＝读不出或压到邻块。
func _test_city_blocks() -> void:
	var settled: bool = await _open_city()
	var strip := _panel.find_child("CityStrip", true, false) as Control
	_runner.assert_true(settled and strip != null, "建造页应建出街景条（CityStrip）且布局落定")
	if strip == null:
		return
	var hits: Array = strip._geo.get("hits", [])
	_runner.assert_true(hits.size() >= 2, "街景条上应量得到楼块（实得 %d 块）" % hits.size())
	var narrow := PackedStringArray()
	var unnamed := PackedStringArray()
	var spilling := PackedStringArray()
	for h_v in hits:
		var h: Dictionary = h_v
		var entry: Dictionary = h.get("entry", {})
		var r: Rect2 = h.get("rect", Rect2())
		var who := "%s·%s 第 %d 座" % [String(entry.get("kind", "")), String(entry.get("type", "")),
				int(entry.get("idx", -1)) + 1]
		if r.size.x < CITY_BLOCK_MIN_W - EPS:
			narrow.append("%s 宽 %.0f" % [who, r.size.x])
		var texts: Array = h.get("texts", [])
		if String(entry.get("kind", "")) != "pending" and texts.is_empty():
			unnamed.append(who)
		var need := 0.0
		for t_v in texts:
			var t: Array = t_v
			need += Draw.text_w(String(t[0]), int(t[1])) + 4.0
		if not texts.is_empty() and need - 4.0 > r.size.x - CITY_BLOCK_PAD_X + EPS:
			spilling.append("%s 名行要 %.0f，块面内宽 %.0f" % [who, need - 4.0, r.size.x - CITY_BLOCK_PAD_X])
	_runner.assert_true(narrow.is_empty(), "街景条每栋楼块宽应 ≥ %.0f：违例 %d 块——%s" % [CITY_BLOCK_MIN_W,
			narrow.size(), "；".join(narrow)])
	_runner.assert_true(unnamed.is_empty(), "街景条每栋已落成的楼都应画出楼名：缺名 %d 块——%s" % [unnamed.size(),
			"；".join(unnamed)])
	_runner.assert_true(spilling.is_empty(), "街景条楼块的名行应放得进块面：溢出 %d 块——%s" % [spilling.size(),
			"；".join(spilling)])


## ⑪ 停摆楼的详情：题下状态行（StateLine）可见、写整句停摆原因、红字。
## 原因取 api.get_stall_info（所驻组织报的那句）——面板不另编一套。
func _test_stall_line() -> void:
	var settled: bool = await _open_city()
	var stalled: Array = CityOverview.stalled_buildings(_api)
	_runner.assert_true(settled and not stalled.is_empty(), "夹具：样板里应有停摆的楼（实得 %d 栋）" % stalled.size())
	if stalled.is_empty():
		return
	var b: Dictionary = stalled[0]
	_panel.selection = {"org": "", "slot": "", "building_type": String(b["type"]), "building_idx": int(b["idx"])}
	_panel.request_refresh()
	await _settle()
	var line := _panel.find_child("StateLine", true, false) as Label
	_runner.assert_true(line != null and line.is_visible_in_tree(), "停摆楼（%s）的详情应有可见的题下状态行（StateLine）" % [
			String(b["name"])])
	if line == null:
		return
	_runner.assert_true(line.text.contains(String(b["why"])), "停摆楼的状态行应写整句停摆原因「%s」，实得「%s」" % [
			String(b["why"]), line.text])
	_runner.assert_true(line.modulate.is_equal_approx(StickTokens.DANGER), "停摆原因应红字（实得 %s）" % str(line.modulate))


## ⑫ 下一步清单（右栏）：逐行对行模型——办得动＝按钮在、不压暗、状态写「已满足」；
## 办不动＝按钮收起、只压暗名称与按钮位（CityRow.DIM_A）、原因文字保持全亮（读着不费劲）。
## 新楼候选每种一行，仓库也在。
func _test_next_rows() -> void:
	var settled: bool = await _open_city()
	var area := _panel.find_child("ModeArea", true, false) as Control
	_runner.assert_true(settled and area != null, "建造页总览态应有下半区（ModeArea）且布局落定")
	if area == null:
		return
	var list: Array = NextRows.rows(_api)
	var missing := PackedStringArray()
	for def_v in _api.get_build_candidates():
		if _panel.find_child("Next_shell_%s" % String((def_v as Dictionary).get("id", "")), true, false) == null:
			missing.append(String((def_v as Dictionary).get("id", "")))
	_runner.assert_true(missing.is_empty(), "下一步清单应给每种候选新楼一行：缺 %s" % "、".join(missing))
	_runner.assert_true(_panel.find_child("Next_shell_warehouse", true, false) != null,
			"下一步清单应有仓库一行（卫星区端只收它）")
	var bad := PackedStringArray()
	var reason_bad := PackedStringArray()
	var lack_rows := 0
	for data_v in list:
		var data: Dictionary = data_v
		var key := String(data["key"])
		var row := _panel.find_child("Next_%s" % key, true, false) as Control
		if row == null:
			bad.append("%s 缺行" % key)
			continue
		var name_l := row.get_node_or_null("Name") as Label
		var go := row.get_node_or_null("Go") as Button
		var status := row.get_node_or_null("Status") as Label
		if name_l == null or go == null or status == null:
			bad.append("%s 缺名称 / 按钮 / 状态格" % key)
			continue
		var can := bool(data["can"])
		if go.visible != can:
			bad.append("%s %s" % [key, "办得动却没给「建」" if can else "办不动却给了「建」"])
		# 行本身不整体压暗：原因文字要全亮（0.5 的一行小暗红字读着吃力）
		if absf(row.modulate.a - 1.0) > 0.01:
			bad.append("%s 整行不透明度 %.2f（应 1.00——只暗名称与按钮位）" % [key, row.modulate.a])
		var name_a := name_l.modulate.a * row.modulate.a
		if absf(name_a - (1.0 if can else CityRow.DIM_A)) > 0.01:
			bad.append("%s 名称不透明度 %.2f（应 %s）" % [key, name_a, "1.00" if can else str(CityRow.DIM_A)])
		if not can:
			# 原因格的色档是语义（缺料红 / 未解锁淡），行置灰不能再乘一层；
			# 缺料的红字档要求最终不透明度 = 1——一行小暗红字读着吃力。
			var tone: Color = data["tone"]
			var reason_a := status.modulate.a * row.modulate.a
			var is_lack := String(data["why"]).begins_with("资源不足：")
			if is_lack:
				lack_rows += 1
			if not is_equal_approx(reason_a, tone.a):
				reason_bad.append("%s 原因被行置灰再压暗（%.2f，色档 %.2f）" % [key, reason_a, tone.a])
			elif is_lack and absf(reason_a - 1.0) > 0.01:
				reason_bad.append("%s 缺料原因不透明度 %.2f（应 1.00）" % [key, reason_a])
		if status.text.is_empty():
			bad.append("%s 状态格空着" % key)
		elif can and not status.text.begins_with("已满足"):
			bad.append("%s 办得动却写「%s」" % [key, status.text])
	_runner.assert_true(bad.is_empty(), "下一步清单逐行违例 %d 处：%s" % [bad.size(), "；".join(bad)])
	_runner.assert_true(lack_rows > 0, "夹具：下一步清单里应有缺料行（量「原因文字不透明度 = 1」的对象）")
	_runner.assert_true(reason_bad.is_empty(), "置灰行的原因文字不透明度 = 1（缺料红字全亮，淡字档不再乘行置灰）：%s"
			% "；".join(reason_bad))


## 页面区里「有内容」的控件：带字的标签 / 按钮 / 自绘控件（非容器、带脚本、非分隔线）。
## 容器与卡片（PanelContainer）只算骨架不算内容——一张导览卡撑在下半页、里面没有字，不算填满。
func _is_ink(n: Node) -> bool:
	if not (n is Control) or not (n as Control).is_visible_in_tree():
		return false
	if n is Label:
		return not (n as Label).text.is_empty()
	if n is Button:
		return true
	if n is Container or n is SketchSep:
		return false
	return n.get_script() != null


## ⑩ 建造页总览态（未选建筑、未点扩建位）：页面区里最低的一段内容到页面区底边的距离。
func _test_city_blank() -> void:
	var settled: bool = await _open_city()
	var page := _panel.find_child("Page", true, false) as Control
	_runner.assert_true(settled and page != null, "建造页应建出页面区（Page）且布局落定")
	if page == null:
		return
	var pr := page.get_global_rect()
	var all: Array = []
	_collect(page, all)
	var bottom := -INF
	var lowest := ""
	for n in all:
		if not _is_ink(n):
			continue
		var r := (n as Control).get_global_rect()
		if r.size.x < 0.5 or r.size.y < 0.5:
			continue
		if r.end.y > bottom:
			bottom = r.end.y
			lowest = _path(n)
	var blank := pr.end.y - bottom
	_runner.assert_true(not lowest.is_empty(), "建造页总览态页面区里应量得到内容")
	_runner.assert_true(blank <= pr.size.y * CITY_BLANK_MAX + EPS, "建造页总览态页面区底部留白 %.0fpx，超过页面高 %.0f 的 8%%（%.0fpx）——最低的内容是 %s（底边 %.0f，页面区底边 %.0f）" % [
			blank, pr.size.y, pr.size.y * CITY_BLANK_MAX, lowest, bottom, pr.end.y])


## 空态注脚的桩面板：attach 只把它闭进点击回调（本用例不点），sync 只读 api
class PanelStub:
	var api = null

	func set_tab(_tab_id: String) -> void:
		pass
