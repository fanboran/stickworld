extends RefCounted
## M0 灰盒中的实体行人试块。闭环是工装，不是导航、行为或道路系统。

const TOTAL_SLOTS := 30
const SPEED := 1.55
const CORNER_MARGIN := 0.11
const ROUTE := [
	Vector2(-6.15, 1.14), Vector2(6.15, 1.14),
	Vector2(6.15, 5.05), Vector2(-6.15, 5.05)
]
const FRAME_BUDGET_MS := 1000.0 / 60.0


class Walker:
	var body: CharacterBody3D
	var visual: Node3D
	var left := false
	var target := 0
	var distance := 0.0


var _walkers: Array[Walker] = []


func spawn(stage: Node3D) -> void:
	var perimeter := 2.0 * (ROUTE[0].distance_to(ROUTE[1]) + ROUTE[1].distance_to(ROUTE[2]))
	for index in TOTAL_SLOTS:
		var along := perimeter * (float(index) + 0.5) / TOTAL_SLOTS
		var walker := Walker.new()
		for corner in ROUTE.size():
			var next := (corner + 1) % ROUTE.size()
			var length: float = ROUTE[corner].distance_to(ROUTE[next])
			if along >= length:
				along -= length
				continue
			var pos: Vector2 = ROUTE[corner].lerp(ROUTE[next], along / length)
			walker.target = next
			walker.body = stage._spawn_body("StreetWalker%02d" % index, Vector3(pos.x, 0.0, pos.y))
			if stage._buckets != null:
				walker.visual = stage._spawn_visual()
				walker.left = ROUTE[next].x < pos.x
				walker.left = stage._feed_visual(walker.body, walker.visual, walker.left)
			_walkers.append(walker)
			break


func tick(stage: Node3D) -> void:
	for walker in _walkers:
		var pos := Vector2(walker.body.position.x, walker.body.position.z)
		var offset: Vector2 = ROUTE[walker.target] - pos
		if offset.length_squared() <= CORNER_MARGIN * CORNER_MARGIN:
			walker.target = (walker.target + 1) % ROUTE.size()
			offset = ROUTE[walker.target] - pos
		var direction := offset.normalized()
		if walker.target == 1 and stage._player.velocity.is_zero_approx():
			direction = _door_lane_direction(pos, stage._player.position, direction, stage.BODY_RADIUS)
		stage._walk(walker.body, direction, SPEED)
		walker.distance += walker.body.get_position_delta().length()
		walker.left = stage._feed_visual(walker.body, walker.visual, walker.left)


func _door_lane_direction(pos: Vector2, player: Vector3, forward: Vector2, radius: float) -> Vector2:
	# 靠门一排向街心绕，留出住户进出的通道。越过玩家后平滑回线。
	var lane: float = ROUTE[0].y
	var ahead := player.x - pos.x
	var gap := 2.0 * radius + 0.16
	if absf(player.x) > 2.0 or absf(player.z - lane) >= gap or ahead > 1.8 or ahead < -1.5:
		return forward
	var weight := 1.0 - smoothstep(gap, 1.5, absf(ahead))
	var target_z := lerpf(lane, player.z + gap, weight)
	return Vector2(1.0, (target_z - pos.y) * 4.0).normalized()


func reset_distances() -> void:
	for walker in _walkers:
		walker.distance = 0.0


func moving_count() -> int:
	var count := 0
	for walker in _walkers:
		count += int(walker.distance > 2.0)
	return count


func _percentile(sorted: Array[float], quantile: float) -> float:
	return sorted[clampi(ceili(quantile * sorted.size()) - 1, 0, sorted.size() - 1)]


class Trial:
	var frames: Array[float] = []
	var contact_ticks := 0
	var stamp := 0

	func record() -> void:
		var now := Time.get_ticks_usec()
		frames.append(float(now - stamp) / 1000.0)
		stamp = now


func _walk_to(stage: Node3D, point: Vector2, deadline: float, trial: Trial) -> bool:
	for step in ceili(deadline * Engine.physics_ticks_per_second):
		var pos: Vector3 = stage._player.position
		var diff := point - Vector2(pos.x, pos.z)
		# 与方向键一样只发八向移动。被碰偏则纠正方向，不改物理位置。
		var dir := Vector2(signf(diff.x) if absf(diff.x) > 0.12 else 0.0,
				signf(diff.y) if absf(diff.y) > 0.12 else 0.0)
		stage._drive_dir = dir.limit_length()
		if dir == Vector2.ZERO:
			return true
		await stage.get_tree().physics_frame
		for index in stage._player.get_slide_collision_count():
			if stage._player.get_slide_collision(index).get_collider() is CharacterBody3D:
				trial.contact_ticks += 1
				break
	stage._drive_dir = Vector2.ZERO
	print("[m0-crowd] 未到达 %s，停在 %s" % [point, stage._player.position])
	return false


