extends Node
## 角色动作审查台：真实 StickmanRig + 原始 Animation 资源的确定性逐帧出图。
##
## 这里只审「剪辑 → 骨架 → 当前渲染器」，不跑行为状态机、不跑程序化叠加。
## 运行时过渡、LOD、HD-2D 另有场景验收；分开采样才能定位问题属于哪一层。
##
## 用法（必须经不可见桌面入口）：
##   bash tools/dev/shot.sh res://tests/dev/char_anim_review.tscn -- \
##     --out=F:/VSCode/stickworld/.temp/char-anim/stick-world/temp/anim_review/baseline/clips
## 可选参数：--anims=idle,walk,attack --fps=15 --columns=8 --weapon=0
##
## 每个动作输出 frames/NNN.png 与 <动作>_sheet.png；manifest.json 记录时长、
## 事件、轨道和循环闭合误差。改动画后以相同参数跑到另一目录即可做帧条对照。

const RIG_SCENE: PackedScene = preload("res://modules/stick_rig/scenes/stickman_test.tscn")
const RigAPI := preload("res://modules/stick_rig/api.gd")
const HAND_BONE := "hip/spine_root/lower_torso/chest_mid/upper_torso/upper_arm_inner/forearm_inner/hand_inner/weapon_hand"

const DEFAULT_ANIMS: Array[String] = [
	"idle", "idle_v2", "walk", "run", "walk_carry", "build", "arrive",
	"work_hammer", "work_shake", "work_stir",
	"attack", "attack_2", "attack_spear", "attack_pickaxe", "attack_staff",
	"attack_bow_hold", "attack_bow_release", "block", "hit_front", "hit_back",
	"dead", "dead_headshot",
]
const CELL := Vector2i(240, 320)
const RIG_ORIGIN := Vector2(120, 128)
const GROUND_Y := 274
const BG := Color(0.075, 0.085, 0.105)

var _out_dir := "res://temp/anim_review/baseline/clips"
var _fps := 15.0
var _columns := 8
var _weapon := 0
var _anims: Array[String] = DEFAULT_ANIMS.duplicate()
var _viewport: SubViewport
var _rig: Node2D
var _player: AnimationPlayer
var _tree: AnimationTree
var _caption: Label
var _rest_rot: Dictionary = {}
var _rest_pos: Dictionary = {}
var _failures: Array[String] = []
var _manifest: Dictionary = {"fps": 15.0, "animations": {}}


func _ready() -> void:
	_parse_args()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	await _build_stage()
	await _run()
	_write_manifest()
	print("[AnimReview] DONE out=%s failures=%d" % [
			ProjectSettings.globalize_path(_out_dir), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--fps="):
			_fps = maxf(1.0, arg.trim_prefix("--fps=").to_float())
		elif arg.begins_with("--columns="):
			_columns = maxi(1, arg.trim_prefix("--columns=").to_int())
		elif arg.begins_with("--weapon="):
			_weapon = arg.trim_prefix("--weapon=").to_int()
		elif arg.begins_with("--anims="):
			_anims.clear()
			for name in arg.trim_prefix("--anims=").split(",", false):
				_anims.append(name)
	_manifest["fps"] = _fps


func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.size = CELL
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = Vector2(CELL)
	# 背景必须压在骨架描边层（z=-1）之下，否则默认 z=0 会把白描边整层盖掉。
	bg.z_index = -10
	_viewport.add_child(bg)
	var ground := ColorRect.new()
	ground.color = Color(0.34, 0.37, 0.42)
	ground.position = Vector2(0, GROUND_Y)
	ground.size = Vector2(CELL.x, 1)
	ground.z_index = -9
	_viewport.add_child(ground)
	var inst: Node2D = RIG_SCENE.instantiate() as Node2D
	inst.set_script(null)
	_rig = inst.get_node("OutlineGroup/StickmanRig") as Node2D
	_rig.position = RIG_ORIGIN
	# 审查台固定走矢量肢体：与渲染批桶的脏标记/flush 节奏解耦。
	_rig.set("force_vector_limbs", true)
	_viewport.add_child(inst)
	# StickmanRig._ready 要等进树后的下一帧才装配骨骼/动画库/叠加层。
	await get_tree().process_frame
	_player = _rig.get_node("AnimationPlayer") as AnimationPlayer
	_tree = _rig.get_node("AnimationTree") as AnimationTree
	_rig.set("outline_zoom_external", true)
	_rig.call("set_outline_canvas_scale", 1.0)
	# 与游戏内 WeaponMount 同一挂载函数：GripPoint 必须落在主手骨原点。
	var weapon_scene: PackedScene = load(RigAPI.WEAPON_SCENE_PATHS.get(_weapon,
			RigAPI.WEAPON_SWORD_PATH)) as PackedScene
	RigAPI.WEAPON_SCRIPT.mount_to_bone(weapon_scene,
			_rig.get_node_or_null(HAND_BONE) as Node2D, "Weapon")
	# 停自动时钟；后续只用 AnimationPlayer.seek 推进到绝对时刻。
	_rig.call("set_anim_update_hz", 0.0)
	_tree.active = false
	_player.speed_scale = 0.0
	for id in _rig.call("get_bone_ids"):
		var bone := _rig.call("get_bone_by_id", id) as Bone2D
		if bone != null:
			_rest_rot[id] = bone.rotation
			_rest_pos[id] = bone.position
	_caption = Label.new()
	_caption.position = Vector2(7, 296)
	_caption.add_theme_font_size_override("font_size", 13)
	_caption.add_theme_color_override("font_color", Color(0.8, 0.84, 0.9))
	_viewport.add_child(_caption)


func _run() -> void:
	for anim_name in _anims:
		if not _player.has_animation(anim_name):
			_failures.append("缺动画: " + anim_name)
			continue
		await _capture_anim(anim_name, _player.get_animation(anim_name))


func _capture_anim(anim_name: String, anim: Animation) -> void:
	var anim_dir := _out_dir.path_join(anim_name).path_join("frames")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(anim_dir))
	var count := maxi(1, ceili(anim.length * _fps)) + 1
	var rows := ceili(float(count) / float(_columns))
	var sheet := Image.create(_columns * CELL.x, rows * CELL.y, false, Image.FORMAT_RGBA8)
	sheet.fill(BG.darkened(0.25))
	var events: Array = anim.get_meta("anim_events", [])
	var track_report := _audit_tracks(anim)
	var first_pose := PackedFloat64Array()
	var last_pose := PackedFloat64Array()
	var times: Array[float] = []
	for i in count:
		var t := anim.length * float(i) / float(maxi(1, count - 1))
		times.append(t)
		_reset_pose()
		_player.play(anim_name)
		_player.seek(t, true)
		_caption.text = "%s  %.3fs" % [anim_name, t]
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := _viewport.get_texture().get_image()
		# SubViewport 回读可能是 RGB8；帧条 Image 是 RGBA8，格式不一致 blit 会
		# 静默失败，必须先统一格式。
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var err := img.save_png(anim_dir.path_join("%03d.png" % i))
		if err != OK:
			_failures.append("保存失败: %s/%03d" % [anim_name, i])
		var x := (i % _columns) * CELL.x
		var y := (i / _columns) * CELL.y
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(x, y))
		var event_color := _event_color(events, t)
		if event_color.a > 0.0:
			sheet.fill_rect(Rect2i(x, y, CELL.x, 4), event_color)
		var pose := _pose_signature()
		if i == 0:
			first_pose = pose
		if i == count - 1:
			last_pose = pose
	var sheet_path := _out_dir.path_join(anim_name + "_sheet.png")
	var sheet_err := sheet.save_png(sheet_path)
	if sheet_err != OK:
		_failures.append("帧条保存失败: " + anim_name)
	var closure := _pose_distance(first_pose, last_pose)
	_manifest["animations"][anim_name] = {
		"duration": anim.length,
		"loop": anim.loop_mode != Animation.LOOP_NONE,
		"frames": count,
		"times": times,
		"events": events,
		"tracks": track_report,
		"loop_closure_max_angle_deg": closure,
		"sheet": ProjectSettings.globalize_path(sheet_path),
	}
	print("[AnimReview] %s len=%.4f frames=%d closure=%.3f tracks=%s" % [
			anim_name, anim.length, count, closure, track_report])


