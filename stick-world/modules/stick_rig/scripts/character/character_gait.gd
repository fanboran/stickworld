class_name CharacterGait
extends RefCounted
## 下肢运动学：足底状态机的宿主——持状态与参数，编排三个子域。
##
## 步态相位只由位移积分；步幅 = 平滑速度 × 步态周期，钳在 [最小, 最大]。
## 行走占空比 > 0.5 有双支撑，跑步 < 0.5 有腾空相。支撑末段绕脚尖蹬离：
## 接触点（脚掌球）仍世界锁定。所有段长恒定——屈膝程度只由「髋到踝有多远」决定
## （CharacterTwoBoneIK.solve_position）。
##
## 子域助手（持本宿主回引）：
##   · CharacterStepPlanner  何时抬脚、落在哪、何时收步
##   · CharacterGround       地面采样与落点扫描
##   · CharacterPelvis       骨盆、可达域钳制与垂直状态

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")
const IK := preload("res://modules/stick_rig/scripts/character/character_two_bone_ik.gd")
const Ground := preload("res://modules/stick_rig/scripts/character/character_ground.gd")
const Pelvis := preload("res://modules/stick_rig/scripts/character/character_pelvis.gd")
const Planner := preload("res://modules/stick_rig/scripts/character/character_step_planner.gd")

## 垂直状态（与 CharacterPoseBuffer 同值）
const GROUNDED := 0
const AIRBORNE := 1
const OUTER := 0
const INNER := 1


class Foot:
	extends RefCounted
	## home：站立时相对身体的偏移（面朝系，外脚在前）
	## swing_kind：gait 步态摆动 / close 收步 / land 落地收脚 / air 腾空
	var home: float = 14.0
	var phase_offset: float = 0.0
	## 支撑期世界锁定点 = 脚掌球；平踩时踝就在这点上
	var contact := Vector2.ZERO
	var surface_y: float = 0.0
	var surface_pitch: float = 0.0
	var ankle := Vector2.ZERO
	var knee := Vector2.ZERO
	var toe := Vector2.ZERO
	var planted := true
	var swing_from := Vector2.ZERO
	var swing_to := Vector2.ZERO
	var swing_s: float = 0.0
	var swing_dur: float = 0.3
	var swing_lift: float = 0.0
	## 脚掌俯仰（弧度）：0 = 平贴支撑面，正 = 脚尖朝下（跟抬起）
	var pitch: float = 0.0
	var pitch_from: float = 0.0
	var landing_pitch: float = 0.0
	var toe_off: float = 0.0
	var swing_kind := ""
	var u: float = 0.0
	## 腾空下落时脚已探到地面
	var touching := false
	## 收步的目标落点（世界 x），由步态时序子域给出
	var close_to_x: float = 0.0


# ── 步态参数（rig px、秒）──
var cycle_time_walk := 0.75
var cycle_time_run := 0.55
var duty_walk := 0.62
var duty_run := 0.40
## 平滑速度从 walk_ref_speed 到 run_speed 之间，走 / 跑参数连续过渡
var run_speed := 250.0
var walk_ref_speed := 160.0
var stride_min := 46.0
var stride_max := 250.0
## 外推质心特征角频率 √(g/h)：前导 = v / omega，钳在 lead_max 之内
## （不限幅时跑步会跨成够不着的大步）
var omega := 5.0
var lead_max_walk := 34.0
var lead_max_run := 46.0
var lift_walk := 26.0
var lift_run := 46.0
var toe_off_span := 0.16
var toe_off_angle := 1.05
var toe_off_rate := 9.0
var vel_track_rate := 12.0

var ground = Ground.new()
var pelvis_solver = Pelvis.new()
var planner = Planner.new()

# ── 状态 ──
var phase := 0.0
var facing := 1.0
## false = 朝向由行为层给定（倒退、侧移时身体朝向与位移方向脱钩）
var auto_facing := true
## 平滑速度（带符号，世界 x）
var vel := 0.0
var moving := false
var run_blend := 0.0
var duty := 0.62
var cycle_time := 0.75
var stride := 0.0
var pelvis := Vector2.ZERO
## 骨盆跟踪的支撑面高度（世界 y，已平滑限速）
var pelvis_ground := 0.0
var pelvis_dy_vel := 0.0
var pelvis_shift := 0.0
var vertical_state := GROUNDED
var air_height := 0.0
var air_vy := 0.0
## 本拍落地冲击量（0 = 本拍没有落地）
var land_strength := 0.0
## 落地下蹲量（rig px）：落地瞬间抬到冲击量 × 增益，之后按包络恢复，
## 骨盆高度的目标里加上它——压膝走骨盆，两腿由两骨 IK 自然弯
var squash := 0.0
var _feet: Array = [Foot.new(), Foot.new()]
var _prev_x := 0.0
var _initialized := false
var _pending_land := 0.0

## 骨盆跟踪支撑面的最大速度（跨阶不瞬移）；转发骨盘子域。
var max_ground_rate: float:
	get:
		return pelvis_solver.max_ground_rate
	set(value):
		pelvis_solver.max_ground_rate = value


