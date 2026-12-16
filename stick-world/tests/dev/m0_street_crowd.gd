extends RefCounted
## 灰盒行人沿街边四个区域循环，每段独立挑落脚点。固定种子便于对照试走。

const TOTAL_SLOTS := 30
const CORNER_MARGIN := 0.38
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
	var goal: Vector2
	var pace: float
	var velocity := Vector2.ZERO
	var pause := 0.0
	var arrivals := 0
	var since_turn := 0.0
	var longest := 0.0

	func at_corner(pos: Vector2, setback: float) -> bool:
		if setback == 0:
			return pos.distance_squared_to(goal) <= CORNER_MARGIN * CORNER_MARGIN
		# 双向人流经过同一个路口时，越过转弯线即可换向，避免回头抢同一点。
		match target:
			0: return pos.y <= goal.y + 0.2
			1: return pos.x >= goal.x - 0.2
			2: return pos.y >= goal.y - 0.2
			_: return pos.x <= goal.x + 0.2

	func choose_goal(rng: RandomNumberGenerator, setback: float) -> void:
		var depth := rng.randf_range(0.78, 1.85) + setback if target < 2 else rng.randf_range(3.6, 5.5)
		if setback > 0:
			depth = minf(depth, 2.87) if target < 2 else maxf(depth, 4.36)
		goal = Vector2(signf(ROUTE[target].x) * rng.randf_range(4.3, 6.9), depth)
		# 避开左下角的前景障碍物。
		if goal.x < -6.0 and goal.y > 4.2:
			goal.x = -6.0


var _rng := RandomNumberGenerator.new()
var _walkers: Array[Walker] = []
var commuters: Array[CharacterBody3D] = []
var slots := TOTAL_SLOTS
var lane_setback := 0.0


func spawn(stage: Node3D) -> void:
	_rng.seed = 317
	var perimeter := 2.0 * (ROUTE[0].distance_to(ROUTE[1]) + ROUTE[1].distance_to(ROUTE[2]))
	for index in slots:
		var along := perimeter * (float(index) + _rng.randf_range(0.35, 0.65)) / slots
		var walker := Walker.new()
		for corner in ROUTE.size():
			var next := (corner + 1) % ROUTE.size()
			var length: float = ROUTE[corner].distance_to(ROUTE[next])
			if along >= length:
				along -= length
				continue
			var pos: Vector2 = ROUTE[corner].lerp(ROUTE[next], along / length)
			if next % 2 == 1:
				pos.y += _rng.randf_range(-0.42, 0.42)
			pos.y = remap(pos.y, ROUTE[0].y, ROUTE[2].y, ROUTE[0].y + lane_setback, ROUTE[2].y)
			walker.target = next
			walker.choose_goal(_rng, lane_setback)
			walker.pace = _rng.randf_range(1.31, 1.98)
			walker.body = stage._spawn_body("StreetWalker%02d" % index, Vector3(pos.x, 0.0, pos.y))
			if stage._buckets != null:
				walker.visual = stage._spawn_visual()
				walker.left = walker.goal.x < pos.x
				walker.left = stage._feed_visual(walker.body, walker.visual, walker.left)
			_walkers.append(walker)
			break


func tick(stage: Node3D) -> void:
	var dt := stage.get_physics_process_delta_time()
	for walker in _walkers:
		var pos := Vector2(walker.body.position.x, walker.body.position.z)
		var offset := walker.goal - pos
		if walker.at_corner(pos, lane_setback):
			walker.arrivals += 1
			walker.since_turn = 0.0
			walker.target = (walker.target + 1) % ROUTE.size()
			if _rng.randf() < 0.48:
				walker.pause = _rng.randf_range(0.38, 0.86)
			walker.choose_goal(_rng, lane_setback)
			offset = walker.goal - pos
		walker.since_turn += dt
		walker.longest = maxf(walker.longest, walker.since_turn)
		var desired := Vector2.ZERO
		if walker.pause > 0.0:
			walker.pause -= dt
		else:
			var direction := _steer(walker, pos, offset.normalized())
			# 玩家走动时只让尚未并肩的行人改道，避免贴身横切。
			var approaching: bool = pos.x < stage._player.position.x - 0.3
			if walker.target == 1 and (stage._player.velocity.is_zero_approx() or approaching):
				# 多户街面的玩家可以停在任一扇门外，整条横街都要主动让行。
				direction = _door_lane_direction(pos, stage._player.position, direction,
						stage.BODY_RADIUS, 7.0 if lane_setback > 0 else 2.0)
			# 靠墙逆行的住户需要走到另一扇门，横穿整条街时预留错身空间。
			if walker.target == 1:
				for commuter in commuters:
					if commuter.position.z > 0:
						direction = _door_lane_direction(pos, commuter.position, direction, stage.BODY_RADIUS, 7.0)
			desired = direction * walker.pace
		walker.velocity = walker.velocity.move_toward(desired, 6.0 * dt)
		stage._walk(walker.body, walker.velocity, 1.0)
		walker.distance += walker.body.get_position_delta().length()
		walker.left = stage._feed_visual(walker.body, walker.visual, walker.left)


