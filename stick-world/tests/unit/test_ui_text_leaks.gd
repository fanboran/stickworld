extends Node
## 单元测试：正式界面文字除漏（UT-0）。
##
## 钉住五处「不该出现在正式界面上的字」——内部标识 / 开发占位句 / 实现说明：
##   1) 聚落面板题头「样板」按钮只在显式环境变量门控下出现（STICK_SETTLEMENT_DEMO）；
##   2) 班组卡组建态只留状态词「征募中」+ 空进度条，不出「待兵营接线」；
##   3) NPC 对话面板页脚不出实现说明「对话只读」；
##   4) 指挥链兵牌与悬停不出单位内部 id（▲#<id>），只用人形符号表达；
##   5) 战斗面板小队段显示班组名（空名回落「小队」），不出内部 squad_id；
##   6) 组织管理面板的树行 / 详情 / 补位候选 / 插入统辖下拉不出单位内部 id（▲#<id>）；
##   7) 三处「打开聚落管理 / 下一步」导航教程句已删（UT-2a）：题头不再出「下一步：…」，
##      economy 初始化不再发「打开聚落管理」toast，主街新手提示不再教按 B 开面板。
##
## 构造夹具说明：各 UI 均按生产装配路径造真实节点，系统查询用 duck 桩替代
## （与 test_command_chain.gd 的 BoardOrgApi 同惯例）；聚落面板只走题头
## Header.build（整面板需要完整经济 API，题头即本用例的作用范围）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const SettlementState := preload("res://modules/economy/scripts/settlement_state.gd")
const HeaderScript := preload("res://modules/economy/ui/settlement_header.gd")
const SquadCardScene: PackedScene = preload("res://modules/formation/ui/squad_card.tscn")
const NpcDialogueScript := preload("res://modules/world/ui/npc_dialogue_panel.gd")
const BoardScript := preload("res://modules/organization/ui/command_chain_board.gd")
const OrgPanelScript := preload("res://modules/organization/ui/org_panel.gd")
const BattlePanelScript := preload("res://modules/combat/ui/battle_panel.gd")
const EconomyApiScript := preload("res://modules/economy/api.gd")
const DialogueCatalog := preload("res://modules/world/scripts/dialogue/dialogue_catalog.gd")

const DEMO_ENV := "STICK_SETTLEMENT_DEMO"
const BEGINNER_TIPS_PATH := "res://config/dialogues/beginner_tips.json"

signal test_done(code: int)

var _runner: TestRunner


# ─────────────────────────── duck 桩 ────────────────────────────

## 经济 API 桩：只覆盖题头渲染所需查询；state 用真 SettlementState（建筑/组织真查询）。
class FakeEconomyApi extends Node:
	var state: Variant = null

	func get_org(_id: String) -> Dictionary:
		return {"name": "聚落"}

	func get_people() -> Array:
		return []

	func get_hours() -> float:
		return 8.0

	func get_population() -> int:
		return 0

	func get_housing_cap() -> int:
		return int(state.housing_cap())

	func get_stocks() -> Dictionary:
		return {}

	func get_rates() -> Dictionary:
		return {}

	func set_mobilized(_v: bool) -> void:
		pass

	func recruit_soldier() -> void:
		pass

	func demobilize_soldiers() -> void:
		pass

	func load_demo() -> void:
		pass

	func found_settlement() -> void:
		pass


## 聚落面板桩：题头只读 api / header_ops_seen / bind 三件。
class FakeSettlementPanel extends Control:
	var api: Node = null
	var header_ops_seen: Dictionary = {}
	var _bindings: Array = []

	func bind(updater: Callable) -> void:
		_bindings.append(updater)
		updater.call()


## 编队桩（班组卡 / 战斗面板共用）。
class FakeFormation extends Node:
	var squads: Array = []
	var names: Dictionary = {}
	var sizes: Dictionary = {}
	var units: Dictionary = {}

	func get_all_squads() -> Array:
		return squads

	func get_squad_units(squad_id: String) -> Array:
		return units.get(squad_id, [])

	func get_squad_leader(_squad_id: String) -> Node:
		return null

	func get_squad_name(squad_id: String) -> String:
		return String(names.get(squad_id, ""))

	func get_squad_size(squad_id: String) -> int:
		return int(sizes.get(squad_id, 0))


