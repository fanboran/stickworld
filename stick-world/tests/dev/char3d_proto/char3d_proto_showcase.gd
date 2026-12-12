extends Node3D
## 方案 A v2 演示舞台（正交/等距投影 + 6 组无缝描边 + 1:1 原版待机基准 + Kimodo 动作直读）。
##
## 打开本场景按 F6 即可运行；支持鼠标左键拖拽旋转等距视角、滚轮缩放、顶部按钮切换。
## 若 stick-world/tests/dev/char3d_proto/kimodo_clips/ 下存在 Colab 导出的 *.json 动捕文件，
## 顶部会自动出现对应动作按钮，直接用真人光学动捕数据驱动 6 组无缝 3D 火柴人！

const RIG_SCRIPT: GDScript = preload("res://tests/dev/char3d_proto/stick_rig_3d.gd")
const KIMODO_PLAYER_SCRIPT: GDScript = preload("res://tests/dev/char3d_proto/kimodo_motion_player.gd")
const CLIPS_DIR: String = "res://tests/dev/char3d_proto/kimodo_clips"

var _rig: StickRig3DProto
var _kimodo: KimodoMotionPlayerProto
var _cam: Camera3D
var _cam_yaw: float = 0.0
var _cam_pitch: float = 0.0
var _ortho_size: float = 3.2
var _cam_target := Vector3(0.06, 0.88, 0.0)
var _dragging: bool = false
var _active_clip: String = ""


func _ready() -> void:
	_setup_environment()
	_rig = RIG_SCRIPT.new()
	add_child(_rig)
	_kimodo = KIMODO_PLAYER_SCRIPT.new()
	var loaded: PackedStringArray = _scan_kimodo_clips()
	_setup_ui(loaded)


func _setup_environment() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.50, 0.62, 0.76)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.45
	env_node.environment = env
	add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -30.0, 0.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)

	# 真正的正交/等距投影相机（零透视畸变）+ 深度跳变无接缝描边后处理
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = _ortho_size
	add_child(_cam)

	var post_quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(2.0, 2.0)
	post_quad.mesh = qm
	post_quad.extra_cull_margin = 16384.0
	var post_mat := ShaderMaterial.new()
	post_mat.shader = load("res://tests/dev/char3d_proto/stick_depth_outline.gdshader")
	post_quad.material_override = post_mat
	_cam.add_child(post_quad)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(16.0, 10.0)
	ground.mesh = plane
	var g_mat := StandardMaterial3D.new()
	g_mat.albedo_color = Color(0.58, 0.55, 0.51)
	g_mat.roughness = 0.92
	ground.material_override = g_mat
	add_child(ground)


func _scan_kimodo_clips() -> PackedStringArray:
	var names := PackedStringArray()
	if not DirAccess.dir_exists_absolute(CLIPS_DIR):
		return names
	var d := DirAccess.open(CLIPS_DIR)
	if d == null:
		return names
	d.list_dir_begin()
	var fn: String = d.get_next()
	while not fn.is_empty():
		if not d.current_is_dir() and fn.ends_with(".json"):
			var cname: String = fn.get_basename()
			if _kimodo.load_clip_file(CLIPS_DIR.path_join(fn), cname):
				names.append(cname)
		fn = d.get_next()
	d.list_dir_end()
	return names


func _setup_ui(kimodo_clips: PackedStringArray) -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var bar := HBoxContainer.new()
	bar.position = Vector2(16.0, 16.0)
	layer.add_child(bar)

	_add_btn(bar, "1:1 待机基准", func() -> void: _active_clip = ""; _set_cam(0.0, 0.0, 3.2))
	_add_btn(bar, "标准等距视角", func() -> void: _set_cam(0.52, 0.42, 4.0))
	_add_btn(bar, "正侧正交", func() -> void: _set_cam(0.0, 0.0, 3.2))
	for cname: String in kimodo_clips:
		_add_btn(bar, "Kimodo: " + cname, func() -> void:
			_active_clip = cname
			_kimodo.play(cname, true)
			_set_cam(0.52, 0.42, 4.2)
		)


func _add_btn(parent: Control, label: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = label
	b.pressed.connect(cb)
	parent.add_child(b)


func _set_cam(yaw: float, pitch: float, ortho_sz: float) -> void:
	_cam_yaw = yaw
	_cam_pitch = pitch
	_ortho_size = ortho_sz


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	if not _active_clip.is_empty() and _kimodo.has_clip(_active_clip):
		_kimodo.step(_rig, dt, Vector3.ZERO, 0.065)
	else:
		var rest: Dictionary = StickRig3DProto.get_legacy_rest_pose()
		for j: String in StickRig3DProto.JOINTS:
			_rig.target_pose[j] = rest[j]
		_rig.apply_pose_inertial(0.06, dt)

	_cam.size = _ortho_size
	var cp: float = cos(_cam_pitch)
	var dir := Vector3(cp * sin(_cam_yaw), sin(_cam_pitch), cp * cos(_cam_yaw))
	_cam.look_at_from_position(_cam_target + dir * 12.0, _cam_target, Vector3.UP)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_ortho_size = clampf(_ortho_size - 0.3, 1.5, 8.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_ortho_size = clampf(_ortho_size + 0.3, 1.5, 8.0)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * 0.008
		_cam_pitch = clampf(_cam_pitch + mm.relative.y * 0.006, 0.0, 1.15)
