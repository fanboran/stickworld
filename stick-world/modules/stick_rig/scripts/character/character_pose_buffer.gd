class_name CharacterPoseBuffer
extends RefCounted
## 唯一姿态快照：骨架、足底接触点、骨盆、动作相位与事件的不可变输出。
##
## 2D 矢量肢体 / HD-2D 3D 实例桶 / crowd GPU 桶只读这份缓冲，
## 各自不再持有动画状态，也不再自行改写骨骼。

var action_id: String = ""
var phase: float = 0.0
var frame_stamp: int = 0
## 骨名 -> 相对 rest 的旋转增量（弧度）
var bone_rotations: Dictionary = {}
## "outer" / "inner" -> {contact: Vector2, planted: bool, swing_u: float}
var feet: Dictionary = {}
var pelvis_position: Vector2 = Vector2.ZERO
var pelvis_ground: float = 0.0
## 本拍由固定步时间线发出的事件（渲染层只读，不据此改游戏状态）
var events: Array = []
## 上肢/道具约束解（主手握点、副手握点、工具接触点），由后续层填充
var constraints: Dictionary = {}


func is_valid() -> bool:
	for k in bone_rotations:
		var v: float = float(bone_rotations[k])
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


func rotation_of(bone: String) -> float:
	return float(bone_rotations.get(bone, 0.0))


func duplicate_buffer() -> CharacterPoseBuffer:
	var b := CharacterPoseBuffer.new()
	b.action_id = action_id
	b.phase = phase
	b.frame_stamp = frame_stamp
	b.bone_rotations = bone_rotations.duplicate()
	b.feet = feet.duplicate(true)
	b.pelvis_position = pelvis_position
	b.pelvis_ground = pelvis_ground
	b.events = events.duplicate(true)
	b.constraints = constraints.duplicate(true)
	return b