func _init() -> void:
	ground.host = self
	pelvis_solver.host = self
	planner.host = self
	_feet[OUTER].home = Skeleton.STANCE_OFFSET
	_feet[OUTER].phase_offset = 0.0
	_feet[INNER].home = -Skeleton.STANCE_OFFSET
	_feet[INNER].phase_offset = 0.5


func foot(which: int) -> Foot:
	return _feet[which] as Foot


func is_initialized() -> bool:
	return _initialized


## 站位点的世界坐标（面朝系偏移 × facing）。
func home_x(body_x: float, which: int) -> float:
	return body_x + (_feet[which] as Foot).home * facing


## 地面采样器：输入世界 x，输出脚底世界 y 或 {height, normal}。未注入按平地。
func set_ground_sampler(fn: Callable) -> void:
	ground.set_sampler(fn)


func reset(world_x: float, ground_y: float) -> void:
	_prev_x = world_x
	pelvis_ground = ground_y
	pelvis = Vector2(world_x, ground_y - Skeleton.STAND_HIP_HEIGHT)
	pelvis_dy_vel = 0.0
	pelvis_shift = 0.0
	squash = 0.0
	phase = 0.0
	vel = 0.0
	moving = false
	vertical_state = GROUNDED
	air_height = 0.0
	air_vy = 0.0
	_initialized = true
	_pending_land = 0.0
	land_strength = 0.0
	_feet[OUTER].phase_offset = 0.0
	_feet[INNER].phase_offset = 0.5
	planner.reset()
	for f in _feet:
		var spot: Dictionary = ground.landing_spot(world_x + f.home * facing)
		f.contact = Vector2(float(spot["x"]), float(spot["y"]))
		f.surface_y = f.contact.y
		f.surface_pitch = float(spot["pitch"])
		f.ankle = f.contact
		f.pitch = f.surface_pitch
		f.toe_off = 0.0
		f.planted = true
		f.swing_kind = ""
	_solve_legs()


## 腾空 / 落地由行为层告知：height = 脚底离地高度（≥0），vy = 竖直速度（y 向下为正）。
## height 归零即落地：冲击量按下落速度折算为压膝下蹲；探到地的脚原地踩实，
## 还在空中的脚用一小段落地摆动收脚。
func set_air(height: float, vy: float) -> void:
	var h := maxf(height, 0.0)
	if h > 1.0:
		vertical_state = AIRBORNE
		air_height = h
		air_vy = vy
		return
	if vertical_state == AIRBORNE:
		_pending_land = maxf(_pending_land, clampf(vy / 350.0, 0.25, 2.0))
		# 落地拍直接把髋落到「站立高度 + 压膝深度」：腾空时髋高由离地高度决定，
		# 若交给弹簧从空中高度慢慢落，压膝被阻尼吃掉、身体还会在空中飘几拍
		pelvis.y = pelvis_ground - Skeleton.STAND_HIP_HEIGHT 				+ _pending_land * pelvis_solver.squash_gain
		pelvis_dy_vel = 0.0
		squash = 0.0
		for f in _feet:
			if f.touching:
				var spot: Dictionary = ground.landing_spot(f.ankle.x)
				f.contact = Vector2(float(spot["x"]), float(spot["y"]))
				f.surface_y = f.contact.y
				f.surface_pitch = float(spot["pitch"])
				f.ankle = f.contact
				f.pitch = f.surface_pitch
				f.toe_off = 0.0
				f.planted = true
				f.swing_kind = ""
			else:
				f.swing_from = f.ankle
				f.pitch_from = f.pitch
				var spot: Dictionary = ground.landing_spot(pelvis.x + f.home * facing)
				f.swing_to = Vector2(float(spot["x"]), float(spot["y"]))
				f.landing_pitch = float(spot["pitch"])
				f.swing_s = 0.0
				f.swing_dur = 0.08
				f.swing_lift = 0.0
				f.swing_kind = "land"
				f.planted = false
	vertical_state = GROUNDED
	air_height = 0.0
	air_vy = 0.0


## 主入口：每固定步一次。返回本拍事件（落地足音）。
## locomotion=false 时收步站立；travel 非空 = 跑步机模式（角色世界 x 不变，地面后退）。
func step(dt: float, body_x: float, ground_y: float, locomotion: bool,
		travel: float = NAN) -> Array:
	if not _initialized:
		reset(body_x, ground_y)
	var events: Array = []
	land_strength = _pending_land
	_pending_land = 0.0
	var dx := body_x - _prev_x
	if not is_nan(travel):
		dx = travel
		if absf(dx) > 0.000001:
			for f in _feet:
				for field in ["contact", "swing_from", "swing_to", "ankle"]:
					f.set(field, (f.get(field) as Vector2) - Vector2(dx, 0.0))
	_prev_x = body_x
	vel += (dx / maxf(dt, 0.00001) - vel) * (1.0 - exp(-vel_track_rate * dt))
	if absf(dx) > 0.00001 and auto_facing:
		facing = signf(dx)
	var displaced := absf(dx) > 0.00001
	moving = locomotion and displaced
	_update_gait_params()
	if moving:
		phase = fposmod(phase + absf(dx) / stride, 1.0)

	if vertical_state == AIRBORNE:
		pelvis_solver.air_pose(body_x)
		_solve_legs()
		return events
	planner.advance(dt, body_x, displaced, events)
	_pose_feet(dt, body_x, displaced)
	pelvis_solver.solve(dt, body_x, ground_y)
	_solve_legs()
	return events


