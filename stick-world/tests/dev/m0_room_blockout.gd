extends Node3D
## M0 空间试块：米制主路与街屋在同一 3D 场景，无存档、无主游戏入口、不充当美术验收。

const ProcStickHost := preload("res://modules/hd2d/scripts/char_stage/proc_stick_host.gd")
const ProcStickBuckets := preload("res://modules/hd2d/scripts/char_stage/proc_stick_buckets.gd")
const FrontCut := preload("res://tests/dev/m0_front_cut.gdshader")
const StreetGait := preload("res://tests/dev/m0_street_gait.gd")
const CrowdProbe := preload("res://tests/dev/m0_street_crowd.gd")
const FRONT_HEIGHT := 0.75
const FRONT_DEPTH := 0.26
const SILL_HEIGHT := 0.06
const THRESHOLD := 0.30
const WALL_COLOR := Color(0.50, 0.52, 0.54)
const SPEED := 3.2
const BODY_RADIUS := 0.28
const BODY_HEIGHT := 1.72
# 测试住户的固定轨迹，不代表 NPC 寻路或道路规则。
const RESIDENT_LANE := -0.39
const RESIDENT_RANGE := 2.8
const ROOM_DEPTH := 7.0
const ROOM_HALF_WIDTH := 2.8
const DOOR_HALF_WIDTH := 0.85
const TILT_DEG := 26.0
const START := Vector3(0.0, 0.0, 2.6)

@export var crowd_preview := false

@onready var _prompt: Label = $Overlay/Prompt
var _player: CharacterBody3D
var _crowd: CrowdProbe
var _gaits: Dictionary[Node3D, StreetGait] = {}
var _visual: Node3D
var _buckets: Node
var _resident: CharacterBody3D
var _resident_visual: Node3D
var _resident_drive := Vector2.ZERO
var _resident_facing_left := false
var _resident_heading := 1.0
var _resident_on_route := false
var _front := ShaderMaterial.new()
var _facing_left := false
var _scripted := false
var _drive_dir := Vector2.ZERO


func _ready() -> void:
	_setup_stage()
	var args := OS.get_cmdline_user_args()
	if "--check-crowd" in args:
		_scripted = true
		_check_crowd.call_deferred()
		return
	if "--check" in args:
		_scripted = true
		_check_route.call_deferred()
		return
	if "--check-traffic" in args:
		_scripted = true
		_check_traffic_and_quit.call_deferred()
		return
	for arg in args:
		if arg.begins_with("--crowd-bench="):
			_run_crowd_bench.call_deferred(arg.trim_prefix("--crowd-bench="), args)
			return
	for arg in args:
		if arg.begins_with("--out="):
			_scripted = true
			_capture_views.call_deferred(arg.trim_prefix("--out="))
			return
	_enable_resident()
	if crowd_preview:
		_enable_crowd(CrowdProbe.new())


func _enable_crowd(probe: CrowdProbe) -> void:
	_crowd = probe
	_crowd.spawn(self)
	if _visual != null:
		# 密集街面试走要一眼能找到受控角色，沿用现有 SDF 染色。
		_visual.set_light(Color(1.0, 0.70, 0.34), Color.BLACK)


func _enable_resident() -> void:
	_spawn_resident(Vector3(RESIDENT_LANE, 0.0, -RESIDENT_RANGE))
	_resident_on_route = true


func _run_crowd_bench(request: String, args: PackedStringArray) -> void:
	if request != "2" and request != "32":
		push_error("[m0-crowd] 用 --crowd-bench=2 或 --crowd-bench=32")
		get_tree().quit(2)
		return
	var screenshot := ""
	for arg in args:
		if arg.begins_with("--out="):
			screenshot = arg.trim_prefix("--out=")
	_scripted = true
	_enable_resident()
	var probe := CrowdProbe.new()
	if request == "32":
		_enable_crowd(probe)
	var code := await probe.measure(self, int(request), screenshot)
	get_tree().quit(code)


