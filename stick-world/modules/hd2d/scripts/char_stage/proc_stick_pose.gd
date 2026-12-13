extends RefCounted
## proc_stick_pose.gd —— 1:1 复刻网页 stickman_3d_proto.html 的纯程序化 3D 火柴人姿态引擎。
##
## 特点：
## - 100% 复刻网页骨架尺寸（PX2M = 1.72/268.90、头 r=23px = 肢体 r=11.5px 的 2.0 倍）；
## - 100% 复刻网页 2-Bone IK（solve_two_bone_ik）与临界阻尼弹簧惯性混合（spring_vec3）；
## - 100% 复刻网页程序化动作（idle/walk/run/slide/smith/alchemy/clerk），并经
##   proc_stick_combat_poses 扩展覆盖游戏内全战斗/受击/死亡动词；
## - 全程使用定长 PackedVector3Array(20) 存关节，零 Dictionary 分配，千人级 CPU 友好。

const CombatPoses := preload("res://modules/hd2d/scripts/char_stage/proc_stick_combat_poses.gd")

## 20 关节固定下标（与网页 JOINT_NAMES 一一对应）
enum J {
	PELVIS = 0, LOWER_TORSO = 1, CHEST_MID = 2, UPPER_TORSO = 3, NECK = 4, HEAD = 5,
	SH_O = 6, EL_O = 7, HA_O = 8,
	SH_I = 9, EL_I = 10, HA_I = 11,
	HIP_O = 12, KN_O = 13, AN_O = 14, TOE_O = 15,
	HIP_I = 16, KN_I = 17, AN_I = 18, TOE_I = 19,
	COUNT = 20,
}

## 1:1 换算自 stickman_skeleton.gd（总高 268.90 rig px -> 1.72m）
const PX2M := 1.72 / 268.90
const HIP_GROUND_PX := 132.70
const LIMB_R := 11.5 * PX2M
const HEAD_R := 23.0 * PX2M
const THIGH_LEN := 66.0 * PX2M
const SHIN_LEN := 69.0 * PX2M
const FOOT_LEN := 11.0 * PX2M
const U_ARM_LEN := 64.0 * PX2M
const F_ARM_LEN := 49.0 * PX2M
const HIP_HALF_Z := 0.036
const SH_HALF_Z := 0.072

## 当前/速度/目标 20 关节（角色局部米制：脚底 y=0，面向 +X，屏幕外 +Z）
var pose := PackedVector3Array()
var pose_vel := PackedVector3Array()
var target_pose := PackedVector3Array()

var gait_phase := 0.0
var anim_time := 0.0
var idle_time := 0.0
var is_front_clerk := false
var _params := {}  # 复用临时表，零每帧字典分配


func _init() -> void:
	pose.resize(J.COUNT)
	pose_vel.resize(J.COUNT)
	target_pose.resize(J.COUNT)
	reset_to_rest()


static func _from_legacy_2d(lx: float, ly: float, z: float = 0.0) -> Vector3:
	return Vector3(lx * PX2M, (HIP_GROUND_PX - ly + 11.5) * PX2M, z)


