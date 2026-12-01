class_name CharacterPoseSolver
extends RefCounted
## 程序化姿态求值器：解析式步态 + 两骨 IK + 足底锁定 + 台阶 + 加性层。
##
## 与旧 procedural_overlay 的区别：
##   · 旧实现是「AnimationTree 播完后再覆写几根骨骼」，姿态仍由 K 帧决定，
##     脚是否打滑无人负责，且每帧 notify_pose_dirty()。
##   · 本实现由**累计位移**积分步态相位（不再按 speed_scale 猜步频），
##     支撑期把足底锁在世界坐标，摆动期沿弧线送到地面采样给出的落点，
##     再用解析两骨 IK 反解关节角；骨盆按两脚支撑面平滑升降。
##   · 不创建物理刚体、不跑修改器栈，按 LOD 降频即可；输出唯一 PoseBuffer。

const SKELETON_SCRIPT := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")
const PoseBuffer := preload("res://modules/stick_rig/scripts/character/character_pose_buffer.gd")
const TwoBoneIK := preload("res://modules/stick_rig/scripts/character/character_two_bone_ik.gd")
const Inertial := preload("res://modules/stick_rig/scripts/character/character_inertialization.gd")

const TAU := 6.2831853
const STANCE_RATIO := 0.5
const MAX_REACH_EPS := 0.001

## 步态/身体参数（rig px；腿段向量一律从 SKELETON_DATA 读，不复制常量）
var stride_length: float = 118.0     ## 一个完整步态周期的水平位移
var pelvis_height: float = 128.0
var stance_width: float = 18.0
var step_lift: float = 21.0
var ground_track_rate: float = 11.0
var max_ground_rate: float = 360.0   ## 骨盆跟随地面的最大速度，跨阶不瞬移
var bend_sign: float = -1.0
var breath_amp: float = 0.021        ## rad
var lean_gain: float = 0.00055       ## rad per (px/s)
## ── 成熟 IK 口径（SoupIK / Godot SkeletonModification2DTwoBoneIK）──
var scale_orient: float = 1.0         ## sign(det(global_transform))，镜像朝向填 -1
var flip_bend: bool = false
var ik_softness: float = 0.12         ## 接近伸直时减速，防甩腿
var ik_strength: float = 1.0          ## K 帧 ↔ 程序化的角度混合权重
var target_min_distance: float = 0.0
var target_max_distance: float = 0.0

var phase: float = 0.0
var facing: float = 1.0
var pose_time: float = 0.0
var frame_stamp: int = 0

var _prev_x: float = 0.0
var _initialized: bool = false
var _pelvis_ground: float = 0.0
var _smooth_speed: float = 0.0
var _lean: float = 0.0
var _hit_spring: float = 0.0
var _landing: float = 0.0
var _stand_blend: float = 0.0
var _ground_fn: Callable = Callable()
var _default_ground: float = 0.0
var _feet: Dictionary = {}
## 动作切换的惯性化过渡（GDC 2018）：只求值新姿态 + 衰减 offset，不做双动画 crossfade
var _inertial = null
var _last_pose: Dictionary = {}
var _prev_pose: Dictionary = {}


func _init() -> void:
	var outer := {
		"v1": _rest_vec(3), "v2": _rest_vec(4),
		"thigh": "thigh_outer", "shin": "shin_outer", "foot": "foot_outer",
		"offset": 0.0,
	}
	var inner := {
		"v1": _rest_vec(11), "v2": _rest_vec(12),
		"thigh": "thigh_inner", "shin": "shin_inner", "foot": "foot_inner",
		"offset": 0.5,
	}
	for d in [outer, inner]:
		d["contact"] = Vector2.ZERO
		d["swing_from"] = Vector2.ZERO
		d["swing_to"] = Vector2.ZERO
		d["planted"] = true
		d["u"] = 0.0
	_feet["outer"] = outer
	_feet["inner"] = inner


static func _rest_vec(child_id: int) -> Vector2:
	var d: Dictionary = SKELETON_SCRIPT.SKELETON_DATA[child_id]
	return Vector2(float(d["x"]), float(d["y"]))


## 地面采样器：输入世界 x，输出脚底世界 y（y 向下为正；台阶向上 = y 变小）。
## 由导航/地形层注入；未注入时按平坦地面处理。
func set_ground_sampler(fn: Callable) -> void:
	_ground_fn = fn


## 采样器可返回 float（只有高度）或 {height, normal}（带坡面法线）。
## HD-2D 主地图的马路牙子采样器返回后者，脚掌据此贴平踏面。
static func _as_height(v: Variant) -> float:
	if v is Dictionary:
		return float((v as Dictionary).get("height", 0.0))
	return float(v)


func _sample_ground(x: float) -> float:
	if _ground_fn.is_valid():
		return _as_height(_ground_fn.call(x))
	return _default_ground


