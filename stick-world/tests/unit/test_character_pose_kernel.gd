extends Node
## 单元测试：统一动作时钟 + 完整运动学内核。
##
## 锁死的契约：命中事件时刻不变且不重不漏；支撑期足底世界锁定（不滑步），腿全程
## 可达且段长恒定；起步 / 急停 / 变速 / 转向的落足由预测给出；台阶落点与骨盆限速；
## 腾空落地压膝回弹；手部 IK / 瞄准 / 持械 / 注视；上半身分层与换姿连续；受击回弹
## 收敛；旧 rig 骨角适配器经正运动学回算闭合；姿态可确定复现且无 NaN。

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const SpecScript := preload("res://modules/stick_rig/scripts/character/character_action_spec.gd")
const ClockScript := preload("res://modules/stick_rig/scripts/character/character_action_clock.gd")
const SolverScript := preload("res://modules/stick_rig/scripts/character/character_pose_solver.gd")
const IKScript := preload("res://modules/stick_rig/scripts/character/character_two_bone_ik.gd")
const InertialScript := preload("res://modules/stick_rig/scripts/character/character_inertialization.gd")
const SkeletonScript := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")
const UpperScript := preload("res://modules/stick_rig/scripts/character/character_upper_body.gd")
const PoseTableScript := preload("res://modules/character/scripts/character_pose_table.gd")
const LegacySkeleton := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")

const DT := 1.0 / 60.0

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("规格: 命中时刻与动画资源逐一相同", _test_spec_from_resource)
	_runner.add_test("时钟: 固定步事件不重不漏且 finished 唯一", _test_clock_oneshot)
	_runner.add_test("时钟: 循环回绕不漏事件、打断不再发 Hit", _test_clock_loop_and_interrupt)
	_runner.add_test("时钟: 渲染降频不改变事件时刻", _test_clock_lod_invariance)
	_runner.add_test("骨架: 段长与旧骨架一致、关节表与姿态表同序", _test_skeleton)
	_runner.add_test("IK: 成熟口径两骨解经正运动学回算无误差", _test_two_bone_ik)
	_runner.add_test("IK: 位置型解段长恒定、可达域钳制、弯曲侧不翻", _test_position_ik)
	_runner.add_test("IK: 镜像缩放/软度/强度/距离钳制", _test_ik_engineering)
	_runner.add_test("过渡: 惯性化五次多项式端点与速度连续", _test_inertialization)
	_runner.add_test("步态: 匀速支撑期足底零滑移、腿可达、段长恒定", _test_no_foot_slide)
	_runner.add_test("步态: 起步首步不过跨且支撑腿不过伸", _test_first_step)
	_runner.add_test("步态: 急停不虚进步频、双脚落地并收成站距", _test_stop_settle)
	_runner.add_test("步态: 变速与折返全程支撑脚锁定", _test_speed_change_and_turn)
	_runner.add_test("步态: 行走有双支撑无腾空、跑步有腾空相", _test_double_support_and_flight)
	_runner.add_test("步态: 骨盆随步态起伏、重心向支撑脚偏移", _test_pelvis)
	_runner.add_test("步态: 双脚分开时髋受可达域钳制", _test_pelvis_reach)
	_runner.add_test("步态: 固定机位下足底仍相对地面锁定", _test_treadmill_ground_lock)
	_runner.add_test("台阶: 落点贴合新支撑面、骨盆限速", _test_step_ground)
	_runner.add_test("台阶: 落点扫描让整只脚站上踏面", _test_landing_scan)
	_runner.add_test("坡面: 脚掌沿踏面切向贴平", _test_slope_foot)
	_runner.add_test("腾空: 双脚离地、落地冲击压膝后恢复站立", _test_air_and_land)
	_runner.add_test("上肢: 手部 IK 到目标、肘朝身后、臂段长恒定", _test_hand_ik)
	_runner.add_test("上肢: 瞄准持杆 / 拉弓 / 举盾", _test_grips)
	_runner.add_test("上肢: 头部注视钳位并可取消", _test_look)
	_runner.add_test("分层: 上半身接管不动下肢、换姿无单帧跳变", _test_upper_layering)
	_runner.add_test("加性: 受击方向正确且弹簧回弹收敛", _test_hit_impulse)
	_runner.add_test("适配器: 旧 rig 骨角经正运动学回算闭合", _test_legacy_adapter)
	_runner.add_test("姿态: 确定性、无 NaN", _test_determinism)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _anim(name: String) -> Animation:
	return load("res://modules/stick_rig/animations/%s.tres" % name) as Animation


func _collect(clock, seconds: float, dt: float = DT) -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	var t := 0.0
	while t < seconds - 0.000001:
		for e in clock.advance(dt):
			all.append(e)
		t += dt
	return all


