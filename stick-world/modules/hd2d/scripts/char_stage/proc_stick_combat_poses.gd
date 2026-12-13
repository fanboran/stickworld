extends RefCounted
## proc_stick_combat_poses.gd —— 游戏内战斗/受击/死亡/搬运等扩展程序化动作目标。
##
## 与 proc_stick_pose.gd 共用同一套 1:1 网页骨架比例与 2-Bone IK + 弹簧惯性，
## 负责把游戏内视觉控制器下发的各类动画动词（attack/bow/block/hit/dead/carry/stir）
## 映射为手脚目标点与躯干倾角，确保全游戏动作风格与网页示例 100% 统一。

const PX2M := 1.72 / 268.90
const LIMB_R := 11.5 * PX2M
const HIP_HALF_Z := 0.036
const SH_HALF_Z := 0.072


## 根据动画名分类写入姿态参数字典（零节点开销，纯算术）：
## 返回 true 表示已接管该动画，false 回退基础 idle/walk/run/work 路径。
static func fill_action_params(anim: String, act_t: float, gait_phase: float,
		aim_pitch: float, out: Dictionary) -> bool:
	if anim.begins_with("dead"):
		_pose_dead(anim, act_t, out)
		return true
	if anim.begins_with("hit"):
		_pose_hit(act_t, out)
		return true
	if anim.begins_with("attack_bow"):
		_pose_bow(anim, act_t, aim_pitch, out)
		return true
	if anim.begins_with("attack_spear") or anim == "attack_spear_throw":
		_pose_spear_attack(act_t, out)
		return true
	if anim.begins_with("attack_staff") or anim.begins_with("heal_meric"):
		_pose_staff_cast(act_t, out)
		return true
	if anim.begins_with("attack") or anim.begins_with("block_attack"):
		_pose_melee_attack(anim, act_t, out)
		return true
	if anim == "block" or anim == "block_crouch":
		_pose_block(anim == "block_crouch", out)
		return true
	if anim == "block_walk":
		_pose_block_walk(gait_phase, out)
		return true
	if anim == "walk_carry":
		_pose_walk_carry(gait_phase, out)
		return true
	if anim == "work_stir":
		_pose_stir(act_t, out)
		return true
	return false


