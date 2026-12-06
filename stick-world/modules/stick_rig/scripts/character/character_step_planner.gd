class_name CharacterStepPlanner
extends RefCounted
## 步态时序子域（CharacterGait 的子域助手，持宿主回引）：决定何时抬脚、落在哪、何时收步。
##
## 抬脚 = 相位到**或**腿顶到骨盆可达域的钳制线；落地时把该脚的相位重新锚定，
## 所以不管哪一步因何而起，步态出错后都能自愈。
## 落足 = Raibert 落足启发式 + Hof (2005) 外推质心：摆动脚的落点取
## 「摆动剩余时间内身体的匀速外推位置 + v/ω 前导」（前导随速度增大、钳在 lead_max 之内）。
## 收步是纯几何规则，不看速度。

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")

const OUTER := 0
const INNER := 1

var host = null   # CharacterGait 回引

## 收步容差（rig px）：后脚落后前脚超过「一个站距 + 容差」、或前脚偏离站位超过容差才收
var close_threshold := 20.0
var close_speed := 30.0
var close_duration := 0.2
var close_cooldown := 0.25

var _close_timer := 0.0


func reset() -> void:
	_close_timer = 0.0


## 每拍的状态迁移。displaced = 身体这一拍有位移。
func advance(dt: float, body_x: float, displaced: bool, events: Array) -> void:
	# 先推进摆动与落地：支撑脚的抬脚判定要看对方「这一拍」是否已经落地，
	# 否则每个周期都会晚一拍抬脚，双支撑被吃掉、落地相位偏晚。
	for f in host._feet:
		if not f.planted:
			f.swing_s += dt / f.swing_dur
			if f.swing_s >= 1.0:
				land(f, events)
	_close_timer = maxf(_close_timer - dt, 0.0)
	for i in _close_order(body_x):
		var f = host._feet[i]
		var other = host._feet[1 - i]
		if not f.planted:
			continue
		var u: float = fposmod(host.phase + f.phase_offset, 1.0)
		f.u = u
		var want: bool = host.moving and u >= host.duty
		var critical := false
		# 伸直极限只管落在身后的支撑脚：身体走离它、腿顶到骨盆可达域的钳制线，就得出脚。
		# 前腿在落地瞬间本来就接近伸展极限（前导落点 + 站立髋高 ≈ 腿长），
		# 身体会追上去，不算。只看「髋到踝的真实距离」——不按水平间距算：
		# 站立髋高下横向可达只有 30 多像素，支撑脚本来就要退到 40 开外，靠蹬离抬踝才够得着。
		var behind: bool = (body_x + host.pelvis_shift - f.contact.x) * host.travel_dir() > 0.0
		if not want and displaced and behind:
			var dist: float = host.pelvis.distance_to(f.ankle)
			var limit: float = Skeleton.LEG_REACH - host.pelvis_solver.reach_margin
			critical = dist > limit + 0.5          # 钳制都兜不住：必须抬，不计支撑
			want = critical or dist > limit - 0.5  # 到钳制线：抬，但行走须等对方落地
		if not want and not displaced and absf(host.vel) < close_speed \
				and _close_timer <= 0.0 and other.planted:
			want = _want_close(f, other, body_x)
		if want and not critical and host.duty >= 0.5:
			# 双支撑对称：行走时抬脚还须等对方落地满「半个双支撑相」，
			# 否则两只脚的交替间隔一旦偏到一边就再也回不来（一侧双支撑长、一侧短）
			var other_u: float = fposmod(host.phase + other.phase_offset, 1.0)
			want = other.planted and other_u >= host.duty - 0.5
		if want:
			var needs_support: bool = host.duty >= 0.5 and not critical
			if not needs_support or other.planted:
				begin_swing(f, body_x)
				if not displaced:
					# 收步落点取几何规则给的位置，不带速度前导
					var spot: Dictionary = host.ground.landing_spot(f.close_to_x)
					f.swing_to = Vector2(float(spot["x"]), float(spot["y"]))
					f.landing_pitch = float(spot["pitch"])
					f.swing_kind = "close"
					f.swing_dur = close_duration
					f.swing_lift = 8.0
					_close_timer = close_cooldown


