extends SceneTree
## 关键姿势烘焙器：AI K 出的 key pose 规格 → 可播放 .tres + 姿态表。
##
## 这是「K 帧母姿势 + 程序化求值」链路的入口，不是又一个正弦合成器：
## 规格里每个姿势由动画师/AI 显式给出手脚 IK 目标、髋角与脚掌贴地标记，
## 生成器只负责缓入缓出插值、循环闭合与事件/约束烘焙。
##
## 产物：
##   modules/stick_rig/animations/key_walk.tres / key_attack.tres（旧系统可预览）
##   modules/stick_rig/animations/key_pose_table.json（新 GPU 姿态表烘焙输入）
##
## 运行：
##   godot --headless --path stick-world --script res://tools/animation/generate_key_poses.gd
##   ... -- --check   # 只比对签名，不写文件

const SPEC_PATH := "res://tools/animation/key_pose_specs.json"
const OUT_DIR := "res://modules/stick_rig/animations/"
const TABLE_PATH := OUT_DIR + "key_pose_table.json"

var _fails: Array[String] = []


func _init() -> void:
	var check := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--check":
			check = true
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(SPEC_PATH))
	if not (raw is Dictionary):
		push_error("[KeyPoseBake] 规格解析失败")
		quit(1)
		return
	var fps := float((raw as Dictionary).get("fps", 30.0))
	var table := {"generator": "tools/animation/generate_key_poses.gd",
			"fps": fps, "actions": {}}
	for item in (raw as Dictionary).get("actions", []):
		var action: Dictionary = item as Dictionary
		var name := str(action.get("name", ""))
		if name.is_empty():
			_fails.append("缺 name")
			continue
		if not _validate(action, fps):
			continue
		var anim := _build_animation(action, fps)
		var out_path := OUT_DIR + name + ".tres"
		if check:
			if not ResourceLoader.exists(out_path):
				_fails.append("缺产物: " + out_path)
				continue
			var existing := load(out_path) as Animation
			if existing == null or signature(existing) != signature(anim):
				_fails.append("签名漂移: " + name)
			else:
				print("[KeyPoseBake] OK " + name)
		else:
			if ResourceSaver.save(anim, out_path) != OK:
				_fails.append("保存失败 " + out_path)
			else:
				print("[KeyPoseBake] 生成 " + ProjectSettings.globalize_path(out_path))
		table["actions"][name] = _table_for(action, fps)
	if not check:
		var f := FileAccess.open(TABLE_PATH, FileAccess.WRITE)
		if f == null:
			_fails.append("姿态表写入失败")
		else:
			f.store_string(JSON.stringify(table, "  "))
			f.close()
			print("[KeyPoseBake] 生成 " + ProjectSettings.globalize_path(TABLE_PATH))
	else:
		if not FileAccess.file_exists(TABLE_PATH):
			_fails.append("缺产物: " + TABLE_PATH)
		elif _table_signature(table) != _table_signature(JSON.parse_string(
				FileAccess.get_file_as_string(TABLE_PATH))):
			_fails.append("姿态表签名漂移")
		else:
			print("[KeyPoseBake] OK key_pose_table.json")
	print("[KeyPoseBake] %s failures=%d" % ["CHECK" if check else "BAKE", _fails.size()])
	for f in _fails:
		push_error("[KeyPoseBake] " + f)
	quit(0 if _fails.is_empty() else 1)


