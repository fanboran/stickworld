extends "res://tests/dev/m0_living.gd"
## 同门相遇试走。两名住户依次外出，访客先在门侧等候，入户后再原路出门。
const Queue := preload("res://tests/dev/m0_door_queue.gd")
var _queue: Queue
var _locals: Array[CharacterBody3D] = []
var _models: Array[Node3D] = []
var _left := [false, false]
var _clear := [false, false]
var _stopped := 0.0
var _wait := 0.0
var _follow_wait := 0.0
var _closest := INF
var _crossings: Array[String] = []
var _was_open := false
var _inside := false


func _ready() -> void:
	super()
	if not _player:
		return
	_queue = _homes[0].queue
	_player.position.x += 1.6
	_queue.join(_player, false)
	for i in 2:
		var body := _walker("Resident%d" % i, Vector3(_door, _floor_y + 0.005, 1.46 - i * 1.04))
		_locals.append(body)
		_queue.join(body, true)
		if _buckets:
			var model := _spawn_visual()
			model.set_light(Color("66ceff") if i == 0 else Color("75e689"), Color.BLACK)
			_models.append(model)
	if not Queue.check(_locals[0], _locals[1], _player):
		_fail("反向轮候或折返撤销异常")
		return
	_route = [Vector2(_door + 1.08, 4.9), Vector2(_door, 4.9), Vector2(_door, -1.45),
			Vector2(_door, 5.65)]


func _move_actor(body: CharacterBody3D, direction: Vector2) -> void:
	var old := body.position
	body.velocity = Vector3(direction.x * 1.94, -1.2, direction.y * 1.94)
	body.move_and_slide()
	var pivot := _homes[0].hinge.position.z
	if (old.z < pivot) != (body.position.z < pivot):
		_crossings.append(str(body.name))
		if _homes[0].hinge.rotation.y < 1.54:
			_fail("门未开足")
	if body.position.distance_to(old) > 2.7 * get_physics_process_delta_time():
		_fail("通行位移异常")


func _advance_locals(delta: float) -> void:
	for i in _locals.size():
		var body := _locals[i]
		var dir := Vector2.ZERO
		if _clear[i]:
			if body.position.x > _door - 4.3 + i * 1.3:
				dir = Vector2.LEFT
		elif not _queue.can_follow(body):
			_follow_wait += delta
		elif i == 0 and body.position.z >= 3.25 and _stopped < 0.65:
			# 在门扇扫过的范围内暂停，验证门不会夹人。
			_stopped += delta
		else:
			dir = Vector2.DOWN
		_move_actor(body, dir)
		_homes[0].request_passage(body, dir)
		if not _clear[i] and body.position.z > 5.7:
			_queue.cleared(body)
			_clear[i] = true
		if _buckets:
			_left[i] = _feed_visual(body, _models[i], _left[i])


func _physics_process(delta: float) -> void:
	if not _player:
		return
	_queue.dispatch()
	_advance_locals(delta)
	var pos := _player.position
	var diff := _route[_next] - Vector2(pos.x, pos.z)
	var dir := Vector2.ZERO
	if _pause > 0:
		_pause -= delta
	elif diff.length() >= 0.042:
		dir = diff.normalized()
	elif _next == 0 and not _queue.admitted(_player):
		_wait += delta
	else:
		_next += 1
		if _next == 3:
			_pause = 0.75
			_queue.join(_player, true)
		if _next == _route.size():
			_finish()
			return
	_tick += 1
	_move_actor(_player, dir)
	if (_next == 2 and _player.position.z < 2.25) or (_next == 3 and _player.position.z > 4.25):
		_queue.cleared(_player)
	_facing_left = _feed_visual(_player, _visual, _facing_left)
	for home in _homes:
		home.advance(_player, dir, delta)
	_reveal = _homes[0].reveal
	_inside = _inside or (_player.position.z < -1.3 and _reveal == 1)
	if _camera:
		var focus := Vector3(_door + 0.55, 1.43, 3.12).lerp(Vector3(-0.4, 1.45, 0), _reveal)
		_camera.position = focus + _camera.basis.z * 20
		_camera.size = lerpf(6.25, 6.65, _reveal)
	_closest = minf(_closest, _locals[0].position.distance_to(_locals[1].position))
	for local in _locals:
		_closest = minf(_closest, local.position.distance_to(_player.position))
	var angle := _homes[0].hinge.rotation.y
	_was_open = _was_open or angle > 1.54
	if _was_open and _crossings.size() < 3 and angle < 1.54:
		_fail("队列交接时提前关门")
		return
	if _tick > 20 * Engine.physics_ticks_per_second or _closest < BODY_RADIUS * 2 - 0.005:
		_fail("超时或角色重叠")
		return
	if not _homes[1].closed() or (_next == 0 and _reveal > 0):
		_fail("误剖视")
		return
	if not _output.is_empty():
		_capture()


func _finish() -> void:
	var order := ["Resident0", "Resident1", "Visitor", "Visitor"]
	if _crossings != order or _wait < 0.5 or _follow_wait < 0.25 or not _inside or not _homes[0].closed():
		_fail("门序或让行异常 %s 等候 %.2f 跟停 %.2f" % [_crossings, _wait, _follow_wait])
		return
	print("[passage] order=", _crossings, " wait=", _wait, " follow=", _follow_wait, " min=", _closest)
	print("[living] roundtrip ticks=", _tick, " ok=true")
	set_physics_process(false)
	get_tree().quit()
