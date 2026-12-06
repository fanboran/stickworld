class_name CharacterPoseSolver
extends RefCounted
## 程序化姿态求值器：按固定顺序编排整套运动学，输出唯一 PoseBuffer。
##
## 求值顺序（角色动作架构 §四）：
##   1 基础：步态相位只由位移积分（CharacterGait）
##   2 过渡：上半身动作切换走惯性化（CharacterInertialization）
##   3 下肢与地面：落足预测、足底锁定、蹬离、骨盆可达域（CharacterGait）
##   4 上肢与道具：躯干链、手部 IK 目标、瞄准、持械、注视（CharacterUpperBody）
##   5 加性：前倾 / 加速度、呼吸、受击弹簧链、落地回弹
##   6 输出：关节坐标 → PoseBuffer；渲染后端只读
##
## 与旧 procedural_overlay 的区别：旧实现是「AnimationTree 播完后再覆写几根骨骼」，
## 脚是否打滑无人负责；本实现的整套姿态由约束求出来——不创建物理刚体、不跑修改器栈，
## 按 LOD 降频即可。行为层只发意图（位移、朝向、腾空、握持、瞄准、注视、受击）。

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")
const PoseBuffer := preload("res://modules/stick_rig/scripts/character/character_pose_buffer.gd")
const Inertial := preload("res://modules/stick_rig/scripts/character/character_inertialization.gd")
const Gait := preload("res://modules/stick_rig/scripts/character/character_gait.gd")
const UpperBody := preload("res://modules/stick_rig/scripts/character/character_upper_body.gd")

const TAU := 6.2831853
## 上半身关节区间：分层接管与惯性化只作用在这段通道上（下肢恒由步态给）
const UPPER_FIRST := Skeleton.LOWER_TORSO
const UPPER_LAST := Skeleton.WEAPON_HAND

# ── 加性层参数 ──
## 前倾 = 速度项 + 加速度项（急起前倾、急停后仰），面朝系弧度
var lean_gain := 0.00042
var accel_lean_gain := 0.00030
var lean_max := 0.26
var breath_amp := 0.021
var transition_duration := 0.22
var weight_smooth_time := 0.08

var pose_time := 0.0
var frame_stamp := 0
var gait = Gait.new()
var upper = UpperBody.new()
var _lean := 0.0
var _prev_vel := 0.0
var _inertial = Inertial.new()
var _pending_blend := false
## 上半身分层接管：外部姿态（局部关节坐标）+ 其来源键；键变化触发惯性化
var _upper_pose := PackedFloat32Array()
var _upper_key := ""
var _upper_w_in := 0.0
var _upper_weight := 0.0
## 最近两拍的最终输出（惯性化取初速度用）
var _final_prev := PackedFloat32Array()
var _final_prev2 := PackedFloat32Array()


## 地面采样器：输入世界 x，输出脚底世界 y（y 向下为正）或 {height, normal}。
func set_ground_sampler(fn: Callable) -> void:
	gait.set_ground_sampler(fn)


func reset(world_x: float, ground_y: float) -> void:
	pose_time = 0.0
	frame_stamp = 0
	_lean = 0.0
	_prev_vel = 0.0
	_inertial.clear()
	_pending_blend = false
	_final_prev = PackedFloat32Array()
	_final_prev2 = PackedFloat32Array()
	upper.reset()
	gait.reset(world_x, ground_y)


## 朝向由行为层给定（倒退、侧移时身体朝向与位移方向脱钩）；auto = 按位移方向自动翻转。
func set_facing(value: float, p_auto: bool = false) -> void:
	gait.auto_facing = p_auto
	if not p_auto:
		gait.facing = signf(value) if value != 0.0 else 1.0


func set_air(height: float, vy: float) -> void:
	gait.set_air(height, vy)


## ── 上肢与道具约束（转发 CharacterUpperBody）──
func set_grip(mode: String) -> void:
	upper.grip = mode


func set_aim(world_dir: Vector2) -> void:
	upper.aim = world_dir


