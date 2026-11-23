extends Node
## 集成测试：帝国功能面板接管（K 技能台账 / L 物流网络 / O 总览报表）。
##
## 走真实 GameRoot 装配 → UIPlaceholderPanel.open_panel 入口（顶栏/快捷键同路径）
## → 断言打开的是业务模块真面板而非占位，关键内容存在，关闭后模态栈干净。
##
## 运行：godot --headless --path stick-world res://tests/integration/test_empire_panels.tscn -- --fresh-start

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const BOOT_TIMEOUT := 30.0
## 预设 id → 接管面板节点名（工厂命名，见 system_setup._register_empire_panels）
const PANELS: Dictionary = {
	"tech_tree": "SkillLedgerPanel",
	"logistics": "LogisticsNetworkPanel",
	"empire_overview": "OverviewReportPanel",
}

var _runner: TestRunner
var _gr: Node = null
var _modal: Control = null


func _ready() -> void:
	_runner = TestRunner.new()
	_flow_async()


func _flow_async() -> void:
	_runner.begin_test("装配: GameRoot boot 与 UIRoot 就绪")
	_gr = GameRootScene.instantiate()
	add_child(_gr)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool:
				var ui: Variant = _gr.get("ui_root")
				if ui == null or not (ui is CanvasLayer) or _gr.get_current_map() == null:
					return false
				_modal = (ui as CanvasLayer).get_node_or_null("ModalOverlay") as Control
				return _modal != null,
			BOOT_TIMEOUT, "GameRoot boot")
	_runner.assert_true(booted, "GameRoot 应在 %.0fs 内 boot 完成" % BOOT_TIMEOUT)
	_runner.end_test()
	if not booted:
		_finish()
		return
	for preset in PANELS:
		await _check_panel(String(preset), String(PANELS[preset]))
	_finish()


func _check_panel(preset: String, node_name: String) -> void:
	_runner.begin_test("面板: %s 打开真面板（非占位）" % preset)
	UIPlaceholderPanel.open_panel(_modal, preset)
	await _frames(4)
	var panel: Control = null
	for c in _modal.get_children():
		if c.name == node_name:
			panel = c as Control
	_runner.assert_not_null(panel, "应打开节点 %s" % node_name)
	if panel == null:
		_runner.end_test()
		return
	_runner.assert_false(panel is UIPlaceholderPanel, "不是占位面板")
	_runner.assert_true(panel.visible, "面板可见")
	var labels := _collect_label_text(panel)
	var probe := _content_probe(preset)
	_runner.assert_true(labels.contains(probe), "内容含「%s」" % probe)
	(panel as StickScreen).close()
	await _frames(3)
	# 关闭后模态栈不应留着已释放面板
	var still_open := false
	for c in _modal.get_children():
		if c == panel and is_instance_valid(c):
			still_open = true
	_runner.assert_false(still_open, "关闭后不残留面板实例")
	_runner.end_test()


## 每个面板一条可判读的内容探针（真数据文案，占位面板不含）
func _content_probe(preset: String) -> String:
	match preset:
		"tech_tree":
			return "木工"
		"logistics":
			return "收货政策"
		"empire_overview":
			return "势力排行"
	return ""


func _collect_label_text(root: Node) -> String:
	var text := ""
	for l in root.find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	return text


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _finish() -> void:
	if _gr != null and is_instance_valid(_gr):
		_gr.queue_free()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