static func _smoothstep(e0: float, e1: float, x: float) -> float:
	var t := clampf((x - e0) / maxf(e1 - e0, 1e-5), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _pose_melee_attack(anim: String, act_t: float, out: Dictionary) -> void:
	var period := 0.56 if anim.find("pickaxe") < 0 else 0.78
	var u := clampf(fmod(act_t, period) / period, 0.0, 1.0)
	var sw: float
	var lean: float
	if u < 0.34:
		var k := _smoothstep(0.0, 0.34, u)
		sw = lerpf(0.2, 2.05, k)
		lean = lerpf(0.16, -0.18, k)
	elif u < 0.56:
		var k := pow((u - 0.34) / 0.22, 2.0)
		sw = lerpf(2.05, -0.45, k)
		lean = lerpf(-0.18, 0.42, k)
	else:
		var k := _smoothstep(0.56, 1.0, u)
		sw = lerpf(-0.45, 0.2, k)
		lean = lerpf(0.42, 0.16, k)
	out["lean_fwd"] = lean
	out["pelvis_drop"] = -0.04 if u >= 0.34 and u < 0.65 else 0.0
	out["ankle_o"] = Vector3(0.32, LIMB_R, HIP_HALF_Z)
	out["ankle_i"] = Vector3(-0.26, LIMB_R, -HIP_HALF_Z)
	# 武器握在手 I（内手/前手），外手平衡或持盾
	var pivot := Vector3(0.16, 1.24, -SH_HALF_Z)
	out["hand_i"] = pivot + Vector3(cos(sw) * 0.46, sin(sw) * 0.48, 0.0)
	out["hand_o"] = Vector3(-0.18 + sin(sw) * 0.12, 0.98 - cos(sw) * 0.08, SH_HALF_Z)
	out["blend_time"] = 0.035


static func _pose_spear_attack(act_t: float, out: Dictionary) -> void:
	var u := clampf(fmod(act_t, 0.62) / 0.62, 0.0, 1.0)
	var thrust: float
	if u < 0.32:
		thrust = lerpf(0.0, -0.26, _smoothstep(0.0, 0.32, u))
	elif u < 0.54:
		thrust = lerpf(-0.26, 0.54, pow((u - 0.32) / 0.22, 1.8))
	else:
		thrust = lerpf(0.54, 0.0, _smoothstep(0.54, 1.0, u))
	out["lean_fwd"] = 0.20 + maxf(thrust, 0.0) * 0.45
	out["pelvis_drop"] = -0.05 if thrust > 0.1 else 0.0
	out["ankle_o"] = Vector3(0.34, LIMB_R, HIP_HALF_Z)
	out["ankle_i"] = Vector3(-0.28, LIMB_R, -HIP_HALF_Z)
	out["hand_i"] = Vector3(0.28 + thrust, 1.08, -SH_HALF_Z)
	out["hand_o"] = Vector3(0.05 + thrust * 0.55, 1.04, SH_HALF_Z)
	out["blend_time"] = 0.035


static func _pose_bow(anim: String, act_t: float, aim_pitch: float, out: Dictionary) -> void:
	var pitch := clampf(-aim_pitch, -0.75, 0.75)
	var dir := Vector3(cos(pitch), sin(pitch), 0.0)
	var draw := 0.85
	if anim == "attack_bow_release":
		draw = lerpf(0.95, 0.15, clampf(act_t / 0.18, 0.0, 1.0))
	elif anim == "attack_bow_reload":
		draw = lerpf(0.15, 0.65, clampf(act_t / 0.35, 0.0, 1.0))
	elif anim == "attack_bow":
		var u := clampf(fmod(act_t, 0.85) / 0.85, 0.0, 1.0)
		draw = _smoothstep(0.0, 0.55, u) if u < 0.72 else lerpf(1.0, 0.1, (u - 0.72) / 0.28)
	out["lean_fwd"] = 0.08
	out["ankle_o"] = Vector3(0.24, LIMB_R, HIP_HALF_Z)
	out["ankle_i"] = Vector3(-0.22, LIMB_R, -HIP_HALF_Z)
	var sh := Vector3(0.10, 1.34, 0.0)
	# 前手伸直持弓，后手向耳侧拉弦
	out["hand_i"] = sh + dir * 0.58 + Vector3(0.0, 0.0, -SH_HALF_Z)
	out["hand_o"] = sh + dir * lerpf(0.28, -0.06, draw) + Vector3(0.0, 0.04, SH_HALF_Z)
	out["blend_time"] = 0.045


static func _pose_staff_cast(act_t: float, out: Dictionary) -> void:
	var u := clampf(fmod(act_t, 0.90) / 0.90, 0.0, 1.0)
	var lift := sin(u * PI)
	out["lean_fwd"] = 0.08 - lift * 0.12
	out["hand_i"] = Vector3(0.32, 1.18 + lift * 0.36, -SH_HALF_Z)
	out["hand_o"] = Vector3(0.16, 1.04 + lift * 0.24, SH_HALF_Z)
	out["blend_time"] = 0.05


static func _pose_block(crouch: bool, out: Dictionary) -> void:
	out["lean_fwd"] = 0.30 if crouch else 0.18
	out["pelvis_drop"] = -0.22 if crouch else -0.06
	out["ankle_o"] = Vector3(0.30, LIMB_R, HIP_HALF_Z)
	out["ankle_i"] = Vector3(-0.26, LIMB_R, -HIP_HALF_Z)
	var dy := -0.18 if crouch else 0.0
	out["hand_o"] = Vector3(0.34, 1.14 + dy, SH_HALF_Z)
	out["hand_i"] = Vector3(-0.08, 0.96 + dy, -SH_HALF_Z)
	out["blend_time"] = 0.05


static func _pose_block_walk(gait_phase: float, out: Dictionary) -> void:
	out["use_walk_legs"] = true
	out["is_running"] = false
	out["lean_fwd"] = 0.22
	out["hand_o"] = Vector3(0.34, 1.12 + sin(gait_phase) * 0.03, SH_HALF_Z)
	out["hand_i"] = Vector3(-0.10, 0.94 - sin(gait_phase) * 0.04, -SH_HALF_Z)
	out["blend_time"] = 0.06


static func _pose_walk_carry(gait_phase: float, out: Dictionary) -> void:
	out["use_walk_legs"] = true
	out["is_running"] = false
	out["lean_fwd"] = 0.12
	var bob := absf(sin(gait_phase)) * 0.03
	out["hand_o"] = Vector3(0.26, 1.04 + bob, SH_HALF_Z)
	out["hand_i"] = Vector3(0.30, 1.04 + bob, -SH_HALF_Z)
	out["blend_time"] = 0.06


static func _pose_stir(act_t: float, out: Dictionary) -> void:
	var a := act_t * 5.2
	out["lean_fwd"] = 0.22 + sin(a) * 0.03
	out["hand_o"] = Vector3(0.32 + cos(a) * 0.09, 0.98 + sin(a) * 0.04, SH_HALF_Z)
	out["hand_i"] = Vector3(0.24 - cos(a) * 0.05, 0.96, -SH_HALF_Z)
	out["blend_time"] = 0.05


static func _pose_hit(act_t: float, out: Dictionary) -> void:
	var k := sin(clampf(act_t / 0.28, 0.0, 1.0) * PI)
	out["lean_fwd"] = lerpf(0.14, -0.45, k)
	out["pelvis_drop"] = -0.06 * k
	out["hand_o"] = Vector3(-0.22 * k, 1.12 + 0.12 * k, SH_HALF_Z)
	out["hand_i"] = Vector3(0.24 - 0.18 * k, 1.16 + 0.15 * k, -SH_HALF_Z)
	out["blend_time"] = 0.03


static func _pose_dead(anim: String, act_t: float, out: Dictionary) -> void:
	var k := _smoothstep(0.0, 0.42, act_t)
	var fwd_fall: bool = anim.find("fwd") >= 0
	out["dead_fall"] = k
	out["dead_fwd"] = fwd_fall
	out["blend_time"] = 0.055
