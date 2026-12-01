extends Node
## 程序化动作审查台：把 CharacterPoseSolver 的姿态写到**真实 StickmanRig 骨骼**，
## 固定机位逐帧出图，判读足底锁定、跨台阶落点、急停收步与跑步机步态。
##
## 与 char_anim_review.tscn 的分工：那边审「旧 K 帧 → 骨架」，这边审
## 「程序化求值 → 骨架」，同机位同 CELL，可直接做 before/after 对照。
##
## 用法：
##   bash tools/dev/shot.sh res://tests/dev/char_procedural_review.tscn -- \
##     --out=F:/VSCode/stickworld/.temp/char-anim/stick-world/temp/anim_review/procedural

const RIG_SCENE: PackedScene = preload("res://modules/stick_rig/scenes/stickman_test.tscn")
const RigAPI := preload("res://modules/stick_rig/api.gd")
const Skeleton := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")
const SolverScript := preload("res://modules/stick_rig/scripts/character/character_pose_solver.gd")
const Overlay := preload("res://modules/stick_rig/scripts/procedural_overlay.gd")
const HAND_BONE := "hip/spine_root/lower_torso/chest_mid/upper_torso/upper_arm_inner/forearm_inner/hand_inner/weapon_hand"

const CELL := Vector2i(240, 320)
const RIG_ORIGIN := Vector2(120, 128)
const GROUND_Y := 274.0
const BG := Color(0.075, 0.085, 0.105)
const FPS := 15.0
const FRAMES := 16
const COLUMNS := 8

var _out_dir := "res://temp/anim_review/procedural"
var _viewport: SubViewport
var _rig: Node2D
var _caption: Label
var _high_ground: ColorRect
var _rest_rot: Dictionary = {}
var _rest_pos: Dictionary = {}
var _manifest: Dictionary = {"fps": FPS, "scenes": {}}
var _failures: Array[String] = []
var _solver = null
var _scene_ground := GROUND_Y
var _traveled := 0.0
var _ground_prev := 0.0
var _max_slip := 0.0
var _max_settle_shift := 0.0
var _prev_feet: Dictionary = {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	await _build_stage()
	await _run()
	_write_manifest()
	print("[ProcReview] DONE out=%s failures=%d" % [
			ProjectSettings.globalize_path(_out_dir), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _ground_at(_x: float) -> float:
	return _scene_ground


func _build_stage() -> void:
	Overlay.ENABLED = false
	_viewport = SubViewport.new()
	_viewport.size = CELL
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = Vector2(CELL)
	bg.z_index = -10
	_viewport.add_child(bg)
	var ground := ColorRect.new()
	ground.color = Color(0.34, 0.37, 0.42)
	ground.position = Vector2(0, GROUND_Y)
	ground.size = Vector2(CELL.x, 1)
	ground.z_index = -9
	_viewport.add_child(ground)
	_high_ground = ColorRect.new()
	_high_ground.color = Color(0.30, 0.33, 0.38)
	_high_ground.position = Vector2(0, GROUND_Y - 24.0)
	_high_ground.size = Vector2(CELL.x, 24.0)
	_high_ground.z_index = -9
	_high_ground.visible = false
	_viewport.add_child(_high_ground)

	var inst: Node2D = RIG_SCENE.instantiate() as Node2D
	inst.set_script(null)
	_rig = inst.get_node("OutlineGroup/StickmanRig") as Node2D
	_rig.position = RIG_ORIGIN
	_rig.set("force_vector_limbs", true)
	_viewport.add_child(inst)
	await get_tree().process_frame
	_rig.set("outline_zoom_external", true)
	_rig.call("set_outline_canvas_scale", 1.0)
	_rig.call("set_anim_update_hz", 0.0)
	var tree := _rig.get_node("AnimationTree") as AnimationTree
	tree.active = false
	var weapon_scene: PackedScene = load(RigAPI.WEAPON_SWORD_PATH) as PackedScene
	RigAPI.WEAPON_SCRIPT.mount_to_bone(weapon_scene,
			_rig.get_node_or_null(HAND_BONE) as Node2D, "Weapon")
	for id in _rig.call("get_bone_ids"):
		var bone := _rig.call("get_bone_by_id", id) as Bone2D
		if bone != null:
			_rest_rot[id] = bone.rotation
			_rest_pos[id] = bone.position
	_caption = Label.new()
	_caption.position = Vector2(7, 296)
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_color_override("font_color", Color(0.8, 0.84, 0.9))
	_viewport.add_child(_caption)


func _run() -> void:
	await _capture("walk_flat", 160.0, false, false)
	await _capture("run_flat", 320.0, false, false)
	await _capture("step_up", 160.0, true, false)
	await _capture("stop", 160.0, false, true)


func _capture(scene_id: String, speed: float, with_step: bool, with_stop: bool) -> void:
	_solver = SolverScript.new()
	_solver.pelvis_height = GROUND_Y - RIG_ORIGIN.y
	_solver.set_ground_sampler(Callable(self, "_ground_at"))
	_scene_ground = GROUND_Y
	_traveled = 0.0
	_ground_prev = GROUND_Y
	_max_slip = 0.0
	_max_settle_shift = 0.0
	_prev_feet = {}
	_high_ground.visible = false
	_solver.reset(RIG_ORIGIN.x, GROUND_Y)

	var frames_dir := _out_dir.path_join(scene_id).path_join("frames")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(frames_dir))
	var rows := ceili(float(FRAMES) / float(COLUMNS))
	var sheet := Image.create(COLUMNS * CELL.x, rows * CELL.y, false, Image.FORMAT_RGBA8)
	sheet.fill(BG.darkened(0.25))
	var dt := 1.0 / FPS
	var pelvis_trace: Array[float] = []
	for i in FRAMES:
		var locomotion := not (with_stop and i >= FRAMES / 2)
		var travel := speed * dt if locomotion else 0.0
		_traveled += travel
		if with_step and _traveled >= 40.0:
			_scene_ground = GROUND_Y - 24.0
			_high_ground.visible = true
		var buf = _solver.step(dt, RIG_ORIGIN.x, _scene_ground, locomotion,
				"walk", [], travel)
		_measure_slip(buf, locomotion)
		_apply_pose(buf)
		pelvis_trace.append(buf.pelvis_ground)
		_caption.text = "%s  f=%d ph=%.2f gr=%.0f planted=%d" % [
				scene_id, i, buf.phase, buf.pelvis_ground, buf.planted_foot_count()]
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := _viewport.get_texture().get_image()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		if img.save_png(frames_dir.path_join("%03d.png" % i)) != OK:
			_failures.append("保存失败 %s/%03d" % [scene_id, i])
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL),
				Vector2i((i % COLUMNS) * CELL.x, (i / COLUMNS) * CELL.y))
	var sheet_path := _out_dir.path_join(scene_id + "_sheet.png")
	if sheet.save_png(sheet_path) != OK:
		_failures.append("帧条保存失败 " + scene_id)
	_manifest["scenes"][scene_id] = {
		"speed": speed, "step": with_step, "stop": with_stop,
		"max_stance_ground_slip": _max_slip,
		"max_settle_shift": _max_settle_shift,
		"pelvis_ground": pelvis_trace,
		"sheet": ProjectSettings.globalize_path(sheet_path),
	}
	print("[ProcReview] %s slip=%.5f settle=%.3f sheet=%s" % [
			scene_id, _max_slip, _max_settle_shift,
			ProjectSettings.globalize_path(sheet_path)])