func measure(stage: Node3D, total: int, screenshot_path := "") -> int:
	if DisplayServer.get_name() == "headless" or stage.get_viewport().get_visible_rect().size != Vector2(1920, 1080):
		push_error("[m0-crowd] 需要带渲染的 1920×1080 宿主")
		return 2
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await stage._drive(Vector2.ZERO, 2.0)
	reset_distances()
	var trial := Trial.new()
	var tree := stage.get_tree()
	var start := Time.get_ticks_usec()
	trial.stamp = start
	tree.process_frame.connect(trial.record)
	var crossed := await _walk_to(stage, Vector2(2.0, 2.6), 1.40, trial)
	var aligned := await _walk_to(stage, Vector2(0.42, 2.6), 1.40, trial)
	var begin_entry := Time.get_ticks_usec()
	var entered := await _walk_to(stage, Vector2(0.42, -2.5), 3.3, trial)
	var entered_sec := float(Time.get_ticks_usec() - begin_entry) / 1e6 if entered else -1.0
	var exited := await _walk_to(stage, Vector2(0.42, 2.6), 3.3, trial)
	stage._drive_dir = Vector2.ZERO
	tree.process_frame.disconnect(trial.record)
	var draw_calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var late_frames := 0
	for ms in trial.frames:
		late_frames += int(ms > FRAME_BUDGET_MS)
	trial.frames.sort()
	var moving := moving_count()
	print("[m0-crowd] ", JSON.stringify({
		"people": total, "street_walkers_travelled_2m": moving,
		"seconds": snappedf(float(trial.stamp - start) / 1e6, 0.01), "frames": trial.frames.size(),
		"ms_p50": snappedf(_percentile(trial.frames, 0.50), 0.01),
		"ms_p95": snappedf(_percentile(trial.frames, 0.95), 0.01),
		"ms_p99": snappedf(_percentile(trial.frames, 0.99), 0.01),
		"pct_frames_over_16_67ms": snappedf(100.0 * late_frames / trial.frames.size(), 0.1),
		"draw_calls_last_frame": draw_calls, "physics_hz": Engine.physics_ticks_per_second,
		"crossed_street": crossed, "character_contact_ticks": trial.contact_ticks,
		"entered": entered, "time_to_room_in_entry_phase_s": snappedf(entered_sec, 0.01),
		"exited": entered and exited, "budget_frame_ms": snappedf(FRAME_BUDGET_MS, 0.01)
	}))
	var screenshot_ok := true
	if not screenshot_path.is_empty():
		screenshot_ok = await stage._shot(screenshot_path, "m0_crowd_%d.png" % total)
	return 0 if crossed and aligned and entered and exited and moving == total - 2 and screenshot_ok else 1


func check_passage(stage: Node3D) -> int:
	# 站在门前横向人流中心，统计真正从左到右越过玩家的不同路人。
	var trial := Trial.new()
	if not await _walk_to(stage, Vector2(0.42, 1.14), 2.0, trial):
		return 1
	var stop: Vector3 = stage._player.position
	var waiting: Array[Walker] = []
	for walker in _walkers:
		if walker.target == 1 and walker.body.position.x < stop.x:
			waiting.append(walker)
	var clearance := INF
	for tick_index in 5 * Engine.physics_ticks_per_second:
		await stage.get_tree().physics_frame
		for walker in _walkers:
			clearance = minf(clearance, walker.body.position.distance_to(stage._player.position))
	var passed := 0
	for walker in waiting:
		if walker.body.position.x > stop.x + 0.6:
			passed += 1
	var entered := await _walk_to(stage, Vector2(0.42, -2.5), 3.3, trial)
	var exited := await _walk_to(stage, Vector2(0.42, 2.6), 3.3, trial)
	reset_distances()
	await stage._drive(Vector2.ZERO, 3.0)
	var moving := moving_count()
	print("[m0-passage] stop=%s passed=%d clearance=%.3f entered=%s exited=%s moving=%d" %
			[stop, passed, clearance, entered, exited, moving])
	return 0 if passed >= 3 and clearance >= 2.0 * stage.BODY_RADIUS - 0.005 and entered and exited and moving == TOTAL_SLOTS else 1