func _steer(walker: Walker, pos: Vector2, forward: Vector2) -> Vector2:
	# 只对身前的慢行者预留侧向空间，实际碰撞仍交给胶囊体。
	var side := Vector2(-forward.y, forward.x)
	var drift := 0.0
	for other in _walkers:
		if other == walker:
			continue
		var diff := Vector2(other.body.position.x, other.body.position.z) - pos
		var ahead := forward.dot(diff)
		if ahead <= 0.0 or ahead > 1.25:
			continue
		var lateral := side.dot(diff)
		if absf(lateral) < 0.76 and other.velocity.dot(forward) < walker.pace:
			var strength := (1.25 - ahead) * (0.76 - absf(lateral))
			drift += strength * (-2.0 if lateral > 0.0 else 2.0)
	return (forward + side * clampf(drift, -0.9, 0.9)).normalized()


func _door_lane_direction(pos: Vector2, player: Vector3, forward: Vector2, radius: float,
		extent := 2.0) -> Vector2:
	# 靠门一排向街心绕，留出住户进出的通道。越过玩家后平滑回线。
	var lane: float = ROUTE[0].y + lane_setback
	var ahead := player.x - pos.x
	var gap := 2.0 * radius + 0.32
	if absf(player.x) > extent or absf(player.z - lane) >= gap or ahead > 1.8 or ahead < -1.5:
		return forward
	var weight := 1.0 - smoothstep(gap, 1.5, absf(ahead))
	var shift := maxf(0.0, player.z + gap - pos.y)
	return forward.lerp(Vector2(1.0, shift * 4.0).normalized(), weight).normalized()


func reset_distances() -> void:
	for walker in _walkers:
		walker.distance = 0.0


func check_flow() -> bool:
	var longest := 0.0
	var turns := 10000
	for walker in _walkers:
		if walker.longest > 18:
			print("[jam] ", walker.body.position, " next=", walker.target, " goal=", walker.goal)
		longest = maxf(longest, walker.longest)
		turns = mini(turns, walker.arrivals)
	print("[flow] walkers=", _walkers.size(), " min_turns=", turns, " max_segment=", longest)
	return _walkers.size() == slots and turns >= 8 and longest < 18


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
			var separation := walker.body.position.distance_to(stage._player.position)
			clearance = minf(clearance, separation)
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
	if passed < 3 or clearance < 2.0 * stage.BODY_RADIUS - 0.005 or not entered or not exited or moving != TOTAL_SLOTS:
		return 1
	return await _check_flow(stage)


func _check_flow(stage: Node3D) -> int:
	# 距离会把原地抖动算作进展。长测要求每人实际到达新的目的地。
	var before: Array[int] = []
	var paces := {}
	var destinations := {}
	for walker in _walkers:
		before.append(walker.arrivals)
		paces[snappedf(walker.pace, 0.1)] = true
		destinations[walker.goal] = true
	if paces.size() < 3 or destinations.size() < TOTAL_SLOTS / 2:
		push_error("[m0-flow] 步速或目的地缺少差异")
		return 1
	var rested := {}
	var resumed := {}
	for frame in 24 * Engine.physics_ticks_per_second:
		await stage.get_tree().physics_frame
		for walker in _walkers:
			if walker.pause > 0.0 and walker.velocity.is_zero_approx():
				rested[walker] = true
			elif rested.has(walker) and walker.body.get_real_velocity().length() > 1.0:
				resumed[walker] = true
	var progressed := 0
	for i in _walkers.size():
		var walker := _walkers[i]
		if walker.arrivals - before[i] >= 2:
			progressed += 1
		else:
			print("[m0-flow] 未通过 ", i, " ", walker.body.position, " -> ", walker.goal)
	print("[m0-flow] progressed=%d rested_and_resumed=%d" % [progressed, resumed.size()])
	return 0 if progressed == TOTAL_SLOTS and resumed.size() >= 2 else 1