func reset_to_rest() -> void:
	var r := PackedVector3Array()
	r.resize(J.COUNT)
	r[J.PELVIS]      = _from_legacy_2d(0.00, 0.00, 0.0)
	r[J.LOWER_TORSO] = _from_legacy_2d(1.80, -30.90, 0.0)
	r[J.CHEST_MID]   = _from_legacy_2d(4.65, -46.15, 0.0)
	r[J.UPPER_TORSO] = _from_legacy_2d(7.50, -61.40, 0.0)
	r[J.NECK]        = _from_legacy_2d(17.90, -90.60, 0.0)
	r[J.HEAD]        = _from_legacy_2d(22.70, -101.70, 0.0)
	r[J.SH_O]        = _from_legacy_2d(17.90, -90.60, SH_HALF_Z)
	r[J.EL_O]        = _from_legacy_2d(-16.80, -36.70, SH_HALF_Z)
	r[J.HA_O]        = _from_legacy_2d(-19.90, 12.00, SH_HALF_Z)
	r[J.SH_I]        = _from_legacy_2d(17.90, -90.60, -SH_HALF_Z)
	r[J.EL_I]        = _from_legacy_2d(19.00, -26.50, -SH_HALF_Z)
	r[J.HA_I]        = _from_legacy_2d(52.80, 8.70, -SH_HALF_Z)
	r[J.HIP_O]       = _from_legacy_2d(0.00, 0.00, HIP_HALF_Z)
	r[J.KN_O]        = _from_legacy_2d(25.40, 60.90, HIP_HALF_Z)
	r[J.AN_O]        = _from_legacy_2d(28.30, 129.80, HIP_HALF_Z)
	r[J.TOE_O]       = _from_legacy_2d(39.30, 129.80, HIP_HALF_Z)
	r[J.HIP_I]       = _from_legacy_2d(0.00, 0.00, -HIP_HALF_Z)
	r[J.KN_I]        = _from_legacy_2d(-4.80, 65.80, -HIP_HALF_Z)
	r[J.AN_I]        = _from_legacy_2d(-21.70, 132.70, -HIP_HALF_Z)
	r[J.TOE_I]       = _from_legacy_2d(-10.70, 132.50, -HIP_HALF_Z)
	for i in J.COUNT:
		pose[i] = r[i]
		target_pose[i] = r[i]
		pose_vel[i] = Vector3.ZERO


func restart_action() -> void:
	anim_time = 0.0