## 组织 API 桩（班组卡组织态 / 指挥链 / 组织面板共用）。
class FakeOrgApi extends Node:
	var roots: Array = []
	var orgs: Dictionary = {}
	var candidates: Dictionary = {}

	func list_root_orgs() -> Array:
		return roots

	func list_preset_names() -> Array:
		return []

	func get_organization(org_id: String) -> Dictionary:
		if not orgs.has(org_id):
			return {"ok": false}
		return {"ok": true, "data": orgs[org_id]}

	func get_succession_candidates(org_id: String) -> Array:
		return candidates.get(org_id, [])


## GameRoot 桩（各 UI setup 注入面）。
class FakeGameRoot extends Node:
	var org_api: Node = null
	var formation: Node = null

	func get_organization_api() -> Node:
		return org_api

	func get_formation_system() -> Node:
		return formation

	func get_selection_system() -> Node:
		return null

	func get_tactical_orders() -> Node:
		return null


## 事件总线 duck 桩：EconomyAPI 只经 /root/EventBus 的信号面交互；本桩形态与
## 真总线同签名（ui_notification / game_saving / game_loaded），供需要独立总线
## 的用例使用——收件箱在 notifications。
class FakeBus extends Node:
	signal ui_notification(title: String, body: String, level: String)
	signal game_saving(slot_index: int)
	signal game_loaded(slot_index: int)

	var notifications: Array = []

	func _init() -> void:
		ui_notification.connect(func(title: String, body: String, _level: String) -> void:
			notifications.append({"title": title, "body": body}))


func _ready() -> void:
	# 等一帧让场景树装配落定：economy 用例要把 duck 总线临时挂到 /root
	# （root 在场景初始化期间拒收子节点，见 Node.add_child 的 busy 报错）
	await get_tree().process_frame
	_runner = TestRunner.new()
	_runner.add_test("聚落题头: 样板钮默认不出，环境变量门控才出", _test_settlement_demo_gate)
	_runner.add_test("班组卡: 组建态只留「征募中」", _test_squad_card_forming_text)
	_runner.add_test("对话面板: 页脚不出「对话只读」", _test_dialogue_footer)
	_runner.add_test("指挥链: 兵牌与悬停不出内部 id（▲#）", _test_command_chain_no_internal_id)
	_runner.add_test("组织面板: 自主档下拉只出中文", _test_autonomy_dropdown_zh_only)
	_runner.add_test("战斗面板: 小队条目显示班组名（空名回落「小队」）", _test_battle_panel_squad_name)
	_runner.add_test("组织面板: 树行/详情/候选/下拉不出单位内部 id（▲#）", _test_org_panel_no_internal_id)
	_runner.add_test("聚落题头: 不再出「下一步」提示", _test_settlement_header_no_next_hint)
	_runner.add_test("economy API: 初始化不发「打开聚落管理」toast", _test_economy_api_no_intro_toast)
	_runner.add_test("新手提示: 主街文案不再教「按 B 打开聚落管理」", _test_beginner_tip_no_panel_key)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 用例 ────────────────────────────

func _test_settlement_demo_gate() -> void:
	# 未设环境变量：即便开发构建（OS.is_debug_build()）也不得出样板钮
	OS.set_environment(DEMO_ENV, "")
	var box_a := _build_settlement_header(true)
	_runner.assert_null(box_a.find_child("Op_demo", true, false),
			"STICK_SETTLEMENT_DEMO 未设时不得出 Op_demo（开发构建也不行）")
	# 显式设成 1 且有市政厅：样板钮出现
	OS.set_environment(DEMO_ENV, "1")
	var box_b := _build_settlement_header(true)
	_runner.assert_not_null(box_b.find_child("Op_demo", true, false),
			"STICK_SETTLEMENT_DEMO=1 且有市政厅时应出 Op_demo")
	OS.set_environment(DEMO_ENV, "")


func _test_squad_card_forming_text() -> void:
	var card = _runner.track_node(SquadCardScene.instantiate())
	add_child(card)
	var formation = _runner.track_node(FakeFormation.new())
	formation.squads = ["org_forming"]
	formation.names = {"org_forming": "新兵班"}
	var org_api = _runner.track_node(FakeOrgApi.new())
	org_api.orgs = {"org_forming": {"state": 0, "tier": 1, "name": "新兵班"}}
	card._formation = formation
	card._org_api = org_api
	card.show_squad("org_forming")
	var row: Control = card.get_node("Body/Forming")
	_runner.assert_true(row.visible, "组建态应显示招兵进度行")
	var text := _visible_text(row)
	_runner.assert_false(text.contains("待兵营接线"), "组建态不得出「待兵营接线」（实测：%s）" % text)
	_runner.assert_true(text.contains("征募中"), "组建态应留状态词「征募中」（实测：%s）" % text)


