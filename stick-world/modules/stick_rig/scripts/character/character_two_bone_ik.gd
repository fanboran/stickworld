class_name CharacterTwoBoneIK
extends RefCounted
## 解析两骨 IK —— 移植自成熟开源实现，不是本项目自创公式。
##
## 出处与许可证：
##   1. SoupIK / Souperior 2D Skeleton Modifications, MIT,
##      https://github.com/ZedManul/souperior-2d-skeleton-modifications
##      （addons/soupik/modifications/soup_two_bone_ik.gd）
##      抄：余弦定理 _cos_from_sides、length_check 拉直分支、
##      bend_direction_coefficient、scale_orient 镜像补偿、softness 减速、
##      strength 角度混合。
##   2. Godot Engine SkeletonModification2DTwoBoneIK（MIT），其源码头注明
##      改编自 http://theorangeduck.com/page/simple-two-joint 与
##      https://www.alanzucconi.com/2018/05/02/ik-2d-2/ 。
##      抄：target_minimum/maximum_distance 距离钳制、bone_angle 补偿语义。
##   3. Spine Runtimes / motion matching 均未引入，原因见
##      docs/技术/架构/场景与战斗/角色动作架构.md「第三方口径」。
##
## 与节点式原版的差别：这里是纯数值、无场景树依赖，可在固定步逻辑里
## 单测、按 LOD 降频、并写进 PoseBuffer 供 GPU 合批消费。角度均为「相对
## rest 段的局部旋转增量」，与 Bone2D.rotation 同域。

const REACH_EPS := 0.001


static func cos_from_sides(a: float, b: float, c: float) -> float:
	if a > 0.0 and b > 0.0:
		return (a * a + b * b - c * c) / (2.0 * a * b)
	return 0.0


## SoupIK softness：目标接近完全伸直时压低等效距离，避免链条在临界点甩直。
static func soften_vector(raw: Vector2, a: float, b: float, softness: float) -> Vector2:
	if softness <= 0.0:
		return raw
	var diff: float = absf(a - b)
	var full: float = (a + b) - diff
	if full < REACH_EPS:
		return raw
	var ratio: float = (raw.length() - diff) / full
	if ratio >= (1.0 + softness) or ratio <= (1.0 - softness):
		return raw
	var eased: float = -(0.25 * (ratio - 1.0 - softness) * (ratio - 1.0 - softness) / softness) + 1.0
	return raw.normalized() * (diff + full * eased)


