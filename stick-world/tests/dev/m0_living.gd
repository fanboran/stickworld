extends "res://tests/dev/m0_room_blockout.gd"
## 米制住宅独立试走。墙体、家具取真实三角面，门阶沿用斜坡过渡。
const Home := preload("res://tests/dev/m0_home_unit.gd")
const SPACING := 7.1
const FRONT := 3.5
var _homes: Array[Home] = []
var _shut_inside := [false, false]
var _entered := [false, false]
var _blocked := [false, false]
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
			if record.get("file") == "house_w12.glb" and record.has("furniture") and record.has("leaf"):
				_build_room(record)
				return
	_fail("需要用 --furnish 导出 house:12")


func _build_room(record: Dictionary) -> void:
	_door = record.room.door_x
	_floor_y = record.room.plinth_h
	for x in [0.0, SPACING]:
		var home := Home.new()
		add_child(home)
		home.position.x = x
		if not home.build(_folder, record):
			_fail("无法载入建筑、家具或活动门")
			return
		_homes.append(home)
		var run := Home.RAMP_RUN
		var angle := atan2(_floor_y, run)
		var ramp := _barrier(Vector3(x + _door, _floor_y / 2 - 0.046, Home.RAMP_START + run / 2),
				Vector3(Home.RAMP_WIDTH, 0.1, run / cos(angle)))
		ramp.rotation.x = angle
	_box(Vector3(0, -0.1, 0), Vector3(40, 0.2, 40), Color("929084"))
	_barrier(Vector3(0, -0.1, 0), Vector3(40, 0.2, 40))
	_player = _walker("Visitor", Vector3(_door, 0.01, 5.65))
	_route = [Vector2(_door, 1.55), Vector2(1.36, 1.55), Vector2(1.36, -1.51),
			Vector2(-0.75, -1.51), Vector2(_door, -1.51), Vector2(_door, 5.65),
			Vector2(SPACING + _door, 5.65), Vector2(SPACING + _door, -1.55),
			Vector2(SPACING + _door, 5.65)]
	if DisplayServer.get_name() != "headless":
		_setup_view()


func _walker(label: String, at: Vector3) -> CharacterBody3D:
	var body := _spawn_body(label, at)
	body.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	body.floor_snap_length = 0.19
	body.floor_constant_speed = true
	return body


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
			if _next in [4, 8]:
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
	_reveal = 0
	var camera_x := clampf(pos.x - _door, 0, SPACING)
	for home in _homes:
		home.advance(_player, dir, delta)
		if home.reveal > _reveal:
			_reveal = home.reveal
			camera_x = lerpf(camera_x, home.position.x + (pos.x - home.position.x) * 0.24, _reveal)
	if _camera:
		var focus := Vector3(camera_x, lerpf(1.9, 1.45, _reveal), lerpf(0.65, pos.z * 0.31, _reveal))
		_camera.position = focus + _camera.basis.z * 20
		_camera.size = lerpf(8.8, 6.35, _reveal)
	if _scripted:
		_tick += 1
		for i in _homes.size():
			var home := _homes[i]
			if _tick == 2:
				var check := Transform3D(Basis.IDENTITY, Vector3(home.position.x + _door, _floor_y + 0.01, 4.18))
				var collision := KinematicCollision3D.new()
				_blocked[i] = _player.test_move(check, Vector3.FORWARD * 1.1, collision) and collision.get_collider() == home.hinge
			if absf(pos.x - home.position.x) < 2.5 and pos.z < 2.6:
				_entered[i] = home.reveal == 1.0
				if is_zero_approx(home.hinge.rotation.y) and home.panel.get_instance_shader_parameter("reveal") == 1.0:
					_shut_inside[i] = true
				if not _homes[1-i].closed():
					_fail("邻户误开")
					return
			if absf(pos.z - home.hinge.position.z) < 0.2 and absf(pos.x - home.position.x - _door) < 0.3:
				if home.hinge.rotation.y < 1.54:
					_fail("未开门即穿过")
					return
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
	if false in _shut_inside or false in _blocked or false in _entered or not _homes[0].closed() or not _homes[1].closed():
		_fail("双户门扇或剖视异常 %s %s" % [_blocked, _entered])
		return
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
