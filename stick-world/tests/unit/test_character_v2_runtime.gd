extends Node
## 单元测试：角色 V2 运行时（姿态表 / SoA / 固定步内核 / 单一绘制后端）。
##
## 锁定重做后的硬约束：
##   · 姿态表来自程序化基元 + IK，绝不 FK 搬运旧 .tres
##   · 旧资源只贡献 length / loop / events，命中时刻不漂移
##   · 单位无节点、姿态唯一缓冲、确定性可复现
##   · 脚掌按踏面法线水平贴地；步频与移动速度匹配

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const PoseTable := preload("res://modules/character/scripts/character_pose_table.gd")
const SoA := preload("res://modules/character/scripts/character_soa.gd")
const Kernel := preload("res://modules/character/scripts/character_kernel.gd")
const BatchRender := preload("res://modules/character/scripts/character_batch_render.gd")

var _runner: TestRunner
var _table = null


func _ready() -> void:
	_runner = TestRunner.new()
	_table = PoseTable.new()
	var loaded: bool = _table.load_table()
	_runner.add_test("姿态表: 加载成功且动作覆盖全部可见行为",
			_test_table_loaded.bind(loaded))
	_runner.add_test("姿态表: 旧 K 帧只作契约，姿态全部程序化生成", _test_source_policy)
	_runner.add_test("姿态表: 无 NaN、通道数一致", _test_finite)
	_runner.add_test("姿态表: 循环动作首尾闭合", _test_loop_closure)
	_runner.add_test("运动学: 支撑脚掌水平贴地", _test_foot_flat)
	_runner.add_test("运动学: 膝向前弯、肘向后弯，不得反曲", _test_bend_direction)
	_runner.add_test("SoA: 1024 单位连续内存、intent 可写", _test_soa)
	_runner.add_test("内核: 固定步确定性可复现", _test_determinism)
	_runner.add_test("内核: 命中事件绝对时刻不漂移且不重不漏", _test_events)
	_runner.add_test("内核: 步频与实际速度匹配", _test_phase_rate)
	_runner.add_test("内核: 单次动作结束后回落基础态", _test_oneshot_fallback)
	_runner.add_test("内核: LOD0 移动单位可被运动学钩子整份接管 pose", _test_locomotion_hook)
	_runner.add_test("渲染: 全部单位共用单一 CanvasItem", _test_single_canvas_item)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _new_kernel(cap: int):
	var s = SoA.new(cap)
	var k = Kernel.new()
	k.setup(_table, s)
	return {"soa": s, "kernel": k}


func _test_table_loaded(loaded: bool) -> void:
	_runner.assert_true(loaded, "姿态表应加载成功: " + str(_table.load_error))
	_runner.assert_gt(_table.action_count(), 60, "应覆盖全部 60+ 可见行为")
	for n in ["idle", "walk", "run", "attack", "attack_spear", "attack_bow_hold",
			"block", "hit_front", "hit_back", "dead", "build", "walk_carry",
			"work_hammer", "work_shake", "work_stir", "v2_walk", "v2_attack"]:
		_runner.assert_true(_table.has_action(n), "应含动作 " + n)


func _test_source_policy() -> void:
	for i in _table.action_count():
		var src: String = _table.source_of(i)
		_runner.assert_false(src == "tres_fk",
				"禁止 FK 搬运旧 K 帧: " + _table.action_name(i))
		_runner.assert_true(src.begins_with("procedural:") or src == "ai_keyed_ik",
				"姿态须来自语义基元或 AI K 帧: " + src)
	# 契约仍来自旧资源：attack 时长/事件不变
	var legacy: Animation = load("res://modules/stick_rig/animations/attack.tres") as Animation
	_runner.assert_approx(_table.length_of(_table.action_id("attack")),
			legacy.length, 0.0001, "时长须沿用旧资源契约")
	_runner.assert_equal(_table.events_of(_table.action_id("attack")).size(),
			(legacy.get_meta("anim_events", []) as Array).size(), "事件条目数不变")


func _test_finite() -> void:
	_runner.assert_false(_table.has_non_finite(), "姿态表不得含 NaN/Inf")
	var buf := PackedFloat32Array()
	buf.resize(_table.channels)
	_table.sample(_table.action_id("walk"), 0.3, buf, 0)
	for v in buf:
		_runner.assert_true(is_finite(v), "采样值须有限")


func _test_loop_closure() -> void:
	for n in ["walk", "run", "idle", "v2_walk", "work_hammer", "work_shake",
			"work_stir"]:
		var err: float = _table.loop_closure_error(n)
		_runner.assert_true(err >= 0.0, "应有闭环数据: " + n)
		_runner.assert_lt(err, 0.11, "%s 循环首尾须闭合(误差 %.3f)" % [n, err])


