extends Node3D
## 车轴与推车人共用一条按米采样的轨迹。先检查两处碰撞，任一被挡都保持原位。
const East := preload("res://tests/dev/m0_cart_view.gd")
const Run := preload("res://tests/dev/m0_log_run.gd")
const HANDLE := 1.08
const DEPOT := Vector3(6.84, 0, -1.28)
const STOP := Vector3(-5.72, 0, -1.32)
const START := Vector3(6.84, 0, -3.84)
const GRIP := Vector3(6.62, 0, -4.9)
const STACK := Vector3(7.76, 0, -1.26)
var track := Curve3D.new()
var along := HANDLE
var at_depot := 0.0
var end := 0.0
var axle := CharacterBody3D.new()
var cart: Node3D
var _stack: Array[Node3D] = []
var _logs: Array[Node3D] = []
var _bundle := Node3D.new()
var _wheels: Array[Node3D] = []
var _parked: Vector3


func build(stage: Node3D, east: East) -> void:
	cart = east.cart_model()
	_parked = cart.position
	track.bake_interval = 0.035
	track.add_point(GRIP)
	track.add_point(START, Vector3(-0.16, 0, -0.2))
	track.add_point(DEPOT)
	at_depot = track.get_baked_length()
	# 两扇门间的圆角留出手柄和轮子的扫掠范围。
	track.add_point(Vector3(6.68, 0, 0.35), Vector3.ZERO, Vector3.BACK * 0.58)
	track.add_point(Vector3(5.63, 0, 1.4), Vector3.RIGHT * 0.58)
	track.add_point(Vector3(-4.67, 0, 1.4), Vector3.ZERO, Vector3.LEFT * 0.58)
	track.add_point(Vector3(-5.72, 0, 0.35), Vector3.BACK * 0.58)
	track.add_point(STOP)
	end = track.get_baked_length()
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.53
	shape.height = 1.02
	collider.position.y = 0.55
	collider.shape = shape
	axle.add_child(collider)
	axle.position = START
	add_child(axle)
	enable(false)
	stage._barrier(STACK + Vector3.UP * 0.4, Vector3(0.56, 0.8, 1.38))
	# 每个木捆代表至多十根，画面保持在人物与车斗尺度内。
	add_child(_bundle)
	for i in 3:
		var piece := east._piece(Vector3(0, 0.94 + i * 0.14, 0.22),
				Vector3(1.02, 0.15, 0.15), East.OAK, true)
		piece.reparent(_bundle, false)
	for i in ceili(float(Run.INITIAL) / Run.HAND):
		var piece := east._piece(STACK + Vector3.UP * (0.13 + i * 0.26),
				Vector3(1.34, 0.26, 0.26), East.OAK, true)
		piece.rotation.y = PI / 2
		_stack.append(piece)
	for i in ceili(float(Run.LOAD) / Run.HAND):
		var log := east._piece(Vector3((i % 2 - 0.5) * 0.29 if i < 4 else 0.0, 0.77 + floori(i / 2.0) * 0.28, -0.14), Vector3(1.18, 0.28, 0.28), East.OAK, true)
		log.rotation.y = PI / 2
		log.reparent(cart, false)
		_logs.append(log)
	for part in cart.get_children():
		if part is MeshInstance3D and part.mesh is CylinderMesh and absf(part.position.x) > 0.4:
			_wheels.append(part)
			var spoke := east._piece(Vector3(0.02, -signf(part.position.x) * 0.067, 0),
					Vector3(0.56, 0.02, 0.06), East.WARM)
			spoke.reparent(part, false)


func enable(active: bool) -> void:
	axle.collision_layer = 1 if active else 0
	axle.collision_mask = 1 if active else 0


func advance(person: CharacterBody3D, target: float, dt: float, loaded: bool) -> bool:
	var rolling := axle.collision_layer != 0
	# 徒手时沿用同一条街道，人物自己抵达装卸点。
	if not rolling and target != HANDLE:
		target += HANDLE
	var speed := (1.35 if loaded else 1.78) if rolling else 2.0
	var step := move_toward(along, target, dt * speed)
	var cart_delta := track.sample_baked(step) - axle.position
	var body_delta := track.sample_baked(step - HANDLE) - person.position
	body_delta.y = 0
	if (rolling and axle.test_move(axle.global_transform, cart_delta)) or person.test_move(person.global_transform, body_delta):
		person.velocity = Vector3.ZERO
		person.move_and_slide()
		return false
	if rolling:
		axle.move_and_collide(cart_delta)
	# 人群擦肩时可能挤偏，回到曲线也受步速约束。
	person.velocity = body_delta.limit_length(2.25 * dt) / dt
	person.move_and_slide()
	if person.position.distance_to(track.sample_baked(step - HANDLE)) > 0.045:
		return false
	along = step
	return is_equal_approx(along, target)


func show_load(run: Run, extension: float, assigned: bool, person: Vector3) -> void:
	_bundle.visible = not assigned and run.cargo > 0
	_bundle.position = person
	for i in _stack.size():
		_stack[i].visible = i * Run.HAND < run.depot
	for i in _logs.size():
		_logs[i].visible = assigned and i * Run.HAND < run.cargo
	if not assigned:
		cart.position = _parked
		cart.rotation.y = PI
		return
	var direction := (track.sample_baked(along - HANDLE) - axle.position).normalized()
	cart.visible = true
	cart.position = _parked.lerp(axle.position + direction * 0.2, extension)
	cart.rotation.y = atan2(direction.x, direction.z)
	for wheel in _wheels:
		# 圆柱已横置，绕自身轴转动，保持两轮平行。
		wheel.basis = Basis(Vector3.BACK, PI / 2) * Basis(Vector3.UP, (along - HANDLE) / 0.34)
