extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：rig 写行热环的折算等价性（性能批 V1 的数学保真断言）。
##
## 背景：char_rig_3d_batch._write_body 把「逐部件 acc·P 再折上仰平面」重排成
## 「骨级折 acc → 乘部件静态列」。重排依据是折叠对 2D 基列线性：
##   fold(A·P).x = e1·P.x + e2·P.y，e1/e2 = fold(A.x)/fold(A.y)
## 本测试用随机位姿把两条算式逐位比对（含锚点/纵深/翻面/描边 zb），是本批
## 唯一「数学没漂」的守门人——观感取证抓不到亚像素投影漂移。
##
## 覆盖：①折叠重排等价（基列 + 原点）②描边/填充两行尺寸差与 zb 垫后
## ③打包静态列（c0/c1 = 容器基列 × 格位尺寸）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")

const RIG_SCALE := 0.35625
const PX := 1.0 / 24.0
const FOOT_ANCHOR := Vector2(3.0, 141.0)
const ZB_STROKE := -0.06

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("折叠重排: 基列与原点逐位等价", _test_fold_equivalence)
	_runner.add_test("折叠重排: 描边/填充/zb 两行齐全", _test_two_rows)
	_runner.add_test("折叠重排: 随机位姿 200 组无漂", _test_random_sweep)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 参考实现（旧热环逐部件式，逐字搬自改造前的 _write_body）
func _legacy_row(acc: Transform2D, cont: Transform2D, cs: Vector2,
		sfx: float, fs: float, ct: float, st: float,
		anchor: Vector2, base: Vector3, zb: float) -> Transform3D:
	var xf: Transform2D = acc * cont
	var ox := sfx * (xf.origin.x - anchor.x)
	var oy := -fs * (xf.origin.y - anchor.y)
	var axx := sfx * xf.x.x
	var axy := -fs * xf.x.y
	var ayx := sfx * xf.y.x
	var ayy := -fs * xf.y.y
	var origin := Vector3(base.x + ox, base.y + oy * ct, base.z - oy * st)
	var normal := Vector3(0.0, st, ct)
	return Transform3D(
			Basis(Vector3(axx * cs.x, axy * ct * cs.x, -axy * st * cs.x),
					Vector3(ayx * cs.y, ayy * ct * cs.y, -ayy * st * cs.y), normal),
			origin + Vector3(0.0, zb * st, zb * ct))


## 新实现（生产式：骨级折叠 + 静态列乘子，与 _write_body 内联同式）
func _folded_row(acc: Transform2D, cont: Transform2D, cs: Vector2,
		sfx: float, fs: float, ct: float, st: float,
		anchor: Vector2, base: Vector3, zb: float) -> Transform3D:
	var e1 := Vector3(sfx * acc.x.x, -fs * acc.x.y * ct, fs * acc.x.y * st)
	var e2 := Vector3(sfx * acc.y.x, -fs * acc.y.y * ct, fs * acc.y.y * st)
	var dx := sfx * (acc.origin.x - anchor.x)
	var dy := -fs * (acc.origin.y - anchor.y)
	var a0 := Vector3(dx, dy * ct, -dy * st)
	var c0 := cont.x * cs.x
	var c1 := cont.y * cs.y
	var off := cont.origin
	var normal := Vector3(0.0, st, ct)
	var origin := base + a0 + e1 * off.x + e2 * off.y
	return Transform3D(Basis(e1 * c0.x + e2 * c0.y, e1 * c1.x + e2 * c1.y, normal),
			origin + Vector3(0.0, zb * st, zb * ct))


func _assert_xf_close(a: Transform3D, b: Transform3D, label: String) -> void:
	var eps := 0.0001
	var err := _basis_err(a.basis, b.basis)
	_runner.assert_true(err < eps, "%s: 基列差 %.6f" % [label, err])
	_runner.assert_true(a.origin.distance_to(b.origin) < eps,
			"%s: 原点差 %.6f" % [label, a.origin.distance_to(b.origin)])


## 基列逐分量绝对差之和（Basis 不支持 - 运算符，逐分量比）
func _basis_err(a: Basis, b: Basis) -> float:
	return absf(a.x.x - b.x.x) + absf(a.x.y - b.x.y) + absf(a.x.z - b.x.z) 			+ absf(a.y.x - b.y.x) + absf(a.y.y - b.y.y) + absf(a.y.z - b.y.z) 			+ absf(a.z.x - b.z.x) + absf(a.z.y - b.z.y) + absf(a.z.z - b.z.z)


