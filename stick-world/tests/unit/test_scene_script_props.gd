extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：手写 .tscn 的脚本属性要写在 script = 之后。
##
## 写在之前的会在实例化时被静默丢弃——那一刻节点还是基类（PanelContainer），没有 tone / compact
## 这些脚本属性，赋值落空、也不报错，实例上只剩脚本缺省值（不紧凑）。这里把出过这类问题的
## 手绘面板节点逐个实例化（不入树，不触发 _ready），断言场景里写的脚本属性值真的到了实例上。
## 面板保持深色是刻意的：这几个节点里的文字是浅色（主题默认字色、资源条白字），浅色面板读不出来。
## 读值用 str() 再比（int(null) 在 GDScript 里是脚本错误，会把用例中途掐断）。
## 类引用一律显式 preload（tests/README 禁区：不依赖 class_name 全局注册）。

const TestRunner := preload("res://tests/core/test_runner.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("班组卡: 状态徽标与缺陷提示紧凑、深色", _test_squad_card, true)
	_runner.add_test("全局 HUD: 资源条宿主紧凑、深色", _test_global_hud, true)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_squad_card() -> void:
	var card: Node = _instantiate("res://modules/formation/ui/squad_card.tscn")
	if card == null:
		return
	var chip: Node = card.get_node("Body/Header/StatusChip")
	_runner.assert_equal(str(chip.get("compact")), "true", "StatusChip compact 应为 true")
	var hint: Node = card.get_node("Body/AuthCompare/DefectHint")
	_runner.assert_equal(str(hint.get("tone")), "0", "DefectHint tone 应为 0（DARK，里面的字是浅色）")
	_runner.assert_equal(str(hint.get("compact")), "true", "DefectHint compact 应为 true")
	card.free()


func _test_global_hud() -> void:
	var hud: Node = _instantiate("res://modules/ui_global/scenes/hud/global_hud.tscn")
	if hud == null:
		return
	var host: Node = hud.get_node("ResourceBarHost")
	_runner.assert_equal(str(host.get("compact")), "true", "ResourceBarHost compact 应为 true")
	_runner.assert_equal(str(host.get("tone")), "0", "ResourceBarHost tone 应为 0（DARK，资源条是白字）")
	hud.free()


## 实例化一个场景但不入树（_ready 不跑）。脚本没加载上时脚本属性读出来是 null，
## str(null) = "<null>"——断言照样会报，不会假装通过。
func _instantiate(path: String) -> Node:
	var packed: PackedScene = load(path)
	_runner.assert_not_null(packed, "场景加载失败: %s" % path)
	return packed.instantiate() if packed != null else null