func _test_foot_flat() -> void:
	var frames: Array = (_table._actions["walk"] as Dictionary)["frames"] as Array
	var j: Array = _table.joints
	var ia: int = j.find("foot_outer")
	var it: int = j.find("toe_outer")
	var checked := 0
	for fr in frames:
		var p: PackedFloat32Array = fr as PackedFloat32Array
		if absf(p[ia * 2 + 1] - 131.0) < 0.2:
			_runner.assert_lt(absf(p[ia * 2 + 1] - p[it * 2 + 1]), 0.11,
					"支撑脚掌面须水平（toe.y == ankle.y）")
			_runner.assert_gt(absf(p[it * 2] - p[ia * 2]), 5.0,
					"脚掌须有长度，不能退化成点")
			checked += 1
	_runner.assert_gt(checked, 5, "应检到多个支撑帧")


func _test_bend_direction() -> void:
	var j: Array = _table.joints
	var ia_s: int = j.find("upper_arm_outer")
	var ia_e: int = j.find("forearm_outer")
	var ia_w: int = j.find("hand_outer")
	var i_h: int = j.find("hip")
	var i_k: int = j.find("shin_outer")
	var i_a: int = j.find("foot_outer")
	for action in ["walk", "attack", "work_hammer"]:
		var frames: Array = (_table._actions[action] as Dictionary)["frames"] as Array
		var arms: int = 0
		var legs: int = 0
		for fr in frames:
			var p: PackedFloat32Array = fr as PackedFloat32Array
			var shoulder := Vector2(p[ia_s * 2], p[ia_s * 2 + 1])
			var wrist := Vector2(p[ia_w * 2], p[ia_w * 2 + 1])
			var elbow := Vector2(p[ia_e * 2], p[ia_e * 2 + 1])
			var arm: Vector2 = wrist - shoulder
			if arm.y > 5.0:
				var ae: Vector2 = elbow - shoulder
				var arm_side: float = arm.x * ae.y - arm.y * ae.x
				_runner.assert_gt(arm_side, 1.0,
						"%s 肘须落在肩→腕连线后侧（不得反曲）" % action)
				arms += 1
			var hip := Vector2(p[i_h * 2], p[i_h * 2 + 1])
			var ankle := Vector2(p[i_a * 2], p[i_a * 2 + 1])
			var knee := Vector2(p[i_k * 2], p[i_k * 2 + 1])
			var leg: Vector2 = ankle - hip
			if leg.y > 5.0:
				var hk: Vector2 = knee - hip
				var leg_side: float = leg.x * hk.y - leg.y * hk.x
				_runner.assert_lt(leg_side, -1.0,
						"%s 膝须落在髋→踝连线前侧（正曲）" % action)
				legs += 1
		_runner.assert_gt(arms, 5, "%s 应检到多个上肢帧" % action)
		_runner.assert_gt(legs, 5, "%s 应检到多个下肢帧" % action)


func _test_soa() -> void:
	var s = SoA.new(1024)
	for i in 1024:
		var u: int = s.spawn(float(i), 300.0, 1, 1.0, i % 3, float(i), 0.0)
		_runner.assert_equal(u, i, "spawn 索引连续")
	_runner.assert_equal(s.count, 1024, "容量应装满")
	_runner.assert_equal(s.spawn(0.0, 0.0, 0), -1, "超容量应拒绝")
	s.set_action(7, 3, true)
	_runner.assert_equal(s.action_id[7], 3, "intent 可写")
	_runner.assert_equal(s.base_action[7], -1, "hold_last 不回落")
	s.set_motion(7, 123.0, 320.0)
	_runner.assert_equal(s.speed[7], 320.0, "速度可写")


func _test_determinism() -> void:
	var a : Dictionary = _new_kernel(2)
	var b : Dictionary = _new_kernel(2)
	for pair in [a, b]:
		var s = pair["soa"]
		var k = pair["kernel"]
		s.spawn(0.0, 300.0, _table.action_id("walk"), 1.0, 0, 3.0, 0.0)
		s.speed[0] = 160.0
		for _i in 90:
			k.tick_once()
	var pa: PackedFloat32Array = a["kernel"].pose
	var pb: PackedFloat32Array = b["kernel"].pose
	_runner.assert_equal(pa.size(), pb.size(), "缓冲尺寸一致")
	var max_diff := 0.0
	for i in pa.size():
		max_diff = maxf(max_diff, absf(pa[i] - pb[i]))
	_runner.assert_lt(max_diff, 0.00001, "相同输入须得到逐位相同姿态")


