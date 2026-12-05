extends SceneTree
## 工作动作烘焙器：语义规格 JSON → 可复现的 Animation .tres。
##
## 生产设施只需要声明 station_tags / tool / primitive / cadence / 事件，
## 不需要为每个建筑手 K 一段动画。本生成器把动作基元（敲击/摇晃/搅拌）
## 展开成全骨旋转轨；输出 .tres 是产物，禁止手改。
##
## 运行：
##   godot --headless --path stick-world --script \
##     res://tools/animation/generate_work_actions.gd -- --check
##   godot --headless --path stick-world --script \
##     res://tools/animation/generate_work_actions.gd
## --check 只比对现有 .tres 的轨道/事件签名，不写文件。

const Skeleton := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")

const SPEC_PATH := "res://tools/animation/work_action_specs.json"
const OUT_DIR := "res://modules/stick_rig/animations/"
const SAMPLE_FPS := 30.0
const TAU := 6.2831853

var _fails: Array[String] = []


func _init() -> void:
	var check := false
	for arg in OS.get_cmdline_user_args():
		if arg == "--check":
			check = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SPEC_PATH))
	if not (parsed is Dictionary) or not (parsed as Dictionary).has("specs"):
		push_error("[WorkActionBake] 规格文件解析失败: " + SPEC_PATH)
		quit(1)
		return
	var paths := _bone_paths()
	for raw in (parsed as Dictionary)["specs"]:
		var spec: Dictionary = raw as Dictionary
		var anim := _build_animation(spec, paths)
		var name := str(spec.get("name", ""))
		if name.is_empty():
			_fails.append("缺 name")
			continue
		var out_path := OUT_DIR + name + ".tres"
		if check:
			if not ResourceLoader.exists(out_path):
				_fails.append("缺产物: " + out_path)
				continue
			var existing := load(out_path) as Animation
			if existing == null or signature(existing) != signature(anim):
				_fails.append("签名漂移: " + name)
			else:
				print("[WorkActionBake] OK " + name)
		else:
			var err := ResourceSaver.save(anim, out_path)
			if err != OK:
				_fails.append("保存失败 %s (%d)" % [name, err])
			else:
				print("[WorkActionBake] 生成 " + ProjectSettings.globalize_path(out_path))
	print("[WorkActionBake] %s failures=%d" % [
			"CHECK" if check else "BAKE", _fails.size()])
	for f in _fails:
		push_error("[WorkActionBake] " + f)
	quit(0 if _fails.is_empty() else 1)


## 由骨架拓扑推出全部 Bone2D 的 NodePath（id → 路径），与 rig 构建同源。
func _bone_paths() -> Dictionary:
	var data: Dictionary = Skeleton.SKELETON_DATA
	var out: Dictionary = {}
	var visited: Dictionary = {}
	for id in data.keys():
		_visit_path(int(id), data, visited, out)
	return out


func _visit_path(id: int, data: Dictionary, visited: Dictionary, out: Dictionary) -> void:
	if visited.has(id) or not data.has(id):
		return
	visited[id] = true
	var entry: Dictionary = data[id]
	var parent: int = int(entry.get("parent", -1))
	if parent >= 0:
		_visit_path(parent, data, visited, out)
	var bone_name := str(Skeleton.BONE_NAMES.get(id, "bone_%d" % id))
	out[id] = (str(out.get(parent, "")) + "/" + bone_name) if parent >= 0 else bone_name


func _build_animation(spec: Dictionary, paths: Dictionary) -> Animation:
	var anim := Animation.new()
	var duration := maxf(0.1, float(spec.get("duration", 1.0)))
	anim.length = duration
	anim.loop_mode = Animation.LOOP_LINEAR if bool(spec.get("loop", true)) \
			else Animation.LOOP_NONE
	anim.step = 1.0 / SAMPLE_FPS
	var samples := maxi(1, roundi(duration * SAMPLE_FPS))
	var sorted: Array = paths.values()
	sorted.sort()
	for bone_path in sorted:
		var idx := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(idx, NodePath(str(bone_path) + ":rotation"))
		anim.track_set_interpolation_type(idx, Animation.INTERPOLATION_LINEAR)
		anim.track_set_interpolation_loop_wrap(idx, true)
		for i in range(samples + 1):
			var t := duration * float(i) / float(samples)
			anim.track_insert_key(idx, t, _sample_bone(spec, str(bone_path), t, duration))
	var events: Array = []
	for raw in spec.get("events", []):
		var e: Dictionary = raw as Dictionary
		events.append({
			"time": float(e.get("time", 0.0)),
			"name": str(e.get("name", "")),
			"string": str(e.get("string", "")),
			"int": int(e.get("int", 0)),
			"float": float(e.get("float", 0.0)),
		})
	anim.set_meta("anim_events", events)
	anim.set_meta("action_spec", {
		"primitive": str(spec.get("primitive", "")),
		"tool": str(spec.get("tool", "")),
		"station_tags": spec.get("station_tags", []),
		"generator": "tools/animation/generate_work_actions.gd",
	})
	return anim