func _test_dialogue_footer() -> void:
	var dlg = _runner.track_node(NpcDialogueScript.new())
	add_child(dlg)
	dlg.setup()
	dlg.open()
	var text := _visible_text(dlg)
	_runner.assert_false(text.contains("对话只读"), "对话面板不得出实现说明「对话只读」（实测：%s）" % text)
	_runner.assert_true(text.contains("关闭"), "页脚关闭钮应保留（实测：%s）" % text)


func _test_command_chain_no_internal_id() -> void:
	var api = _runner.track_node(FakeOrgApi.new())
	api.roots = ["root"]
	api.orgs = {
		"root": {"id": "root", "name": "第三营", "tier": 2, "tag": 0,
				"commander_id": "130593851586", "personnel": ["a", "b", "c"],
				"child_orgs": []},
	}
	api.candidates = {"root": [{"id": "a"}, {"id": "b"}, {"id": "c"}]}
	var board = _runner.track_node(BoardScript.new())
	add_child(board)
	board.build_tree(api)
	var text := _visible_text(board)
	_runner.assert_false(text.contains("▲#"), "兵牌不得出内部 id（实测：%s）" % text)
	_runner.assert_true(text.contains("指挥官 ▲"), "兵牌指挥官行应只留人形符号（实测：%s）" % text)
	_runner.assert_true(text.contains("候补 ▲▲▲"), "候补行符号数应等于候补数（实测：%s）" % text)
	var tips := _tooltips(board)
	_runner.assert_false(tips.contains("▲#"), "悬停不得出内部 id（实测：%s）" % tips)
	_runner.assert_true(tips.contains("指挥官：▲"), "悬停指挥官行应只留人形符号（实测：%s）" % tips)


func _test_autonomy_dropdown_zh_only() -> void:
	var api = _runner.track_node(FakeOrgApi.new())
	api.roots = ["root"]
	api.orgs = {
		"root": {"id": "root", "name": "第三营", "tier": 2, "tag": 0, "state": 1,
				"parent_org": "", "location": "", "personnel": ["p1"], "child_orgs": [],
				"commander_id": "p1", "autonomy_level": 1},
	}
	var game_root = _runner.track_node(FakeGameRoot.new())
	game_root.org_api = api
	var panel = _runner.track_node(OrgPanelScript.new())
	add_child(panel)
	panel.setup(game_root)
	panel._selected_org = "root"
	panel._refresh_detail()
	var opt: OptionButton = panel._autonomy_option
	_runner.assert_not_null(opt, "选中组织后应建出自主档下拉")
	if opt == null:
		return
	var texts: Array[String] = []
	for i in opt.item_count:
		texts.append(opt.get_item_text(i))
	var joined := "|".join(texts)
	_runner.assert_false(joined.contains("MEDIUM") or joined.contains("HIGH") or joined.contains("LOW"),
			"自主档下拉不得出英文枚举名（实测：%s）" % joined)
	_runner.assert_true(joined.contains("中自主"), "自主档下拉应出中文档名（实测：%s）" % joined)


func _test_battle_panel_squad_name() -> void:
	var formation = _runner.track_node(FakeFormation.new())
	formation.squads = ["org_1", "org_2"]
	formation.names = {"org_1": "先锋班", "org_2": ""}
	formation.sizes = {"org_1": 5, "org_2": 3}
	var game_root = _runner.track_node(FakeGameRoot.new())
	game_root.formation = formation
	var panel = _runner.track_node(BattlePanelScript.new())
	add_child(panel)
	panel.setup(game_root)
	var text := _visible_text(panel)
	_runner.assert_true(text.contains("先锋班"), "小队条目应显示班组名（实测：%s）" % text)
	_runner.assert_true(text.contains("小队"), "空班组名应回落「小队」（实测：%s）" % text)
	_runner.assert_false(text.contains("org_1") or text.contains("org_2"),
			"小队条目不得出内部 squad_id（实测：%s）" % text)