## ① 固定位姿等价
func _test_fold_equivalence() -> void:
	var acc := Transform2D(Vector2(0.94, 0.11), Vector2(-0.11, 0.94), Vector2(18.0, 90.0))
	var cont := Transform2D(Vector2(0.8, 0.0), Vector2(0.0, 0.8), Vector2(12.0, 130.0))
	var args := [0.35625 * PX * 1.1, 0.35625 * PX * 1.1, 0.8988, 0.4384,
			FOOT_ANCHOR, Vector3(4.0, 0.0, 2.0)]
	for flip in [1.0, -1.0]:
		var sfx: float = float(args[0]) * flip
		var cs := Vector2(1.25, 1.25)
		var legacy := _legacy_row(acc, cont, cs, sfx, args[1], args[2], args[3],
				args[4], args[5], 0.0)
		var folded := _folded_row(acc, cont, cs, sfx, args[1], args[2], args[3],
				args[4], args[5], 0.0)
		_assert_xf_close(legacy, folded, "flip=%+.0f" % flip)


## ② 描边行（更大格位 + zb 垫后）与填充行不同，且描边沿法线垫后
func _test_two_rows() -> void:
	var acc := Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, 0.0))
	var cont := Transform2D(Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(60.0, 90.0))
	var sfx := -0.0148
	var fs := 0.0148
	var ct := 0.8988
	var st := 0.4384
	var fill := _folded_row(acc, cont, Vector2(1.0, 1.0), sfx, fs, ct, st,
			FOOT_ANCHOR, Vector3.ZERO, 0.0)
	var stroke := _folded_row(acc, cont, Vector2(1.25, 1.25), sfx, fs, ct, st,
			FOOT_ANCHOR, Vector3.ZERO, ZB_STROKE)
	_runner.assert_approx(stroke.basis.x.length() / fill.basis.x.length(), 1.25, 0.001,
			"描边列 = 填充列 × 格位尺寸比")
	var dz := (stroke.origin - fill.origin).dot(Vector3(0.0, st, ct))
	_runner.assert_approx(dz, ZB_STROKE, 0.0005, "描边沿法线垫后 = ZB_STROKE")
	_runner.assert_approx((stroke.origin - fill.origin).length(), absf(ZB_STROKE), 0.0005,
			"垫后位移纯沿法线（无屏内位移）")


## ③ 随机位姿扫掠（随机旋转/缩放/锚点偏移/纵深/翻面）
func _test_random_sweep() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261124
	var worst := 0.0
	for i in 200:
		var ang := rng.randf_range(-PI, PI)
		var sc := rng.randf_range(0.5, 1.6)
		var acc := Transform2D(ang, Vector2(rng.randf_range(-40, 40), rng.randf_range(0, 160))) \
				.scaled(Vector2(sc, sc))
		var cont := Transform2D(rng.randf_range(-0.6, 0.6),
				Vector2(rng.randf_range(-2, 14), rng.randf_range(60, 144)))
		var cs := Vector2(rng.randf_range(0.6, 2.0), rng.randf_range(0.6, 2.0))
		var depth := rng.randf_range(0.7, 1.4)
		var s: float = RIG_SCALE * PX * depth
		var sfx: float = s * (1.0 if i % 2 == 0 else -1.0)
		var ct := cos(deg_to_rad(26.0))
		var st := sin(deg_to_rad(26.0))
		var base := Vector3(rng.randf_range(-50, 50), 0.0, rng.randf_range(-5, 5))
		var zb := ZB_STROKE if i % 3 == 0 else 0.0
		var a := _legacy_row(acc, cont, cs, sfx, s, ct, st, FOOT_ANCHOR, base, zb)
		var b := _folded_row(acc, cont, cs, sfx, s, ct, st, FOOT_ANCHOR, base, zb)
		worst = maxf(worst, a.origin.distance_to(b.origin))
		worst = maxf(worst, _basis_err(a.basis, b.basis))
	_runner.assert_true(worst < 0.001, "200 组随机位姿最大偏差 %.6f < 1e-3" % worst)
