extends RefCounted
## 只移动测试玩家，木匠与锯木班组均须自行走完两轮配送。
const East := preload("res://tests/dev/m0_cart_view.gd")
const Mill := preload("res://tests/dev/m0_mill_view.gd")
var _collected := false
var _restocked := false


func _press(stage: Node3D, point: Vector3) -> void:
	var old: Vector3 = stage._player.position
	stage._player.position = point
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	# 连按不能重复领取或叠加库存。
	stage._unhandled_input(key)
	stage._unhandled_input(key)
	stage._player.position = old


func observe(stage: Node3D) -> void:
	var job: East.Job = stage._job_cart
	if job.trips == 1 and not _collected and job.timer > 7.5:
		_press(stage, stage.START)
		if job.blocked() != "待提车" or job.carts != 1 or job.iron != 0:
			stage._failed = true
		_press(stage, East.STAND)
		if job.blocked() != "缺铁" or job.picked_up != 1:
			stage._failed = true
		_collected = true
	if _collected and not _restocked and job.timer > 9:
		if job.blocked() != "缺铁" or job.carts != 0:
			stage._failed = true
		_press(stage, East.TABLE)
		_press(stage, Mill.STOPS[0])
		_restocked = job.iron_in == 2 and job.blocked().is_empty()
		if not _restocked:
			stage._failed = true
	if job.trips == 2 and job.timer > 0.4:
		var ok := _restocked and job.balanced(stage._order) and job.picked_up == 1 and job.carts == 1
		ok = ok and job.iron == 0 and stage._order.shipped == 4 and stage._maker.position.distance_to(East.BED) < 0.13
		print("[delivery] trips=", job.trips, " picked=", job.picked_up, " stored=", job.carts, " ok=", ok)
		stage.get_tree().quit(0 if ok and not stage._failed else 1)