## 组织面板：给定带单位 id 的组织数据，树行 / 详情 / 补位候选 / 插入统辖下拉
## 的可见文字与悬停都不得出 ▲#<id>（单位无取名接口，只用人形符号 ▲ 占位）。
func _test_org_panel_no_internal_id() -> void:
	var api = _runner.track_node(FakeOrgApi.new())
	api.roots = ["root"]
	api.orgs = {
		"root": {"id": "root", "name": "第三营", "tier": 3, "tag": 0, "state": 1,
				"parent_org": "", "location": "营部", "personnel": ["130593851586", "130593851587"],
				"child_orgs": ["child"], "commander_id": "130593851586", "autonomy_level": 1},
		"child": {"id": "child", "name": "一排", "tier": 2, "tag": 0, "state": 1,
				"parent_org": "root", "location": "", "personnel": [], "child_orgs": [],
				"commander_id": ""},
	}
	api.candidates = {"root": [{"id": "130593851586"}, {"id": "130593851587"}]}
	var game_root = _runner.track_node(FakeGameRoot.new())
	game_root.org_api = api
	var panel = _runner.track_node(OrgPanelScript.new())
	add_child(panel)
	panel.setup(game_root)
	panel._selected_org = "root"
	panel.open()
	var tree_text: Array[String] = []
	var tree_tips: Array[String] = []
	_collect_tree_text(panel._tree, tree_text, tree_tips)
	var visible := _visible_text(panel) + "\n" + "\n".join(tree_text)
	_runner.assert_false(visible.contains("▲#"), "组织面板可见文字不得出「▲#」（实测：%s）" % visible)
	_runner.assert_false(visible.contains("130593851586"),
			"组织面板可见文字不得出单位内部 id（实测：%s）" % visible)
	_runner.assert_true(visible.contains("指挥官：▲") or visible.contains("▲成员"),
			"组织面板应以 ▲ 表达指挥官（实测：%s）" % visible)
	var tips := _tooltips(panel) + "\n" + "\n".join(tree_tips)
	_runner.assert_false(tips.contains("▲#"), "组织面板悬停不得出「▲#」（实测：%s）" % tips)
	_runner.assert_false(tips.contains("130593851586"), "组织面板悬停不得出单位内部 id（实测：%s）" % tips)
	# 插入统辖流程：指挥官下拉项只出序号 + ▲，取值仍走 item metadata
	panel._insert_position = "below"
	panel._refresh_detail()
	var opt: OptionButton = panel._insert_commander_option
	_runner.assert_not_null(opt, "插入中层应建出指挥官下拉")
	if opt == null:
		return
	var items: Array[String] = []
	for i in opt.item_count:
		items.append(opt.get_item_text(i))
	var joined := "|".join(items)
	_runner.assert_false(joined.contains("▲#"), "插入统辖下拉不得出「▲#」（实测：%s）" % joined)
	_runner.assert_false(joined.contains("130593851586"), "插入统辖下拉不得出单位内部 id（实测：%s）" % joined)
	_runner.assert_true(joined.contains("▲"), "插入统辖下拉应保留人形符号（实测：%s）" % joined)
	_runner.assert_equal(String(opt.get_item_metadata(0)), "130593851586",
			"下拉取值应仍走 metadata（显示文案不影响功能）")


## 题头「下一步：…」导航教程句已删（UT-2a）：题头树里任何 label 都不得再以「下一步」开头。
func _test_settlement_header_no_next_hint() -> void:
	var box := _build_settlement_header(true)
	var labels: Array[String] = []
	_collect_label_texts(box, labels)
	var offending := ""
	for text in labels:
		if text.begins_with("下一步"):
			offending = text
	_runner.assert_true(offending.is_empty(),
			"聚落题头不得再出「下一步」提示（实测：%s）" % offending)


## economy 初始化不得再发「打开聚落管理」toast。
## EconomyAPI 按绝对路径取 /root/EventBus：临时换成 duck 桩捕获 ui_notification，
## 用例结束前还原真总线。headless 下 setup 的显示门控不触发，开场提示入口若还在
## 就直接调用一次——钉住「这条导航教程句已不存在」。
func _test_economy_api_no_intro_toast() -> void:
	var real_bus := get_node_or_null("/root/EventBus")
	var duck := FakeBus.new()
	duck.name = "EventBus"
	if real_bus != null:
		real_bus.name = "EventBusReal"
	get_tree().root.add_child(duck)
	var api = _runner.track_node(EconomyApiScript.new())
	add_child(api)
	api.setup(20261124)
	if api.has_method("_post_intro_hint"):
		api.call("_post_intro_hint")
	var bodies: Array[String] = []
	for row_v: Variant in duck.notifications:
		bodies.append(String((row_v as Dictionary).get("body", "")))
	var joined := "\n".join(bodies)
	# 先还原真总线：后续用例照常用 EventBus，本用例的断言不依赖还原顺序
	get_tree().root.remove_child(duck)
	duck.free()
	if real_bus != null:
		real_bus.name = "EventBus"
	_runner.assert_false(joined.contains("打开聚落管理"),
			"economy 初始化不得再发「打开聚落管理」toast（实测：%s）" % joined)


