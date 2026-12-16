extends "res://tests/dev/m0_block.gd"
## 木匠在原木耗尽时领用自己组装的车，东侧装货，送至锯木坊后拉回空车。
const Rig := preload("res://tests/dev/m0_freight_rig.gd")
const Run := preload("res://tests/dev/m0_log_run.gd")
enum Trip { IDLE, FETCH, TAKE, EMPTY, LOAD, PUSH, DROP, BACK, PUT, PARK, HOME }
const ACTION := ["", "领车", "取车", "空车", "装木", "送木", "卸木", "回程", "还料", "还车", "归家"]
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
var _divert := false
var _intervened := false
var _normal_hz := 0


func _ready() -> void:
	super()
	_divert = "--check-diversion" in OS.get_cmdline_user_args()
	_check_run = _divert or "--check-freight" in OS.get_cmdline_user_args()
	_scripted = _check_run or not _output.is_empty()
	_timeout = 215
	_rig = Rig.new()
	add_child(_rig)
	_rig.build(self, _east)
	_rig.show_load(_run, 0, false)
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
	_prompt.text = "%s    车载 %d    料架 %d" % [ACTION[_trip], _run.cargo, _order.stock.log]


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


func _advance_maker(delta: float) -> void:
	if _trip == Trip.IDLE:
		super(delta)
		# 锯工抵达原木架且确实无法取货时才产生补给需求。
		var waiting := _shift == Shift.WORK and _order.blocked() == "缺料" and (
				_resident.position.distance_to(MillView.STOPS[0]) < 0.14)
		_began_wait = _began_wait or waiting
		if waiting and _job_cart.phase == Job.Phase.HOME and _run.needed(_job_cart, _order):
			_enter(Trip.FETCH)
		return
	_stop_time += delta
	var prior := _maker.position
	var angle := _rig.along
	if _trip not in [Trip.FETCH, Trip.EMPTY, Trip.PUSH, Trip.BACK, Trip.PUT, Trip.HOME]:
		_walk(_maker, Vector2.ZERO, 0)
	match _trip:
		Trip.FETCH:
			if _walk_route(GET):
				if _run.needed(_job_cart, _order) and _job_cart.dispatch():
					_enter(Trip.TAKE)
				else:
					_enter(Trip.HOME)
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
				_enter(Trip.PUSH if _run.cargo > 0 else Trip.PUT)
		Trip.PUSH:
			if _rig.advance(_maker, _rig.end, delta, true):
				_before_drop = _order.delivered
				_enter(Trip.DROP)
		Trip.DROP:
			if _stop_time >= 1.1:
				_run.unload(_order)
				_enter(Trip.BACK)
		Trip.BACK:
			if _rig.advance(_maker, _rig.at_depot, delta, _run.cargo > 0):
				_enter(Trip.PUT)
		Trip.PUT:
			_run.restock()
			if _rig.advance(_maker, Rig.HANDLE, delta, false):
				_rig.enable(false)
				_enter(Trip.PARK)
		Trip.PARK:
			_extension = move_toward(_extension, 0, delta / 1.3)
			if _extension == 0:
				_job_cart.park()
				_trips += 1
				_enter(Trip.HOME)
		Trip.HOME:
			if _walk_route(GO_HOME):
				_job_cart.timer = 0
				_enter(Trip.IDLE)
	if _maker_model != null:
		_looks_left = _feed_visual(_maker, _maker_model, _looks_left)
		if _trip in [Trip.LOAD, Trip.DROP]:
			_maker_model.set_anim("work_shake")
			_maker_model.set_anim_speed(1)
	_east.display(_job_cart, _maker.position)
	_rig.show_load(_run, _extension, _job_cart.assigned == 1)
	if _scripted and (prior.distance_to(_maker.position) > 3.1 * delta or absf(angle - _rig.along) > 1.8 * delta):
		_failed = true


func _observe() -> void:
	if not _run.balanced(_job_cart, _order):
		_failed = true
	if _trip == Trip.FETCH and _maker.position.distance_to(Rig.GRIP) < 0.4:
		_record("01_claim")
	if _trip == Trip.EMPTY and _rig.along > 2:
		_record("02_empty")
	if _trip == Trip.PUSH:
		if _rig.along < 4.1:
			_record("03_loaded")
		if _check_run and _rig.axle.position.x < 4.8 and _blocked_time < 1:
			_player.position = Vector3(2.7, 0, 1.4)
			if _rig.axle.position.x < 3.56:
				_blocked_time += get_physics_process_delta_time()
				if _rig.axle.position.x < 3.49 or _run.cargo != 2:
					_failed = true
				if _blocked_time >= 1:
					_player.position = START + Vector3.RIGHT * 3.25
		if absf(_rig.axle.position.x) < 0.14:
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
			_unhandled_input(key)
			_player.position = previous
			_intervened = _order.stock.log == Order.CAPACITY
			_failed = _failed or not _intervened
	if _trip == Trip.BACK and _run.cargo != (Run.LOAD if _divert else 0):
		_failed = true
	if _trip == Trip.BACK and absf(_rig.axle.position.x) < 0.15:
		_record("06_return")
	if _trips > 0 and _trip == Trip.IDLE and _order.delivered > _before_drop:
		var expected := 0 if _divert else Run.LOAD
		var ok := _seen.size() == 6 and _run.delivered == expected and _job_cart.carts == 1 and _began_wait
		ok = ok and _run.depot == Run.INITIAL - expected and _intervened == _divert and not _failed
		ok = ok and _maker.position.distance_to(East.BED) < 0.13 and (not _check_run or _blocked_time >= 1)
		print("[freight] delivered=", _run.delivered, " depot=", _run.depot, " output=", _order.delivered,
				" waited=", _began_wait, " blocked=", _blocked_time, " ok=", ok)
		get_tree().quit(0 if ok else 1)
	if _time > _timeout or _failed:
		print("[freight] stuck=", _trip, " maker=", _maker.position, " axle=", _rig.axle.position, " s=", _rig.along)