## 支撑期滑移（相对地面）与收步位移分开记账：
## 前者必须为 0，后者是急停时把悬空脚收回站位的过渡，不是打滑。
func _measure_slip(buf, locomotion: bool) -> void:
	var next: Dictionary = {}
	for k in buf.feet:
		var gx: float = float(buf.feet[k]["contact"].x) + _traveled
		var planted: bool = bool(buf.feet[k]["planted"])
		if _prev_feet.has(k) and bool(_prev_feet[k]["planted"]):
			var d := absf(gx - float(_prev_feet[k]["gx"]))
			if locomotion and planted:
				_max_slip = maxf(_max_slip, d)
			elif not locomotion:
				_max_settle_shift = maxf(_max_settle_shift, d)
		next[k] = {"planted": planted, "gx": gx}
	_prev_feet = next


func _apply_pose(buf) -> void:
	# 唯一的骨骼写入者：先把全部骨骼复位，再只写 PoseBuffer 给出的通道。
	for id in _rest_rot:
		var bone := _rig.call("get_bone_by_id", id) as Bone2D
		bone.rotation = _rest_rot[id]
		bone.position = _rest_pos[id]
	for bone_name in buf.bone_rotations:
		var id: int = int(Skeleton.BONE_NAME_TO_ID.get(bone_name, -1))
		if id < 0 or not _rest_rot.has(id):
			_failures.append("未知骨通道: " + str(bone_name))
			continue
		var bone := _rig.call("get_bone_by_id", id) as Bone2D
		bone.rotation = float(_rest_rot[id]) + float(buf.bone_rotations[bone_name])
	_rig.position = RIG_ORIGIN + Vector2(0.0, buf.pelvis_position.y - RIG_ORIGIN.y)


func _write_manifest() -> void:
	_manifest["failures"] = _failures
	var file := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_manifest, "  "))
		file.close()
	else:
		push_error("[ProcReview] manifest 写入失败")