func _setup_stage() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.20, 0.23)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.76, 0.80, 0.84)
	env.ambient_light_energy = 0.78
	env_node.environment = env
	add_child(env_node)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-58.0, -24.0, 0.0)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	add_child(sun)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 10.5
	add_child(cam)
	var target := Vector3(0.0, 0.0, -1.15)
	cam.position = target + Vector3(0.0, tan(deg_to_rad(TILT_DEG)) * 18.0, 18.0)
	cam.look_at(target)
	cam.current = true

	# 只剖开前墙网格。两侧共用本房间的材质，实体墙不跟随剖视。
	_box(Vector3(0.0, -0.09, 3.15), Vector3(17.0, 0.18, 6.3), Color(0.32, 0.39, 0.45))
	_box(Vector3(0.0, -0.09, -ROOM_DEPTH / 2.0), Vector3(ROOM_HALF_WIDTH * 2.0, 0.18, ROOM_DEPTH),
			Color(0.56, 0.57, 0.55))
	_box(Vector3(0.0, -0.025, 0.0), Vector3(DOOR_HALF_WIDTH * 2.0, 0.05, 0.36), Color(0.86, 0.66, 0.34))
	_front.shader = FrontCut
	_front.set_shader_parameter("wall_color", WALL_COLOR)
	_front.set_shader_parameter("full_height", FRONT_HEIGHT)
	_front.set_shader_parameter("visible_height", FRONT_HEIGHT)
	var wing_width := ROOM_HALF_WIDTH - DOOR_HALF_WIDTH
	for side: float in [-1.0, 1.0]:
		_wall(Vector3(side * (DOOR_HALF_WIDTH + wing_width / 2.0), 0.0, 0.0), wing_width,
				FRONT_DEPTH, FRONT_HEIGHT, _front)
		_wall(Vector3(side * ROOM_HALF_WIDTH, 0.0, -ROOM_DEPTH / 2.0), 0.26, ROOM_DEPTH, 1.8)
	_wall(Vector3(0.0, 0.0, -ROOM_DEPTH), ROOM_HALF_WIDTH * 2.0, 0.26, 1.8)

	# Clip this sample, not the future world: the play route stays on street or
	# in the room and cannot wander into the neutral 3D backdrop.
	_barrier(Vector3(0.0, 1.0, 6.15), Vector3(17.0, 2.0, 0.3))
	_barrier(Vector3(-8.35, 1.0, 2.9), Vector3(0.3, 2.0, 6.5))
	_barrier(Vector3(8.35, 1.0, 2.9), Vector3(0.3, 2.0, 6.5))
	_build_neighbors()
	_box(Vector3(-7.2, 0.68, 5.25), Vector3(1.15, 1.36, 0.75), Color(0.23, 0.31, 0.37))
	_barrier(Vector3(-7.2, 0.68, 5.25), Vector3(1.15, 1.36, 0.75))

	_player = _spawn_body("PlayerProbe", START)
	if DisplayServer.get_name() != "headless":
		_buckets = ProcStickBuckets.new()
		add_child(_buckets)
		_visual = _spawn_visual()
		_feed_visual(_player, _visual, _facing_left)


func _build_neighbors() -> void:
	for side: float in [-1.0, 1.0]:
		_barrier(Vector3(side * 5.65, 1.0, 0.0), Vector3(5.7, 2.0, 0.3))
	for i in 7:
		var height := 2.0 + float((i * 7) % 4) * 0.65
		_box(Vector3(float(i - 3) * 2.4, height / 2.0, -8.75),
				Vector3(2.1, height, 1.6), Color(0.29, 0.35, 0.38))


func _spawn_body(body_name: String, pos: Vector3) -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = body_name
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = BODY_RADIUS
	capsule.height = BODY_HEIGHT
	collider.shape = capsule
	collider.position.y = capsule.height / 2.0
	body.add_child(collider)
	body.position = pos
	add_child(body)
	return body


func _spawn_visual() -> Node3D:
	var visual := ProcStickHost.new()
	_gaits[visual] = StreetGait.new()
	add_child(visual)
	visual.build(self, _buckets, "idle", TILT_DEG)
	return visual


func _spawn_resident(pos: Vector3) -> void:
	_resident = _spawn_body("ResidentProbe", pos)
	_resident_heading = 1.0
	if _buckets != null:
		_resident_visual = _spawn_visual()
		_resident_visual.set_light(Color(0.56, 0.88, 1.0), Color.BLACK)
		_feed_visual(_resident, _resident_visual, _resident_facing_left)


