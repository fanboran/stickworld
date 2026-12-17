extends "res://tests/dev/m0_block.gd"
## 木匠从东侧木堆补给锯木坊。大单有车就领车，徒手分趟完成同一订单。
const Rig := preload("res://tests/dev/m0_freight_rig.gd")
const Run := preload("res://tests/dev/m0_log_run.gd")
enum Trip { IDLE, FETCH, TAKE, EMPTY, LOAD, PUSH, DROP, BACK, PUT, PARK, HOME }
const ACTION := ["", "备运", "取车", "取货", "装木", "送木", "卸木", "回程", "回坊", "还车", "归家"]
const GET := [DOOR, EAST, East.TABLE, Rig.GRIP]
const GO_HOME := [East.TABLE, EAST, DOOR, East.BED]
var _run := Run.new()
var _rig: Rig
var _trip := Trip.IDLE
var _stop_time := 0.0
var _extension := 0.0
var _trips := 0
var _before_drop := 0
var _began_wait := false
var _check_run := false
var _blocked_time := 0.0
var _bootstrap := false
var _manual := false
var _divert := false
var _intervened := false
var _normal_hz := 0


func _ready() -> void:
	super()
	_order.log_capacity = Run.INITIAL
	_order.supply_batch = Run.HAND
	_bootstrap = "--bootstrap" in OS.get_cmdline_user_args()
	if _bootstrap or "--empty-mill" in OS.get_cmdline_user_args():
		_order.stock.log = 0
		_order.received = 0
		_mill.sync(_order, BED, false)
	_manual = "--check-manual" in OS.get_cmdline_user_args() or "--manual" in OS.get_cmdline_user_args()
	_divert = "--check-diversion" in OS.get_cmdline_user_args()
	_check_run = _bootstrap or _manual or _divert or "--check-freight" in OS.get_cmdline_user_args()
	_scripted = _check_run or not _output.is_empty()
	_timeout = 330
	_rig = Rig.new()
	add_child(_rig)
	_rig.build(self, _east)
	_rig.show_load(_run, 0, false, _maker.position)
	# 出图预热只少画中间帧，物理步长与实际生产一致。领车前恢复原速。
	if not _output.is_empty() and "--fast-warmup" in OS.get_cmdline_user_args():
		_normal_hz = Engine.physics_ticks_per_second
		Engine.physics_ticks_per_second *= 4
		Engine.time_scale *= 4
	if _check_run and not Run.check():
		push_error("手推车竞争或原木收发异常")
		get_tree().quit(1)


func _end_warmup() -> void:
	if _normal_hz > 0:
		Engine.time_scale /= 4
		Engine.physics_ticks_per_second = _normal_hz
		_normal_hz = 0


func _exit_tree() -> void:
	_end_warmup()


func _focus_house(p: Vector3) -> void:
	super(p)
	if _trip == Trip.IDLE or not _follow or not _watch:
		return
	var street := smoothstep(-4.5, 1.3, _maker.position.z)
	_camera.size = lerpf(8.4, 6.5, street)
	_camera.position.y = _baseline - 2.0 * street
	_camera.position.x = clampf((_maker.position.x + _rig.axle.position.x) * 0.5, -5.5, 5.5) if (
			_job_cart.assigned == 1) else clampf(_maker.position.x, -5.5, 5.5)
	var action: String = "回坊" if _trip == Trip.HOME and _job_cart.phase == Job.Phase.WAIT else ACTION[_trip]
	_prompt.text = "%s    载货 %d    已送 %d" % [action, _run.cargo, _run.delivered]


func _enter(next: Trip) -> void:
	_end_warmup()
	_trip = next
	_stop_time = 0
	_leg = 0
	if _scripted:
		print("[freight] t=%.2f %s depot=%d cargo=%d mill=%d" % [
				_time, ACTION[next], _run.depot, _run.cargo, _order.stock.log])


func _walk_route(points: Array) -> bool:
	var diff: Vector3 = points[_leg] - _maker.position
	if diff.length() < 0.085:
		_walk(_maker, Vector2.ZERO, 0)
		_leg += 1
		return _leg == points.size()
	_walk(_maker, Vector2(diff.x, diff.z).normalized(), 2.0)
	return false


func _door_busy() -> bool:
	if _shift == Shift.OUTBOUND and _index >= 5:
		return true
	for worker in [_resident, _mate]:
		if worker.position.x < -3.4 and worker.position.z > -2.0:
			return true
	return false