## 动作基元求值：返回骨骼相对 rest 的旋转（弧度）。其余骨骼保持 0，避免
## 切动作时残留上一动画的姿态。
func _sample_bone(spec: Dictionary, bone_path: String, t: float, duration: float) -> float:
	var cycles := maxf(1.0, float(spec.get("cycles", 1.0)))
	var p := fposmod(t / duration * cycles, 1.0)
	var amp := deg_to_rad(float(spec.get("amplitude_deg", 20.0)))
	var upper := 0.0
	var forearm := 0.0
	var wrist := 0.0
	var torso := 0.0
	var head := 0.0
	match str(spec.get("primitive", "")):
		"strike":
			# 预备 → 快速下击 → 缓慢收势；峰值落在约 0.42 周期，对应 Mine 事件。
			var swing := sin(TAU * (p - 0.17))
			upper = amp * swing
			forearm = -amp * 0.42 * swing
			wrist = amp * 0.18 * sin(TAU * (p - 0.09))
			torso = amp * 0.10 * sin(TAU * (p - 0.22))
			head = -amp * 0.04 * swing
		"shake":
			var q := sin(TAU * p)
			forearm = amp * q
			wrist = amp * 1.25 * sin(TAU * p + 0.7)
			upper = amp * 0.18 * q
			torso = -amp * 0.08 * q
		"stir":
			# 上臂/前臂相位差形成近圆形工具轨迹。
			upper = amp * 0.42 * sin(TAU * p)
			forearm = amp * 0.58 * cos(TAU * p)
			wrist = amp * 0.30 * sin(TAU * p + PI * 0.5)
			torso = amp * 0.06 * sin(TAU * p)
		_:
			return 0.0
	if bone_path.ends_with("upper_arm_inner"):
		return upper
	if bone_path.ends_with("forearm_inner"):
		return forearm
	if bone_path.ends_with("weapon_hand"):
		return wrist
	if bone_path.ends_with("lower_torso"):
		return torso
	if bone_path.ends_with("head"):
		return head
	if bone_path.ends_with("upper_arm_outer"):
		return -upper * 0.18
	return 0.0


## 用于 --check 的可复现签名：时长、循环、每轨每键、事件与生成规格。
static func signature(anim: Animation) -> String:
	# 只取能决定播放结果的字段，且 float 统一 3 位小数：ResourceSaver 会把
	# float64 落成 float32，逐位比较会把同一份规格误判为漂移。
	var parts := PackedStringArray()
	parts.append("%.3f/%d" % [anim.length, anim.loop_mode])
	for i in anim.get_track_count():
		parts.append(str(anim.track_get_path(i)))
		for k in anim.track_get_key_count(i):
			parts.append("%s=%s" % [
					_q(anim.track_get_key_time(i, k)),
					_q(float(anim.track_get_key_value(i, k)))])
	for raw in anim.get_meta("anim_events", []):
		var e: Dictionary = raw as Dictionary
		parts.append("%.3f|%s|%s" % [
				float(e.get("time", 0.0)), str(e.get("name", "")),
				str(e.get("string", ""))])
	var spec: Dictionary = anim.get_meta("action_spec", {}) as Dictionary
	for key in ["primitive", "tool", "generator"]:
		parts.append(str(spec.get(key, "")))
	for tag in spec.get("station_tags", []):
		parts.append(str(tag))
	return "|".join(parts)


## 3 位小数且把负零归一：float64→float32 落盘后的 -1e-17 不应算漂移。
static func _q(v: float) -> String:
	return "%.3f" % (0.0 if absf(v) < 0.0005 else v)
