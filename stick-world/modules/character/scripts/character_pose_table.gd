extends RefCounted
## 姿态表运行时读取器 —— 新角色系统唯一的动作数据入口。
##
## 数据由 tools/animation/bake_character_pose_table.gd 离线烘焙，运行时只读：
## 不加载 StickmanRig 场景、不建 Bone2D、不跑 AnimationTree。
## 每帧姿态 = 23 个关节的 (x,y) 共 46 个 float，按 (action_id, phase) 线性插值。

const TABLE_PATH := "res://modules/character/data/character_pose_table.json"

var joints: Array[String] = []
var channels: int = 0
var action_names: Array[String] = []
var _actions: Dictionary = {}
var _id_of: Dictionary = {}
var head_radius: float = 23.0
var load_error: String = ""
## 热路径缓存：固定步内核每 tick 每单位都要查长度/循环/事件/帧表，
## 走字符串键字典会吃掉大部分预算。加载后按 action_id 直接索引。
var _lengths := PackedFloat32Array()
var _loops := PackedByteArray()
var _sources := PackedStringArray()
var _frames_by_id: Array = []
var _events_by_id: Array = []


func load_table() -> bool:
	if not FileAccess.file_exists(TABLE_PATH):
		load_error = "缺姿态表: " + TABLE_PATH
		return false
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(TABLE_PATH))
	if not (raw is Dictionary):
		load_error = "姿态表解析失败"
		return false
	var d: Dictionary = raw as Dictionary
	for j in d.get("joints", []):
		joints.append(str(j))
	channels = joints.size() * 2
	head_radius = float(d.get("head_radius", 23.0))
	var acts: Dictionary = d.get("actions", {}) as Dictionary
	var names: Array = acts.keys()
	names.sort()
	for n in names:
		var a: Dictionary = acts[n] as Dictionary
		var frames_in: Array = a.get("frames", []) as Array
		if frames_in.is_empty():
			load_error = "动作无姿态帧: " + str(n)
			return false
		var frames: Array[PackedFloat32Array] = []
		for fr in frames_in:
			var buf := PackedFloat32Array()
			buf.resize(channels)
			var arr: Array = fr as Array
			for k in mini(arr.size(), channels):
				buf[k] = float(arr[k])
			frames.append(buf)
		var id: int = action_names.size()
		action_names.append(str(n))
		_id_of[str(n)] = id
		_actions[str(n)] = {
			"id": id,
			"length": float(a.get("length", 1.0)),
			"loop": bool(a.get("loop", false)),
			"events": a.get("events", []),
			"source": str(a.get("source", "")),
			"frames": frames,
		}
		_lengths.append(float(a.get("length", 1.0)))
		_loops.append(1 if bool(a.get("loop", false)) else 0)
		_sources.append(str(a.get("source", "")))
		_frames_by_id.append(frames)
		_events_by_id.append(a.get("events", []))
	return true


func action_count() -> int:
	return action_names.size()


func action_id(name: String) -> int:
	return int(_id_of.get(name, -1))


func action_name(id: int) -> String:
	return action_names[id] if id >= 0 and id < action_names.size() else ""


func has_action(name: String) -> bool:
	return _id_of.has(name)


func length_of(id: int) -> float:
	return _lengths[id] if id >= 0 and id < _lengths.size() else 1.0


func is_loop(id: int) -> bool:
	return _loops[id] == 1 if id >= 0 and id < _loops.size() else false


func events_of(id: int) -> Array:
	return _events_by_id[id] if id >= 0 and id < _events_by_id.size() else []


func frame_count(id: int) -> int:
	return (_frames_by_id[id] as Array).size() \
			if id >= 0 and id < _frames_by_id.size() else 0


func source_of(id: int) -> String:
	return _sources[id] if id >= 0 and id < _sources.size() else ""


## 采样到 out[offset .. offset+channels)。越界/未加载时写 0，不抛异常。
## 热路径：只做数组索引 + 46 次 lerp，无字符串键查找。
func sample(id: int, t: float, out: PackedFloat32Array, offset: int) -> void:
	if id < 0 or id >= _frames_by_id.size() or out.size() < offset + channels:
		return
	var frames: Array = _frames_by_id[id] as Array
	var n: int = frames.size()
	var length: float = _lengths[id]
	var u: float = clampf(t / maxf(length, 0.00001), 0.0, 1.0) * float(n - 1)
	var i0: int = mini(int(floorf(u)), n - 1)
	var i1: int = mini(i0 + 1, n - 1)
	var f: float = clampf(u - float(i0), 0.0, 1.0)
	var p0: PackedFloat32Array = frames[i0]
	var p1: PackedFloat32Array = frames[i1]
	for k in channels:
		out[offset + k] = lerpf(p0[k], p1[k], f)


## 循环动作首尾姿势的最大通道差（验收口径）。
func loop_closure_error(name: String) -> float:
	if not _id_of.has(name):
		return -1.0
	var a: Dictionary = _actions[name] as Dictionary
	var frames: Array = a["frames"] as Array
	var p0: PackedFloat32Array = frames[0]
	var p1: PackedFloat32Array = frames[frames.size() - 1]
	var err: float = 0.0
	for k in channels:
		err = maxf(err, absf(p0[k] - p1[k]))
	return err


func has_non_finite() -> bool:
	for n in action_names:
		var frames: Array = (_actions[n] as Dictionary)["frames"] as Array
		for p in frames:
			for v in p as PackedFloat32Array:
				if not is_finite(v):
					return true
	return false