func _advance_maker(delta: float) -> void:
	if _trip == Trip.IDLE:
		super(delta)
		# 锯工抵达原木架且确实无法取货时才产生补给需求。
		var waiting := _shift == Shift.WORK and _order.blocked() == "缺料" and (
				_resident.position.distance_to(MillView.STOPS[0]) < 0.14)
		_began_wait = _began_wait or waiting
		# 等板的木匠可先给上游送一批料，随后回到原工位继续等板。
		if waiting and _job_cart.phase in [Job.Phase.HOME, Job.Phase.WAIT] and _run.needed(_order):
			_leg_time = 0
			_enter(Trip.FETCH)
		return
	_stop_time += delta
	var prior := _maker.position
	var previous_distance := _rig.along
	if _trip not in [Trip.FETCH, Trip.EMPTY, Trip.PUSH, Trip.BACK, Trip.PUT, Trip.HOME]:
		_walk(_maker, Vector2.ZERO, 0)
	match _trip:
		Trip.FETCH:
			if _walk_route([Rig.GRIP] if _job_cart.phase == Job.Phase.WAIT else GET):
				if _manual:
					_job_cart.collect_cart()
				if not _run.needed(_order):
					_enter(Trip.HOME)
				elif _run.use_cart(_job_cart, _order):
					_enter(Trip.TAKE)
				else:
					_enter(Trip.EMPTY)
		Trip.TAKE:
			_extension = move_toward(_extension, 1, delta / 1.3)
			if _extension == 1:
				_rig.enable(true)
				_enter(Trip.EMPTY)
		Trip.EMPTY:
			if _rig.advance(_maker, _rig.at_depot, delta, false):
				_enter(Trip.LOAD)
		Trip.LOAD:
			if _stop_time >= 1.1:
				_run.load_logs(_job_cart, _order)
				if _run.cargo == 0:
					_run.restock()
					_enter(Trip.PUT)
				else:
					_enter(Trip.PUSH)
		Trip.PUSH:
			# 西门只容一列通行。班组正在进出时在街边等，留出转角。
			if _maker.position.x < -4.4 and _maker.position.z > 1.3 and _door_busy():
				_walk(_maker, Vector2.ZERO, 0)
			elif _rig.advance(_maker, _rig.end, delta, true):
				if _run.trips == 1:
					_before_drop = _order.delivered
				_enter(Trip.DROP)
		Trip.DROP:
			if _stop_time >= 1.1:
				_run.unload(_order)
				_enter(Trip.BACK)
		Trip.BACK:
			if _rig.advance(_maker, _rig.at_depot, delta, _run.cargo > 0):
				# 若玩家已补货，退回余货后结束这单，避免追着新消耗反复补一根。
				var again: bool = _job_cart.phase == Job.Phase.HOME and _run.cargo == 0 and (
						_run.depot > 0 and _order.stock.log < _order.log_capacity)
				_run.restock()
				_enter(Trip.LOAD if again else Trip.PUT)
		Trip.PUT:
			if _rig.advance(_maker, Rig.HANDLE, delta, false):
				if _job_cart.assigned == 1:
					_rig.enable(false)
					_enter(Trip.PARK)
				else:
					_trips += 1
					_enter(Trip.HOME)
		Trip.PARK:
			_extension = move_toward(_extension, 0, delta / 1.3)
			if _extension == 0:
				_job_cart.park()
				_trips += 1
				_enter(Trip.HOME)
		Trip.HOME:
			if _walk_route([East.TABLE] if _job_cart.phase == Job.Phase.WAIT else GO_HOME):
				_job_cart.timer = 0
				_enter(Trip.IDLE)
	if _maker_model != null:
		_looks_left = _feed_visual(_maker, _maker_model, _looks_left)
		if _trip in [Trip.LOAD, Trip.DROP]:
			_maker_model.set_anim("work_shake")
			_maker_model.set_anim_speed(1)
	_east.display(_job_cart, _maker.position)
	_rig.show_load(_run, _extension, _job_cart.assigned == 1, _maker.position)
	if _scripted and (prior.distance_to(_maker.position) > 3.1 * delta or absf(previous_distance - _rig.along) > 2.01 * delta):
		print("[freight] step ", prior, " speed=", prior.distance_to(_maker.position) / delta, " curve=", absf(previous_distance - _rig.along) / delta)
		_failed = true