## 规格自检：时刻递增、首尾闭合（循环动作）、贴地标记与脚高一致、事件在时长内。
func _validate(action: Dictionary, fps: float) -> bool:
	var poses: Array = action.get("key_poses", [])
	var ok := true
	var last_t := -1.0
	for p in poses:
		var d: Dictionary = p as Dictionary
		var t := float(d.get("t", 0.0))
		if t <= last_t:
			_fails.append("%s: 关键帧时刻未递增" % action.get("name", "?"))
			ok = false
		last_t = t
		var flat := str(d.get("foot_flat", ""))
		var outer_y := float((d.get("outfoot", [0, 131]) as Array)[1])
		var inner_y := float((d.get("innerfoot", [0, 131]) as Array)[1])
		if flat in ["both", "outer"] and outer_y < 130.0:
			_fails.append("%s@%.2f: outer 标记贴地却悬空" % [action.get("name", "?"), t])
			ok = false
		if flat in ["both", "inner"] and inner_y < 130.0:
			_fails.append("%s@%.2f: inner 标记贴地却悬空" % [action.get("name", "?"), t])
			ok = false
	if bool(action.get("loop", false)) and poses.size() >= 2:
		var a: Dictionary = poses[0] as Dictionary
		var b: Dictionary = poses[poses.size() - 1] as Dictionary
		if str(a.get("label", "")) != str(b.get("label", "")) \
				or not _v2(a, "outfoot").is_equal_approx(_v2(b, "outfoot")):
			_fails.append("%s: 循环首尾关键姿势不闭合" % action.get("name", "?"))
			ok = false
	for e in action.get("events", []):
		if float((e as Dictionary).get("time", 0.0)) > float(action.get("length", 1.0)):
			_fails.append("%s: 事件超出动作时长" % action.get("name", "?"))
			ok = false
	return ok


static func _v2(d: Dictionary, key: String) -> Vector2:
	var a: Array = d.get(key, [0, 0]) as Array
	return Vector2(float(a[0]), float(a[1]))


static func _ease(kind: String, u: float) -> float:
	match kind:
		"in": return u * u
		"out": return 1.0 - (1.0 - u) * (1.0 - u)
		"inout": return u * u * (3.0 - 2.0 * u)
		_: return u


## 关键姿势插值：唯一入口，.tres 与姿态表共用，杜绝两处口径分叉。
static func sample_pose(action: Dictionary, t: float) -> Dictionary:
	var poses: Array = action.get("key_poses", []) as Array
	var a: Dictionary = poses[0] as Dictionary
	var b: Dictionary = poses[poses.size() - 1] as Dictionary
	for i in range(poses.size() - 1):
		var p0: Dictionary = poses[i] as Dictionary
		var p1: Dictionary = poses[i + 1] as Dictionary
		if t >= float(p0.get("t", 0.0)) and t <= float(p1.get("t", 0.0)):
			a = p0
			b = p1
			break
	var t0 := float(a.get("t", 0.0))
	var t1 := float(b.get("t", 0.0))
	var u := 0.0 if t1 <= t0 else clampf((t - t0) / (t1 - t0), 0.0, 1.0)
	var e := _ease(str(a.get("ease", "inout")), u)
	var out := {}
	for k in ["outfoot", "innerfoot", "outhand", "innerhand"]:
		out[k] = _v2(a, k).lerp(_v2(b, k), e)
	out["hip_rot"] = deg_to_rad(lerpf(float(a.get("hip_rot_deg", 0.0)),
			float(b.get("hip_rot_deg", 0.0)), e))
	out["hip_y"] = lerpf(float(a.get("hip_y", 0.0)), float(b.get("hip_y", 0.0)), e)
	# 运动学约束：脚掌面是否贴地由脚踝高度直接判定，不靠标记插值。
	out["foot_flat"] = {
		"outer": float((out["outfoot"] as Vector2).y) >= 130.0,
		"inner": float((out["innerfoot"] as Vector2).y) >= 130.0,
	}
	return out