## 步态参数随平滑速度在走 / 跑之间连续过渡；步幅 = 速度 × 周期，钳在 [最小, 最大]。
func _update_gait_params() -> void:
	var t := clampf((absf(vel) - walk_ref_speed) / maxf(run_speed - walk_ref_speed, 1.0),
			0.0, 1.0)
	run_blend = t * t * (3.0 - 2.0 * t)
	duty = lerpf(duty_walk, duty_run, run_blend)
	cycle_time = lerpf(cycle_time_walk, cycle_time_run, run_blend)
	stride = clampf(absf(vel) * cycle_time, stride_min, stride_max)


## 把一个踝目标钳进当前髋位的腿可达域：抬脚瞬间已经够不着的脚，
## 摆动起点取钳制后的位置（画面上脚本来就画在这里），不从够不着的地方起摆。
func clamp_reach(p: Vector2) -> Vector2:
	return (IK.solve_position(pelvis, p, Skeleton.THIGH_LEN, Skeleton.SHIN_LEN,
			Vector2(facing, 0.0)) as Dictionary)["end"]


## 行进方向：有速度看速度符号，静止时看朝向。
func travel_dir() -> float:
	return signf(vel) if absf(vel) > 1.0 else facing


## 落地回调（步态时序子域调用）：记冲击量、压膝下蹲、发足音。
func on_land(f: Foot, events: Array) -> void:
	var strength := 0.25 + 0.75 * run_blend
	land_strength = maxf(land_strength, strength)
	squash = maxf(squash, strength * pelvis_solver.squash_gain)
	var side := "outer" if f == _feet[OUTER] else "inner"
	events.append({"kind": "event", "name": "Footstep", "string": side})


# ─────────────────────── 摆动轨迹与蹬离 ───────────────────────

## 支撑脚：支撑末段绕脚掌球转，踝前移上抬、脚尖仍踩地；角度按速率渐变，
## 重新起步时不会从半个蹬离角突然冒出来。
## 摆动脚：水平 / 竖直缓入缓出，叠加抬脚弧线；步态摆动每拍重预测落点并临界跟随
## （身体变速 / 急停时落点跟着走）；脚不插地。
func _pose_feet(dt: float, body_x: float, displaced: bool) -> void:
	var l := Skeleton.FOOT_LEN
	for f in _feet:
		if f.planted:
			var target := 0.0
			if displaced:
				var start_u := duty - toe_off_span
				if f.u >= start_u:
					target = clampf((f.u - start_u) / toe_off_span, 0.0, 1.0) * toe_off_angle
			f.toe_off = move_toward(f.toe_off, target, toe_off_rate * dt)
			var theta: float = f.toe_off
			f.ankle = f.contact + Vector2(l * facing * (1.0 - cos(theta)), -l * sin(theta))
			f.pitch = f.surface_pitch + theta
		else:
			var s := clampf(f.swing_s, 0.0, 1.0)
			if f.swing_kind == "gait" and s < 0.85:
				var pred := planner.predict_landing(f, body_x)
				var k := 1.0 - exp(-dt * 10.0)
				f.swing_to.x = lerpf(f.swing_to.x, float(pred["x"]), k)
				f.swing_to.y = float(pred["y"])
				f.landing_pitch = float(pred["pitch"])
			var e := s * s * (3.0 - 2.0 * s)
			var x := lerpf(f.swing_from.x, f.swing_to.x, e)
			var y: float = lerpf(f.swing_from.y, f.swing_to.y, e) \
					- f.swing_lift * sin(PI * s)
			f.ankle = Vector2(x, minf(y, ground.height(x)))   # 脚不插地
			f.pitch = lerpf(f.pitch_from, f.landing_pitch, e)


func _solve_legs() -> void:
	var l := Skeleton.FOOT_LEN
	for f in _feet:
		var sol: Dictionary = IK.solve_position(pelvis, f.ankle, Skeleton.THIGH_LEN,
				Skeleton.SHIN_LEN, Vector2(facing, 0.0))
		f.knee = sol["joint"] as Vector2
		# 够不着的踝目标钳回可达域并写回：画出来的脚就是钳制后的位置，
		# 「髋到踝的距离」这项度量跟着绘制走，不会出现腿看着没断、数值超长
		f.ankle = sol["end"] as Vector2
		f.toe = f.ankle + Vector2(l * facing, 0.0).rotated(f.pitch * facing)
