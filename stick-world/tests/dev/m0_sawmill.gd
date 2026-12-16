extends "res://tests/dev/m0_commute.gd"
## 住户一班轮转两道工序，手中物料随角色走，备料和提货限在对应料架附近。

const Order := preload("res://tests/dev/m0_mill_order.gd")
const MillView := preload("res://tests/dev/m0_mill_view.gd")
var _order := Order.new()
var _mill: MillView
var _zoom := 0.0
var _events: Array[String] = []
var _stalled := 0.0
var _recovered := false


func _ready() -> void:
	if not _order.configure() or ("--check-sawmill" in OS.get_cmdline_user_args() and not Order.check()):
		push_error("锯木坊配方或订单回归异常")
		set_physics_process(false)
		get_tree().quit(1)
		return
	super()
	if "--check-sawmill" in OS.get_cmdline_user_args():
		_scripted = true
		_checking = true
		_timeout = 200.0
		_player.position = PATH[3]


func _furnish() -> void:
	_mill = MillView.new()
	add_child(_mill)
	_mill.build(self)
	_mill.sync(_order, BED, false)


func _unhandled_input(event: InputEvent) -> void:
	super(event)
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		if _near(0):
			_order.supply()
		elif _near(3):
			_order.collect()


func _near(index: int) -> bool:
	return _player.position.distance_to(MillView.STOPS[index]) < 0.77


func _status() -> String:
	if _shift != Shift.WORK:
		return super()
	if not _working and not _order.cargo.is_empty():
		return {"log": "搬原木", "timber": "搬木材", "plank": "搬木板"}[_order.cargo]
	var blocked := _order.blocked()
	return blocked if not blocked.is_empty() else Order.ACTION[_order.step]


func _focus_house(p: Vector3) -> void:
	super(p)
	var focus := _resident.position if _follow else p
	var target := smoothstep(0.25, 2.3, -focus.z) if focus.x < -ROOM_HALF_WIDTH else 0.0
	_zoom = move_toward(_zoom, target, get_physics_process_delta_time() * 1.35)
	_camera.size = lerpf(12.6, 7.9, _zoom)
	_camera.position.x = lerpf(-1.7, SHOP, _zoom)
	_camera.position.y += _zoom * 1.12
	if _zoom > 0.1:
		_prompt.text = "%s    原木 %d    木板 %d" % [_status(), _order.stock.log, _order.stock.plank]
	if _near(0):
		_prompt.text = "E  补料"
	elif _near(3):
		_prompt.text = "E  提货"


func _job(delta: float) -> bool:
	if _order.step == Order.Step.LEAVE:
		if _seek(ENTRY):
			_order.step = Order.Step.TAKE
			return true
		return false
	var station := _order.step
	var here := _seek(MillView.STOPS[station])
	_working = here and _order.blocked().is_empty()
	if here:
		_resident_facing_left = station <= Order.Step.SAW
	_order.tick(delta, here)
	if _order.step != station:
		_working = false
		if _scripted:
			_events.append(Order.ACTION[station])
	return false


func _physics_process(delta: float) -> void:
	super(delta)
	_sync_mill()


func _sync_mill() -> void:
	_mill.sync(_order, _resident.position, _working)


func _check_restock() -> void:
	# 第四班先在远处按键，再把测试玩家分别放在两架前。住户始终自行走动。
	if _days != Order.CAPACITY or _shift != Shift.WORK or _recovered:
		return
	if _resident.position.distance_to(MillView.STOPS[0]) > 0.14:
		return
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	if _stalled == 0:
		_unhandled_input(key)
		_failed = _failed or _order.stock.log != 0 or _order.stock.plank != Order.CAPACITY
	_stalled += get_physics_process_delta_time()
	var reason := "缺料" if _order.stock.log == 0 else "满架"
	if _order.blocked() != reason or _order.progress != 0 or _order.delivered != Order.CAPACITY:
		_failed = true
	if reason == "缺料" and _stalled >= 1:
		_player.position = MillView.STOPS[0] + Vector3.RIGHT * 0.69
		_unhandled_input(key)
		_failed = _failed or _order.blocked() != "满架"
	elif reason == "满架" and _stalled >= 2:
		_player.position = MillView.STOPS[3] + Vector3.LEFT * 0.69
		_unhandled_input(key)
		_recovered = _order.blocked().is_empty() and _order.collected == Order.CAPACITY
		_player.position = START + Vector3.RIGHT * 3.25
		print("[mill] shortage + full rack: waited=%.2f recovered=%s" % [_stalled, _recovered])


func _observe() -> void:
	if _checking:
		_check_restock()
	if not _order.balanced() or (_shift != Shift.WORK and _order.cargo != ""):
		_failed = true
	var p := _resident.position
	if _days == 0:
		if _time > 0.5 and _shift == Shift.REST:
			_record("01_home")
		if _shift == Shift.OUTBOUND and p.x < -2.9 and p.z > 0.3:
			_record("02_commute")
		if _working:
			if p.distance_to(MillView.STOPS[_order.step]) > 0.15:
				_failed = true
			if _order.progress > 0.44:
				_record(["03_take", "05_saw", "07_plane", "09_store"][_order.step])
		elif _order.cargo == "log" and p.z < -4.3:
			_record("04_log")
		elif _order.cargo == "timber" and p.x > SHOP - 0.09:
			_record("06_timber")
		elif _order.cargo == "plank" and p.z > -5.2:
			_record("08_plank")
		if _order.delivered == 1 and _order.step == Order.Step.LEAVE:
			_record("10_rack")
		if _shift == Shift.RETURN and p.y > 1.1:
			_record("11_return")
	var shifts := Order.CAPACITY + 1 if _checking else 1
	if _days == shifts and _shift == Shift.REST and _elapsed > 0.4:
		var expected := []
		for i in shifts:
			expected.append_array(["取料", "锯解", "刨光", "入架"])
		var ok := _events == expected and _seen.size() == 11 and _order.delivered == shifts
		ok = ok and _order.stock.log == Order.CAPACITY - 1 and _order.stock.plank == 1
		ok = ok and p.distance_to(BED) < 0.14 and (not _checking or (_waited >= 0.8 and _recovered))
		print("[mill] %s stock=%s home=%s days=%d ok=%s" % [_events, _order.stock, p, _days, ok])
		get_tree().quit(0 if ok else 1)