func _observe() -> void:
	if not _run.balanced(_job_cart, _order):
		_failed = true
	if _bootstrap:
		_observe_bootstrap()
		return
	var carrier := _rig.axle if _job_cart.assigned == 1 else _maker
	if _trip == Trip.FETCH and _maker.position.distance_to(Rig.GRIP) < 0.4:
		_record("01_claim")
	if _trip == Trip.EMPTY and _rig.along > 2:
		_record("02_empty")
	if _trip == Trip.PUSH:
		if _rig.along < 5.1:
			_record("03_loaded")
		if _check_run and not _manual and _rig.axle.position.x < 4.8 and _blocked_time < 1:
			_player.position = Vector3(2.7, 0, 1.4)
			if _rig.axle.position.x < 3.56:
				_blocked_time += get_physics_process_delta_time()
				if _rig.axle.position.x < 3.49 or _run.cargo != Run.LOAD:
					_failed = true
				if _blocked_time >= 1:
					_player.position = START + Vector3.RIGHT * 3.25
		if absf(carrier.position.x) < 0.14:
			_record("04_crossing")
	if _trip == Trip.DROP:
		_record("05_unload")
		# 卸货前玩家从料架另一侧补满，整车原木必须沿原路带回。
		if _divert and not _intervened and _stop_time > 0.9:
			var previous := _player.position
			_player.position = MillView.STOPS[0] + Vector3.RIGHT * 0.68
			var key := InputEventKey.new()
			key.physical_keycode = KEY_E
			key.pressed = true
			for i in ceili(float(_order.log_capacity) / Run.HAND):
				_unhandled_input(key)
				if i == 0 and _order.stock.log != Run.HAND:
					_failed = true
			_player.position = previous
			_intervened = _order.stock.log == _order.log_capacity
			_failed = _failed or not _intervened
	if _trip == Trip.BACK and _run.cargo != (Run.LOAD if _divert else 0):
		_failed = true
	if _trip == Trip.BACK and absf(carrier.position.x) < 0.15:
		_record("06_return")
	if _trips > 0 and _trip == Trip.IDLE and _order.delivered > _before_drop:
		var expected := 0 if _divert else Run.LOAD
		var ok := _seen.size() == 6 and _run.delivered == expected and _job_cart.carts == int(not _manual) and _began_wait
		ok = ok and _run.trips == (5 if _manual else 1) and _job_cart.picked_up == int(_manual)
		ok = ok and _run.depot == Run.INITIAL - expected and _intervened == _divert and not _failed
		ok = ok and _maker.position.distance_to(East.BED) < 0.13 and (not _check_run or _manual or _blocked_time >= 1)
		print("[freight] trips=", _run.trips, " delivered=", _run.delivered, " depot=", _run.depot, " output=", _order.delivered,
				" waited=", _began_wait, " blocked=", _blocked_time, " ok=", ok)
		get_tree().quit(0 if ok else 1)
	if _time > _timeout or _failed:
		print("[freight] stuck=", _trip, " maker=", _maker.position, " axle=", _rig.axle.position, " s=", _rig.along)


func _observe_bootstrap() -> void:
	if _job_cart.assigned != 0 or _run.cargo > Run.HAND or _order.received != _run.delivered:
		_failed = true
	if _trip == Trip.PUSH and absf(_maker.position.x) < 0.14:
		_record("01_logs")
	if _order.cargo == "timber":
		_record("02_timber")
	if _job_cart.boards == Job.BATCH and absf(_maker.position.x) < 0.14:
		_record("03_boards")
	if _job_cart.parts == 1:
		_record("04_parts")
	if _job_cart.carts == 1:
		_record("05_cart")
	if _job_cart.trips == 1:
		var ok := _began_wait and _seen.size() == 5 and _run.trips == 1 and _run.delivered == Run.HAND
		ok = ok and _order.shipped == Job.BATCH and _job_cart.carts == 1 and _job_cart.iron == 0
		ok = ok and _maker.position.distance_to(East.BED) < 0.13 and not _failed
		print("[bootstrap] depot=", _run.depot, " logs=", _run.delivered, " boards=", _order.shipped,
				" carts=", _job_cart.carts, " ok=", ok)
		get_tree().quit(0 if ok else 1)