## 推进一帧程序化姿态解算 + 临界阻尼弹簧混合
func step(dt: float, anim: String, anim_speed: float, aim_pitch: float,
		phase_seed: float = 0.0) -> void:
	var sdt := clampf(dt, 0.001, 0.05) * maxf(anim_speed, 0.05)
	anim_time += sdt
	idle_time += sdt
	var t := idle_time + phase_seed
	is_front_clerk = (anim == "clerk")

	if anim == "slide":
		_solve_slide(anim_time, dt)
		return

	_params.clear()
	var custom := CombatPoses.fill_action_params(anim, anim_time, gait_phase, aim_pitch, _params)
	if custom and _params.has("dead_fall"):
		_solve_dead(float(_params["dead_fall"]), bool(_params["dead_fwd"]), dt)
		return

	var is_run := anim.begins_with("run") or bool(_params.get("is_running", false))
	var is_walk := anim.begins_with("walk") or is_run or bool(_params.get("use_walk_legs", false))
	if is_walk:
		var freq := 2.55 if is_run else 1.75
		gait_phase += sdt * freq * TAU

	# 1. 下肢踝关节 + 骨盆高度与躯干前倾
	var ankle_o: Vector3
	var ankle_i: Vector3
	var pelvis_drop := float(_params.get("pelvis_drop", 0.0))
	var lean_fwd := float(_params.get("lean_fwd", 0.14))
	var lean_side := 0.0
	var blend_time := float(_params.get("blend_time", 0.075))
	var has_hand_o := _params.has("hand_o")
	var has_hand_i := _params.has("hand_i")
	var hand_o: Vector3 = _params.get("hand_o", Vector3.ZERO)
	var hand_i: Vector3 = _params.get("hand_i", Vector3.ZERO)

	if is_walk:
		var rf := 1.0 if is_run else 0.0
		var stride := lerpf(0.33, 0.54, rf)
		var lift := lerpf(0.11, 0.24, rf)
		var p := gait_phase
		ankle_o = Vector3(sin(p) * stride, LIMB_R + maxf(0.0, cos(p)) * lift, HIP_HALF_Z)
		ankle_i = Vector3(sin(p + PI) * stride, LIMB_R + maxf(0.0, cos(p + PI)) * lift, -HIP_HALF_Z)
		pelvis_drop += -0.035 + absf(sin(p)) * lerpf(0.036, 0.075, rf)
		if not custom:
			lean_fwd = lerpf(0.14, 0.34, rf)
	elif _params.has("ankle_o"):
		ankle_o = _params["ankle_o"]
		ankle_i = _params["ankle_i"]
	else:
		ankle_o = Vector3(28.3 * PX2M, LIMB_R, HIP_HALF_Z)
		ankle_i = Vector3(-21.7 * PX2M, LIMB_R, -HIP_HALF_Z)

	# 2. 网页特色工作/待机动作
	var breath := sin(t * 2.4) * 0.011
	if not custom:
		if anim == "work_hammer" or anim == "smith" or anim == "build":
			var period := 1.15
			var u := fmod(t, period) / period
			var sw: float
			if u < 0.48:
				var k := _smoothstep(0.0, 0.48, u)
				sw = lerpf(0.15, 1.85, k)
				lean_fwd = lerpf(0.18, -0.14, k)
			elif u < 0.62:
				var k := pow((u - 0.48) / 0.14, 2.2)
				sw = lerpf(1.85, 0.0, k)
				lean_fwd = lerpf(-0.14, 0.34, k)
			elif u < 0.68:
				sw = 0.0
				lean_fwd = 0.36
			else:
				var k := _smoothstep(0.68, 1.0, u)
				sw = lerpf(0.0, 0.15, k) + sin(k * PI) * 0.12
				lean_fwd = lerpf(0.36, 0.18, k)
			hand_i = Vector3(0.34, 0.72, -0.06)
			hand_o = Vector3(0.28 + cos(sw - 0.45) * 0.325, 1.00 + sin(sw - 0.45) * 0.50, 0.06)
			has_hand_o = true
			has_hand_i = true
			blend_time = 0.045
		elif anim == "work_shake" or anim == "alchemy":
			var f := 16.5
			var sx := sin(t * f) * 0.048
			var sy := cos(t * f) * 0.085
			lean_fwd = 0.14 + sin(t * f) * 0.016
			hand_o = Vector3(0.34 + sx, 1.30 + sy, SH_HALF_Z)
			hand_i = Vector3(0.22 - sx * 0.3, 1.16 - sy * 0.25, -SH_HALF_Z)
			has_hand_o = true
			has_hand_i = true
			blend_time = 0.045
		elif is_front_clerk:
			var ph := fmod(t, 12.0)
			if ph < 6.8:
				lean_fwd = 0.16
				hand_i = Vector3(0.22, 1.00, 0.06)
				hand_o = Vector3(-0.08 + sin(t * 14.0) * 0.045, 1.02, 0.08)
			elif ph < 8.8:
				var u := _smoothstep(6.8, 7.3, ph) * (1.0 - _smoothstep(8.3, 8.8, ph))
				var scr := sin(t * 14.0) * 0.024 * u
				lean_fwd = 0.06
				hand_i = Vector3(0.22, 1.00, 0.08)
				hand_o = Vector3(lerpf(-0.18, -0.06 + scr, u), lerpf(1.04, 1.66 + scr * 0.5, u), 0.05)
			else:
				var push := sin(_smoothstep(8.8, 11.6, ph) * PI)
				lean_fwd = 0.10 + push * 0.16
				hand_i = Vector3(0.18, 1.01, 0.08 + push * 0.22)
				hand_o = Vector3(-0.18, 1.01, 0.08 + push * 0.22)
			has_hand_o = true
			has_hand_i = true
		elif not is_walk:
			lean_side = sin(t * 1.1) * 0.025
			lean_fwd = 0.14 + sin(t * 1.4) * 0.025

	# 3. 脊柱链（与网页逐行同式）
	var pelvis_y := (HIP_GROUND_PX + 11.5) * PX2M + pelvis_drop + breath * 0.5
	var pelvis := Vector3(0.0, pelvis_y, 0.0)
	var d1 := Vector3(sin(lean_fwd * 0.4), cos(lean_fwd * 0.4), lean_side * 0.4).normalized()
	var lower_torso := pelvis + d1 * (30.95 * PX2M)
	var d2 := Vector3(sin(lean_fwd * 0.8), cos(lean_fwd * 0.8), lean_side * 0.7).normalized()
	var chest_mid := lower_torso + d2 * (15.5 * PX2M)
	var upper_torso := chest_mid + d2 * (15.5 * PX2M)
	var d3 := Vector3(sin(lean_fwd * 1.2), cos(lean_fwd * 1.2), lean_side).normalized()
	var neck := upper_torso + d3 * (31.0 * PX2M + breath)
	var head := neck + Vector3(4.8 * PX2M + 0.015, 11.1 * PX2M, 0.0)

	# 侧身强制垂直屏幕（根部三点连线零错位），正身 clerk 沿 X 展开肩宽 0.090m
	var hip_r := Vector3(1.0, 0.0, 0.0) if is_front_clerk else Vector3(0.0, 0.0, 1.0)
	var sh_span := 0.090 if is_front_clerk else SH_HALF_Z
	var hip_o := pelvis + hip_r * HIP_HALF_Z
	var hip_i := pelvis - hip_r * HIP_HALF_Z
	var sh_o := neck + hip_r * sh_span
	var sh_i := neck - hip_r * sh_span

	# 4. 双腿 2-Bone IK
	var knee_pole := Vector3(1.0, 0.12, 0.0)
	var leg_o := solve_two_bone_ik(hip_o, ankle_o, THIGH_LEN, SHIN_LEN, knee_pole)
	var leg_i := solve_two_bone_ik(hip_i, ankle_i, THIGH_LEN, SHIN_LEN, knee_pole)

	# 5. 双手默认摆臂 / 经典站姿 + 2-Bone IK
	if not has_hand_o or not has_hand_i:
		if is_walk:
			var p := gait_phase
			var amp := 0.42 if is_run else 0.26
			var bent := 0.25 if is_run else 0.10
			var lift_r := 0.12 if is_run else 0.0
			if not has_hand_o:
				var ph_o := p + PI
				hand_o = sh_o + Vector3(sin(ph_o) * amp, -0.58 + maxf(0.0, sin(ph_o)) * bent + lift_r, 0.04)
			if not has_hand_i:
				hand_i = sh_i + Vector3(sin(p) * amp, -0.58 + maxf(0.0, sin(p)) * bent + lift_r, -0.04)
		else:
			var sw := sin(t * 1.4) * 0.02
			if not has_hand_o:
				hand_o = pelvis + Vector3(-19.9 * PX2M + sw, -12.0 * PX2M, SH_HALF_Z)
			if not has_hand_i:
				hand_i = pelvis + Vector3(52.8 * PX2M - sw, -8.7 * PX2M, -SH_HALF_Z)

	var ep_o := Vector3(0.85, -0.25, -0.30) if is_front_clerk else Vector3(-0.9, -0.15, 0.3)
	var ep_i := Vector3(-0.85, -0.25, -0.30) if is_front_clerk else Vector3(-0.9, -0.15, -0.3)
	var arm_o := solve_two_bone_ik(sh_o, hand_o, U_ARM_LEN, F_ARM_LEN, ep_o)
	var arm_i := solve_two_bone_ik(sh_i, hand_i, U_ARM_LEN, F_ARM_LEN, ep_i)

	target_pose[J.PELVIS] = pelvis
	target_pose[J.LOWER_TORSO] = lower_torso
	target_pose[J.CHEST_MID] = chest_mid
	target_pose[J.UPPER_TORSO] = upper_torso
	target_pose[J.NECK] = neck
	target_pose[J.HEAD] = head
	target_pose[J.SH_O] = sh_o
	target_pose[J.EL_O] = arm_o[0]
	target_pose[J.HA_O] = arm_o[1]
	target_pose[J.SH_I] = sh_i
	target_pose[J.EL_I] = arm_i[0]
	target_pose[J.HA_I] = arm_i[1]
	target_pose[J.HIP_O] = hip_o
	target_pose[J.KN_O] = leg_o[0]
	target_pose[J.AN_O] = leg_o[1]
	target_pose[J.TOE_O] = leg_o[1] + Vector3(FOOT_LEN, 0.0, 0.0)
	target_pose[J.HIP_I] = hip_i
	target_pose[J.KN_I] = leg_i[0]
	target_pose[J.AN_I] = leg_i[1]
	target_pose[J.TOE_I] = leg_i[1] + Vector3(FOOT_LEN, 0.0, 0.0)

	_apply_springs(blend_time, clampf(dt, 0.001, 0.05))