## 主求解。
##   root        : 第一关节世界坐标
##   target      : 末端目标世界坐标
##   v1 / v2     : rest 下两段向量（含长度与方向，已含缩放）
##   scale_orient: sign(det(global_transform))，镜像朝向时 = -1
##   flip_bend   : 反转弯曲方向
##   softness    : 0..1，接近伸直时减速
##   strength    : 0..1，与当前角度做角度插值（K 帧 ↔ 程序化混合）
##   current1/2  : 当前关节角，供 strength 插值
##   min_d/max_d : 目标距离钳制（0 = 不限制），Godot 官方口径
## 返回 {rot1, rot2, reach, straightened, softened}
static func solve(root: Vector2, target: Vector2, v1: Vector2, v2: Vector2,
		scale_orient: float = 1.0, flip_bend: bool = false,
		softness: float = 0.0, strength: float = 1.0,
		current1: float = 0.0, current2: float = 0.0,
		min_d: float = 0.0, max_d: float = 0.0) -> Dictionary:
	var raw := target - root
	var dist := raw.length()
	if max_d > 0.0 and dist > max_d:
		raw = raw.normalized() * max_d if dist > 0.00001 else Vector2(max_d, 0.0)
	elif min_d > 0.0 and dist < min_d:
		raw = raw.normalized() * min_d if dist > 0.00001 else Vector2(min_d, 0.0)
	var goal := root + raw

	var a := v1.length()
	var b := v2.length()
	var tv := soften_vector(raw, a, b, softness)
	var softened := not tv.is_equal_approx(raw)

	# 弯曲系数：SoupIK flip_bend_direction → (int(!flip)*2 - 1)，再乘镜像符号
	var bend_coeff := (1.0 if flip_bend else -1.0) * scale_orient
	var rot1_goal: float
	var straightened := false
	# length_check：目标过近/退化时把链条朝目标拉直，不再解三角形
	if tv.length() < REACH_EPS or tv.length() < absf(a - b):
		straightened = true
		rot1_goal = (PI if a < b else 0.0) + raw.angle()
	else:
		var c := clampf(cos_from_sides(a, tv.length(), b), -1.0, 1.0)
		rot1_goal = acos(c) * bend_coeff + raw.angle() - v1.angle()

	var rot1 := lerp_angle(current1, rot1_goal, clampf(strength, 0.0, 1.0))
	# 第二关节位置必须用**第一关节已旋转后**的结果（SoupIK handle_ik 顺序）
	var joint2 := root + v1.rotated(rot1)
	# SoupIK 原版把第二骨的 **global_rotation** 直接设为 rot2_goal。
	# 本项目输出的是 Bone2D.rotation（相对父骨的局部角），父骨已旋转 rot1，
	# 故需减去 rot1 才能保持 forward_kinematics 的 (rot1 + rot2) 语义。
	var rot2_goal := (goal - joint2).angle() - v2.angle()
	var rot2_global := lerp_angle(current2 + rot1, rot2_goal, clampf(strength, 0.0, 1.0))
	var rot2 := wrapf(rot2_global - rot1, -PI, PI)
	return {
		"rot1": rot1, "rot2": rot2, "rot2_global": rot2_global, "reach": goal,
		"straightened": straightened, "softened": softened,
	}


## 正运动学：把解作用到 rest 段，返回末端（验收用）。
static func forward_kinematics(root: Vector2, rot1: float, rot2: float,
		v1: Vector2, v2: Vector2) -> Vector2:
	return root + v1.rotated(rot1) + v2.rotated(rot1 + rot2)


## 位置型两骨 IK：给定根、末端与「哪一侧弯」的世界方向，直接返回中间关节与
## 钳制后的末端。与 solve() 是同一个余弦定理，只是输出坐标而非骨角——
## 关节坐标姿态（姿态表 / 姿态求值器）用它，省掉「角度 → 正运动学 → 坐标」的往返。
##
## 两段长度恒等于传入的骨长：屈膝程度只由「髋到踝有多远」决定。不靠缩弯曲量
## 「收膝」——那会把肢体画短。末端超出可达域时沿根→末端方向钳到
## 全长 − REACH_EPS；弯曲侧方向与根→末端共线时退到其法向。
##
## bend_scale 只给离线烘焙用：姿态表要「支撑腿近直、摆动腿抬肘收膝」的
## 风格化弯曲量，乘在弯曲高度 h 上；运行时（求值器 / 上肢 / 收步）一律默认 1，
## 段长恒为 len_a/len_b。
## 返回 {joint: Vector2, end: Vector2, limited: bool}
static func solve_position(root: Vector2, end: Vector2, len_a: float, len_b: float,
		bend_dir: Vector2, bend_scale: float = 1.0) -> Dictionary:
	var raw := end - root
	var dist := raw.length()
	var reach := len_a + len_b
	# 目标过近时同样钳制：两段长度不等，末端贴到根上无解
	var d := clampf(dist, absf(len_a - len_b) + REACH_EPS, reach - REACH_EPS)
	var dir := raw / dist if dist > 0.0001 else Vector2.DOWN
	var along := len_a * clampf(cos_from_sides(len_a, d, len_b), -1.0, 1.0)
	var h := sqrt(maxf(len_a * len_a - along * along, 0.0))
	var perp := bend_dir - dir * bend_dir.dot(dir)
	if perp.length_squared() < 0.0001:
		perp = dir.orthogonal()
	return {
		"joint": root + dir * along + perp.normalized() * (h * bend_scale),
		"end": root + dir * d,
		"limited": absf(dist - d) > 0.0001,
	}
