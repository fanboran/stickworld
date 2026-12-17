extends "res://tests/dev/m0_living.gd"
## 同门相遇试走。两名住户依次外出，访客先在门侧等候，入户后再原路出门。
const Queue := preload("res://tests/dev/m0_door_queue.gd")
const WaitingSpace := preload("res://tests/dev/m0_waiting_space.gd")
var _approach: Array[Vector2] = []
var _watch := WaitingSpace.new()
var _slots: Array[Vector2]
var _passer: CharacterBody3D
var _passer_model: Node3D
var _passer_left := true
var _passing := false
var _returning := false
var _stay := 1.45
var _detour := false
var _block_left := false
var _block_right := false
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
	_player.position += Vector3(1.6, 0, 0.77)
	var args := OS.get_cmdline_user_args()
	_slots = _homes[0].waiting_slots(BODY_RADIUS)
	_passing = "--passing" in args
	var trapped := "--moving-blocked" in args
	if trapped:
		_stay = 1.0
	if _passing or trapped or "--moving" in args:
		_passer = _walker("Passer", Vector3(_slots[1].x + 1.05, 0.01, _slots[1].y))
		if _buckets:
			_passer_model = _spawn_visual()
			_passer_model.set_light(Color("ff6350"), Color.BLACK)
	_block_left = trapped or "--block-left" in args or "--block-both" in args
	_block_right = "--block-right" in args or "--block-both" in args
	_detour = "--block-approach" in args
	if _detour:
		_crate(1.77, 5.49)
	if _block_left:
		_crate(-1)
	if _block_right:
		_crate(1)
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
	_route.clear()


func _crate(offset: float, z := 4.83) -> void:
	# 货箱坐标独立于选位算法，使用实际物理碰撞挡路。
	var p := Vector3(_door + offset, 0.34, z)
	_barrier(p, Vector3(0.7, 0.68, 0.64))
	_box(p, Vector3(0.7, 0.68, 0.64), Color("92633c"))
	for y in [-0.26, 0.26]:
		_box(p + Vector3.UP * y, Vector3(0.74, 0.085, 0.68), Color("c4935c"))
	for x in [-0.265, 0.265]:
		_box(p + Vector3(x, 0, 0.33), Vector3(0.075, 0.64, 0.03), Color("553e30"))


func _plan_arrival() -> bool:
	var slots := _slots
	_approach = WaitingSpace.choose(_player, slots, _door)
	var wait := _approach.back() as Vector2
	var street := Vector2(_player.position.x, _player.position.z)
	var expected := street if _block_left and _block_right else slots[0 if _block_right else 1]
	if not wait.is_equal_approx(expected) or (_detour and _approach.size() != 2):
		_fail("选位异常 %s 预期 %s" % [wait, expected])
		return false
	print("[passage] approach=", _approach, " wait=", wait)
	_route = [wait, Vector2(_door, wait.y), Vector2(_door, -1.45), Vector2(_door, 5.65)]
	return true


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


func _advance_passer(delta: float) -> void:
	var dir := Vector2.ZERO
	var turn := _slots[1].x + (0.56 if _passing else 0.0)
	if not _returning and _passer.position.x > turn:
		dir = Vector2.LEFT
	elif not _passing and _stay > 0:
		_stay -= delta
	else:
		_returning = true
		if _passer.position.x < _door + 4.0:
			dir = Vector2.RIGHT
	_move_actor(_passer, dir)
	if _passer_model:
		_passer_left = _feed_visual(_passer, _passer_model, _passer_left)


func _physics_process(delta: float) -> void:
	if not _player:
		return
	if _route.is_empty() and not _plan_arrival():
		return
	_queue.dispatch()
	_advance_locals(delta)
	if _passer:
		_advance_passer(delta)
	var hold := _next == 0 and _watch.hold(_player, _approach, _slots, _door, delta)
	if hold:
		_route[0] = _approach.back()
		_route[1] = Vector2(_door, _route[0].y)
	var pos := _player.position
	var aim := _approach[0] if _next == 0 else _route[_next]
	var diff := aim - Vector2(pos.x, pos.z)
	var dir := Vector2.ZERO
	if hold:
		dir = Vector2.ZERO
	elif _pause > 0:
		_pause -= delta
	elif diff.length() >= 0.042:
		dir = diff.normalized()
	elif _next == 0 and _approach.size() > 1:
		_approach.pop_front()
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
		var focus := Vector3(_door + 0.30, 1.26, 3.45).lerp(Vector3(-0.4, 1.45, 0), _reveal)
		_camera.position = focus + _camera.basis.z * 20
		_camera.size = lerpf(6.25, 6.65, _reveal)
	_closest = minf(_closest, _locals[0].position.distance_to(_locals[1].position))
	for local in _locals:
		_closest = minf(_closest, local.position.distance_to(_player.position))
	if _passer:
		for actor in [_player, _locals[0], _locals[1]]:
			_closest = minf(_closest, actor.position.distance_to(_passer.position))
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
	print("[passage] pauses=", _watch.pauses, " changes=", _watch.changes, " target=", _route[0])
	if _passer:
		var side := 1 if _passing or _block_left else 0
		if _block_left and _watch.pauses < Engine.physics_ticks_per_second:
			_fail("两侧受阻时未持续等待")
			return
		if not _watch.pauses or _watch.changes != 1 - side or _route[0] != _slots[side]:
			_fail("动态换位或短暂停步异常")
			return
	var order := ["Resident0", "Resident1", "Visitor", "Visitor"]
	if _crossings != order or _wait < 0.5 or _follow_wait < 0.25 or not _inside or not _homes[0].closed():
		_fail("门序或让行异常 %s 等候 %.2f 跟停 %.2f" % [_crossings, _wait, _follow_wait])
		return
	print("[passage] order=", _crossings, " wait=", _wait, " follow=", _follow_wait, " min=", _closest)
	print("[living] roundtrip ticks=", _tick, " ok=true")
	set_physics_process(false)
	get_tree().quit()
