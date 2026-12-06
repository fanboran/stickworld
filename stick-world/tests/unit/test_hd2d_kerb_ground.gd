extends Node
## 单元测试：HD-2D 主地图路缘（马路牙子）地面采样。
##
## 锁死：台面标高仍为 PLAT_H；但跨路缘不再是阶跃，脚底标高连续抬升、
## 并提供踏面法线给脚掌贴平；门口落坡与战场/墙外语义不变。

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Ground := preload("res://modules/hd2d/scripts/ground/hd2d_ground.gd")

## 远场剖面替身：单测只锁路缘，平地基准不下倾。
class StubFarField extends RefCounted:
	func drop_at(_z: float) -> float:
		return 0.0


class StubWorld extends Node3D:
	var battlefield: bool = false
	var resource_field: bool = false
	var PLAT_H: float = 0.65
	var BAND_SIDEWALK: Vector2 = Vector2(0.42, 1.95)
	var far_field = StubFarField.new()
	func _wall_x() -> float:
		return 100.0

var _runner: TestRunner
var _g = null
var _w: StubWorld = null


func _ready() -> void:
	_runner = TestRunner.new()
	_w = StubWorld.new()
	add_child(_w)
	_g = Ground.new()
	_g.w = _w
	_runner.add_test("路缘: 台面与路面标高保持原值", _test_levels)
	_runner.add_test("路缘: 跨缘连续无瞬移", _test_continuity)
	_runner.add_test("路缘: 过渡带提供踏面法线", _test_normal)
	_runner.add_test("路缘: 墙外/战场/落坡语义", _test_domains)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_levels() -> void:
	_runner.assert_approx(_g.get_ground_lift_world(0.0, 1.0), 0.65, 0.0001,
			"人行道台面仍是 PLAT_H")
	_runner.assert_approx(_g.get_ground_lift_world(0.0, 3.0), 0.0, 0.0001,
			"路面标高为 0")
	var s: Dictionary = _g.get_ground_sample(0.0, 1.0)
	_runner.assert_approx(float(s["height"]), 0.65, 0.0001,
			"采样高度与旧抬升口径一致")
	_runner.assert_approx(_g.get_ground_lift_world(0.0, 1.0), float(s["height"]),
			0.0001, "两个入口不得分叉")


func _test_continuity() -> void:
	var front: float = _w.BAND_SIDEWALK.y
	var prev := -1.0
	var max_jump := 0.0
	var increasing := true
	for i in range(101):
		var z: float = (front + 0.5) - float(i) * 1.0 / 100.0
		var h: float = _g.get_ground_lift_world(0.0, z)
		if prev >= 0.0:
			var d := h - prev
			max_jump = maxf(max_jump, absf(d))
			if d < -0.0001:
				increasing = false
		prev = h
	_runner.assert_true(increasing, "从路面走向台面标高单调抬升")
	# 100 点采样覆盖 1.0 格，过渡带 0.34 格内约 34 步走完 PLAT_H，
	# smoothstep 峰值单步 ≈0.029 格；判据按「远小于台面高」定，不是绝对像素。
	_runner.assert_lt(max_jump, _w.PLAT_H * 0.05, "跨缘单步不得出现 PLAT_H 级瞬移")
	_runner.assert_lt(max_jump, _w.PLAT_H * 0.1, "最大跳变远小于台面高")


func _test_normal() -> void:
	var front: float = _w.BAND_SIDEWALK.y
	var s: Dictionary = _g.get_ground_sample(0.0, front)
	_runner.assert_true(bool(s["kerb"]), "路缘中心应标记为过渡带")
	var n: Vector2 = s["normal"]
	_runner.assert_lt(n.x, 0.0, "上坡段法线应朝坡面后方倾斜")
	_runner.assert_approx(n.length(), 1.0, 0.0001, "法线须归一")
	var flat: Dictionary = _g.get_ground_sample(0.0, 3.0)
	var fn: Vector2 = flat["normal"]
	_runner.assert_approx(fn.x, 0.0, 0.0001, "水平路面法线垂直向上")
	_runner.assert_approx(fn.y, -1.0, 0.0001, "2D y 向下，法线 y=-1")


func _test_domains() -> void:
	_runner.assert_approx(_g.get_ground_lift_world(200.0, 1.0), 0.0, 0.0001,
			"墙外野地维持街面标高")
	_w.battlefield = true
	var s: Dictionary = _g.get_ground_sample(0.0, 1.0)
	_runner.assert_approx(float(s["height"]), 0.0, 0.0001, "战场无台面语义")
	_runner.assert_approx(s["normal"].y, -1.0, 0.0001, "战场法线水平")
	_w.battlefield = false
	_w.resource_field = true
	_runner.assert_approx(_g.get_ground_lift_world(0.0, 1.0), 0.0, 0.0001,
			"资源图无台面语义")
	_w.resource_field = false
