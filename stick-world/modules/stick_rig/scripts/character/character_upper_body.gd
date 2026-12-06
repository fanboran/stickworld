class_name CharacterUpperBody
extends RefCounted
## 上肢、躯干与道具：躯干链、摆臂与手部 IK 目标、瞄准、双手持械、头部注视。
##
## 求值顺序（角色动作架构 §四 第 4、5 步）：躯干链先走角度弹簧链（受击 / 落地的
## 冲击沿「腰→胸→颈→头」传播），手部 IK 目标经临界阻尼跟随后再解两骨 IK（肘朝身后），
## 头部注视只转颈→头一段并钳位。所有约束都带权重、默认不启用，彼此按顺序叠加：
##   摆臂（基础）→ 握持模式（瞄准）→ 外部手部目标（工具锚点）。
## 上半身被外部姿态接管（姿态表动作 + 行走下肢）时，由姿态求值器做分层合成，
## 本类只额外输出躯干链的加性偏移，让受击 / 落地回弹照样叠在表姿态上。

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")
const IK := preload("res://modules/stick_rig/scripts/character/character_two_bone_ik.gd")
const Spring := preload("res://modules/stick_rig/scripts/character/character_spring.gd")

const TAU := 6.2831853
const OUTER := 0
const INNER := 1

## 握持模式：free 单手垂体侧 / shaft 双手持长杆 / bow 持弓拉弦 / shield 举盾护胸
const GRIP_FREE := "free"
const GRIP_SHAFT := "shaft"
const GRIP_BOW := "bow"
const GRIP_SHIELD := "shield"

## 基础前倾在躯干五段上的分配（髋→下腹 / 下腹→胸中 / 胸中→上胸 / 上胸→颈根 / 颈→头）
const LEAN_SPLIT: Array[float] = [0.25, 0.2, 0.2, 0.35, 0.0]
## 躯干链各关节（加性偏移按此顺序输出）
const TORSO_JOINTS: Array[int] = [Skeleton.LOWER_TORSO, Skeleton.CHEST_MID,
		Skeleton.UPPER_TORSO, Skeleton.NECK, Skeleton.HEAD]
## 举盾时外侧手相对肩的落点（姿态表 block 动作同一口径）
const SHIELD_GUARD := Vector2(34.0, 62.6)

# ── 参数（rig px、弧度、秒）──
var hand_smooth_time := 0.07
var look_smooth_time := 0.10
var weight_smooth_time := 0.09
## 头部注视的最大倾角（自竖直方向起算）
var max_look := 0.9
var arm_swing_walk := 14.0
var arm_swing_run := 34.0
var shaft_hold := 62.0
var shaft_gap := 40.0
var bow_draw_len := 46.0
var torso_impulse_gain := 3.2
var land_impulse_gain := 2.2

# ── 约束输入 ──
var grip := GRIP_FREE
## 瞄准轴（世界方向）；ZERO = 不瞄准
var aim := Vector2.ZERO
var bow_draw := 0.0
var look_target := Vector2.ZERO

var _seg_len: Array[float] = []
var _torso = Spring.AngularChain.new(5)
var _hand_target := [Vector2.ZERO, Vector2.ZERO]
var _hand_w_in := [0.0, 0.0]
var _hand_w := [0.0, 0.0]
var _look_w_in := 0.0
var _look_w := 0.0
var _grip_w := 0.0
var _aim_w := 0.0
var _hand_state := [Spring.state2(), Spring.state2()]
var _look_state := Spring.state1()
var _facing := 1.0
var _started := false


func _init() -> void:
	var rest: Dictionary = Skeleton.TORSO_REST
	_seg_len = [
		(rest["lower_torso"] as Vector2).length(),
		(rest["chest_mid"] as Vector2 - rest["lower_torso"] as Vector2).length(),
		(rest["upper_torso"] as Vector2 - rest["chest_mid"] as Vector2).length(),
		(rest["neck"] as Vector2 - rest["upper_torso"] as Vector2).length(),
		(rest["head"] as Vector2 - rest["neck"] as Vector2).length(),
	]


## 清空全部约束与弹簧状态。
func reset() -> void:
	grip = GRIP_FREE
	aim = Vector2.ZERO
	bow_draw = 0.0
	look_target = Vector2.ZERO
	_hand_w_in = [0.0, 0.0]
	_hand_w = [0.0, 0.0]
	_look_w_in = 0.0
	_look_w = 0.0
	_grip_w = 0.0
	_aim_w = 0.0
	_hand_state = [Spring.state2(), Spring.state2()]
	_look_state = Spring.state1()
	_torso.reset(PackedFloat32Array())
	_started = false


## 外部手部目标（世界坐标）：工具锚点 / 握点。weight 归零即取消。
func set_hand_target(side: int, world: Vector2, weight: float = 1.0) -> void:
	_hand_target[side] = world
	_hand_w_in[side] = clampf(weight, 0.0, 1.0)