func _physics_process(_delta: float) -> void:
	if _player == null:
		return
	var direction := _drive_dir if _scripted else _keyboard_dir()
	_walk(_player, direction, SPEED)
	# 按穿门的实际进度剖视；停在门槛或中途折返时无需倒放计时器。
	var reveal := smoothstep(-THRESHOLD, THRESHOLD, _player.position.z)
	_front.set_shader_parameter("visible_height", lerpf(SILL_HEIGHT, FRONT_HEIGHT, reveal))
	_facing_left = _feed_visual(_player, _visual, _facing_left)
	if _resident != null:
		var direction_other := _resident_drive
		var speed := SPEED
		if _resident_on_route:
			if _resident.position.z >= RESIDENT_RANGE:
				_resident_heading = -1.0
			elif _resident.position.z <= -RESIDENT_RANGE:
				_resident_heading = 1.0
			# 靠近走廊中心线时撞击会侧滑；逐帧跟回固定路线，不让碰撞把住户越推越偏。
			var steer := clampf((RESIDENT_LANE - _resident.position.x) * 3.0, -1.0, 1.0)
			direction_other = Vector2(steer, _resident_heading).limit_length()
			speed = 1.65
		_walk(_resident, direction_other, speed)
		_resident_facing_left = _feed_visual(_resident, _resident_visual, _resident_facing_left)
	if _crowd != null:
		_crowd.tick(self)
	if _prompt != null:
		_prompt.text = "室内 · 7 米进深" if _is_inside() else "主路 · 门洞直进"


func _keyboard_dir() -> Vector2:
	if Input.is_physical_key_pressed(KEY_ESCAPE):
		get_tree().quit()
	var left := Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)
	var right := Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)
	var up := Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)
	var down := Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)
	return Vector2(int(right) - int(left), int(down) - int(up)).limit_length()


func _walk(body: CharacterBody3D, direction: Vector2, speed: float) -> void:
	body.velocity = Vector3(direction.x, 0.0, direction.y) * speed
	body.move_and_slide()


func _feed_visual(body: CharacterBody3D, visual: Node3D, face_left: bool) -> bool:
	if visual == null:
		return face_left
	var gait := _gaits[visual]
	face_left = gait.advance(body.get_real_velocity(), face_left, get_physics_process_delta_time())
	visual.set_anim(gait.animation())
	visual.set_anim_speed(gait.cadence)
	visual.set_world_pos(body.position.x, body.position.z, face_left, 1.0 / ProcStickHost.M2W,
			body.position.y)
	return face_left


func _is_inside() -> bool:
	return absf(_player.position.x) < ROOM_HALF_WIDTH - 0.15 and _player.position.z < -THRESHOLD


func _wall(origin: Vector3, width: float, depth: float, visible_height: float,
		material: Material = null) -> void:
	_box(origin + Vector3.UP * visible_height / 2.0, Vector3(width, visible_height, depth),
			WALL_COLOR, material)
	_barrier(origin + Vector3.UP * 1.2, Vector3(width, 2.4, depth))


