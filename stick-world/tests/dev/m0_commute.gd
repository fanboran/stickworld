extends "res://tests/dev/m0_stairs.gd"
## 同一个蓝色住户实体在床边、街面与工位间往返。每段都由实际接触位置推进。

enum Shift { REST, OUTBOUND, WORK, RETURN }
const BED := Vector3(-1.26, RISE, -3.6)
const SHOP := -5.6
const ENTRY := Vector3(SHOP, 0, -1.12)
const BENCH := Vector3(-6.36, 0, -5.25)
const PATH := [
	BED, Vector3(-1.26, RISE, -6.08), Vector3(1.92, RISE, -6.08),
	Vector3(1.92, 0, -0.76), Vector3(0, 0, -0.76),
	Vector3(0, 0, 0.54), Vector3(SHOP, 0, 0.54), ENTRY
]
const PACE := 2.08
var _shift := Shift.REST
var _index := 0
var _elapsed := 0.0
var _days := 0
var _follow := true
var _working := false
var _output := ""
var _seen := {}
var _checking := false
var _time := 0.0
var _timeout := 110.0
var _failed := false
var _waited := 0.0
var _block_seconds := 0.8


func _ready() -> void:
	_setup_duplex()
	_player.position.x = 3.25
	_spawn_resident(BED)
	_ground(_resident)
	var crowd := CrowdProbe.new()
	crowd.commuters.append(_resident)
	_prepare_crew(crowd)
	_enable_crowd(crowd)
	# 床架、枕头和被褥都随二层裁切。
	_upper(Vector3(-2.14, RISE + 0.19, -3.6), Vector3(0.88, 0.38, 2.04), RAIL)
	_upper(Vector3(-2.14, RISE + 0.43, -3.38), Vector3(0.88, 0.1, 1.6), Color("668d98"))
	_upper(Vector3(-2.14, RISE + 0.49, -4.32), Vector3(0.71, 0.16, 0.38), Color("eee7d3"))
	_furnish()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_output = arg.trim_prefix("--out=")
		if arg == "--check-commute":
			_checking = true
	_scripted = _checking or not _output.is_empty()
	if _checking:
		_player.position = PATH[3]
	$Overlay/Title.text = "M0  ·  Tab 跟随住户  ·  WASD 移动"


func _prepare_crew(_group: CrowdProbe) -> void:
	pass


func _build_east() -> void:
	_barrier(Vector3(5.65, 1, 0), Vector3(5.7, 2, 0.3))


func _build_neighbors() -> void:
	_build_east()
	# 左邻为十米进深的开敞工坊，门前留出一条横向通勤带。
	_box(Vector3(SHOP, -0.09, -5), Vector3(5.6, 0.18, 10), Color("897d70"))
	_barrier(Vector3(SHOP, -0.1, -8.5), Vector3(5.6, 0.2, 3)).collision_layer = 2
	_wall(Vector3(-8.32, 0, -5), 0.24, 10, 1.8)
	_wall(Vector3(-2.8, 0, -8.5), 0.26, 3, 1.8)
	_wall(Vector3(SHOP, 0, -10), 5.6, 0.26, 1.8)
	for side: float in [-1.0, 1.0]:
		_wall(Vector3(SHOP + side * 1.9, 0, 0), 1.8, 0.22, 0.42)
	for i in range(2, 7):
		var h := 2.0 + float((i * 7) % 4) * 0.65
		_box(Vector3(float(i - 3) * 2.4, h / 2, -10.95),
				Vector3(2.1, h, 1.6), Color(0.29, 0.35, 0.38))


func _furnish() -> void:
	_wall(Vector3(-7.4, 0, BENCH.z), 1.2, 1.65, 0.8)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_focus_next"):
		_follow = not _follow


