extends "res://tests/dev/m0_crew.gd"
## 两户共用主路。木匠在东侧作息，独立决定何时去西侧提板。
const Job := preload("res://tests/dev/m0_cart_job.gd")
const East := preload("res://tests/dev/m0_cart_view.gd")
const EAST := Vector3(6.64, 0, 0.57)
const DOOR := Vector3(3.98, 0, 0.57)
const WALK := [DOOR, EAST, East.TABLE]
# 贴墙一侧留给进出住宅的班组，跨街搬货在外侧错身。
const WEST_LANE := Vector3(-5.14, 0, 1.42)
const EAST_LANE := Vector3(6.64, 0, 1.42)
const PICK := [EAST_LANE, WEST_LANE, MillView.STOPS[3]]
const HAUL := [WEST_LANE, EAST_LANE, East.TABLE]
const REST := [EAST, DOOR, East.BED]
var _job_cart := Job.new()
var _east: East
var _maker: CharacterBody3D
var _maker_model: Node3D
var _looks_left := false
var _leg := 0
var _jam_time := 0.0
var _leg_time := 0.0
var _watch := true
var _wait_for_stock := 0.0
var _crossed := false
var _check_block := false
var _delivery_test: RefCounted


func _build_east() -> void:
	# 派生场景替换宿主脚本时，只有真正建房的实例创建节点。
	_east = East.new()
	add_child(_east)
	_east.furnish(self)


func _prepare_crew(group: CrowdProbe) -> void:
	super(group)
	_maker = _spawn_body("Cartwright", East.BED)
	_ground(_maker)
	group.slots -= 1
	group.lane_setback = 1.48
	group.commuters.append(_maker)
	if _buckets != null:
		_maker_model = _spawn_visual()
		_maker_model.set_light(Color(1, 0.47, 0.34), Color.BLACK)


func _ready() -> void:
	super()
	_check_block = "--check-block" in OS.get_cmdline_user_args()
	_timeout = 145
	if "--check-delivery" in OS.get_cmdline_user_args():
		_delivery_test = preload("res://tests/dev/m0_delivery_check.gd").new()
		_check_block = true
		_timeout = 245
	_scripted = _check_block or not _output.is_empty()
	if not _job_cart.configure() or (_check_block and not Job.check()):
		push_error("车料配方或提板竞争验证失败")
		set_physics_process(false)
		get_tree().quit(1)
		return
	$Overlay/Title.text = "M0  ·  Tab 切换  ·  WASD 移动"


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_focus_next"):
		if not _follow:
			_follow = true
			_watch = true
		elif _watch:
			_watch = false
		else:
			_follow = false
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_E:
		if _player.position.distance_to(East.TABLE) < 0.77:
			_job_cart.supply_iron()
		elif _player.position.distance_to(East.STAND) < 0.77:
			_job_cart.collect_cart()
	super(event)


func _focus_house(p: Vector3) -> void:
	super(p)
	if not _follow:
		if p.x > ROOM_HALF_WIDTH:
			_camera.position.x = 3.8
			_camera.size = 10
			_prompt.text = "木器坊" if p.x > 5 else "住宅"
			if p.distance_to(East.TABLE) < 0.77 and _job_cart.iron == 0:
				_prompt.text = "E  补铁"
			elif p.distance_to(East.STAND) < 0.77 and _job_cart.carts > 0:
				_prompt.text = "E  提车"
		return
	if not _watch:
		return
	var pos := _maker.position
	var interior := smoothstep(0.1, 2.3, -pos.z)
	_camera.position.x = lerpf(0, clampf(pos.x, -5.6, 5.6), interior)
	_camera.position.y = _baseline
	_camera.size = lerpf(11.4, 8.2, interior)
	var action := _job_cart.blocked()
	if action.is_empty():
		action = Job.LABEL[_job_cart.phase]
	_prompt.text = "%s    木板 %d    铁锭 %d    手推车 %d" % [
			action, _order.stock.plank, _job_cart.iron, _job_cart.carts]