func _barrier(pos: Vector3, dims: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = dims
	collision.shape = shape
	body.position = pos
	body.add_child(collision)
	add_child(body)
	return body


func _box(pos: Vector3, dims: Vector3, tint: Color, material: Material = null) -> void:
	var node := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = dims
	if material == null:
		var paint := StandardMaterial3D.new()
		paint.albedo_color = tint
		material = paint
	node.mesh = shape
	node.material_override = material
	node.position = pos
	add_child(node)


func _drive(direction: Vector2, seconds: float) -> void:
	_drive_dir = direction
	for frame in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	_drive_dir = Vector2.ZERO


func _mark(name: String, result: bool) -> bool:
	print("[space] %s %s x=%.2f z=%.2f" % [
		"PASS" if result else "FAIL", name, _player.position.x, _player.position.z])
	return result


func _front_height() -> float:
	return float(_front.get_shader_parameter("visible_height"))


func _check_wings(out_dir := "") -> bool:
	# 从室内贴右墙、平移到左墙、回门洞出屋，使用同一条录像与物理检查路线。
	var ok := true
	for side: float in [1.0, -1.0]:
		if side > 0.0:
			await _drive(Vector2.RIGHT, 0.55)
			await _drive(Vector2.DOWN, 1.0)
		else:
			await _drive(Vector2.LEFT, 1.10)
		await _drive(Vector2.ZERO, 0.35)
		var pos := _player.position
		var against_wall := pos.x * side > DOOR_HALF_WIDTH and absf(pos.z + 0.41) < 0.06
		# 正交相机：脚底到墙内侧的视线高度必须高于剖视后墙顶。
		var sight_height := (-pos.z - FRONT_DEPTH * 0.5) * tan(deg_to_rad(TILT_DEG))
		var label := "右" if side > 0.0 else "左"
		ok = _mark("室内%s墙仍阻挡且脚底可见" % label,
				against_wall and _front_height() < sight_height) and ok
		if not out_dir.is_empty():
			var file := "03_inside_right.png" if side > 0.0 else "04_inside_left.png"
			ok = (await _shot(out_dir, file)) and ok
	await _drive(Vector2.RIGHT, 0.55)
	await _drive(Vector2.DOWN, 1.0)
	await _drive(Vector2.ZERO, 0.35)
	ok = _mark("出门恢复前墙", _player.position.z > 1.0
			and is_equal_approx(_front_height(), FRONT_HEIGHT)) and ok
	if not out_dir.is_empty():
		ok = (await _shot(out_dir, "05_return.png")) and ok
	return ok


func _check_route() -> void:
	await _drive(Vector2.RIGHT, 0.55)
	var ok := _mark("横穿主路", _player.position.x > 1.4 and _player.position.z > 2.0)
	await _drive(Vector2.UP, 1.6)
	ok = _mark("门侧前墙阻挡", _player.position.z > 0.30 and not _is_inside()) and ok
	ok = _mark("路过不剖墙", is_equal_approx(_front_height(), FRONT_HEIGHT)) and ok
	_player.position = START
	await _drive(Vector2.UP, 0.82)
	ok = _mark("门槛半途剖视", _front_height() > SILL_HEIGHT and _front_height() < FRONT_HEIGHT) and ok
	await _drive(Vector2.DOWN, 0.82)
	ok = _mark("折返恢复前墙", is_equal_approx(_front_height(), FRONT_HEIGHT)) and ok
	await _drive(Vector2.UP, 1.6)
	ok = _mark("穿门进入真实室内", _is_inside() and _player.position.z < -2.0) and ok
	ok = (await _check_wings()) and ok
	await _drive(Vector2.UP, 3.35)
	ok = _mark("室内后墙阻挡", _player.position.z > -6.75 and _player.position.z < -6.30) and ok
	await _drive(Vector2.DOWN, 2.6)
	ok = _mark("同一扇门返回主路", _player.position.z > 0.9 and not _is_inside()) and ok
	get_tree().quit(0 if ok else 1)


func _hit_body(body: CharacterBody3D, other: CharacterBody3D) -> bool:
	for index in body.get_slide_collision_count():
		if body.get_slide_collision(index).get_collider() == other:
			return true
	return false


class PairMotion:
	var clearance := INF
	var player_hit := false
	var resident_hit := false


func _drive_pair(player_dir: Vector2, resident_dir: Vector2, seconds: float) -> PairMotion:
	_resident_drive = resident_dir
	_drive_dir = player_dir
	var motion := PairMotion.new()
	for frame in ceili(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		motion.clearance = minf(motion.clearance, _player.position.distance_to(_resident.position))
		motion.player_hit = motion.player_hit or _hit_body(_player, _resident)
		motion.resident_hit = motion.resident_hit or _hit_body(_resident, _player)
	_drive_dir = Vector2.ZERO
	_resident_drive = Vector2.ZERO
	return motion


func _check_traffic(out_dir := "") -> bool:
	# 场景摆位只在两道独立回归的起点做；单道内双方全程走物理。
	_player.position = Vector3(-2.0, 0.0, 3.5)
	_spawn_resident(Vector3(2.0, 0.0, 3.5))
	await _drive_pair(Vector2.ZERO, Vector2.ZERO, 0.25)
	var motion := await _drive_pair(Vector2.RIGHT, Vector2.LEFT, 1.4)
	# 正面挤压时容许一物理步的回弹误差；错身判据下面不放宽。
	var step := SPEED / float(Engine.physics_ticks_per_second)
	var skin := 0.015
	var diameter := 2.0 * BODY_RADIUS
	var ok := _mark("主路正面互挡", _player.position.x < _resident.position.x
			and motion.clearance >= diameter - step - skin and motion.clearance < diameter + skin
			and motion.player_hit and motion.resident_hit)
	await _drive_pair(Vector2.UP, Vector2.DOWN, 0.25)
	motion = await _drive_pair(Vector2.RIGHT, Vector2.LEFT, 0.75)
	ok = _mark("主路让开纵深后双向通过", _player.position.x > 1.0 and _resident.position.x < -1.0
			and motion.clearance > diameter) and ok

	_player.position = Vector3(0.0, 0.0, 1.8)
	_resident.position = Vector3(0.0, 0.0, -1.8)
	await _drive_pair(Vector2.ZERO, Vector2.ZERO, 0.25)
	motion = await _drive_pair(Vector2.UP, Vector2.DOWN, 1.0)
	ok = _mark("门洞正面互挡", _player.position.z > _resident.position.z
			and absf(_player.position.z) < 0.65 and absf(_resident.position.z) < 0.65
			and motion.clearance >= diameter - step - skin and motion.clearance < diameter + skin
			and motion.player_hit and motion.resident_hit) and ok
	if not out_dir.is_empty():
		ok = (await _shot(out_dir, "06_door_wait.png")) and ok
	# 先留出横向空间，再各走门洞一侧。没有关闭碰撞或重新摆位。
	await _drive_pair(Vector2.DOWN, Vector2.UP, 0.20)
	await _drive_pair(Vector2.RIGHT, Vector2.LEFT, 0.13)
	motion = await _drive_pair(Vector2.UP, Vector2.DOWN, 0.73)
	ok = _mark("靠门洞两边通过且未重叠", _is_inside() and _resident.position.z > 1.0
			and motion.clearance >= diameter) and ok
	ok = _mark("错身后仍可向各自区域继续", _player.position.z < -1.0
			and absf(_player.position.x) < DOOR_HALF_WIDTH - BODY_RADIUS
			and absf(_resident.position.x) < DOOR_HALF_WIDTH - BODY_RADIUS) and ok
	if not out_dir.is_empty():
		await _drive_pair(Vector2.ZERO, Vector2.ZERO, 0.16)
		ok = (await _shot(out_dir, "07_door_passed.png")) and ok
	return ok


func _check_resident_route() -> bool:
	# 走普通 F6 的同一条固定路线：玩家在室外挡路，侧移后住户继续。
	_player.position = Vector3(RESIDENT_LANE, 0.0, 1.1)
	_resident.position = Vector3(RESIDENT_LANE, 0.0, -RESIDENT_RANGE)
	_resident_heading = 1.0
	_resident_on_route = true
	var motion := await _drive_pair(Vector2.ZERO, Vector2.ZERO, 2.7)
	var ok := _mark("巡行住户出门后遇到玩家会等", motion.resident_hit
			and _resident.position.z > 0.2 and _resident.position.z < 0.7)
	await _drive_pair(Vector2.RIGHT, Vector2.ZERO, 0.40)
	await _drive_pair(Vector2.ZERO, Vector2.ZERO, 1.1)
	return _mark("玩家侧移后巡行住户继续走", _resident.position.z > 1.7) and ok


func _check_traffic_and_quit() -> void:
	var ok := await _check_traffic()
	ok = (await _check_resident_route()) and ok
	get_tree().quit(0 if ok else 1)


func _capture_views(out_dir: String) -> void:
	if out_dir.is_empty() or DisplayServer.get_name() == "headless":
		push_error("[space] 截图须由静默渲染宿主提供输出目录")
		get_tree().quit(2)
		return
	for frame in 6:
		await get_tree().process_frame
	var ok := await _shot(out_dir, "01_street.png")
	await _drive(Vector2.UP, 1.60)
	ok = _is_inside() and ok
	await get_tree().process_frame
	ok = (await _shot(out_dir, "02_room.png")) and ok
	ok = (await _check_wings(out_dir)) and ok
	ok = (await _check_traffic(out_dir)) and ok
	get_tree().quit(0 if ok else 1)


func _shot(out_dir: String, filename: String) -> bool:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty() or img.save_png(out_dir.path_join(filename)) != OK:
		push_error("[space] 截图写入失败: %s" % filename)
		return false
	return true


func _check_crowd() -> void:
	if not StreetGait.check():
		push_error("[m0-passage] 步态切换或转向失败")
		get_tree().quit(1)
		return
	_enable_resident()
	_enable_crowd(CrowdProbe.new())
	get_tree().quit(await _crowd.check_passage(self))