func _focus_house(p: Vector3) -> void:
	if not _scripted and not _keyboard_dir().is_zero_approx():
		_follow = false
	var focus := _resident.position if _follow else p
	# 进入隔壁工坊时，住宅保持街面外观。
	super(START if focus.x < -ROOM_HALF_WIDTH else focus)
	var reveal := smoothstep(-THRESHOLD, THRESHOLD, focus.z)
	_front.set_shader_parameter("visible_height", FRONT_HEIGHT if focus.x < -ROOM_HALF_WIDTH
			else lerpf(SILL_HEIGHT, FRONT_HEIGHT, reveal))
	_camera.position.x = -1.7
	_camera.size = 12.6
	_prompt.text = _status() if _follow else ("锯木坊" if p.x < -ROOM_HALF_WIDTH and p.z < 0 else _prompt.text)


func _status() -> String:
	return ["休息", "上工", "劳作", "归家"][_shift]


func _seek(target: Vector3) -> bool:
	var diff := target - _resident.position
	if diff.length() < 0.13 and _resident.is_on_floor():
		return true
	_resident_drive = Vector2(diff.x, diff.z).normalized() * (PACE / SPEED)
	return false


func _begin(state: Shift) -> void:
	_shift = state
	_elapsed = 0.0


func _job(delta: float) -> bool:
	if _elapsed < 2.5:
		if _seek(BENCH):
			_working = true
			_elapsed += delta
		return false
	return _seek(ENTRY)


func _advance(delta: float) -> void:
	_resident_drive = Vector2.ZERO
	_working = false
	match _shift:
		Shift.REST:
			_elapsed += delta
			if _elapsed >= 2.0:
				_index = 1
				_begin(Shift.OUTBOUND)
		Shift.OUTBOUND:
			if _seek(PATH[_index]):
				_index += 1
				if _index == PATH.size():
					_begin(Shift.WORK)
		Shift.WORK:
			if _job(delta):
				_index = PATH.size() - 2
				_begin(Shift.RETURN)
		Shift.RETURN:
			if _seek(PATH[_index]):
				if _index == 0:
					_days += 1
					_begin(Shift.REST)
				else:
					_index -= 1


func _physics_process(delta: float) -> void:
	# 用玩家堵住楼梯底部，等住户确实停下后横移让路。
	if _checking and _days == 0 and _shift == Shift.OUTBOUND:
		if _index == 3 and _resident.position.distance_to(_player.position) < 0.62:
			_waited += delta
		_drive_dir = Vector2.LEFT if _waited >= _block_seconds and _player.position.x > -1.55 else Vector2.ZERO
	_advance(delta)
	var before := _resident.position
	super(delta)
	if _resident_visual != null and _working:
		_resident_visual.set_anim("work_shake")
		_resident_visual.set_anim_speed(1)
	if _scripted:
		_time += delta
		if before.distance_to(_resident.position) > (PACE + 1) * delta:
			_failed = true
		_observe()
		if _time > _timeout or _failed:
			push_error("住户路线异常 %s %s %s t=%.2f step=%.3f" % [
					_status(), _index, _resident.position, _time, before.distance_to(_resident.position)])
			get_tree().quit(1)


func _record(label: String) -> void:
	if _seen.has(label):
		return
	_seen[label] = true
	print("[commute] %s t=%.2f pos=%s" % [label, _time, _resident.position])
	if not _output.is_empty() and not await _shot(_output, label + ".png"):
		_failed = true


func _observe() -> void:
	var p := _resident.position
	if _shift == Shift.REST and _time > 0.4:
		_record("01_home")
	if p.y > 1.15 and p.y < 1.55:
		_record("02_down" if _shift == Shift.OUTBOUND else "06_up")
	if p.z > 0.3 and absf(p.x + 3) < 0.2:
		_record("03_street" if _shift == Shift.OUTBOUND else "05_return")
	if _working and p.distance_to(BENCH) < 0.14:
		_record("04_work")
	if _days == (2 if _checking else 1) and _elapsed > 0.35 and _shift == Shift.REST:
		var ok := _seen.size() == 6 and p.distance_to(BED) < 0.14 and _resident.is_on_floor()
		ok = ok and (not _checking or _waited >= 0.8)
		print("[commute] days=%d waited=%.2f ok=%s" % [_days, _waited, ok])
		get_tree().quit(0 if ok else 1)