## 脚掌面应有的全局角：地面法线旋转 90°。2D y 向下，水平地面法线 (0,-1)
## → 0 rad，即脚掌严格水平贴在地面线上；坡面/台阶则跟着踏面倾斜。
func _sample_ground_angle(x: float) -> float:
	if not _ground_fn.is_valid():
		return 0.0
	var v: Variant = _ground_fn.call(x)
	if not v is Dictionary:
		return 0.0
	var n: Vector2 = (v as Dictionary).get("normal", Vector2.UP)
	if n.length() < 0.001:
		return 0.0
	return wrapf(n.angle() + PI * 0.5, -PI, PI)


func reset(world_x: float, ground_y: float) -> void:
	_prev_x = world_x
	_pelvis_ground = ground_y
	_default_ground = ground_y
	_phase_reset()
	_feet["outer"]["contact"] = Vector2(world_x + stance_width * 0.5, _sample_ground(world_x + stance_width * 0.5))
	_feet["inner"]["contact"] = Vector2(world_x - stance_width * 0.5, _sample_ground(world_x - stance_width * 0.5))
	for k in _feet:
		_feet[k]["planted"] = true
		_feet[k]["u"] = 0.0
	_initialized = true


func _phase_reset() -> void:
	phase = 0.0
	pose_time = 0.0
	frame_stamp = 0
	_smooth_speed = 0.0
	_lean = 0.0
	_hit_spring = 0.0
	_landing = 0.0
	_stand_blend = 0.0


func notify_hit(strength: float = 1.0) -> void:
	_hit_spring = clampf(strength, 0.0, 2.0)


func notify_land(strength: float = 1.0) -> void:
	_landing = clampf(strength, 0.0, 2.0)


## 动作切换：惯性化过渡（GDC 2018）。从当前/上一拍姿态与目标姿态启动，
## 之后每拍由 step() 把衰减 offset 叠加到新姿态上；不做双动画 crossfade。
func begin_action_transition(target_pose: Dictionary, dt: float,
		duration: float = 0.25) -> void:
	if _inertial == null:
		_inertial = Inertial.new()
	_inertial.begin(_last_pose, _prev_pose, target_pose, dt, duration)