## 以速度段驱动求解器：moves = [[拍数, 速度, locomotion?], ...]（第三项缺省取参数）。
## 统计支撑期滑移、腿拉伸比、腾空 / 双支撑拍数、足音（带当拍快照）；
## observe(buf, x) 可逐拍观测。
func _drive(solver, moves: Array, locomotion: bool = true,
		ground: Callable = Callable(), observe: Callable = Callable()) -> Dictionary:
	if ground.is_valid():
		solver.set_ground_sampler(ground)
	solver.reset(0.0, float(ground.call(0.0)) if ground.is_valid() else 0.0)
	var x := 0.0
	var max_slip := 0.0
	var max_stretch := 0.0
	var planted_frames := 0
	var airborne := 0
	var double_support := 0
	var footsteps: Array = []
	var prev := {}
	var last = null
	for m in moves:
		for i in int(m[0]):
			x += float(m[1]) * DT
			var gy := float(ground.call(x)) if ground.is_valid() else 0.0
			var loco: bool = bool(m[2]) if (m as Array).size() > 2 else locomotion
			var buf = solver.step(DT, x, gy, loco, "walk", [])
			max_stretch = maxf(max_stretch, buf.max_leg_stretch())
			if buf.planted_foot_count() == 0:
				airborne += 1
			elif buf.planted_foot_count() == 2:
				double_support += 1
			for e in buf.events:
				if e["name"] == "Footstep":
					footsteps.append(buf)
			for k in buf.feet:
				var planted: bool = bool(buf.feet[k]["planted"])
				if planted and prev.has(k) and bool(prev[k]["planted"]):
					max_slip = maxf(max_slip,
							(buf.feet[k]["contact"] - prev[k]["contact"]).length())
					planted_frames += 1
				prev[k] = {"planted": planted, "contact": buf.feet[k]["contact"]}
			if observe.is_valid():
				observe.call(buf, x)
			last = buf
	return {"max_slip": max_slip, "max_stretch": max_stretch, "last": last,
			"planted_frames": planted_frames, "airborne": airborne,
			"double_support": double_support, "footsteps": footsteps, "x": x}


func _step_gap(buf) -> float:
	return absf((buf.feet["outer"]["contact"] as Vector2).x
			- (buf.feet["inner"]["contact"] as Vector2).x)


# ─────────────────────── 时钟与规格 ───────────────────────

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
	var a := _collect(mk.call(), 1.5, DT)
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


# ─────────────────────── 骨架与 IK ───────────────────────

func _test_skeleton() -> void:
	# 段长取旧骨架的整数名义项（姿态表烘焙口径），与旧 rest 向量的长度差在 0.25px 内
	var d: Dictionary = LegacySkeleton.SKELETON_DATA
	_runner.assert_approx(Vector2(float(d[3]["x"]), float(d[3]["y"])).length(),
			SkeletonScript.THIGH_LEN, 0.25, "大腿长 = 旧骨架骨 16→3")
	_runner.assert_approx(Vector2(float(d[4]["x"]), float(d[4]["y"])).length(),
			SkeletonScript.SHIN_LEN, 0.25, "小腿长 = 旧骨架骨 3→4")
	_runner.assert_approx(Vector2(float(d[1]["x"]), float(d[1]["y"])).length(),
			SkeletonScript.ARM_UPPER_LEN, 0.25, "大臂长 = 旧骨架骨 18→1")
	_runner.assert_approx(Vector2(float(d[2]["x"]), float(d[2]["y"])).length(),
			SkeletonScript.ARM_LOWER_LEN, 0.25, "小臂长 = 旧骨架骨 1→2")
	_runner.assert_gt(SkeletonScript.LEG_REACH, SkeletonScript.STAND_HIP_HEIGHT,
			"站立高度须在腿长之内（站立自带屈膝）")
	var table = PoseTableScript.new()
	_runner.assert_true(table.load_table(), "姿态表可加载")
	_runner.assert_equal(table.joints.size(), SkeletonScript.JOINT_COUNT, "关节数与姿态表一致")
	for i in SkeletonScript.JOINT_COUNT:
		_runner.assert_equal(table.joints[i], SkeletonScript.JOINT_NAMES[i],
				"关节顺序与姿态表一致")