func _audit_tracks(anim: Animation) -> Dictionary:
	var invalid: Array[String] = []
	var non_finite: Array[String] = []
	for i in anim.get_track_count():
		var path := anim.track_get_path(i)
		if _rig.get_node_or_null(NodePath(String(path).split(":")[0])) == null:
			invalid.append(String(path))
		for k in anim.track_get_key_count(i):
			var value: Variant = anim.track_get_key_value(i, k)
			if (value is float and not is_finite(value)) \
					or (value is Vector2 and not value.is_finite()):
				non_finite.append("%s@%d" % [path, k])
	if not invalid.is_empty():
		_failures.append("无效轨道: %s %s" % [anim.resource_path, invalid])
	if not non_finite.is_empty():
		_failures.append("非有限值: %s %s" % [anim.resource_path, non_finite])
	return {"count": anim.get_track_count(), "invalid": invalid, "non_finite": non_finite}


func _reset_pose() -> void:
	for id in _rest_rot:
		var bone := _rig.call("get_bone_by_id", id) as Bone2D
		bone.rotation = _rest_rot[id]
		bone.position = _rest_pos[id]


func _pose_signature() -> PackedFloat64Array:
	var out := PackedFloat64Array()
	for id in _rig.call("get_bone_ids"):
		var bone := _rig.call("get_bone_by_id", id) as Bone2D
		if bone != null:
			out.append(bone.global_position.x)
			out.append(bone.global_position.y)
			out.append(rad_to_deg(bone.global_rotation))
	return out


static func _pose_distance(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	var result := 0.0
	for i in range(0, mini(a.size(), b.size()), 3):
		result = maxf(result, absf(a[i] - b[i]))
		result = maxf(result, absf(a[i + 1] - b[i + 1]))
		result = maxf(result, absf(wrapf(a[i + 2] - b[i + 2], -180.0, 180.0)))
	return result


static func _event_color(events: Array, t: float) -> Color:
	for event in events:
		if absf(float(event.get("time", -1.0)) - t) < 0.0001:
			match String(event.get("name", "")):
				"Hit": return Color(0.95, 0.25, 0.22)
				"Sound": return Color(0.95, 0.72, 0.2)
				_: return Color(0.3, 0.75, 0.95)
	return Color(0.0, 0.0, 0.0, 0.0)


func _write_manifest() -> void:
	_manifest["failures"] = _failures
	var file := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_manifest, "  "))
		file.close()
	else:
		push_error("[AnimReview] manifest 写入失败: " + _out_dir)