## 主街新手提示只删「；按 B 打开聚落管理」半句，「按 F 交谈」保留（UT-2a）。
func _test_beginner_tip_no_panel_key() -> void:
	var tips: Array = DialogueCatalog.load_tips(BEGINNER_TIPS_PATH)
	var street: Dictionary = {}
	for row_v: Variant in tips:
		if String((row_v as Dictionary).get("id", "")) == "street_first_enter":
			street = row_v
	_runner.assert_false(street.is_empty(), "新手提示表应有 street_first_enter 条目")
	if street.is_empty():
		return
	var rendered := DialogueCatalog.render_text(String(street.get("text", "")),
			func(action: String) -> String:
				match action:
					"world/panel_settlement":
						return "B"
					"user_control/interact":
						return "F"
				return "?")
	_runner.assert_false(rendered.contains("按 B"),
			"主街提示不得再教「按 B 打开聚落管理」（实测：%s）" % rendered)
	_runner.assert_true(rendered.contains("按 F 交谈"),
			"主街提示应保留「按 F 交谈」半句（实测：%s）" % rendered)


# ─────────────────────────── 夹具与取字 ────────────────────────────

## 造聚落题头：真实 Header.build + 真 SettlementState；parent 挂测试节点下。
func _build_settlement_header(with_hall: bool) -> VBoxContainer:
	var api = _runner.track_node(FakeEconomyApi.new())
	var state = SettlementState.new()
	if with_hall:
		state.buildings["town_hall"] = [{"id": "hall_1", "type": "town_hall"}]
	api.state = state
	var panel = _runner.track_node(FakeSettlementPanel.new())
	panel.api = api
	var parent := VBoxContainer.new()
	add_child(parent)
	_runner.track_node(parent)
	panel.name = "FakeSettlementPanel"
	parent.add_child(panel)
	HeaderScript.build(panel, parent)
	return parent


## 可见文字（只收可见的 Label / Button 文案；隐藏行不计）。
func _visible_text(root: Node) -> String:
	var out: Array[String] = []
	_collect_text(root, out)
	return "\n".join(out)


## 只收可见 Label 的文字（题头「下一步」这类按 label 前缀判定的断言用）。
func _collect_label_texts(n: Node, out: Array[String]) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is Label:
		out.append((n as Label).text)
	for child in n.get_children():
		_collect_label_texts(child, out)


func _collect_text(n: Node, out: Array[String]) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is OptionButton:
		var opt := n as OptionButton
		for i in opt.item_count:
			out.append(opt.get_item_text(i))
	elif n is Button:
		out.append((n as Button).text)
	elif n is Label:
		out.append((n as Label).text)
	for child in n.get_children():
		_collect_text(child, out)


## 全部悬停文字（递归收 tooltip_text）。
func _tooltips(n: Node) -> String:
	var out: Array[String] = []
	_collect_tooltips(n, out)
	return "\n".join(out)


func _collect_tooltips(n: Node, out: Array[String]) -> void:
	if n is Control and not String((n as Control).tooltip_text).is_empty():
		out.append((n as Control).tooltip_text)
	for child in n.get_children():
		_collect_tooltips(child, out)


## 树条目文字与逐项悬停（TreeItem 的 tooltip 不在 Control.tooltip_text 上，单独收）。
func _collect_tree_text(tree: Tree, texts: Array[String], tips: Array[String]) -> void:
	if tree == null:
		return
	var root := tree.get_root()
	if root != null:
		_collect_tree_item(root, texts, tips)


func _collect_tree_item(item: TreeItem, texts: Array[String], tips: Array[String]) -> void:
	texts.append(String(item.get_text(0)))
	tips.append(String(item.get_tooltip_text(0)))
	var child := item.get_first_child()
	while child != null:
		_collect_tree_item(child, texts, tips)
		child = child.get_next()