## 头部注视目标（世界坐标）。weight 归零即取消。
func set_look_target(world: Vector2, weight: float = 1.0) -> void:
	look_target = world
	_look_w_in = clampf(weight, 0.0, 1.0)


## 受击 / 推撞：世界方向的冲量先到躯干，头与手弹性跟随。
## 被往身后推（冲量与面朝反向）= 躯干后仰； strength 0..2。
func apply_impulse(world: Vector2, strength: float) -> void:
	_torso.impulse(world.x * _facing * strength * torso_impulse_gain)
	for s in _hand_state:
		s["v"] = (s["v"] as Vector2) + world * strength * 220.0


## 求值一拍。ctx = {pelvis, facing, lean, phase, run_blend, moving, breath, land}，
## lean / breath 为面朝系弧度（正 = 前倾），land = 本拍落地冲击量。
## 把躯干与双臂写进 buf（局部系），返回 {torso_offset: 5 段加性偏移（局部系）}。
func solve(dt: float, ctx: Dictionary, buf) -> Dictionary:
	var pelvis: Vector2 = ctx["pelvis"]
	_facing = float(ctx["facing"])
	var land: float = float(ctx.get("land", 0.0))
	if land > 0.0:
		_torso.impulse(land * land_impulse_gain)
		for s in _hand_state:
			s["v"] = (s["v"] as Vector2) + Vector2(0.0, land * 150.0)
	_update_weights(dt)
	var base := _torso_targets(dt, ctx)
	_torso.update(base, dt)

	# ── 躯干链：前四段向上，颈→头一段向下（头圆心高出头基点，低头仰头可见）──
	var dynamic_pts: Array[Vector2] = [pelvis]
	var base_pts: Array[Vector2] = [pelvis]
	for i in 5:
		var down := i == 4
		var axis := Vector2(0.0, 1.0 if down else -1.0)
		dynamic_pts.append(dynamic_pts[i]
				+ axis.rotated(_torso.angle[i] * _facing) * _seg_len[i])
		base_pts.append(base_pts[i] + axis.rotated(base[i] * _facing) * _seg_len[i])

	var shoulder: Vector2 = dynamic_pts[4]
	var hands := _solve_hands(dt, ctx, shoulder)
	var offsets := PackedFloat32Array()
	for i in 5:
		var d: Vector2 = buf.to_local(dynamic_pts[i + 1]) - buf.to_local(base_pts[i + 1])
		offsets.append(d.x)
		offsets.append(d.y)

	buf.set_joint(Skeleton.HIP, buf.to_local(pelvis))
	buf.set_joint(Skeleton.SPINE_ROOT, buf.to_local(pelvis))
	for i in 5:
		buf.set_joint(TORSO_JOINTS[i], buf.to_local(dynamic_pts[i + 1]))
	buf.set_joint(Skeleton.UPPER_ARM_OUTER, buf.to_local(shoulder))
	buf.set_joint(Skeleton.UPPER_ARM_INNER, buf.to_local(shoulder))
	buf.set_joint(Skeleton.FOREARM_OUTER, buf.to_local(hands["elbow"][OUTER]))
	buf.set_joint(Skeleton.FOREARM_INNER, buf.to_local(hands["elbow"][INNER]))
	buf.set_joint(Skeleton.HAND_OUTER, buf.to_local(hands["pos"][OUTER]))
	buf.set_joint(Skeleton.HAND_INNER, buf.to_local(hands["pos"][INNER]))
	buf.set_joint(Skeleton.SHIELD_HAND, buf.joint(Skeleton.HAND_OUTER))
	buf.set_joint(Skeleton.WEAPON_HAND, buf.joint(Skeleton.HAND_INNER))
	buf.constraints["hand_outer"] = hands["pos"][OUTER]
	buf.constraints["hand_inner"] = hands["pos"][INNER]
	buf.constraints["weapon_dir"] = hands["weapon_dir"]
	buf.constraints["look"] = _torso.angle[4] * _facing
	return {"torso_offset": offsets}


func _update_weights(dt: float) -> void:
	_grip_w = _approach(_grip_w, 0.0 if grip == GRIP_FREE else 1.0, dt)
	_aim_w = _approach(_aim_w, 0.0 if aim == Vector2.ZERO else 1.0, dt)
	_look_w = _approach(_look_w, _look_w_in, dt)
	for side in 2:
		_hand_w[side] = _approach(_hand_w[side], _hand_w_in[side], dt)


func _approach(cur: float, target: float, dt: float) -> float:
	var k := 1.0 - exp(-dt / maxf(weight_smooth_time, 0.0001))
	return cur + (target - cur) * k