func _solve_slide(t_act: float, dt: float) -> void:
	var rec := _smoothstep(0.65, 1.15, t_act)
	var pelvis := Vector3(0.0, lerpf(0.24, 0.68, rec), 0.0)
	var lb := lerpf(-0.78, 0.32, rec)
	var spine := pelvis + Vector3(sin(lb) * 0.20, cos(lb) * 0.20, 0.0)
	var chest := spine + Vector3(sin(lb) * 0.19, cos(lb) * 0.19, 0.0)
	var neck := chest + Vector3(sin(lb * 0.8) * 0.19, cos(lb * 0.8) * 0.19, 0.0)
	var head := neck + Vector3(0.06, 0.09, 0.0)
	var hip_o := pelvis + Vector3(0.0, 0.0, HIP_HALF_Z)
	var hip_i := pelvis - Vector3(0.0, 0.0, HIP_HALF_Z)
	var sh_o := neck + Vector3(0.0, 0.0, SH_HALF_Z)
	var sh_i := neck - Vector3(0.0, 0.0, SH_HALF_Z)
	var leg_o := solve_two_bone_ik(hip_o, Vector3(lerpf(0.76, 0.32, rec), LIMB_R, HIP_HALF_Z),
			THIGH_LEN, SHIN_LEN, Vector3(1.0, 0.4, 0.0))
	var leg_i := solve_two_bone_ik(hip_i, Vector3(lerpf(-0.18, -0.26, rec), LIMB_R, -HIP_HALF_Z),
			THIGH_LEN, SHIN_LEN, Vector3(1.0, 0.1, -0.5))
	var arm_o := solve_two_bone_ik(sh_o, Vector3(lerpf(-0.42, 0.18, rec), lerpf(LIMB_R + 0.04, 0.72, rec), SH_HALF_Z + 0.10),
			U_ARM_LEN, F_ARM_LEN, Vector3(-0.7, -0.3, 0.4))
	var arm_i := solve_two_bone_ik(sh_i, Vector3(lerpf(0.32, 0.48, rec), lerpf(0.56, 0.85, rec), -SH_HALF_Z),
			U_ARM_LEN, F_ARM_LEN, Vector3(-0.6, -0.4, -0.4))
	target_pose[J.PELVIS] = pelvis
	target_pose[J.LOWER_TORSO] = spine
	target_pose[J.CHEST_MID] = (spine + chest) * 0.5
	target_pose[J.UPPER_TORSO] = chest
	target_pose[J.NECK] = neck
	target_pose[J.HEAD] = head
	target_pose[J.SH_O] = sh_o; target_pose[J.EL_O] = arm_o[0]; target_pose[J.HA_O] = arm_o[1]
	target_pose[J.SH_I] = sh_i; target_pose[J.EL_I] = arm_i[0]; target_pose[J.HA_I] = arm_i[1]
	target_pose[J.HIP_O] = hip_o; target_pose[J.KN_O] = leg_o[0]; target_pose[J.AN_O] = leg_o[1]
	target_pose[J.TOE_O] = leg_o[1] + Vector3(FOOT_LEN, 0.02, 0.0)
	target_pose[J.HIP_I] = hip_i; target_pose[J.KN_I] = leg_i[0]; target_pose[J.AN_I] = leg_i[1]
	target_pose[J.TOE_I] = leg_i[1] + Vector3(FOOT_LEN, 0.0, 0.0)
	_apply_springs(0.06, clampf(dt, 0.001, 0.05))