## 主入口：每固定步调用一次。locomotion=false 时收步站立，脚归位并启用呼吸。
##
## travel 非空 = 跑步机/固定机位模式：角色世界 x 不变，地面按 travel 后退，
## 足底接触点随之平移（相对地面仍锁定）。真实游戏用默认模式（角色真的位移），
## 审查台/画廊用跑步机模式把角色钉在画面中心逐帧判读。
func step(dt: float, world_x: float, ground_y: float, locomotion: bool,
		action_id: String, events: Array, travel: float = NAN) -> CharacterPoseBuffer:
	if not _initialized:
		reset(world_x, ground_y)
	var treadmill := not is_nan(travel)
	var delta_x := world_x - _prev_x
	if treadmill:
		delta_x = travel
	_prev_x = world_x
	var speed := delta_x / maxf(dt, 0.00001)
	if treadmill and absf(delta_x) > 0.000001:
		for k in _feet:
			for field in ["contact", "swing_from", "swing_to"]:
				var v: Vector2 = _feet[k][field]
				v.x -= delta_x
				_feet[k][field] = v
	_smooth_speed = lerpf(_smooth_speed, speed, clampf(dt * 12.0, 0.0, 1.0))
	pose_time += dt
	frame_stamp += 1

	if not is_zero_approx(delta_x):
		facing = signf(delta_x)
	if locomotion and absf(delta_x) > 0.00001:
		phase = fposmod(phase + absf(delta_x) / maxf(stride_length, 1.0), 1.0)
		_stand_blend = 0.0
	else:
		_stand_blend = minf(_stand_blend + dt * 6.0, 1.0)

	# 骨盆地面：平滑跟随 + 单拍限速，跨一级台阶不瞬移
	var target_ground := ground_y
	var next_ground := lerpf(_pelvis_ground, target_ground, clampf(dt * ground_track_rate, 0.0, 1.0))
	next_ground = clampf(next_ground, _pelvis_ground - max_ground_rate * dt,
			_pelvis_ground + max_ground_rate * dt)
	if absf(next_ground - _pelvis_ground) > 24.0:
		notify_land(clampf(absf(next_ground - _pelvis_ground) / 48.0, 0.3, 1.5))
	_pelvis_ground = next_ground
	var bob := -2.6 * sin(TAU * phase * 2.0) if locomotion else 0.0
	var pelvis := Vector2(world_x, _pelvis_ground - pelvis_height + bob)

	# 加性层：惯性倾斜、呼吸、受击回弹、落地压膝
	_lean = lerpf(_lean, clampf(_smooth_speed * lean_gain, -0.13, 0.13), clampf(dt * 8.0, 0.0, 1.0))
	_hit_spring *= exp(-7.0 * dt)
	_landing *= exp(-9.0 * dt)
	var breath := sin(pose_time * TAU * 0.33) * breath_amp if not locomotion else 0.0
	# 上肢反向摆臂：与下肢相位同源，变速/急停自动收敛，不另开一条时钟。
	var arm_swing := sin(TAU * phase) * 0.30 if locomotion else 0.0

	var buf := PoseBuffer.new()
	buf.action_id = action_id
	buf.phase = phase
	buf.frame_stamp = frame_stamp
	buf.events = events.duplicate(true)
	buf.pelvis_position = pelvis
	buf.pelvis_ground = _pelvis_ground
	# hip 是腿链的共同祖先：不写它，保证腿的父链旋转恒为 0，解析 IK 精确。
	# 呼吸/受击改走胸腔（也更符合动画原理），骨盆起伏已由 bob 承担。
	buf.bone_rotations["lower_torso"] = _lean - _hit_spring * 0.05
	buf.bone_rotations["upper_torso"] = -_lean * 0.35 - arm_swing * 0.06 \
			+ breath + _hit_spring * 0.02
	buf.bone_rotations["upper_arm_outer"] = arm_swing
	buf.bone_rotations["upper_arm_inner"] = -arm_swing
	buf.bone_rotations["forearm_outer"] = -arm_swing * 0.35
	buf.bone_rotations["forearm_inner"] = arm_swing * 0.35

	for key in _feet:
		var foot: Dictionary = _feet[key]
		var u := fposmod(phase + float(foot["offset"]), 1.0)
		foot["u"] = u
		var was_planted := bool(foot["planted"])
		var planted := u < STANCE_RATIO
		if not locomotion:
			planted = true
		if planted and not bool(foot["planted"]):
			foot["contact"] = foot["swing_to"]
			foot["planted"] = true
		elif not planted and bool(foot["planted"]):
			foot["swing_from"] = foot["contact"]
			var target_x: float
			if treadmill:
				target_x = world_x + stride_length * 0.5 * facing
			else:
				var other: Dictionary = _feet["inner" if key == "outer" else "outer"]
				target_x = float(other["contact"].x) + stride_length * 0.5 * facing
			foot["swing_to"] = Vector2(target_x, _sample_ground(target_x))
			foot["planted"] = false

		var ankle := Vector2(foot["contact"].x, float(foot["contact"].y))
		if not planted:
			var s := clampf((u - STANCE_RATIO) / (1.0 - STANCE_RATIO), 0.0, 1.0)
			var eased := s * s * (3.0 - 2.0 * s)
			ankle = foot["swing_from"].lerp(foot["swing_to"], eased)
			ankle.y -= step_lift * sin(PI * s)
		elif not locomotion and not was_planted:
			# 收步：只把原本悬空的摆动脚收回站位；已支撑的脚保持世界锁定，
			# 否则急停会在地面上平移支撑脚，看起来又变成滑步。
			var side := stance_width * 0.5 * (1.0 if key == "outer" else -1.0)
			var home := Vector2(world_x + side, _sample_ground(world_x + side))
			foot["contact"] = foot["contact"].lerp(home, clampf(_stand_blend * dt * 9.0, 0.0, 1.0))
			ankle = foot["contact"]

		var v1: Vector2 = foot["v1"]
		var v2: Vector2 = foot["v2"]
		var ik := TwoBoneIK.solve(pelvis, ankle, v1, v2,
				scale_orient, flip_bend, ik_softness, ik_strength,
				0.0, 0.0, target_min_distance, target_max_distance)
		var rot1 := wrapf(float(ik["rot1"]), -PI, PI)
		var rot2 := wrapf(float(ik["rot2"]), -PI, PI)
		# 足底运动学约束：支撑期脚掌面严格贴平地面（平地 = 水平），
		# 摆动期略背屈避免脚尖拖地。这是显式约束，不再靠 -(rot1+rot2) 反推。
		var foot_face: float = _sample_ground_angle(ankle.x) if planted \
				else _sample_ground_angle(float(foot["swing_to"].x)) * 0.5 + 0.06
		var rot3 := wrapf(foot_face - (rot1 + rot2), -PI, PI)
		buf.bone_rotations[foot["thigh"]] = rot1 - _landing * 0.05
		buf.bone_rotations[foot["shin"]] = rot2 + _landing * 0.09
		buf.bone_rotations[foot["foot"]] = rot3
		buf.feet[key] = {
			"contact": ankle if planted else Vector2(foot["contact"].x, float(foot["contact"].y)),
			"planted": planted,
			"swing_u": u,
			"ankle": ankle,
		}
	if _inertial != null and _inertial.is_active():
		var offsets: Dictionary = _inertial.advance(dt)
		buf.bone_rotations = Inertial.apply(buf.bone_rotations, offsets)
	_prev_pose = _last_pose.duplicate()
	_last_pose = buf.bone_rotations.duplicate()
	return buf