## 躯干各段的目标角：前倾分配 + 呼吸（胸中一段）+ 头部注视（颈→头一段）。
func _torso_targets(dt: float, ctx: Dictionary) -> PackedFloat32Array:
	var lean: float = float(ctx["lean"])
	var breath: float = float(ctx.get("breath", 0.0))
	var out := PackedFloat32Array()
	for i in 5:
		out.append(lean * LEAN_SPLIT[i] + (breath if i == 2 else 0.0))
	var desired := 0.0
	if _look_w > 0.0005:
		var d: Vector2 = look_target - (ctx["pelvis"] as Vector2) \
				+ Vector2(0.0, Skeleton.SHOULDER_OFFSET.y)
		desired = clampf(atan2(d.x, -d.y), -max_look, max_look) * _facing
	Spring.damp(_look_state, desired, look_smooth_time, dt)
	out[4] = _look_state["p"]
	return out


## 手部 IK 目标：摆臂 → 握持模式（瞄准）→ 外部目标，依次按权重覆盖；
## 结果经临界阻尼跟随后解两骨 IK（肘朝身后）。位置相对肩，世界系。
func _solve_hands(dt: float, ctx: Dictionary, shoulder: Vector2) -> Dictionary:
	var f := _facing
	var swing := 0.0
	if bool(ctx["moving"]):
		swing = cos(TAU * float(ctx["phase"])) \
				* lerpf(arm_swing_walk, arm_swing_run, float(ctx["run_blend"]))
	var rest_o: Vector2 = Skeleton.HAND_REST_OUTER - Skeleton.SHOULDER_OFFSET
	var rest_i: Vector2 = Skeleton.HAND_REST_INNER - Skeleton.SHOULDER_OFFSET
	var targets := [
		shoulder + _local(rest_o + Vector2(-swing, -absf(swing) * 0.15)),
		shoulder + _local(rest_i + Vector2(swing, -absf(swing) * 0.15)),
	]
	var reach: float = Skeleton.ARM_REACH - 4.0
	var aim_dir := aim if aim != Vector2.ZERO else Vector2(f * 0.9, -0.35).normalized()
	var weapon_dir := Vector2.ZERO
	var grip_aimed := _grip_w * _aim_w
	if grip_aimed > 0.001:
		weapon_dir = _local(aim_dir)
		match grip:
			GRIP_SHAFT:
				# 主手握在瞄准轴上，副手沿杆身后一段；两点同在杆上
				var main := shoulder + aim_dir * shaft_hold
				targets[INNER] = targets[INNER].lerp(main, grip_aimed)
				targets[OUTER] = targets[OUTER].lerp(main - aim_dir * shaft_gap, grip_aimed)
			GRIP_BOW:
				# 持弓手前伸到位，拉弦手沿瞄准轴后拉到拉满
				var bow := shoulder + aim_dir * reach * 0.94
				var string := bow - aim_dir * lerpf(6.0, bow_draw_len, bow_draw) \
						+ Vector2(0.0, 10.0 * bow_draw)
				targets[OUTER] = targets[OUTER].lerp(bow, grip_aimed)
				targets[INNER] = targets[INNER].lerp(string, grip_aimed)
			_:
				targets[INNER] = targets[INNER].lerp(
						shoulder + aim_dir * reach * 0.86, grip_aimed)
	if _grip_w > 0.001 and grip == GRIP_SHIELD:
		# 举盾：外侧手抬到胸前偏前，不依赖瞄准
		targets[OUTER] = (targets[OUTER] as Vector2).lerp(
				shoulder + _local(SHIELD_GUARD), _grip_w)
	for side in 2:
		if _hand_w[side] > 0.001:
			targets[side] = (targets[side] as Vector2).lerp(_hand_target[side], _hand_w[side])
	var pos: Array[Vector2] = []
	var elbow: Array[Vector2] = []
	for side in 2:
		var state: Dictionary = _hand_state[side]
		if not _started:
			state["p"] = targets[side]
			state["v"] = Vector2.ZERO
		var hand: Vector2 = Spring.damp2(state, targets[side], hand_smooth_time, dt)
		# 肘朝「身后 + 向下」：手臂下垂时肘自然在身后，前伸 / 瞄准时垂直分量
		# 退化为向下——只给纯身后的方向在手臂前伸时与连线共线，肘会被甩到头顶
		var sol := IK.solve_position(shoulder, hand, Skeleton.ARM_UPPER_LEN,
				Skeleton.ARM_LOWER_LEN, Vector2(-f, 1.0)) as Dictionary
		pos.append(sol["end"])
		elbow.append(sol["joint"])
	_started = true
	return {"pos": pos, "elbow": elbow, "weapon_dir": weapon_dir}


func _local(v: Vector2) -> Vector2:
	return Vector2(v.x * _facing, v.y)