func _solve_dead(k: float, fwd_fall: bool, dt: float) -> void:
	var s := 1.0 if fwd_fall else -1.0
	var ang := lerpf(0.14, s * 1.48, k)
	var dir := Vector3(sin(ang), cos(ang), 0.0)
	var pelvis := Vector3(s * 0.18 * k, lerpf(0.92, LIMB_R * 1.25, k), 0.0)
	var lower_torso := pelvis + dir * (30.95 * PX2M)
	var chest_mid := lower_torso + dir * (15.5 * PX2M)
	var upper_torso := chest_mid + dir * (15.5 * PX2M)
	var neck := upper_torso + dir * (31.0 * PX2M)
	var head := neck + dir * (12.0 * PX2M)
	var hip_o := pelvis + Vector3(0.0, 0.0, HIP_HALF_Z)
	var hip_i := pelvis - Vector3(0.0, 0.0, HIP_HALF_Z)
	var sh_o := neck + Vector3(0.0, 0.0, SH_HALF_Z)
	var sh_i := neck - Vector3(0.0, 0.0, SH_HALF_Z)
	var leg_o := solve_two_bone_ik(hip_o, Vector3(-s * 0.62 * k + 0.15 * (1.0 - k), LIMB_R, HIP_HALF_Z),
			THIGH_LEN, SHIN_LEN, Vector3(1.0, 0.4, 0.0))
	var leg_i := solve_two_bone_ik(hip_i, Vector3(-s * 0.72 * k - 0.12 * (1.0 - k), LIMB_R, -HIP_HALF_Z),
			THIGH_LEN, SHIN_LEN, Vector3(1.0, 0.2, 0.0))
	var arm_o := solve_two_bone_ik(sh_o, Vector3(neck.x + s * 0.25, LIMB_R * 1.2, SH_HALF_Z),
			U_ARM_LEN, F_ARM_LEN, Vector3(0.0, 1.0, 0.2))
	var arm_i := solve_two_bone_ik(sh_i, Vector3(neck.x + s * 0.42, LIMB_R * 1.1, -SH_HALF_Z),
			U_ARM_LEN, F_ARM_LEN, Vector3(0.0, 1.0, -0.2))
	target_pose[J.PELVIS] = pelvis
	target_pose[J.LOWER_TORSO] = lower_torso
	target_pose[J.CHEST_MID] = chest_mid
	target_pose[J.UPPER_TORSO] = upper_torso
	target_pose[J.NECK] = neck
	target_pose[J.HEAD] = head
	target_pose[J.SH_O] = sh_o; target_pose[J.EL_O] = arm_o[0]; target_pose[J.HA_O] = arm_o[1]
	target_pose[J.SH_I] = sh_i; target_pose[J.EL_I] = arm_i[0]; target_pose[J.HA_I] = arm_i[1]
	target_pose[J.HIP_O] = hip_o; target_pose[J.KN_O] = leg_o[0]; target_pose[J.AN_O] = leg_o[1]
	target_pose[J.TOE_O] = leg_o[1] + Vector3(FOOT_LEN, 0.0, 0.0)
	target_pose[J.HIP_I] = hip_i; target_pose[J.KN_I] = leg_i[0]; target_pose[J.AN_I] = leg_i[1]
	target_pose[J.TOE_I] = leg_i[1] + Vector3(FOOT_LEN, 0.0, 0.0)
	_apply_springs(0.055, clampf(dt, 0.001, 0.05))