func _test_two_bone_ik() -> void:
	var d: Dictionary = LegacySkeleton.SKELETON_DATA
	var v1 := Vector2(float(d[3]["x"]), float(d[3]["y"]))
	var v2 := Vector2(float(d[4]["x"]), float(d[4]["y"]))
	var root := Vector2.ZERO
	var max_d := v1.length() + v2.length() - 0.001
	for target in [Vector2(30, 120), Vector2(-20, 118), Vector2(45, 105), Vector2(0, 130)]:
		var ik := IKScript.solve(root, target, v1, v2, 1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
		var end := IKScript.forward_kinematics(root, float(ik["rot1"]), float(ik["rot2"]), v1, v2)
		var reach: Vector2 = ik["reach"]
		_runner.assert_lt((end - reach).length(), 0.002, "IK 解经 FK 回算须闭合")
	_runner.assert_gt(v1.length(), 60.0, "腿段长度来自 SKELETON_DATA")


func _test_position_ik() -> void:
	var root := Vector2.ZERO
	var target := Vector2(30.0, 120.0)
	var right := IKScript.solve_position(root, target, 66.0, 69.0, Vector2.RIGHT)
	var knee: Vector2 = right["joint"]
	_runner.assert_false(bool(right["limited"]), "可达目标不钳制")
	_runner.assert_approx(root.distance_to(knee), 66.0, 0.001, "大腿段长恒定")
	_runner.assert_approx(knee.distance_to(right["end"]), 69.0, 0.001, "小腿段长恒定")
	_runner.assert_approx((right["end"] as Vector2).distance_to(target), 0.0, 0.001, "末端到目标")
	_runner.assert_gt(knee.x, target.x * 66.0 / 135.0, "弯曲侧朝 +X 时膝在线的外侧")
	var left := IKScript.solve_position(root, target, 66.0, 69.0, Vector2.LEFT)
	_runner.assert_lt((left["joint"] as Vector2).x, target.x * 66.0 / 135.0,
			"弯曲侧朝 −X 时膝翻到另一侧")
	var far := IKScript.solve_position(root, Vector2(0.0, 400.0), 66.0, 69.0, Vector2.RIGHT)
	_runner.assert_true(bool(far["limited"]), "超出可达域须钳制")
	_runner.assert_approx(root.distance_to(far["end"]), 135.0 - 0.001, 0.01, "钳到全长减留量")
	_runner.assert_approx(root.distance_to(far["joint"]), 66.0, 0.001, "钳制后段长仍恒定")
	var near := IKScript.solve_position(root, Vector2(1.0, 1.0), 66.0, 69.0, Vector2.RIGHT)
	_runner.assert_true((near["joint"] as Vector2).is_finite(), "退化目标不得产生 NaN")
	_runner.assert_approx(root.distance_to(near["joint"]), 66.0, 0.001, "过近目标段长仍恒定")


func _test_ik_engineering() -> void:
	var d: Dictionary = LegacySkeleton.SKELETON_DATA
	var v1 := Vector2(float(d[3]["x"]), float(d[3]["y"]))
	var v2 := Vector2(float(d[4]["x"]), float(d[4]["y"]))
	var root := Vector2.ZERO
	var target := Vector2(30.0, 120.0)
	var max_d := v1.length() + v2.length() - 0.001
	var normal := IKScript.solve(root, target, v1, v2, 1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	var mirrored := IKScript.solve(root, target, v1, v2, -1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_false(is_equal_approx(float(normal["rot1"]), float(mirrored["rot1"])),
			"镜像朝向须改变弯曲符号（SoupIK scale_orient）")
	var soft := IKScript.solve(root, target, v1, v2, 1.0, false, 0.4, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_true(bool(soft["softened"]), "接近伸直时 softness 应生效防甩腿")
	var zero := IKScript.solve(root, target, v1, v2, 1.0, false, 0.0, 0.0, 0.7, -0.3, 0.0, max_d)
	_runner.assert_approx(float(zero["rot1"]), 0.7, 0.0001,
			"strength=0 时应保留当前角（K 帧可平滑接管）")
	var clamped := IKScript.solve(root, Vector2(0, 600), v1, v2,
			1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_approx(float(clamped["reach"].length()), max_d, 0.01,
			"超出腿长的目标须按 max_distance 钳制")
	var too_close := IKScript.solve(root, Vector2(0, 2), v1, v2,
			1.0, false, 0.0, 1.0, 0.0, 0.0, 0.0, max_d)
	_runner.assert_true(bool(too_close["straightened"]), "退化目标走拉直分支，不得产生 NaN")


func _test_inertialization() -> void:
	var current := {"upper_arm_inner": 1.0}
	var previous := {"upper_arm_inner": 0.9}
	var target := {"upper_arm_inner": 0.0}
	var i = InertialScript.new()
	i.begin(current, previous, target, DT, 0.3)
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
		var off: Dictionary = i.advance(DT)
		var v: float = float(off.get("upper_arm_inner", 0.0))
		if v < -0.0001:
			overshoot = true
		last = v
	_runner.assert_false(overshoot, "五次多项式不得越过目标（overshoot 保护）")
	_runner.assert_lt(absf(last), 0.001, "衰减末期偏移趋近 0")
	_runner.assert_false(i.is_active(), "衰减完毕后应自动结束，不再求值旧动作")


# ─────────────────────── 步态 ───────────────────────

func _test_no_foot_slide() -> void:
	var r := _drive(SolverScript.new(), [[180, 160.0]])
	_runner.assert_gt(float(r["planted_frames"]), 120, "应覆盖足够多的连续支撑帧")
	_runner.assert_lt(float(r["max_slip"]), 0.0001, "支撑期足底世界坐标必须锁定")
	_runner.assert_true(float(r["max_stretch"]) <= 1.0, "任一拍髋到踝不得超过腿长")
	var buf = r["last"]
	_runner.assert_true(buf.is_valid(), "姿态缓冲不得含 NaN/Inf")
	for base in [SkeletonScript.THIGH_OUTER, SkeletonScript.THIGH_INNER]:
		_runner.assert_approx(buf.joint(base).distance_to(buf.joint(base + 1)),
				SkeletonScript.THIGH_LEN, 0.01, "大腿段长恒定")
		_runner.assert_approx(buf.joint(base + 1).distance_to(buf.joint(base + 2)),
				SkeletonScript.SHIN_LEN, 0.01, "小腿段长恒定")
	_runner.assert_gt((r["footsteps"] as Array).size(), 6, "落地发足音事件")
	_runner.assert_gt(buf.planted_foot_count(), 0, "稳态行走至少一脚支撑")


func _test_first_step() -> void:
	var solver = SolverScript.new()
	var r := _drive(solver, [[180, 160.0]])
	var steps: Array = r["footsteps"]
	_runner.assert_gt(steps.size(), 6, "应有足够落步")
	var first: float = _step_gap(steps[0])
	var steady: float = _step_gap(steps[steps.size() - 1])
	# 旧实现起步固定是半个步幅的大跨（步幅 118 时 59px 起）；预测式落足的第一步
	# 落在稳态步长附近，支撑腿全程可达
	_runner.assert_true(first < 72.0,
			"起步首步不得是半个步幅的大跨（首步 %.1f / 稳态 %.1f）" % [first, steady])
	_runner.assert_true(float(r["max_stretch"]) <= 1.0, "起步过程支撑腿不得过伸")


func _test_stop_settle() -> void:
	var r := _drive(SolverScript.new(), [[60, 160.0], [60, 0.0, false]])
	_runner.assert_lt(float(r["max_slip"]), 0.0001, "急停过程支撑脚不打滑")
	_runner.assert_true(float(r["max_stretch"]) <= 1.0, "急停过程腿可达")
	var solver = SolverScript.new()
	solver.reset(0.0, 0.0)
	var x := 0.0
	for i in range(60):
		x += 160.0 * DT
		solver.step(DT, x, 0.0, true, "walk", [])
	var phase_at_stop: float = solver.gait.phase
	for i in range(60):
		solver.step(DT, x, 0.0, false, "idle", [])
	_runner.assert_approx(solver.gait.phase, phase_at_stop, 0.000001,
			"静止时步态相位不得虚进")
	var buf = solver.step(DT, x, 0.0, false, "idle", [])
	_runner.assert_equal(buf.planted_foot_count(), 2, "急停收步后双脚落地")
	_runner.assert_true(buf.is_valid(), "收步姿态有效")
	# 停稳后两脚成「一前一后一个站距」：后脚跟到前脚后方约 28px，不再是大弓步
	for k in ["outer", "inner"]:
		_runner.assert_lt(absf((buf.feet[k]["contact"] as Vector2).x - x), 45.0,
				"%s 脚须收回到身体附近" % k)
	var stance: float = _step_gap(buf)
	_runner.assert_true(stance > 10.0 and stance < 45.0,
			"停稳后两脚须成一个站距（实测 %.1f）" % stance)


func _test_speed_change_and_turn() -> void:
	var r := _drive(SolverScript.new(),
			[[60, 160.0], [40, 320.0], [40, 90.0], [80, -160.0], [60, 0.0]])
	_runner.assert_lt(float(r["max_slip"]), 0.0001, "变速与折返全程支撑脚不打滑")
	_runner.assert_true(float(r["max_stretch"]) <= 1.0, "变速与折返全程腿可达")
	_runner.assert_true(r["last"].is_valid(), "折返姿态无 NaN")


func _test_double_support_and_flight() -> void:
	var walk := _drive(SolverScript.new(), [[300, 160.0]])
	_runner.assert_gt(float(walk["double_support"]), 50, "行走须有双支撑拍")
	_runner.assert_equal(int(walk["airborne"]), 0, "行走不得双脚同时离地")
	var run := _drive(SolverScript.new(), [[300, 320.0]])
	_runner.assert_gt(float(run["airborne"]), 40, "跑步须有腾空拍")
	_runner.assert_lt(float(run["max_slip"]), 0.0001, "跑步支撑脚不打滑")
	_runner.assert_true(float(run["max_stretch"]) <= 1.0, "跑步腾空落地腿可达")


func _test_pelvis() -> void:
	# λ 捕获的是外层变量的副本，累计量须放进引用类型里
	var acc := {"min_hip": 999.0, "max_hip": 0.0, "max_shift": 0.0}
	var ob := func(buf, x: float):
		var hip: float = buf.pelvis_ground - buf.pelvis_position.y
		acc["min_hip"] = minf(acc["min_hip"], hip)
		acc["max_hip"] = maxf(acc["max_hip"], hip)
		acc["max_shift"] = maxf(acc["max_shift"], absf(buf.pelvis_position.x - x))
	_drive(SolverScript.new(), [[180, 160.0]], true, Callable(), ob)
	_runner.assert_gt(float(acc["max_hip"]) - float(acc["min_hip"]), 3.0,
			"行走时骨盆须有可见起伏")
	_runner.assert_gt(float(acc["max_shift"]), 0.5, "重心须向支撑脚偏移")


func _test_pelvis_reach() -> void:
	# 关掉蹬离（蹬离会让小腿变短、代偿可达域），双脚分开时髋只能靠降低来够到地
	var solver = SolverScript.new()
	solver.gait.toe_off_angle = 0.0
	var min_hip := 999.0
	var acc := {"min_hip": 999.0}
	var ob := func(buf, _x: float):
		acc["min_hip"] = minf(acc["min_hip"], buf.pelvis_ground - buf.pelvis_position.y)
	_drive(solver, [[180, 160.0]], true, Callable(), ob)
	min_hip = float(acc["min_hip"])
	_runner.assert_lt(min_hip, SkeletonScript.STAND_HIP_HEIGHT - 3.0,
			"双脚分开时髋须被可达域压低")
	_runner.assert_gt(min_hip, SkeletonScript.LEG_REACH * 0.9 - 1.0, "下蹲不深于屈膝舒适线")


func _test_treadmill_ground_lock() -> void:
	var solver = SolverScript.new()
	solver.reset(120.0, 274.0)
	var travel := 160.0 * DT
	var total := 0.0
	var max_slip := 0.0
	var stance_frames := 0
	var prev := {}
	for i in range(180):
		total += travel
		var buf = solver.step(DT, 120.0, 274.0, true, "walk", [], travel)
		_runner.assert_true(buf.is_valid(), "跑步机姿态有效")
		for k in buf.feet:
			# 相对地面坐标：屏幕接触点 + 地面已后退量
			var gx: float = float(buf.feet[k]["contact"].x) + total
			var planted: bool = bool(buf.feet[k]["planted"])
			if planted and prev.has(k) and bool(prev[k]["planted"]):
				max_slip = maxf(max_slip, absf(gx - float(prev[k]["gx"])))
				stance_frames += 1
			prev[k] = {"planted": planted, "gx": gx}
	_runner.assert_gt(stance_frames, 60, "应有足够连续支撑帧")
	_runner.assert_lt(max_slip, 0.0001, "固定机位下支撑脚不得相对地面打滑")


func _step_ground(x: float) -> float:
	return -24.0 if x >= 200.0 else 0.0


func _test_step_ground() -> void:
	var solver = SolverScript.new()
	solver.set_ground_sampler(Callable(self, "_step_ground"))
	solver.reset(0.0, 0.0)
	var x := 0.0
	var max_jump := 0.0
	var prev_g := 0.0
	var landed_high := false
	var buf = null
	for i in range(180):
		x += 160.0 * DT
		buf = solver.step(DT, x, _step_ground(x), true, "walk", [])
		max_jump = maxf(max_jump, absf(buf.pelvis_ground - prev_g))
		prev_g = buf.pelvis_ground
		for k in buf.feet:
			if bool(buf.feet[k]["planted"]) \
					and is_equal_approx(float(buf.feet[k]["contact"].y), -24.0):
				landed_high = true
	_runner.assert_gt(x, 400.0, "行程应跨过台阶")
	_runner.assert_lt(max_jump, solver.gait.max_ground_rate * DT + 0.001, "骨盆跨阶不得瞬移")
	_runner.assert_true(landed_high, "摆动脚须落在上一级台阶支撑面")
	_runner.assert_lt(absf(prev_g - (-24.0)), 1.0, "骨盆最终贴合新地面")
	_runner.assert_true(buf.max_leg_stretch() <= 1.0, "跨阶过程腿可达")


func _test_landing_scan() -> void:
	var solver = SolverScript.new()
	var gait = solver.gait
	gait.set_ground_sampler(Callable(self, "_step_ground"))
	gait.reset(0.0, 0.0)
	var straddle: Dictionary = gait.ground.landing_spot(197.0)
	_runner.assert_approx(float(straddle["x"]), 208.0, 0.001, "骑在棱上的落点整只脚上一级")
	_runner.assert_approx(float(straddle["y"]), -24.0, 0.001, "落点高度取上一级踏面")
	var on_tread: Dictionary = gait.ground.landing_spot(220.0)
	_runner.assert_approx(float(on_tread["x"]), 220.0, 0.001, "踏面内的落点不挪动")
	var flat: Dictionary = gait.ground.landing_spot(100.0)
	_runner.assert_approx(float(flat["y"]), 0.0, 0.001, "下级踏面落点")


func _slope_ground(x: float) -> float:
	return 0.3 * x


func _test_slope_foot() -> void:
	var solver = SolverScript.new()
	solver.set_ground_sampler(Callable(self, "_slope_ground"))
	solver.reset(0.0, 0.0)
	var x := 0.0
	var buf = null
	for i in range(150):
		x += 160.0 * DT
		buf = solver.step(DT, x, _slope_ground(x), true, "walk", [])
	var checked := 0
	for k in buf.feet:
		if not bool(buf.feet[k]["planted"]):
			continue
		checked += 1
		var contact: Vector2 = buf.feet[k]["contact"]
		var ankle: Vector2 = buf.feet[k]["ankle"]
		var toe: Vector2 = buf.feet[k]["toe"]
		_runner.assert_lt(absf(contact.y - _slope_ground(contact.x)), 0.01, "坡面支撑脚掌球贴地")
		_runner.assert_lt(absf(toe.y - _slope_ground(toe.x)), 1.5, "脚尖不插地也不悬空")
		if ankle.distance_to(contact) < 0.01:
			var want := Vector2(1.0, 0.3).normalized()
			_runner.assert_lt(absf(want.angle_to((toe - ankle).normalized())), 0.02,
					"平踩的脚掌沿坡面切向贴平")
	_runner.assert_gt(checked, 0, "应有支撑脚可查")


func _test_air_and_land() -> void:
	var solver = SolverScript.new()
	solver.reset(0.0, 0.0)
	for i in range(10):
		solver.step(DT, 0.0, 0.0, false, "idle", [])
	var air_ok := true
	for i in range(20):
		# 跳跃弧线：h = 60·sin(πt)，竖直速度（y 向下为正）= −dh/dt
		var h := 60.0 * sin(PI * float(i) / 20.0)
		var vy := -565.0 * cos(PI * float(i) / 20.0)
		solver.set_air(maxf(h, 2.0), vy)
		var buf = solver.step(DT, float(i) * 2.0, 0.0, true, "walk", [])
		if buf.vertical_state != CharacterPoseBuffer.AIRBORNE or buf.planted_foot_count() != 0:
			air_ok = false
	_runner.assert_true(air_ok, "腾空期双脚离地且不锁足")
	solver.set_air(0.0, 300.0)
	var min_hip := 999.0
	var landed := 0.0
	var last = null
	# 落地后原地站定：locomotion=false 是「站住」，不能再喂位移
	# （脚掌球锁定、脚不抬，髋会被越走越远的身体拖到地面）
	for i in range(90):
		last = solver.step(DT, 40.0, 0.0, false, "walk", [])
		landed = maxf(landed, float(last.constraints["land_strength"]))
		min_hip = minf(min_hip, last.pelvis_ground - last.pelvis_position.y)
	_runner.assert_gt(landed, 0.5, "落地须按冲击量记录")
	_runner.assert_lt(min_hip, SkeletonScript.STAND_HIP_HEIGHT - 4.0, "落地须压膝")
	_runner.assert_gt(min_hip, SkeletonScript.LEG_REACH * 0.9 - 1.0, "压膝不深于屈膝舒适线")
	_runner.assert_equal(last.planted_foot_count(), 2, "落地后恢复双脚站立")
	_runner.assert_approx(last.pelvis_ground - last.pelvis_position.y,
			SkeletonScript.STAND_HIP_HEIGHT, 1.5, "回弹后恢复站立高度")


func _stand(solver, ticks: int) -> void:
	for i in range(ticks):
		solver.step(DT, 0.0, 0.0, false, "idle", [])


func _test_hand_ik() -> void:
	var solver = SolverScript.new()
	solver.reset(0.0, 0.0)
	_stand(solver, 5)
	var target := Vector2(50.0, -170.0)
	solver.set_hand_target(UpperScript.INNER, target, 1.0)
	_stand(solver, 60)
	var buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	var shoulder: Vector2 = buf.to_world(buf.joint(SkeletonScript.UPPER_ARM_INNER))
	var elbow: Vector2 = buf.to_world(buf.joint(SkeletonScript.FOREARM_INNER))
	var hand: Vector2 = buf.constraints["hand_inner"]
	_runner.assert_lt(hand.distance_to(target), 0.5, "持械手须到 IK 目标")
	_runner.assert_approx(shoulder.distance_to(elbow), SkeletonScript.ARM_UPPER_LEN, 0.01,
			"大臂段长恒定")
	_runner.assert_approx(elbow.distance_to(hand), SkeletonScript.ARM_LOWER_LEN, 0.01,
			"小臂段长恒定")
	_runner.assert_gt((hand - shoulder).cross(elbow - shoulder) * buf.facing, 0.0,
			"肘须落在肩→腕连线的身后侧")
	solver.set_hand_target(UpperScript.INNER, target, 0.0)
	_stand(solver, 60)
	var rest = solver.step(DT, 0.0, 0.0, false, "idle", [])
	_runner.assert_gt((rest.constraints["hand_inner"] as Vector2).distance_to(target), 20.0,
			"取消目标后手回到体侧")


func _test_grips() -> void:
	var solver = SolverScript.new()
	solver.reset(0.0, 0.0)
	var aim := Vector2(1.0, 0.0)
	solver.set_grip(UpperScript.GRIP_SHAFT)
	solver.set_aim(aim)
	_stand(solver, 60)
	var buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	var shoulder: Vector2 = buf.to_world(buf.joint(SkeletonScript.UPPER_ARM_INNER))
	var main: Vector2 = buf.constraints["hand_inner"]
	var off: Vector2 = buf.constraints["hand_outer"]
	_runner.assert_lt(absf((main - shoulder).cross(aim)), 0.5, "主手在瞄准轴上")
	_runner.assert_lt(absf((off - shoulder).cross(aim)), 0.5, "副手在瞄准轴上")
	_runner.assert_gt(main.distance_to(shoulder), off.distance_to(shoulder),
			"双手沿杆身一前一后")
	_runner.assert_approx((buf.constraints["weapon_dir"] as Vector2).x, 1.0, 0.01,
			"武器轴跟随瞄准方向")

	solver.set_grip(UpperScript.GRIP_BOW)
	solver.set_bow_draw(1.0)
	_stand(solver, 60)
	buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	var bow: Vector2 = buf.constraints["hand_outer"]
	var string: Vector2 = buf.constraints["hand_inner"]
	_runner.assert_approx(bow.distance_to(buf.to_world(buf.joint(SkeletonScript.UPPER_ARM_OUTER))),
			(SkeletonScript.ARM_REACH - 4.0) * 0.94, 1.5, "持弓手沿瞄准轴伸到接近臂长")
	_runner.assert_approx(bow.distance_to(string), Vector2(46.0, 10.0).length(), 1.5,
			"拉满时两手沿轴拉开")
	_runner.assert_lt(string.x, bow.x, "拉弦手在弓的身后")

	solver.set_grip(UpperScript.GRIP_SHIELD)
	solver.set_aim(Vector2.ZERO)
	_stand(solver, 60)
	buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	var guard: Vector2 = buf.constraints["hand_outer"] \
			- buf.to_world(buf.joint(SkeletonScript.UPPER_ARM_OUTER))
	_runner.assert_lt(guard.distance_to(Vector2(34.0, 62.6)), 1.0, "举盾手在胸前偏前")


func _test_look() -> void:
	var solver = SolverScript.new()
	solver.breath_amp = 0.0   # look 度量头段绝对角，呼吸会让站立的头微微跟着躯干晃
	solver.reset(0.0, 0.0)
	solver.set_look_target(Vector2(-500.0, -400.0), 1.0)
	_stand(solver, 60)
	var buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	var look: float = float(buf.constraints["look"])
	_runner.assert_true(look < -0.3, "目标在身后上方时头向后仰")
	_runner.assert_true(absf(look) <= solver.upper.max_look + 0.01, "注视角须钳位")
	solver.set_look_target(Vector2.ZERO, 0.0)
	# 躯干链是欠阻尼弹簧（刚度 170 / 阻尼 16），慢模态 2 秒内才收干净
	_stand(solver, 150)
	buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	_runner.assert_lt(absf(float(buf.constraints["look"])), 0.01, "取消注视后头回正")


func _shifted_upper(dx: float, dy: float) -> PackedFloat32Array:
	var pose := PackedFloat32Array()
	pose.resize(SkeletonScript.CHANNELS)
	for j in range(SkeletonScript.LOWER_TORSO, SkeletonScript.WEAPON_HAND + 1):
		pose[j * 2] = dx * float(j)
		pose[j * 2 + 1] = dy
	return pose


func _test_upper_layering() -> void:
	var plain = SolverScript.new()
	var layered = SolverScript.new()
	for i in range(60):
		plain.step(DT, float(i) * 2.0, 0.0, true, "walk", [])
		layered.step(DT, float(i) * 2.0, 0.0, true, "walk", [])
	layered.set_upper_pose(_shifted_upper(1.0, -3.0), "a")
	var prev = null
	var max_jump := 0.0
	var a = null
	var b = null
	for i in range(60, 100):
		var x := float(i) * 2.0
		a = plain.step(DT, x, 0.0, true, "walk", [])
		b = layered.step(DT, x, 0.0, true, "walk", [])
		if i == 70:
			layered.set_upper_pose(_shifted_upper(-2.0, 4.0), "b")
		if i >= 69:
			max_jump = maxf(max_jump, b.joint(SkeletonScript.UPPER_TORSO)
					.distance_to(prev.joint(SkeletonScript.UPPER_TORSO)))
		prev = b
		for base in [SkeletonScript.THIGH_OUTER, SkeletonScript.THIGH_INNER]:
			for k in range(4):
				_runner.assert_approx(b.joints[(base + k) * 2], a.joints[(base + k) * 2], 0.0001,
						"上半身接管不得改动下肢")
	# 不做惯性化时两份姿态的差是 14px；惯性化后换姿当拍只剩行走本身的逐拍位移
	_runner.assert_lt(max_jump, 8.0, "换姿当拍不得出现单帧姿态跳变（惯性化）")
	var upper_gap: float = (b.joint(SkeletonScript.UPPER_TORSO)
			- (a.joint(SkeletonScript.HIP) + Vector2(-8.0, 4.0))).length()
	_runner.assert_lt(upper_gap, 4.0, "稳态后上半身贴合接管姿态（按髋重新锚定，叠着落地回弹）")


func _test_hit_impulse() -> void:
	var solver = SolverScript.new()
	solver.breath_amp = 0.0   # 呼吸会让弹簧链一直追一个动目标，这里只看受击回弹
	solver.reset(0.0, 0.0)
	_stand(solver, 10)
	solver.notify_hit(Vector2(-1.0, 0.0), 1.0)
	var min_dx := 0.0
	for i in range(24):
		var buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
		min_dx = minf(min_dx, buf.joint(SkeletonScript.UPPER_TORSO).x
				- buf.joint(SkeletonScript.HIP).x)
	_runner.assert_lt(min_dx, -3.0, "正面受击（被往后推）躯干须后仰")
	_stand(solver, 120)
	var buf = solver.step(DT, 0.0, 0.0, false, "idle", [])
	_runner.assert_lt(absf(buf.joint(SkeletonScript.UPPER_TORSO).x
			- buf.joint(SkeletonScript.HIP).x), 0.3, "回弹后躯干回正")
	_runner.assert_true(solver.upper._torso.is_settled(), "弹簧链须收敛")


func _test_legacy_adapter() -> void:
	var solver = SolverScript.new()
	solver.reset(0.0, 0.0)
	var x := 0.0
	var buf = null
	for i in range(40):
		x += 160.0 * DT
		buf = solver.step(DT, x, 0.0, true, "walk", [])
	var rots: Dictionary = buf.to_bone_rotations()
	var d: Dictionary = LegacySkeleton.SKELETON_DATA
	# 链：[起点关节, [(骨名, 旧子骨 id, 新子关节)…], 起始累计旋转的骨名…]
	var chains := [
		[SkeletonScript.HIP, [["thigh_outer", 3, SkeletonScript.SHIN_OUTER],
				["shin_outer", 4, SkeletonScript.FOOT_OUTER],
				["foot_outer", 5, SkeletonScript.TOE_OUTER]], []],
		[SkeletonScript.HIP, [["thigh_inner", 11, SkeletonScript.SHIN_INNER],
				["shin_inner", 12, SkeletonScript.FOOT_INNER],
				["foot_inner", 13, SkeletonScript.TOE_INNER]], []],
		[SkeletonScript.LOWER_TORSO, [["lower_torso", 22, SkeletonScript.CHEST_MID],
				["chest_mid", 7, SkeletonScript.UPPER_TORSO],
				["upper_torso", 9, SkeletonScript.NECK]], []],
		[SkeletonScript.UPPER_ARM_OUTER, [["upper_arm_outer", 1, SkeletonScript.FOREARM_OUTER],
				["forearm_outer", 2, SkeletonScript.HAND_OUTER]],
				["lower_torso", "chest_mid", "upper_torso"]],
		[SkeletonScript.UPPER_ARM_INNER, [["upper_arm_inner", 14, SkeletonScript.FOREARM_INNER],
				["forearm_inner", 15, SkeletonScript.HAND_INNER]],
				["lower_torso", "chest_mid", "upper_torso"]],
	]
	for c in chains:
		# 方向只看姿态自己的父子关节，不受新旧骨长的取整差影响
		var parent: int = c[0]
		var acc := 0.0
		for anc in c[2]:
			acc += float(rots[anc])
		for seg in c[1]:
			acc += float(rots[seg[0]])
			var rest: Vector2 = Vector2(float(d[seg[1]]["x"]), float(d[seg[1]]["y"]))
			var want: Vector2 = (buf.joint(seg[2]) - buf.joint(parent)).normalized()
			_runner.assert_lt(absf(want.angle_to(rest.rotated(acc))), 0.00001,
					"%s 段方向须与新姿态一致" % seg[0])
			parent = seg[2]


func _test_determinism() -> void:
	var a := _drive(SolverScript.new(), [[120, 160.0], [60, 0.0]], false)
	var b := _drive(SolverScript.new(), [[120, 160.0], [60, 0.0]], false)
	var ja: PackedFloat32Array = a["last"].joints
	var jb: PackedFloat32Array = b["last"].joints
	_runner.assert_equal(ja.size(), jb.size(), "关节数一致")
	for k in ja.size():
		_runner.assert_approx(ja[k], jb[k], 0.000001, "同输入序列姿态必须逐位相同")
	_runner.assert_true(a["last"].is_valid(), "无 NaN/Inf")