func _path_for(phase: Job.Phase) -> Array:
	match phase:
		Job.Phase.HOME: return [East.BED]
		Job.Phase.START: return WALK
		Job.Phase.FETCH: return PICK
		Job.Phase.LOAD: return [MillView.STOPS[3]]
		Job.Phase.CARRY: return HAUL
		Job.Phase.MOVE, Job.Phase.BUILD: return [East.STAND]
		Job.Phase.RETURN: return REST
	return [East.TABLE]


func _advance(delta: float) -> void:
	super(delta)
	_advance_maker(delta)


func _advance_maker(delta: float) -> void:
	var phase := _job_cart.phase
	var path := _path_for(phase)
	var before := _maker.position
	var offset: Vector3 = path[_leg] - before
	var here := offset.length() < 0.13 and _maker.is_on_floor()
	var drive := Vector2.ZERO if here else Vector2(offset.x, offset.z).normalized()
	# 横穿主路时若迎面卡住，向靠墙侧错半个身位，绕开后渐回搬运线。
	var crossing := not here and _leg == 1 and phase in [Job.Phase.FETCH, Job.Phase.CARRY]
	if crossing and _jam_time >= 0.4 and before.z > 1.09:
		drive = Vector2(signf(offset.x) * 0.35, -1).normalized()
	_walk(_maker, drive, 2.28)
	if crossing and absf(_maker.position.x - before.x) < 0.9 * delta:
		_jam_time += delta
	else:
		_jam_time = 0
	if _scripted:
		_leg_time = 0.0 if here else _leg_time + delta
		if _leg_time > 9:
			push_error("木匠通行超时 %s → %s" % [before, path[_leg]])
			_failed = true
	if here and _leg < path.size() - 1:
		_leg += 1
	else:
		_job_cart.advance(delta, here, _order)
	if phase != _job_cart.phase:
		_leg = 0
		if _scripted:
			print("[block] t=%.2f %s %s" % [_time, Job.LABEL[_job_cart.phase], _maker.position])
	if _maker_model != null:
		_looks_left = _feed_visual(_maker, _maker_model, _looks_left)
		if here and phase in [Job.Phase.PREP, Job.Phase.BUILD, Job.Phase.LOAD]:
			_looks_left = phase == Job.Phase.PREP
			_maker_model.set_anim("work_shake")
			_maker_model.set_anim_speed(1)
	_east.display(_job_cart, _maker.position)
	if _scripted and before.distance_to(_maker.position) > 3.3 * delta:
		_failed = true


func _observe() -> void:
	var phase := _job_cart.phase
	var pos := _maker.position
	if not _job_cart.balanced(_order):
		_failed = true
	if _time > 0.45 and phase == Job.Phase.HOME:
		_record("01_east_home")
	if phase == Job.Phase.START and pos.z > 0.35:
		_record("02_neighbor")
	if phase == Job.Phase.WAIT and _order.stock.plank < Job.BATCH:
		_wait_for_stock += get_physics_process_delta_time()
	if phase == Job.Phase.FETCH and pos.x < 0:
		_record("03_pickup")
	if phase == Job.Phase.LOAD:
		_record("04_load")
	if phase == Job.Phase.CARRY and absf(pos.x) < 0.3 and pos.z > 0.3 and _job_cart.boards == 2:
		_crossed = true
		_record("05_haul")
	if phase == Job.Phase.PREP and _job_cart.timer > 1:
		_record("06_prep")
	if phase == Job.Phase.MOVE and pos.z < -3.2:
		_record("07_parts")
	if phase == Job.Phase.BUILD and _job_cart.timer > 1:
		_record("08_build")
	if phase == Job.Phase.RETURN:
		_record("09_cart")
	if _time > _timeout or _failed:
		print("[block] stuck ", phase, " leg=", _leg, " pos=", pos, " mate=", _mate.position)
	if _delivery_test != null:
		_delivery_test.observe(self)
		return
	if _job_cart.trips == 1 and _job_cart.timer > 0.4:
		var ok := _crowd.check_flow() and _seen.size() == 9 and _wait_for_stock > 1 and _crossed and _job_cart.carts == 1
		ok = ok and _order.shipped == 2 and _passes >= 2 and pos.distance_to(East.BED) < 0.13
		print("[block] stock=", _order.stock, " shipped=", _order.shipped, " carts=", _job_cart.carts, " ok=", ok)
		get_tree().quit(0 if ok else 1)
