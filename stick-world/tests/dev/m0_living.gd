extends "res://tests/dev/m0_room_blockout.gd"
## 米制住宅独立试走。墙体、家具取真实三角面，门阶沿用斜坡过渡。
const Probe := preload("res://tests/dev/m0_house_probe.gd")
const FRONT := 3.5
var _house: MeshInstance3D
var _camera: Camera3D
var _door: float
var _floor_y: float
var _route: Array[Vector2]
var _next := 0
var _tick := 0
var _output := ""
var _reveal := 0.0
var _pause := 0.0
var _saved := {}
var _tested := false
var _reached := false
var _folder := ProjectSettings.globalize_path("res://../temp/m0_living")


func _ready() -> void:
	$Overlay.visible = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			_folder = arg.trim_prefix("--models=")
		if arg.begins_with("--out="):
			_output = arg.trim_prefix("--out=")
	if not _output.is_empty():
		DirAccess.make_dir_recursive_absolute(_output.path_join("take/frames"))
	_scripted = not _output.is_empty() or "--check-living" in OS.get_cmdline_user_args()
	var records = JSON.parse_string(FileAccess.get_file_as_string(_folder.path_join("buildings.json")))
	if records is Array:
		for record in records:
			if record.get("file") == "house_w12.glb" and record.has("furniture"):
				_build_room(record)
				return
	_fail("需要用 --furnish 导出 house:12")


func _load_mesh(file: String, y: float) -> MeshInstance3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(_folder.path_join(file), state) != OK:
		return null
	var root := doc.generate_scene(state) as Node3D
	if root == null:
		return null
	root.position.y = y
	add_child(root)
	var nodes := root.find_children("*", "MeshInstance3D", true, false)
	if nodes.size() != 1:
		return null
	var mesh := nodes[0] as MeshInstance3D
	mesh.create_trimesh_collision()
	return mesh


func _build_room(record: Dictionary) -> void:
	_door = record.room.door_x
	_floor_y = record.room.plinth_h
	_house = _load_mesh(record.file, 0)
	if _house == null or _load_mesh(record.furniture.file, _floor_y) == null:
		_fail("无法载入建筑或家具")
		return
	Probe.install_cut(_house, record.room.eave_h)
	_box(Vector3(0, -0.1, 0), Vector3(40, 0.2, 40), Color("929084"))
	_barrier(Vector3(0, -0.1, 0), Vector3(40, 0.2, 40))
	var run := 0.77
	var angle := atan2(_floor_y, run)
	var ramp := _barrier(Vector3(_door, _floor_y / 2 - 0.046, FRONT + 0.2 + run / 2),
			Vector3(1.1, 0.1, run / cos(angle)))
	ramp.rotation.x = angle
	_player = _spawn_body("Visitor", Vector3(_door, 0.01, 5.65))
	_player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	_player.floor_snap_length = 0.19
	_player.floor_constant_speed = true
	_route = [Vector2(_door, 1.55), Vector2(1.36, 1.55), Vector2(1.36, -1.51),
			Vector2(-0.75, -1.51), Vector2(_door, -1.51), Vector2(_door, 5.65)]
	if DisplayServer.get_name() != "headless":
		_setup_view()


func _setup_view() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("c4cccf")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d7e4fa")
	env.ambient_light_energy = 0.74
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_color = Color("ffebd1")
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.environment = env
	add_child(_camera)
	_camera.rotation_degrees.x = -TILT_DEG
	_buckets = ProcStickBuckets.new()
	add_child(_buckets)
	_visual = _spawn_visual()
	_visual.set_light(Color(1, 0.64, 0.27), Color.BLACK)


func _physics_process(delta: float) -> void:
	if _player == null:
		return
	var pos := _player.position
	var dir := Vector2.ZERO
	if _scripted:
		var diff := _route[_next] - Vector2(pos.x, pos.z)
		if _pause > 0:
			_pause -= delta
		elif diff.length() < 0.045:
			_next += 1
			if _next == 4:
				_pause = 0.85
			if _next == _route.size():
				_finish()
				return
		else:
			dir = diff.normalized()
	else:
		dir = _keyboard_dir()
	_player.velocity = Vector3(dir.x * 2.05, -1.2, dir.y * 2.05)
	_player.move_and_slide()
	pos = _player.position
	_facing_left = _feed_visual(_player, _visual, _facing_left)
	# 屋外从门侧贴墙走不应触发，跨过门槛后在整间室内保持剖视。
	var near := absf(pos.x - _door) < 0.56 or pos.z < FRONT - 0.15
	var inside := absf(pos.x) < 2.5 and pos.z > -FRONT
	var target := 1.0 - smoothstep(2.87, 4.52, pos.z) if near and inside else 0.0
	_reveal = move_toward(_reveal, target, delta * 2.4)
	_house.set_instance_shader_parameter("reveal", _reveal)
	if _camera:
		var focus := Vector3(0, 1.9, 0.65).lerp(Vector3(pos.x * 0.24, 1.45, pos.z * 0.31), _reveal)
		_camera.position = focus + _camera.basis.z * 20
		_camera.size = lerpf(8.8, 6.35, _reveal)
	if _scripted:
		_tick += 1
		if _tick > 24 * Engine.physics_ticks_per_second or pos.y < -0.04 or pos.y > _floor_y + 0.06:
			_fail("路线异常")
			return
		if _next == 2 and not _tested:
			var origin := Transform3D(Basis.IDENTITY, Vector3(1.35, _floor_y + 0.01, 0))
			_tested = _player.test_move(origin, Vector3.LEFT * 1.2)
		if _next == 4 and _pause > 0:
			_reached = _reveal == 1 and absf(pos.y - _floor_y) < 0.015
		if not _output.is_empty():
			_capture()


func _capture() -> void:
	if _tick < 3 or _tick % 2 != 1:
		return
	get_tree().paused = true
	var folder := _output.path_join("take/frames")
	var file := "%04d.png" % _tick
	if not await _shot(folder, file):
		_fail("保存截图失败")
	if not _saved.has(_next):
		_saved[_next] = true
		DirAccess.copy_absolute(folder.path_join(file), _output.path_join(file))
	get_tree().paused = false


func _finish() -> void:
	if not _reached or not _tested or _reveal > 0 or absf(_player.position.y) > 0.015:
		_fail("床边、桌面碰撞或屋顶恢复异常")
		return
	print("[living] roundtrip ticks=", _tick, " ok=true")
	set_physics_process(false)
	get_tree().quit()


func _fail(reason: String) -> void:
	push_error("[living] %s leg=%d player=%s" % [reason, _next, _player.position if _player else null])
	set_physics_process(false)
	get_tree().quit(1)