func set_bow_draw(d: float) -> void:
	upper.bow_draw = clampf(d, 0.0, 1.0)


func set_hand_target(side: int, world: Vector2, weight: float = 1.0) -> void:
	upper.set_hand_target(side, world, weight)


func set_look_target(world: Vector2, weight: float = 1.0) -> void:
	upper.set_look_target(world, weight)


## 受击 / 推撞：冲量（世界方向 × 强度）先推髋，躯干链与手弹性跟随。
func notify_hit(world_impulse: Vector2, strength: float = 1.0) -> void:
	upper.apply_impulse(world_impulse, strength)
	gait.pelvis_shift += world_impulse.x * strength * 4.0


## 上半身分层接管：给一份局部关节坐标（姿态表动作的上半身），下肢继续走步态，
## 躯干链的加性偏移照叠。key 标记来源，换 key 时用惯性化抹平两份姿态的跳变；
## 传空数组 = 取消接管。
func set_upper_pose(joints: PackedFloat32Array, key: String = "", weight: float = 1.0) -> void:
	if joints.size() < Skeleton.CHANNELS:
		_upper_pose = PackedFloat32Array()
		_upper_key = ""
		_upper_w_in = 0.0
		return
	if key != _upper_key and _upper_weight > 0.5:
		_pending_blend = true
	_upper_key = key
	_upper_pose = joints.duplicate()
	_upper_w_in = clampf(weight, 0.0, 1.0)


## 主入口：每固定步一次。locomotion=false 时收步站立；travel 非空 = 跑步机模式
## （角色世界 x 不变、地面后退，审查台用）。events 是动作时间线本拍已发出的事件，
## 原样并入输出，足音等步态事件追加其后。
func step(dt: float, world_x: float, ground_y: float, locomotion: bool,
		action_id: String, events: Array, travel: float = NAN) -> CharacterPoseBuffer:
	if not gait.is_initialized():
		reset(world_x, ground_y)
	pose_time += dt
	frame_stamp += 1
	var buf := PoseBuffer.new()
	var facing_before: float = gait.facing
	var foot_events: Array = gait.step(dt, world_x, ground_y, locomotion, travel)
	if not is_equal_approx(facing_before, gait.facing):
		_inertial.clear()   # 左右镜像是约定俗成的瞬切，不做「内外翻面」的混合
	buf.action_id = action_id
	buf.phase = gait.phase
	buf.frame_stamp = frame_stamp
	buf.facing = gait.facing
	buf.pelvis_position = gait.pelvis
	buf.pelvis_ground = gait.pelvis_ground
	buf.vertical_state = gait.vertical_state
	buf.origin = Vector2(world_x, gait.pelvis_ground - gait.air_height
			- Skeleton.STAND_HIP_HEIGHT)
	buf.events = events.duplicate(true)
	for e in foot_events:
		(e as Dictionary)["t"] = pose_time
		buf.events.append(e)
	_compose_lower(buf)
	var ctx := _upper_context(dt)
	var solved: Dictionary = upper.solve(dt, ctx, buf)
	_apply_upper_override(buf, solved["torso_offset"], dt)
	if _pending_blend:
		_begin_upper_blend(dt, buf)
	if _inertial.is_active():
		_apply_inertial(dt, buf)
	_final_prev2 = _final_prev
	_final_prev = buf.joints.duplicate()
	buf.feet = {
		"outer": _foot_snapshot(gait.foot(Gait.OUTER)),
		"inner": _foot_snapshot(gait.foot(Gait.INNER)),
	}
	buf.constraints["land_strength"] = gait.land_strength
	return buf


func _foot_snapshot(f) -> Dictionary:
	return {"contact": f.contact, "ankle": f.ankle, "toe": f.toe, "knee": f.knee,
			"planted": f.planted, "swing_u": f.u}


