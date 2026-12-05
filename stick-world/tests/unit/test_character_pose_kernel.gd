extends Node
## 单元测试：统一动作时钟 + 程序化姿态求值内核。
##
## 锁死四条契约：命中事件时刻不变且不重不漏、支撑期足底世界锁定（不滑步）、
## 跨台阶落点贴合支撑面且骨盆不瞬移、姿态可确定复现且无 NaN。

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const SpecScript := preload("res://modules/stick_rig/scripts/character/character_action_spec.gd")
const ClockScript := preload("res://modules/stick_rig/scripts/character/character_action_clock.gd")
const SolverScript := preload("res://modules/stick_rig/scripts/character/character_pose_solver.gd")
const IKScript := preload("res://modules/stick_rig/scripts/character/character_two_bone_ik.gd")
const InertialScript := preload("res://modules/stick_rig/scripts/character/character_inertialization.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("规格: 命中时刻与动画资源逐一相同", _test_spec_from_resource)
	_runner.add_test("时钟: 固定步事件不重不漏且 finished 唯一", _test_clock_oneshot)
	_runner.add_test("时钟: 循环回绕不漏事件、打断不再发 Hit", _test_clock_loop_and_interrupt)
	_runner.add_test("时钟: 渲染降频不改变事件时刻", _test_clock_lod_invariance)
	_runner.add_test("IK: 成熟口径两骨解经正运动学回算无误差", _test_two_bone_ik)
	_runner.add_test("IK: 镜像缩放/软度/强度/距离钳制", _test_ik_engineering)
	_runner.add_test("过渡: 惯性化五次多项式端点与速度连续", _test_inertialization)
	_runner.add_test("步态: 匀速支撑期足底世界坐标零滑移", _test_no_foot_slide)
	_runner.add_test("步态: 急停不虚进步频且双脚落地", _test_stop_settle)
	_runner.add_test("步态: 固定机位下足底仍相对地面锁定", _test_treadmill_ground_lock)
	_runner.add_test("台阶: 落点贴合新支撑面、骨盆限速", _test_step_ground)
	_runner.add_test("姿态: 确定性、循环闭合、无 NaN", _test_determinism)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _anim(name: String) -> Animation:
	return load("res://modules/stick_rig/animations/%s.tres" % name) as Animation


func _collect(clock, seconds: float, dt: float = 1.0 / 60.0) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	var t := 0.0
	while t < seconds - 0.000001:
		for e in clock.advance(dt):
			all.append(e)
		t += dt
	return all


func _test_spec_from_resource() -> void:
	var attack := _anim("attack")
	_runner.assert_not_null(attack, "attack.tres 应可加载")
	var spec = SpecScript.from_animation("attack", attack)
	_runner.assert_approx(spec.length, 1.3333, 0.0002, "时长须与资源一致")
	_runner.assert_false(spec.loop, "攻击为单次动作")
	_runner.assert_approx(spec.hit_time, 1.0, 0.0002, "命中帧保持 1.0s")
	var hit_count := 0
	for e in spec.events:
		if e["name"] == "Hit":
			hit_count += 1
			_runner.assert_approx(float(e["t"]), 1.0, 0.0002, "Hit 事件绝对时刻")
	_runner.assert_equal(hit_count, 1, "attack 只有一个 Hit")
	var walk := SpecScript.from_animation("walk", _anim("walk"))
	_runner.assert_approx(walk.length, 1.6667, 0.0002, "walk 时长")
	_runner.assert_true(walk.loop, "walk 为循环动作")


func _test_clock_oneshot() -> void:
	var clock = ClockScript.new()
	clock.start(SpecScript.from_animation("attack", _anim("attack")))
	var evs := _collect(clock, 2.0)
	var hits: Array[Dictionary] = []
	var finished := 0
	for e in evs:
		if e["name"] == "Hit":
			hits.append(e)
		if e["kind"] == "finished":
			finished += 1
	_runner.assert_equal(hits.size(), 1, "Hit 不得重发")
	_runner.assert_approx(float(hits[0]["t"]), 1.0, 0.02, "Hit 时刻仍在 1.0s")
	_runner.assert_equal(finished, 1, "finished 只发一次")
	_runner.assert_true(clock.finished, "单次动作应置终态")


func _test_clock_loop_and_interrupt() -> void:
	var spec = SpecScript.new()
	spec.id = "loop_test"
	spec.length = 0.5
	spec.loop = true
	var fake_events: Array[Dictionary] = [{"t": 0.25, "name": "Footstep", "string": ""}]
	spec.events = fake_events
	var clock = ClockScript.new()
	clock.start(spec)
	var evs := _collect(clock, 2.0)
	var steps := 0
	for e in evs:
		if e["name"] == "Footstep":
			steps += 1
	_runner.assert_equal(steps, 4, "4 个周期各发一次足音，回绕不漏")

	var atk = ClockScript.new()
	atk.start(SpecScript.from_animation("attack", _anim("attack")))
	_collect(atk, 0.9)
	var cancelled: String = atk.interrupt(SpecScript.from_animation("idle", _anim("idle")))
	_runner.assert_equal(cancelled, "attack", "打断返回被取消的动作 id")
	var rest := _collect(atk, 1.0)
	var leaked := 0
	for e in rest:
		if e["name"] == "Hit":
			leaked += 1
	_runner.assert_equal(leaked, 0, "被取消的攻击不得补发 Hit")
	_runner.assert_true(atk.interrupted, "打断轨迹可观测")


func _test_clock_lod_invariance() -> void:
	var mk := func():
		var c = ClockScript.new()
		c.start(SpecScript.from_animation("attack_bow_release", _anim("attack_bow_release")))
		return c
	var a := _collect(mk.call(), 1.5, 1.0 / 60.0)
	var b := _collect(mk.call(), 1.5, 1.0 / 15.0)
	var ha := -1.0
	var hb := -1.0
	for e in a:
		if e["name"] == "Hit":
			ha = float(e["t"])
	for e in b:
		if e["name"] == "Hit":
			hb = float(e["t"])
	_runner.assert_gt(ha, 0.0, "高频档应发 Hit")
	_runner.assert_gt(hb, 0.0, "低频档也应发 Hit")
	_runner.assert_approx(ha, hb, 0.02, "事件绝对时刻与渲染频率无关")
	_runner.assert_approx(hb, 0.5333, 0.02, "放箭命中帧保持 0.5333s")


func _test_two_bone_ik() -> void:
	var solver = SolverScript.new()
	var foot: Dictionary = solver._feet["outer"]
	var v1: Vector2 = foot["v1"]
	var v2: Vector2 = foot["v2"]
	var root := Vector2(0.0, 0.0)
	var max_d := v1.length() + v2.length() - 0.001
	for target in [Vector2(30, 120), Vector2(-20, 118), Vector2(45, 105), Vector2(0, 130)]:
		var ik := IKScript.solve(root, target, v1, v2,
				1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
		var r1: float = float(ik["rot1"])
		var r2: float = float(ik["rot2"])
		var end := IKScript.forward_kinematics(root, r1, r2, v1, v2)
		var reach: Vector2 = ik["reach"]
		_runner.assert_lt((end - reach).length(), 0.002, "IK 解经 FK 回算须闭合")
	_runner.assert_gt(v1.length(), 60.0, "腿段长度来自 SKELETON_DATA 而非复制常量")


func _test_ik_engineering() -> void:
	var solver = SolverScript.new()
	var v1: Vector2 = solver._feet["outer"]["v1"]
	var v2: Vector2 = solver._feet["outer"]["v2"]
	var root := Vector2.ZERO
	var target := Vector2(30.0, 120.0)
	var max_d := v1.length() + v2.length() - 0.001
	var normal := IKScript.solve(root, target, v1, v2,
			1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	var mirrored := IKScript.solve(root, target, v1, v2,
			-1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_false(is_equal_approx(float(normal["rot1"]), float(mirrored["rot1"])),
			"镜像朝向须改变弯曲符号（SoupIK scale_orient）")
	var soft := IKScript.solve(root, target, v1, v2,
			1.0, false, 0.4, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_true(bool(soft["softened"]), "接近伸直时 softness 应生效防甩腿")
	var zero := IKScript.solve(root, target, v1, v2,
			1.0, false, 0.0, 0.0, 0.7, -0.3, 0.0, max_d)
	_runner.assert_approx(float(zero["rot1"]), 0.7, 0.0001,
			"strength=0 时应保留当前角（K 帧可平滑接管）")
	var clamped := IKScript.solve(root, Vector2(0, 600), v1, v2,
			1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_approx(float(clamped["reach"].length()), max_d, 0.01,
			"超出腿长的目标须按 max_distance 钳制")
	var too_close := IKScript.solve(root, Vector2(0, 2), v1, v2,
			1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_true(bool(too_close["straightened"]),
			"退化目标走拉直分支，不得产生 NaN")


func _test_inertialization() -> void:
	var current := {"upper_arm_inner": 1.0}
	var previous := {"upper_arm_inner": 0.9}
	var target := {"upper_arm_inner": 0.0}
	var dt := 1.0 / 60.0
	var i = InertialScript.new()
	i.begin(current, previous, target, dt, 0.3)
	_runner.assert_true(i.is_active(), "过渡应启动")
	var off0: Dictionary = i.advance(0.0)
	_runner.assert_approx(float(off0.get("upper_arm_inner", 0.0)), 1.0, 0.0001,
			"t=0 偏移等于当前值与目标值之差")
	var sampled := InertialScript.apply(target, off0)
	_runner.assert_approx(float(sampled["upper_arm_inner"]), 1.0, 0.0001,
			"新姿态 + 偏移应还原切换瞬间的显示姿态")
	var last := 1.0
	var overshoot := false
	for n in range(40):
		var off: Dictionary = i.advance(dt)
		var v: float = float(off.get("upper_arm_inner", 0.0))
		if v < -0.0001:
			overshoot = true
		last = v
	_runner.assert_false(overshoot, "五次多项式不得越过目标（overshoot 保护）")
	_runner.assert_lt(absf(last), 0.001, "衰减末期偏移趋近 0")
	_runner.assert_false(i.is_active(), "衰减完毕后应自动结束，不再求值旧动作")


func _walk(solver, seconds: float, speed: float, ground: Callable = Callable()) -> Dictionary:
	if ground.is_valid():
		solver.set_ground_sampler(ground)
	solver.reset(0.0, 0.0)
	var dt := 1.0 / 60.0
	var x := 0.0
	var max_slip := 0.0
	var prev: Dictionary = {}
	var last = null
	var planted_frames := 0
	for i in range(int(seconds / dt)):
		x += speed * dt
		var gy := 0.0
		if ground.is_valid():
			gy = float(ground.call(x))
		var buf = solver.step(dt, x, gy, true, "walk", [])
		last = buf
		for k in buf.feet:
			var planted: bool = bool(buf.feet[k]["planted"])
			if planted and prev.has(k) and bool(prev[k]["planted"]):
				var slip: float = (buf.feet[k]["contact"] - prev[k]["contact"]).length()
				max_slip = maxf(max_slip, slip)
				planted_frames += 1
			prev[k] = {"planted": planted, "contact": buf.feet[k]["contact"]}
	return {"max_slip": max_slip, "last": last, "planted_frames": planted_frames, "x": x}


func _test_no_foot_slide() -> void:
	var solver = SolverScript.new()
	var r := _walk(solver, 3.0, 160.0)
	_runner.assert_gt(float(r["planted_frames"]), 60, "应覆盖足够多的连续支撑帧")
	_runner.assert_lt(float(r["max_slip"]), 0.0001, "支撑期足底世界坐标必须锁定")
	_runner.assert_true(r["last"].is_valid(), "姿态缓冲不得含 NaN/Inf")
	_runner.assert_true(r["last"].planted_foot_count() >= 1, "任一时刻至少一脚支撑")


func _test_stop_settle() -> void:
	var solver = SolverScript.new()
	var dt := 1.0 / 60.0
	solver.reset(0.0, 0.0)
	var x := 0.0
	for i in range(60):
		x += 160.0 * dt
		solver.step(dt, x, 0.0, true, "walk", [])
	var phase_at_stop: float = solver.phase
	for i in range(60):
		solver.step(dt, x, 0.0, false, "idle", [])
	_runner.assert_approx(solver.phase, phase_at_stop, 0.000001,
			"静止时步态相位不得虚进（旧 speed_scale 会继续空转）")
	var last = solver.step(dt, x, 0.0, false, "idle", [])
	_runner.assert_equal(last.planted_foot_count(), 2, "急停收步后双脚落地")
	_runner.assert_true(last.is_valid(), "收步姿态有效")


func _test_treadmill_ground_lock() -> void:
	var solver = SolverScript.new()
	solver.pelvis_height = 146.0
	solver.reset(120.0, 274.0)
	var dt := 1.0 / 60.0
	var travel := 160.0 * dt
	var total := 0.0
	var prev: Dictionary = {}
	var max_slip := 0.0
	var stance_frames := 0
	for i in range(180):
		total += travel
		var buf = solver.step(dt, 120.0, 274.0, true, "walk", [], travel)
		_runner.assert_true(buf.is_valid(), "跑步机姿态有效")
		for k in buf.feet:
			# 相对地面坐标：屏幕接触点 + 地面已后退量
			var gx: float = float(buf.feet[k]["contact"].x) + total
			var planted: bool = bool(buf.feet[k]["planted"])
			if planted and prev.has(k) and bool(prev[k]["planted"]):
				max_slip = maxf(max_slip, absf(gx - float(prev[k]["gx"])))
				stance_frames += 1
			prev[k] = {"planted": planted, "gx": gx}
	_runner.assert_gt(float(stance_frames), 60, "应有足够连续支撑帧")
	_runner.assert_lt(max_slip, 0.0001, "固定机位下支撑脚不得相对地面打滑")


func _step_ground(x: float) -> float:
	return -24.0 if x >= 200.0 else 0.0


func _test_step_ground() -> void:
	var solver = SolverScript.new()
	solver.max_ground_rate = 360.0
	var r := _walk(solver, 3.0, 160.0, Callable(self, "_step_ground"))
	_runner.assert_gt(float(r["x"]), 400.0, "行程应跨过台阶")
	var last = r["last"]
	_runner.assert_true(last.is_valid(), "跨阶姿态无 NaN")
	# 骨盆跟随限速：单拍变化不超过 max_ground_rate * dt
	var max_jump := 0.0
	var prev_g := 0.0
	var s2 = SolverScript.new()
	s2.set_ground_sampler(Callable(self, "_step_ground"))
	s2.reset(0.0, 0.0)
	var dt := 1.0 / 60.0
	var x := 0.0
	var landed_high := false
	for i in range(180):
		x += 160.0 * dt
		var buf = s2.step(dt, x, float(_step_ground(x)), true, "walk", [])
		max_jump = maxf(max_jump, absf(buf.pelvis_ground - prev_g))
		prev_g = buf.pelvis_ground
		for k in buf.feet:
			if bool(buf.feet[k]["planted"]) \
					and is_equal_approx(float(buf.feet[k]["contact"].y), -24.0):
				landed_high = true
	_runner.assert_lt(max_jump, 360.0 * dt + 0.001, "骨盆跨阶不得瞬移")
	_runner.assert_true(landed_high, "摆动脚须落在上一级台阶支撑面")
	_runner.assert_lt(absf(prev_g - (-24.0)), 1.0, "骨盆最终贴合新地面")


func _test_determinism() -> void:
	var a = SolverScript.new()
	var b = SolverScript.new()
	var ra := _walk(a, 2.0, 160.0)
	var rb := _walk(b, 2.0, 160.0)
	var ba: Dictionary = ra["last"].bone_rotations
	var bb: Dictionary = rb["last"].bone_rotations
	_runner.assert_equal(ba.size(), bb.size(), "骨通道数一致")
	for k in ba:
		_runner.assert_approx(float(ba[k]), float(bb[k]), 0.000001,
				"同输入序列姿态必须逐位相同: %s" % str(k))
	# 整数个步态周期后相位闭合
	var c = SolverScript.new()
	var dt := 1.0 / 60.0
	c.reset(0.0, 0.0)
	var x := 0.0
	var steps := int(round(c.stride_length / (160.0 * dt)))
	for i in range(steps):
		x += 160.0 * dt
		c.step(dt, x, 0.0, true, "walk", [])
	_runner.assert_lt(minf(c.phase, 1.0 - c.phase), 0.02,
			"走满一个周期后相位应回到起点（循环闭合）")
