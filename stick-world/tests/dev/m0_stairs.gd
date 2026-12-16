extends "res://tests/dev/m0_room_blockout.gd"
## 独立的双层试块。只有受控角色走地面物理，街上行人沿用原来的平面运动。

const FloorCut := preload("res://tests/dev/m0_floor_cut.gdshader")
const RISE := 2.8
const FOOT := -1.4
const TOP := -5.4
const EDGE := 1.1
const STEPS := 16
const DECK := Color(0.65, 0.57, 0.45)
const RAIL := Color(0.32, 0.39, 0.43)
var _materials: Dictionary[Color, ShaderMaterial] = {}
var _facade := ShaderMaterial.new()
var _camera: Camera3D
var _baseline: float


func _setup_duplex() -> void:
	_setup_stage()
	_camera = get_viewport().get_camera_3d()
	_camera.size = 12.1
	_baseline = _camera.position.y + 1.97
	_build_stairs()
	_build_storey()
	_ground(_player)


func _ground(body: CharacterBody3D) -> void:
	body.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	body.floor_snap_length = 0.22
	body.floor_constant_speed = true
	body.collision_mask |= 2


func _ready() -> void:
	_setup_duplex()
	_enable_resident()
	_enable_crowd(CrowdProbe.new())
	var args := OS.get_cmdline_user_args()
	var output := ""
	for arg in args:
		if arg.begins_with("--out="):
			output = arg.trim_prefix("--out=")
	if "--check-stairs" in args or not output.is_empty():
		_scripted = true
		_player.position.x = 0.4
		_round_trip.call_deferred(output)


func _build_stairs() -> void:
	# 地面单独分层，避免贴地的平面行人碰到支撑面。
	_barrier(Vector3(0, -0.1, -0.35), Vector3(17, 0.2, 13.3)).collision_layer = 2
	var width := ROOM_HALF_WIDTH - EDGE
	var x := EDGE + width / 2
	var run := FOOT - TOP
	var mid := (TOP + FOOT) / 2
	# 台阶共用一道连续斜面，胶囊底部沿坡行走，顶端与楼板齐平。
	var angle := atan2(RISE, run)
	var normal := Vector3.UP.rotated(Vector3.RIGHT, angle)
	var ramp := _barrier(Vector3(x, RISE / 2, mid) - normal * 0.08,
			Vector3(width, 0.16, Vector2(run, RISE).length()))
	ramp.rotation.x = angle
	for i in STEPS:
		var t := (i + 0.5) / STEPS
		var height := RISE * t
		var z := FOOT - run * t
		_box(Vector3(x, height / 2, z), Vector3(width, height, run / STEPS),
				DECK.lightened(0.09) if i % 2 else DECK)
		if i % 3 == 0:
			_box(Vector3(EDGE, height + 0.37, z), Vector3(0.066, 0.74, 0.066), RAIL)
	var handrail := MeshInstance3D.new()
	var beam := BoxMesh.new()
	beam.size = Vector3(0.09, 0.08, Vector2(run, RISE).length())
	handrail.mesh = beam
	handrail.position = Vector3(EDGE, RISE / 2 + 0.74, mid)
	handrail.rotation.x = angle
	add_child(handrail)
	# 防止从楼梯井侧面跨入半空。上端留出完整平台供转身。
	_barrier(Vector3(EDGE, 2, mid), Vector3(0.1, 4, run))


func _upper(pos: Vector3, dims: Vector3, tint: Color) -> void:
	if not _materials.has(tint):
		var paint := ShaderMaterial.new()
		paint.shader = FloorCut
		paint.set_shader_parameter("tint", tint)
		_materials[tint] = paint
	_box(pos, dims, tint, _materials[tint])
	_barrier(pos, dims)


func _build_storey() -> void:
	var w := ROOM_HALF_WIDTH
	var d := ROOM_DEPTH
	var x := (EDGE + w) / 2
	var y := RISE - 0.09
	_upper(Vector3((EDGE - w) / 2, y, -d / 2), Vector3(w + EDGE, 0.18, d), DECK)
	_upper(Vector3(x, y, (TOP - d) / 2), Vector3(w - EDGE, 0.18, d + TOP), DECK)
	_upper(Vector3(x, y, FOOT / 2), Vector3(w - EDGE, 0.18, -FOOT), DECK)
	_upper(Vector3(x, RISE + 0.36, FOOT), Vector3(w - EDGE, 0.72, 0.1), RAIL)
	for side: float in [-1.0, 1.0]:
		_upper(Vector3(side * w, 3.5, -d / 2), Vector3(0.26, 3.4, d), WALL_COLOR)
	_upper(Vector3(0, 3.5, -d), Vector3(2 * w, 3.4, 0.26), WALL_COLOR)
	# 临街面留出窗洞。上楼时只恢复楼板与侧墙，窗下墙仍剖开。
	_facade.shader = FloorCut
	_facade.set_shader_parameter("tint", WALL_COLOR)
	_box(Vector3(0, RISE + 0.36, 0), Vector3(2 * w, 0.72, FRONT_DEPTH), WALL_COLOR, _facade)
	_barrier(Vector3(0, RISE + 1.2, 0), Vector3(2 * w, 2.4, FRONT_DEPTH))
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * 2.55, 4.18, 0), Vector3(0.5, 2.04, FRONT_DEPTH), WALL_COLOR, _facade)
	_box(Vector3(0, 5.05, 0), Vector3(4.6, 0.3, FRONT_DEPTH), WALL_COLOR, _facade)