func _test_events() -> void:
	var p : Dictionary = _new_kernel(1)
	var s = p["soa"]
	var k = p["kernel"]
	var id: int = _table.action_id("attack")
	s.spawn(0.0, 300.0, id, 1.0, 0, 0.0, 0.0)
	s.set_action(0, id, true)
	for _i in 200:
		k.tick_once()
	var hits: Array[Dictionary] = []
	for e in k.events_fired:
		if str(e["name"]) == "Hit":
			hits.append(e)
	_runner.assert_equal(hits.size(), 1, "Hit 只发一次，不重不漏")
	if hits.size() == 1:
		var legacy: Animation = load("res://modules/stick_rig/animations/attack.tres") as Animation
		var want := 1.0
		for e in (legacy.get_meta("anim_events", []) as Array):
			if str((e as Dictionary).get("name", "")) == "Hit":
				want = float((e as Dictionary).get("time", 0.0))
		_runner.assert_approx(float(hits[0]["time"]), want, 0.0001,
				"命中绝对时刻须与旧契约一致")


func _test_phase_rate() -> void:
	var slow : Dictionary = _new_kernel(1)
	var fast : Dictionary = _new_kernel(1)
	for pair in [slow, fast]:
		pair["soa"].spawn(0.0, 300.0, _table.action_id("walk"), 1.0, 0, 0.0, 0.0)
	slow["soa"].speed[0] = 80.0
	fast["soa"].speed[0] = 160.0
	for _i in 30:
		slow["kernel"].tick_once()
		fast["kernel"].tick_once()
	var ps: float = float(slow["soa"].phase[0])
	var pf: float = float(fast["soa"].phase[0])
	_runner.assert_gt(ps, 0.0, "慢速也须推进相位")
	_runner.assert_true(pf > ps * 1.4,
			"两倍速度应推进约两倍相位 (%.3f vs %.3f)" % [pf, ps])


func _test_oneshot_fallback() -> void:
	var p : Dictionary = _new_kernel(1)
	var s = p["soa"]
	var k = p["kernel"]
	var walk: int = _table.action_id("walk")
	s.spawn(0.0, 300.0, walk, 1.0, 0, 0.0, 0.0)
	s.set_action(0, _table.action_id("attack"), false)
	s.speed[0] = 0.0
	for _i in 120:
		k.tick_once()
	_runner.assert_equal(s.action_id[0], walk, "单次动作结束应回落基础态")


## 内核钩子契约：LOD0 移动动作每拍调用，钩子写入的 pose 原样保留（表采样
## 在钩子之前、不覆盖钩子输出）；非移动动作与远景 LOD 不调用。
func _test_locomotion_hook() -> void:
	var soa = SoA.new(4)
	var act: int = _table.action_id("walk")
	var u_near: int = soa.spawn(0.0, 131.0, act, 1.0, 0)
	var u_far: int = soa.spawn(0.0, 131.0, act, 1.0, 2)
	soa.set_motion(u_near, 0.0, 160.0)
	soa.set_motion(u_far, 0.0, 160.0)
	var k = Kernel.new()
	k.setup(_table, soa)
	var calls := {"n": 0}
	k.locomotion_hook = func(i: int, _id: int, _dt: float):
		calls["n"] += 1
		var ch: int = int(_table.channels)
		for c in ch:
			k.pose[i * ch + c] = 1.5
	k.tick_once()
	_runner.assert_equal(int(calls["n"]), 1, "只有 LOD0 单位调用钩子")
	_runner.assert_approx(k.pose[0], 1.5, 0.0001, "钩子写入的姿态不得被表采样覆盖")
	soa.set_action(u_near, _table.action_id("idle"))
	var before: int = int(calls["n"])
	k.tick_once()
	_runner.assert_equal(int(calls["n"]), before, "非移动动作不走运动学钩子")


func _test_single_canvas_item() -> void:
	var p : Dictionary = _new_kernel(8)
	var s = p["soa"]
	for i in 8:
		s.spawn(float(i) * 80.0, 300.0, _table.action_id("walk"), 1.0, 0, float(i), 0.0)
		s.speed[i] = 160.0
	p["kernel"].tick_once()
	var r: Node2D = BatchRender.new()
	r.kernel = p["kernel"]
	_runner.assert_equal(r.get_child_count(), 0, "渲染后端不得为单位创建子节点")
	_runner.assert_equal(s.count, 8, "8 个单位仍是纯数据")
	r.free()
