extends "res://tests/dev/m0_living.gd"
## 三人同拍到访。首两人都偏好右侧，第三人须等门侧腾空。
const Queue := preload("res://tests/dev/m0_door_queue.gd")

class Guest:
	enum { STREET, APPROACH, MERGE, ENTER, DONE, CANCEL }
	var body: CharacterBody3D
	var model: Node3D
	var left := false
	var path: Array[Vector2] = []
	var watch := Queue.WaitingSpace.new()
	var state := STREET
	var destination: float
	var retry := 0.0

var _line: Queue
var _slots: Array[Vector2]
var _guests: Array[Guest] = []
var _host_body: CharacterBody3D
var _host_body_model: Node3D
var _exited := false
var _cancel := false
var _order: Array[String] = []
var _min_gap := INF
var _refilled := false
var _settled := 0.0


func _ready() -> void:
	super()
	if not _player:
		return
	_cancel = "--cancel" in OS.get_cmdline_user_args()
	_line = _homes[0].queue
	_slots = _homes[0].waiting_slots(BODY_RADIUS)
	_host_body = _walker("Resident", Vector3(_door, _floor_y + 0.005, 1.46))
	_line.join(_host_body, true)
	if _buckets:
		_host_body_model = _spawn_visual()
		_host_body_model.set_light(Color("60cfff"), Color.BLACK)
	var starts := [Vector2(1.55, 6.2), Vector2(0.18, 6.45), Vector2(1.0, 7.55)]
	for i in 3:
		var guest := Guest.new()
		guest.body = _player if i == 0 else _walker("Guest%d" % i, Vector3.ZERO)
		guest.body.position = Vector3(_door + starts[i].x, 0.01, starts[i].y)
		guest.destination = -1.55 + 1.42 * i
		if _buckets:
			guest.model = _visual if i == 0 else _spawn_visual()
			guest.model.set_light(Color(["ffaf44", "7bf178", "ff7087"][i]), Color.BLACK)
		_guests.append(guest)
		_line.join(guest.body, false)


func _steer(g: Guest, delta: float) -> Vector2:
	var body := g.body
	var pos := Vector2(body.position.x, body.position.z)
	if g.state == Guest.STREET:
		g.retry -= delta
		if g.retry > 0:
			return Vector2.ZERO
		g.retry = 0.15
		g.path = _line.reserve(body, _slots, _door)
		if g.path.is_empty():
			return Vector2.ZERO
		g.state = Guest.APPROACH
		if g == _guests[2]:
			_refilled = g.path.back() == _slots[1] and _guests[0].state >= Guest.ENTER
	if g.state == Guest.APPROACH:
		if _line.hold(body, g.watch, g.path, _slots, _door, delta):
			return Vector2.ZERO
		if pos.distance_to(g.path[0]) > 0.04:
			return pos.direction_to(g.path[0])
		if g.path.size() > 1:
			g.path.pop_front()
		elif _cancel and body == _player and _tick >= Engine.physics_ticks_per_second:
			_line.cleared(body)
			g.state = Guest.CANCEL
		elif _line.can_follow(body):
			g.state = Guest.MERGE
		return Vector2.ZERO
	if g.state == Guest.CANCEL:
		return Vector2.RIGHT if pos.x < _door + 4.0 else Vector2.ZERO
	if g.state == Guest.MERGE:
		if absf(pos.x - _door) > 0.04:
			return Vector2(signf(_door - pos.x), 0)
		_line.release_slot(body)
		g.state = Guest.ENTER
	if g.state == Guest.ENTER:
		if pos.y < 2.15 and _line.admitted(body):
			_line.cleared(body)
		if pos.y <= g.destination:
			g.state = Guest.DONE
		elif not _line.admitted(body) or _line.can_follow(body):
			return Vector2.UP
	return Vector2.ZERO


func _move(body: CharacterBody3D, dir: Vector2) -> void:
	var z := body.position.z
	body.velocity = Vector3(dir.x * 1.94, -1.2, dir.y * 1.94)
	body.move_and_slide()
	_homes[0].request_passage(body, dir)
	var hinge := _homes[0].hinge
	if (z < hinge.position.z) != (body.position.z < hinge.position.z):
		_order.append(str(body.name))
		if hinge.rotation.y < 1.54:
			_fail("门未开足")


func _physics_process(delta: float) -> void:
	if not _player:
		return
	_line.dispatch()
	var dir := Vector2.DOWN
	if _exited:
		dir = Vector2.LEFT if _host_body.position.x > _door - 4.0 else Vector2.ZERO
	_move(_host_body, dir)
	_feed_visual(_host_body, _host_body_model, true)
	if not _exited and _host_body.position.z > 5.7:
		_exited = true
		_line.cleared(_host_body)
	if _tick == 0 and not _line.reserve(_guests[2].body, _slots, _door).is_empty():
		_fail("后到者抢位")
		return
	var moved := [_host_body]
	var done := true
	for g in _guests:
		dir = _steer(g, delta)
		_move(g.body, dir)
		g.left = _feed_visual(g.body, g.model, g.left)
		for other in moved:
			_min_gap = minf(_min_gap, g.body.position.distance_to(other.position))
		moved.append(g.body)
		if g.state != Guest.DONE and g.state != Guest.CANCEL:
			done = false
	if _tick == 0:
		if _guests[0].path.is_empty() or _guests[1].path.is_empty() or _guests[0].path.back() != _slots[1] or _guests[1].path.back() != _slots[0] or not _guests[2].path.is_empty():
			_fail("首轮分配错误 %s" % [_guests.map(func(g): return g.path)])
			return
	var focus := _guests[1 if _cancel else 0]
	for home in _homes:
		home.advance(focus.body, Vector2.ZERO, delta)
	_reveal = _homes[0].reveal
	if _camera:
		var center := Vector3(_door, 1.25, 4.55).lerp(Vector3(-0.65, 1.35, 1.3), _reveal)
		_camera.position = center + _camera.basis.z * 20
		_camera.size = 7.65
	if _min_gap < BODY_RADIUS * 2 - 0.005 or _tick > 15 * Engine.physics_ticks_per_second or not _homes[1].closed():
		_fail("间距或超时 %.3f %s %s" % [_min_gap, _order, moved.map(func(b): return b.position)])
		return
	if done:
		_settled += delta
	if _settled > 0.6:
		_finish()
		return
	_next = _order.size()
	_tick += 1
	if not _output.is_empty():
		_capture()


func _finish() -> void:
	var expected := ["Resident", "Guest1", "Guest2"]
	if not _cancel:
		expected.insert(1, "Visitor")
	if _line.available(_host_body, _slots) != _slots:
		_fail("门侧预留未释放")
		return
	if _order != expected or not _refilled or _line.hold_open() or _reveal < 1 or _homes[0].hinge.rotation.y > 0:
		_fail("补位或交接失败 %s %s" % [_order, _refilled])
		return
	print("[passage] order=", _order, " refill=", _refilled, " min=", _min_gap)
	print("[living] roundtrip ticks=", _tick, " ok=true")
	set_physics_process(false)
	get_tree().quit()