func _build_animation(action: Dictionary, fps: float) -> Animation:
	var anim := Animation.new()
	var duration := float(action.get("length", 1.0))
	anim.length = duration
	anim.loop_mode = Animation.LOOP_LINEAR if bool(action.get("loop", false)) \
			else Animation.LOOP_NONE
	anim.step = 1.0 / fps
	var tracks := {
		"../Node2D/outfoot:position": "outfoot",
		"../Node2D/innerfoot:position": "innerfoot",
		"../Node2D/outhand:position": "outhand",
		"../Node2D/innerhand:position": "innerhand",
		"hip:rotation": "hip_rot",
		"hip:position": "hip_y",
		"..:position": "root_y",
	}
	var samples := maxi(1, roundi(duration * fps))
	for path in tracks.keys():
		var idx := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(idx, NodePath(str(path)))
		anim.track_set_interpolation_type(idx, Animation.INTERPOLATION_LINEAR)
		anim.track_set_interpolation_loop_wrap(idx, true)
		for i in range(samples + 1):
			var t := duration * float(i) / float(samples)
			var pose := sample_pose(action, t)
			var key: String = str(tracks[path])
			var value: Variant
			if key in ["outfoot", "innerfoot", "outhand", "innerhand"]:
				value = pose[key]
			elif key == "hip_rot":
				value = float(pose["hip_rot"])
			elif key == "hip_y":
				value = Vector2(0.0, float(pose["hip_y"]))
			else:
				# 根节点不产生 root motion：垂直起伏只走 hip，避免双重位移。
				value = Vector2.ZERO
			anim.track_insert_key(idx, t, value)
	var events: Array = []
	for item in action.get("events", []):
		var e: Dictionary = item as Dictionary
		events.append({"time": float(e.get("time", 0.0)),
				"name": str(e.get("name", "")), "string": str(e.get("string", "")),
				"int": 0, "float": 0.0})
	anim.set_meta("anim_events", events)
	anim.set_meta("key_pose_spec", {
		"generator": "tools/animation/generate_key_poses.gd",
		"loop": bool(action.get("loop", false)),
		"pose_times": _pose_times(action),
		"foot_flat_rule": "ankle_y >= 130",
	})
	return anim


static func _pose_times(action: Dictionary) -> Array:
	var out: Array = []
	for p in action.get("key_poses", []):
		out.append(float((p as Dictionary).get("t", 0.0)))
	return out


func _table_for(action: Dictionary, fps: float) -> Dictionary:
	var duration := float(action.get("length", 1.0))
	var samples := maxi(1, roundi(duration * fps))
	var frames: Array = []
	for i in range(samples + 1):
		var t := duration * float(i) / float(samples)
		var p := sample_pose(action, t)
		var of: Vector2 = p["outfoot"]
		var inf: Vector2 = p["innerfoot"]
		var oh: Vector2 = p["outhand"]
		var ih: Vector2 = p["innerhand"]
		frames.append({
			"t": t,
			"outfoot": [of.x, of.y],
			"innerfoot": [inf.x, inf.y],
			"outhand": [oh.x, oh.y],
			"innerhand": [ih.x, ih.y],
			"hip_rot": p["hip_rot"], "hip_y": p["hip_y"],
			"foot_flat": p["foot_flat"],
		})
	return {"length": duration, "loop": bool(action.get("loop", false)),
			"events": action.get("events", []), "key_poses": action.get("key_poses", []),
			"frames": frames}


static func _table_signature(t: Variant) -> String:
	if not (t is Dictionary):
		return ""
	var d: Dictionary = t as Dictionary
	var parts := PackedStringArray()
	var actions: Dictionary = d.get("actions", {}) as Dictionary
	var names: Array = actions.keys()
	names.sort()
	for name in names:
		var a: Dictionary = actions[name] as Dictionary
		parts.append("%s:%.3f:%d" % [str(name), float(a.get("length", 0.0)),
				(a.get("frames", []) as Array).size()])
		for p in a.get("key_poses", []):
			parts.append("%.3f=%s" % [float((p as Dictionary).get("t", 0.0)),
					str((p as Dictionary).get("label", ""))])
	return "|".join(parts)


static func signature(anim: Animation) -> String:
	var parts := PackedStringArray()
	parts.append("%.3f/%d" % [anim.length, anim.loop_mode])
	for i in anim.get_track_count():
		parts.append(str(anim.track_get_path(i)))
		for k in anim.track_get_key_count(i):
			parts.append("%.3f=%s" % [anim.track_get_key_time(i, k),
					str(anim.track_get_key_value(i, k))])
	for e in anim.get_meta("anim_events", []):
		parts.append("%.3f|%s" % [float((e as Dictionary).get("time", 0.0)),
				str((e as Dictionary).get("name", ""))])
	return "|".join(parts)