func _compose_lower(buf: CharacterPoseBuffer) -> void:
	buf.set_joint(Skeleton.HIP, buf.to_local(gait.pelvis))
	buf.set_joint(Skeleton.SPINE_ROOT, buf.joint(Skeleton.HIP))
	for i in 2:
		var f = gait.foot(i)
		var base: int = Skeleton.THIGH_OUTER if i == Gait.OUTER else Skeleton.THIGH_INNER
		buf.set_joint(base, buf.joint(Skeleton.HIP))
		buf.set_joint(base + 1, buf.to_local(f.knee))
		buf.set_joint(base + 2, buf.to_local(f.ankle))
		buf.set_joint(base + 3, buf.to_local(f.toe))


## 加性层输入：前倾（速度 + 加速度）、呼吸、落地冲击量。
func _upper_context(dt: float) -> Dictionary:
	var accel: float = (gait.vel - _prev_vel) / maxf(dt, 0.00001)
	_prev_vel = gait.vel
	var forward_v: float = gait.vel * gait.facing
	var lean_target := clampf(forward_v * lean_gain
			+ clampf(accel, -600.0, 600.0) * gait.facing * accel_lean_gain,
			-lean_max, lean_max)
	if gait.vertical_state == Gait.AIRBORNE:
		lean_target *= 0.3
	_lean = lerpf(_lean, lean_target, clampf(dt * 6.0, 0.0, 1.0))
	var breath := sin(pose_time * TAU * 0.33) * breath_amp if not gait.moving else 0.0
	return {
		"pelvis": gait.pelvis, "facing": gait.facing, "lean": _lean,
		"phase": gait.phase, "run_blend": gait.run_blend, "moving": gait.moving,
		"breath": breath, "land": gait.land_strength,
	}


func _apply_upper_override(buf: CharacterPoseBuffer, torso_offset: PackedFloat32Array,
	 dt: float) -> void:
	_upper_weight += ((_upper_w_in if not _upper_pose.is_empty() else 0.0) - _upper_weight) \
			* (1.0 - exp(-dt / weight_smooth_time))
	if _upper_weight <= 0.001:
		return
	# 按髋重新锚定：表姿态的上半身跟着本求值器的骨盆走
	var my_hip := buf.joint(Skeleton.HIP)
	var table_hip := Vector2(_upper_pose[0], _upper_pose[1])
	for j in range(UPPER_FIRST, UPPER_LAST + 1):
		var dst := Vector2(_upper_pose[j * 2], _upper_pose[j * 2 + 1]) - table_hip + my_hip
		var k := UpperBody.TORSO_JOINTS.find(j)
		if k >= 0:
			dst += Vector2(torso_offset[k * 2], torso_offset[k * 2 + 1])
		buf.set_joint(j, buf.joint(j).lerp(dst, _upper_weight))


## 上半身换姿：以上两拍的输出为起点做惯性化，新姿态逐拍衰减偏移追上。
func _begin_upper_blend(dt: float, buf: CharacterPoseBuffer) -> void:
	_pending_blend = false
	if _final_prev.size() != Skeleton.CHANNELS \
			or _final_prev2.size() != Skeleton.CHANNELS:
		return
	var cur := {}
	var prev := {}
	var dst := {}
	for j in range(UPPER_FIRST, UPPER_LAST + 1):
		var a := Vector2(_final_prev[j * 2], _final_prev[j * 2 + 1])
		var b := Vector2(_final_prev2[j * 2], _final_prev2[j * 2 + 1])
		var c := buf.joint(j)
		cur["%d.x" % j] = a.x
		cur["%d.y" % j] = a.y
		prev["%d.x" % j] = b.x
		prev["%d.y" % j] = b.y
		dst["%d.x" % j] = c.x
		dst["%d.y" % j] = c.y
	_inertial.begin(cur, prev, dst, dt, transition_duration)


func _apply_inertial(dt: float, buf: CharacterPoseBuffer) -> void:
	var offsets: Dictionary = _inertial.advance(dt)
	for j in range(UPPER_FIRST, UPPER_LAST + 1):
		var p := buf.joint(j)
		buf.set_joint(j, p + Vector2(float(offsets.get("%d.x" % j, 0.0)),
				float(offsets.get("%d.y" % j, 0.0))))