func _apply_springs(smooth_time: float, dt: float) -> void:
	var omega := 2.0 / maxf(0.015, smooth_time)
	var x := omega * dt
	var exp_f := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	for i in J.COUNT:
		var cur := pose[i]
		var vel := pose_vel[i]
		var tgt := target_pose[i]
		var chg := cur - tgt
		var tmp := (vel + chg * omega) * dt
		pose_vel[i] = (vel - tmp * omega) * exp_f
		pose[i] = tgt + (chg + tmp) * exp_f


## 精确 2-Bone IK（返回 [mid, end] 2 元素数组，零 Dictionary 分配）
static func solve_two_bone_ik(root: Vector3, target: Vector3, l1: float, l2: float,
		pole_hint: Vector3) -> PackedVector3Array:
	var diff := target - root
	var dist_raw := diff.length()
	var d := clampf(dist_raw, absf(l1 - l2) + 0.012, (l1 + l2) * 0.996)
	var dir := diff / dist_raw if dist_raw > 1e-5 else Vector3.DOWN
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var sin_a := sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
	var bend_dir := pole_hint - dir * pole_hint.dot(dir)
	if bend_dir.length_squared() < 1e-6:
		bend_dir = dir.cross(Vector3.BACK)
		if bend_dir.length_squared() < 1e-6:
			bend_dir = Vector3.RIGHT
	bend_dir = bend_dir.normalized()
	return PackedVector3Array([root + dir * (l1 * cos_a) + bend_dir * (l1 * sin_a), root + dir * d])


static func _smoothstep(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / maxf(e1 - e0, 1e-5), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
