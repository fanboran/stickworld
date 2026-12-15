extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：护甲部件几何规格（Armor.atlas_specs）全量与确定性。
##
## 覆盖：
##   1. 全量：规格数 = 部件表条数，名字唯一、顺序与 Armor.PARTS 一致
##   2. 字段：圆件取 r_fill，线段件取 length + w_fill，数值均为正
##   3. 稳定：同一份数据两次调用逐字相同（规格不依赖档位/可见集）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Armor := preload("res://modules/stick_rig/scripts/stickman_armor.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("全量: 规格数=部件表，名字唯一且顺序一致", _test_specs_complete)
	_runner.add_test("字段: 圆件取 r_fill，线段件取 length/w_fill", _test_specs_fields)
	_runner.add_test("稳定: 两次收集逐字相同", _test_specs_deterministic)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_specs_complete() -> void:
	var specs: Array = Armor.atlas_specs()
	_runner.assert_equal(specs.size(), Armor.PARTS.size(),
			"规格数 = 部件表条数 %d" % Armor.PARTS.size())
	var names := {}
	for i in specs.size():
		var n: String = str((specs[i] as Dictionary)["name"])
		var desc: Dictionary = Armor.PARTS[i]
		_runner.assert_equal(n, str(desc["name"]), "规格名与部件表同序: " + n)
		_runner.assert_false(names.has(n), "规格名唯一: " + n)
		names[n] = true


func _test_specs_fields() -> void:
	var specs: Array = Armor.atlas_specs()
	for i in specs.size():
		var s: Dictionary = specs[i]
		var desc: Dictionary = Armor.PARTS[i]
		var is_circle: bool = str(desc["shape"]) == "circle"
		_runner.assert_equal(bool(s.get("circle", false)), is_circle,
				"形状标记与部件表一致: " + str(s["name"]))
		if is_circle:
			_runner.assert_approx(float(s["r_fill"]), float(desc["r"]), 0.0001,
					"圆半径: " + str(s["name"]))
			_runner.assert_gt(float(s["r_fill"]), 0.0, str(s["name"]) + " 半径>0")
		else:
			_runner.assert_approx(float(s["length"]), float(desc["len"]), 0.0001,
					"线段长: " + str(s["name"]))
			_runner.assert_approx(float(s["w_fill"]), float(desc["w"]), 0.0001,
					"线段宽: " + str(s["name"]))
			_runner.assert_gt(float(s["length"]), 0.0, str(s["name"]) + " 长度>0")
			_runner.assert_gt(float(s["w_fill"]), 0.0, str(s["name"]) + " 宽度>0")


func _test_specs_deterministic() -> void:
	_runner.assert_equal(str(Armor.atlas_specs()), str(Armor.atlas_specs()),
			"同一份数据两次收集逐字相同")