## 收步判定：站稳后两脚应成「一前一后一个站距、前脚在站位」。
##   a 后脚落后前脚超过一个站距 + 容差 → 后脚收到前脚后方一个站距（人停下时后脚跟上）；
##   b 否则前脚偏离站位超过容差 → 前脚挪回站位（转身后归位）。
## 两条最多各触发一次就收敛；每次只动一只脚，且另一只脚必须踩实。
func _want_close(f, other, body_x: float) -> bool:
	var outer = host._feet[OUTER]
	var inner = host._feet[INNER]
	var front = outer if (outer.contact.x - inner.contact.x) * host.facing >= 0.0 else inner
	var back = inner if front == outer else outer
	var width: float = Skeleton.STANCE_OFFSET * 2.0
	if (front.contact.x - back.contact.x) * host.facing > width + close_threshold:
		if f != back:
			return false
		f.close_to_x = front.contact.x - width * host.facing
		return true
	var home_front: float = body_x + Skeleton.STANCE_OFFSET * host.facing
	if absf(front.contact.x - home_front) > close_threshold:
		if f != front:
			return false
		f.close_to_x = home_front
		return true
	return false


## 抬脚判定的先后：行走中保持外脚→内脚；站立收步时离站位远的先判。
func _close_order(body_x: float) -> Array:
	if host.moving:
		return [OUTER, INNER]
	var gap_outer: float = absf(host._feet[OUTER].contact.x - body_x)
	var gap_inner: float = absf(host._feet[INNER].contact.x - body_x)
	if gap_outer >= gap_inner:
		return [OUTER, INNER]
	return [INNER, OUTER]


## 落足预测：摆动剩余时间内身体的匀速外推位置 + v/ω 前导 + 站位偏移（随速度淡出）。
func predict_landing(f, body_x: float) -> Dictionary:
	var remain: float = (1.0 - f.swing_s) * f.swing_dur
	var home_weight: float = 1.0 - clampf(absf(host.vel) / host.walk_ref_speed, 0.0, 1.0)
	var lead_max: float = lerpf(host.lead_max_walk, host.lead_max_run, host.run_blend)
	var lead: float = signf(host.vel) * minf(absf(host.vel) / host.omega, lead_max)
	return host.ground.landing_spot(body_x + host.vel * remain + lead
			+ f.home * host.facing * home_weight)


func begin_swing(f, body_x: float) -> void:
	f.swing_from = host.clamp_reach(f.ankle)
	f.pitch_from = f.pitch
	var cycle_eff: float = host.stride / maxf(absf(host.vel), 1.0)
	f.swing_dur = clampf((1.0 - host.duty) * cycle_eff, 0.14, 0.45)
	f.swing_s = 0.0
	f.swing_kind = "gait"
	var pred := predict_landing(f, body_x)
	f.swing_to = Vector2(float(pred["x"]), float(pred["y"]))
	f.landing_pitch = float(pred["pitch"])
	f.swing_lift = lerpf(host.lift_walk, host.lift_run, host.run_blend) \
			+ maxf(0.0, f.swing_from.y - f.swing_to.y) * 0.7
	f.planted = false


func land(f, events: Array) -> void:
	var spot: Dictionary = host.ground.landing_spot(f.swing_to.x)
	f.contact = Vector2(float(spot["x"]), float(spot["y"]))
	f.surface_y = f.contact.y
	f.surface_pitch = float(spot["pitch"])
	f.ankle = f.contact
	f.pitch = f.surface_pitch
	f.toe_off = 0.0
	f.planted = true
	f.swing_kind = ""
	# 相位以本次落地重新锚定：这只脚从落地起算满一个支撑期
	f.phase_offset = fposmod(-host.phase, 1.0)
	host.on_land(f, events)
