class_name CharacterPoseBuffer
extends RefCounted
## 唯一姿态快照：关节坐标、足底接触点、骨盆、动作相位、事件与约束解。
##
## 2D 矢量肢体 / HD-2D 3D 实例桶 / crowd GPU 桶 / 旧 Skeleton2D rig 都只读这份缓冲，
## 各自不再持有动画状态，也不再自行改写骨骼。
##
## 姿态规范形 = 关节坐标（局部系）：原点 = 髋的站立 rest 位置，x = 面朝方向，
## y 向下，平地在 y = STAND_HIP_HEIGHT——与姿态表 character_pose_table.json 同一
## 约定，所以「姿态表给上半身 + 求解器给下肢」可以逐关节直接拼。
## 世界点 = origin + (x·facing, y)。

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")
const LegacySkeleton := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")

## 垂直状态
const GROUNDED := 0
const AIRBORNE := 1

var action_id: String = ""
var phase: float = 0.0
var frame_stamp: int = 0
## 46 个 float：23 关节的局部坐标，顺序 = CharacterSkeleton.JOINT_NAMES
var joints := PackedFloat32Array()
## 局部系原点的世界坐标；世界点 = origin + (x·facing, y)
var origin := Vector2.ZERO
var facing: float = 1.0
var pelvis_position := Vector2.ZERO
## 骨盆所跟踪的支撑面高度（世界 y，已平滑限速）
var pelvis_ground: float = 0.0
var vertical_state: int = GROUNDED
## "outer" / "inner" -> {contact: Vector2, ankle: Vector2, toe: Vector2,
##   knee: Vector2, planted: bool, swing_u: float}（世界坐标）
var feet: Dictionary = {}
## 本拍由固定步时间线发出的事件（渲染层只读，不据此改游戏状态）
var events: Array = []
## 约束解（世界坐标）：hand_outer / hand_inner 实际到手位置、aim 武器轴方向、
## weapon_dir（局部系）、look_target 等，供渲染与验收读取
var constraints: Dictionary = {}


func _init() -> void:
	joints.resize(Skeleton.CHANNELS)


func joint(idx: int) -> Vector2:
	return Vector2(joints[idx * 2], joints[idx * 2 + 1])


func set_joint(idx: int, p: Vector2) -> void:
	joints[idx * 2] = p.x
	joints[idx * 2 + 1] = p.y


func to_world(local: Vector2) -> Vector2:
	return origin + Vector2(local.x * facing, local.y)


func to_local(world: Vector2) -> Vector2:
	var d := world - origin
	return Vector2(d.x * facing, d.y)


## 写进 V2 内核的 pose 缓冲（SoA 布局：每单位 CHANNELS 个 float）。
## 批渲染器按 (world_x, ground_y, facing, unit_scale) 摆放：局部 y = STAND_HIP_HEIGHT
## 落在 ground_y 上，x 随 facing 镜像。
func write_pose(out: PackedFloat32Array, offset: int) -> void:
	if out.size() < offset + Skeleton.CHANNELS:
		return
	for k in Skeleton.CHANNELS:
		out[offset + k] = joints[k]


## 旧 Skeleton2D rig 的骨角适配器：骨名 → 相对 rest 的局部旋转（弧度，面朝系）。
## rig 节点自身做左右镜像时直接使用（局部角不随镜像变号）。
## 段的世界角取自关节坐标，骨长沿用旧骨架；hip / spine_root 不写，保持腿链父旋转为 0。
func to_bone_rotations() -> Dictionary:
	var out: Dictionary = {}
	for entry in Skeleton.LEGACY_BONES:
		var bone_name: String = entry[0]
		var a := joint(entry[1])
		var b := joint(entry[2])
		var rest_data: Dictionary = LegacySkeleton.SKELETON_DATA[entry[3]]
		var rest_angle := Vector2(float(rest_data["x"]), float(rest_data["y"])).angle()
		var parent_rot := 0.0
		for anc in entry[4]:
			parent_rot += float(out[anc])
		out[bone_name] = wrapf((b - a).angle() - rest_angle - parent_rot, -PI, PI)
	# head 骨不转自己的段，只让头圆的「上方向」等于新姿态的颈→头倾角
	var neck_rot := 0.0
	for anc in ["lower_torso", "chest_mid", "upper_torso", "neck"]:
		neck_rot += float(out[anc])
	var head_tilt := wrapf((joint(Skeleton.HEAD) - joint(Skeleton.NECK)).angle() - PI * 0.5,
			-PI, PI)
	out["head"] = wrapf(head_tilt - neck_rot, -PI, PI)
	return out


func is_valid() -> bool:
	for v in joints:
		if is_nan(v) or is_inf(v):
			return false
	if is_nan(pelvis_position.x) or is_nan(pelvis_position.y) \
			or is_inf(pelvis_position.x) or is_inf(pelvis_position.y):
		return false
	for k in feet:
		var c: Vector2 = feet[k]["contact"]
		if is_nan(c.x) or is_nan(c.y) or is_inf(c.x) or is_inf(c.y):
			return false
	return true


func planted_foot_count() -> int:
	var n := 0
	for k in feet:
		if bool(feet[k]["planted"]):
			n += 1
	return n


## 任一腿当前「髋到踝距离 / 腿长」的最大值：≤ 1 即全部可达（姿态不靠拉伸肢体凑数）。
func max_leg_stretch() -> float:
	var worst := 0.0
	for k in feet:
		worst = maxf(worst, (feet[k]["ankle"] as Vector2).distance_to(pelvis_position))
	return worst / Skeleton.LEG_REACH


func duplicate_buffer() -> CharacterPoseBuffer:
	var b := CharacterPoseBuffer.new()
	b.action_id = action_id
	b.phase = phase
	b.frame_stamp = frame_stamp
	b.joints = joints.duplicate()
	b.origin = origin
	b.facing = facing
	b.pelvis_position = pelvis_position
	b.pelvis_ground = pelvis_ground
	b.vertical_state = vertical_state
	b.feet = feet.duplicate(true)
	b.events = events.duplicate(true)
	b.constraints = constraints.duplicate(true)
	return b
