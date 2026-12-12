class_name KimodoMotionPlayerProto
extends RefCounted
## NVIDIA Kimodo 动捕动作加载器与 1:1 骨架重定向器（方案 A 原型）。
##
## 读取 kimodo_colab_batch.ipynb 导出的 JSON 动作文件（30Hz 3D 关节坐标序列），
## 按原版火柴人段长做等比重定向（保持脚底贴地、段长恒定），
## 并经 StickRig3DProto.apply_pose_inertial() 实现任意动作间丝滑惯性衔接（如奔跑 -> 滑铲 -> 起身）。

var _clips: Dictionary = {} # name -> {fps: float, frames: Array[Dictionary]}
var _current_clip: String = ""
var _play_time: float = 0.0
var _loop: bool = true


## 从目录或单个 JSON 文件加载 Kimodo 动作剪辑
func load_clip_file(path: String, clip_name: String = "") -> bool:
	if not FileAccess.file_exists(path):
		return false
	var txt: String = FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	var frames_raw: Variant = data.get("frames", [])
	if not (frames_raw is Array) or (frames_raw as Array).is_empty():
		return false
	var name_key: String = clip_name if not clip_name.is_empty() else str(data.get("name", path.get_file().get_basename()))
	var fps: float = float(data.get("fps", 30.0))
	var parsed_frames: Array[Dictionary] = []
	for fr: Variant in (frames_raw as Array):
		if fr is Dictionary:
			var pose_dict: Dictionary = {}
			for k: String in (fr as Dictionary).keys():
				var arr: Variant = (fr as Dictionary)[k]
				if arr is Array and (arr as Array).size() >= 3:
					pose_dict[k] = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
			parsed_frames.append(pose_dict)
	if parsed_frames.is_empty():
		return false
	_clips[name_key] = {"fps": fps, "frames": parsed_frames}
	return true


func has_clip(clip_name: String) -> bool:
	return _clips.has(clip_name)


func play(clip_name: String, loop: bool = true) -> void:
	if not _clips.has(clip_name):
		return
	if _current_clip != clip_name:
		_current_clip = clip_name
		_play_time = 0.0
	_loop = loop


## 推进播放并写入 rig.target_pose（由 rig.apply_pose_inertial 完成零跳变惯性衔接）
func step(rig: StickRig3DProto, dt: float, world_offset: Vector3 = Vector3.ZERO, blend_time: float = 0.07) -> bool:
	if _current_clip.is_empty() or not _clips.has(_current_clip):
		return false
	var clip: Dictionary = _clips[_current_clip]
	var fps: float = clip["fps"]
	var frames: Array[Dictionary] = clip["frames"]
	var total: int = frames.size()
	if total == 0:
		return false

	_play_time += dt
	var f_pos: float = _play_time * fps
	if _loop:
		f_pos = fmod(f_pos, float(total))
	else:
		f_pos = minf(f_pos, float(total - 1))

	var i0: int = clampi(int(floor(f_pos)), 0, total - 1)
	var i1: int = (i0 + 1) % total if _loop else mini(i0 + 1, total - 1)
	var frac: float = f_pos - floor(f_pos)
	var p0: Dictionary = frames[i0]
	var p1: Dictionary = frames[i1]

	var rest: Dictionary = StickRig3DProto.get_legacy_rest_pose()
	for j: String in StickRig3DProto.JOINTS:
		var v0: Vector3 = p0.get(j, rest[j])
		var v1: Vector3 = p1.get(j, rest[j])
		rig.target_pose[j] = v0.lerp(v1, frac) + world_offset

	rig.apply_pose_inertial(blend_time, dt)
	return true