func _walk(body: CharacterBody3D, direction: Vector2, speed: float) -> void:
	if body.motion_mode != CharacterBody3D.MOTION_MODE_GROUNDED:
		super(body, direction, speed)
		return
	body.velocity = Vector3(direction.x * speed, -1.0, direction.y * speed)
	body.move_and_slide()


func _physics_process(delta: float) -> void:
	super(delta)
	_focus_house(_player.position)


func _focus_house(p: Vector3) -> void:
	var street := maxf(smoothstep(-THRESHOLD, 1.15, p.z),
			smoothstep(DOOR_HALF_WIDTH - BODY_RADIUS, DOOR_HALF_WIDTH, absf(p.x)) *
			smoothstep(0.0, 0.4, p.z))
	var upstairs := smoothstep(0.45, RISE - 0.05, p.y)
	var cut := lerpf(-ROOM_DEPTH - 0.25, 0.2, maxf(street, upstairs))
	for paint: ShaderMaterial in _materials.values():
		paint.set_shader_parameter("cut_z", cut)
	_facade.set_shader_parameter("cut_z", lerpf(-0.15, 0.15, street))
	_camera.position.y = _baseline - 0.85 * (1.0 - maxf(street, upstairs))
	if _is_inside():
		_prompt.text = "二层" if p.y >= RISE - 0.05 else ("楼梯" if p.y > 0.08 else "一层")


func _round_trip(out_dir: String) -> void:
	await _drive(Vector2.ZERO, 0.2)
	var ok := await _sample(out_dir, "01_street", 0)
	await _drive(Vector2.UP, 1.08)
	await _drive(Vector2.RIGHT, 0.47)
	ok = await _sample(out_dir, "02_inside", 0) and ok
	await _drive(Vector2.UP, 0.96)
	ok = await _sample(out_dir, "03_climb", 1.4, 0.36) and ok
	var halfway := _player.position.y
	await _drive(Vector2.LEFT, 0.35)
	ok = _mark("rail", _player.position.x > EDGE and absf(_player.position.y - halfway) < 0.04) and ok
	await _drive(Vector2.DOWN, 0.4)
	ok = _mark("reverse", _player.position.y < halfway - 0.4) and ok
	await _drive(Vector2.UP, 1.65)
	await _drive(Vector2.LEFT, 0.88)
	await _drive(Vector2.DOWN, 0.93)
	ok = await _sample(out_dir, "04_upstairs", RISE) and ok
	ok = _mark("upper room", _player.position.x < -0.5 and _player.position.z > -4) and ok
	await _drive(Vector2.UP, 1.3)
	await _drive(Vector2.RIGHT, 1.1)
	await _drive(Vector2.DOWN, 1.04)
	ok = await _sample(out_dir, "05_descent", 1.55, 0.38) and ok
	await _drive(Vector2.DOWN, 1.2)
	ok = await _sample(out_dir, "06_return", 0) and ok
	await _drive(Vector2.LEFT, 0.62)
	await _drive(Vector2.DOWN, 0.65)
	ok = _mark("outside", _player.position.z > 1.15 and is_equal_approx(_front_height(), FRONT_HEIGHT)) and ok
	ok = await _sample(out_dir, "07_street", 0) and ok
	get_tree().quit(0 if ok else 1)


func _sample(out_dir: String, label: String, height: float, tolerance := 0.04) -> bool:
	await _drive(Vector2.ZERO, 0.16)
	var ok := _mark(label + " y=%.2f" % _player.position.y,
			_player.is_on_floor() and absf(_player.position.y - height) < tolerance)
	var face := float(_facade.get_shader_parameter("cut_z"))
	var deck := float(_materials[DECK].get_shader_parameter("cut_z"))
	if not _is_inside():
		ok = _mark("street restored", face > FRONT_DEPTH / 2 and deck > 0) and ok
	elif height == RISE:
		ok = _mark("upper floor exposed", face < -FRONT_DEPTH / 2 and deck > 0) and ok
	elif height == 0:
		ok = _mark("lower floor exposed", face < -FRONT_DEPTH / 2 and deck < -ROOM_DEPTH) and ok
	if not out_dir.is_empty():
		ok = await _shot(out_dir, label + ".png") and ok
	return ok
