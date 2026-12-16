extends "res://tests/dev/m0_sawmill.gd"
## 两名住户共用狭窄通道。刨工跟随锯工通过门梯，到坊后各走一侧。
const HOME := Vector3(0, RISE, -1.24)
const PASS_LEFT := Vector3(SHOP - 0.39, 0, -5.1)
const PASS_RIGHT := Vector3(SHOP + 0.39, 0, -5.1)
var _mate: CharacterBody3D
var _model: Node3D
var _left := false
var _route := PATH.duplicate()
var _next := 0
var _sent := false
var _handover := 0.0
var _passes := 0
var _delay := 0.0
var _queued := false
var _mate_work := false


func _prepare_crew(group: CrowdProbe) -> void:
	_mate = _spawn_body("Planer", HOME)
	_ground(_mate)
	group.slots -= 1
	group.commuters.append(_mate)
	_route[0] = HOME
	_route[1] = Vector3(0, RISE, -6.08)
	_upper(Vector3(-1.26, RISE + 0.19, HOME.z), Vector3(1.96, 0.38, 0.88), RAIL)
	_upper(Vector3(-1.1, RISE + 0.43, HOME.z), Vector3(1.55, 0.1, 0.88), Color("528761"))
	_upper(Vector3(-2, RISE + 0.49, HOME.z), Vector3(0.38, 0.16, 0.71), Color("eee7d3"))
	if _buckets != null:
		_model = _spawn_visual()
		_model.set_light(Color(0.5, 1, 0.55), Color.BLACK)


func _ready() -> void:
	super()
	if "--check-crew" in OS.get_cmdline_user_args():
		_checking = true
		_block_seconds = 2.5
		_scripted = true
		_player.position = PATH[3]


func _at(point: Vector3) -> bool:
	return _mate.position.distance_to(point) < 0.13 and _mate.is_on_floor()


func _destination() -> Vector3:
	match _shift:
		Shift.REST:
			return HOME
		Shift.OUTBOUND:
			# 锯工转向楼梯后再并入同一列。
			if _next == 0 and _index >= 2:
				_next = 1
			if _next > 0 and _next < _route.size() - 1 and _at(_route[_next]):
				_next += 1
		Shift.WORK:
			if _next == _route.size():
				if _sent:
					return MillView.STOPS[_order.step] if _order.step < Order.Step.LEAVE else MillView.STOPS[3]
				if _checking and _days == 0 and _delay < 1.0:
					return MillView.STOPS[3]
				return PASS_RIGHT
			if _at(_route[_next]):
				_next += 1
				return _destination()
		Shift.RETURN:
			if _next == _route.size():
				_next -= 1
			if _next > 0 and _at(_route[_next]):
				_next -= 1
	return _route[_next]


func _advance(delta: float) -> void:
	_mate_work = false
	# 领队到家后让同伴走完最后一段，再开始下一班。
	if _shift == Shift.REST and not _at(HOME):
		_resident_drive = Vector2.ZERO
	else:
		super(delta)
	var before := _mate.position
	var offset := _destination() - before
	var drive := Vector2(offset.x, offset.z).normalized()
	var gap := _resident.position - before
	if offset.length() < 0.13 or (_next < _route.size() and gap.length() < 0.92 and drive.dot(Vector2(gap.x, gap.z)) > 0):
		drive = Vector2.ZERO
	_walk(_mate, drive, PACE)
	if _model != null:
		_left = _feed_visual(_mate, _model, _left)
		if _mate_work:
			_model.set_anim("work_shake")
			_model.set_anim_speed(1)
	if _scripted:
		if before.distance_to(_mate.position) > (PACE + 1) * delta:
			_failed = true
		if _waited > 0.65 and _index == 3 and _next == 3 and drive.is_zero_approx():
			_queued = true


func _job(delta: float) -> bool:
	if _order.step == Order.Step.LEAVE:
		if _seek(ENTRY):
			_sent = false
			_order.step = Order.Step.TAKE
			return true
		return false
	if _order.step < Order.Step.PLANE:
		return super(delta)
	if not _sent:
		_resident_facing_left = false
		_left = true
		var ready_pair := _seek(PASS_LEFT) and _at(PASS_RIGHT)
		if _checking and _days == 0 and _resident.position.distance_to(PASS_LEFT) < 0.13 and not ready_pair:
			_delay += delta
		_handover = _handover + delta if ready_pair else 0.0
		if _handover >= 0.65:
			_passes += 1
			_sent = true
			_handover = 0
		return false
	_seek(MillView.STOPS[0])
	_mate_work = _at(MillView.STOPS[_order.step])
	_left = false
	_order.tick(delta, _mate_work)
	return false


func _sync_mill() -> void:
	var pos := _mate.position if _sent else _resident.position
	if _handover > 0:
		pos = pos.lerp(_mate.position, _handover / 0.65)
	_mill.sync(_order, pos, _working or _mate_work)


func _status() -> String:
	if _shift == Shift.WORK and _order.step == Order.Step.PLANE and not _sent:
		return "交接" if _handover > 0 else "待交接"
	if _mate_work:
		return Order.ACTION[_order.step]
	return super()


func _observe() -> void:
	var p := _resident.position
	if not _order.balanced() or p.distance_to(_mate.position) < 2 * BODY_RADIUS - 0.005:
		_failed = true
	if _order.step == Order.Step.PLANE and not _sent and (_order.progress != 0 or _order.cargo != "timber"):
		_failed = true
	if _days == 0:
		if _time > 0.4 and _shift == Shift.REST:
			_record("01_home")
		if _shift == Shift.OUTBOUND and p.y > 0.8 and p.y < 1.15:
			_record("02_stairs")
		if p.x < -3 and p.z > 0.3:
			_record("03_street")
		if _working and _order.step == Order.Step.SAW:
			_record("04_saw")
		if _handover > 0.29:
			_record("05_pass")
		if _mate_work and _order.step == Order.Step.PLANE and _order.progress > 0.4:
			_record("06_plane")
		if _order.delivered == 1:
			_record("07_stock")
		if _shift == Shift.RETURN and p.y > 2:
			_record("08_up")
	if _time > _timeout or _failed:
		print("[crew] mate=", _mate.position, " next=", _next, " step=", _order.step)
	if _days == (2 if _checking else 1) and _shift == Shift.REST and _elapsed > 0.3:
		var ok := _passes == _days and _order.delivered == _days and _seen.size() == 8
		ok = ok and _at(HOME) and p.distance_to(BED) < 0.13 and _order.cargo.is_empty()
		ok = ok and (not _checking or (_queued and _delay >= 1 and _waited >= 0.8))
		print("[crew] passes=", _passes, " queue=", _queued, " delay=", _delay, " stock=", _order.stock, " ok=", ok)
		get_tree().quit(0 if ok else 1)
