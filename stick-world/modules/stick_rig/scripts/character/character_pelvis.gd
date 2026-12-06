class_name CharacterPelvis
extends RefCounted
## 骨盆与垂直状态子域（CharacterGait 的子域助手，持宿主回引）。
##
## 支撑面跟踪（平滑限速，跨阶不瞬移）→ 期望高度 + 走跑起伏 + 腾空抛物线 →
## 垂直弹簧（落地冲击以向下速度注入，压膝后自然回弹）→ 两腿可达域钳制。
## 压膝走骨盆高度：髋降下去，两腿由两骨 IK 自然弯，脚仍在锁定点上——
## 不在 IK 之后改骨角（那会把锁定的脚拽离地面）。
## 重心向支撑脚偏移；双脚分开时髋被可达域压低，走路的双支撑下蹲是这么来的。

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")
const TAU := 6.2831853

# ── 参数（rig px、秒）──
## 骨盆跟踪支撑面的最大速度与跟踪率
var max_ground_rate := 360.0
var ground_track_rate := 11.0
## 走 / 跑的显式起伏幅度（可达域钳制已经给出自然下蹲，这里只补一点弹性）
var bob_walk := 3.0
var bob_run := 3.0
var crouch_run := 5.0
## 骨盆高度弹簧：角频率（临界阻尼）
var pelvis_omega := 16.0
## 落地下蹲：目标高度下沉 = 冲击量 × squash_gain，按 squash_recover 的指数包络恢复
## （行走单步 ≈ 2px，跑步腾空落地 ≈ 7px，深蹲受屈膝舒适线钳制）。
## 不用「注入向下速度」：从空中回来时骨盆在目标上方，速度全被阻尼吃掉，沉不下去。
var squash_gain := 7.0
## 腾空下落时脚离地在这个距离内就算「即将触地」，落地那一刻原地踩实
var landing_reach := 14.0
var squash_recover := 5.0
## 可达域留量；腿最弯也不短于腿长的这个比例（除非可达域要求）
var reach_margin := 1.5
var min_leg_ratio := 0.90
## 重心偏移：向支撑脚中点偏移的增益与限幅
var pelvis_shift_gain := 0.22
var pelvis_shift_max := 12.0

var host = null   # CharacterGait 回引


func solve(dt: float, body_x: float, ground_y: float) -> void:
	# 支撑集 = 已落地的脚 + 临近落地的摆动脚：髋在脚落地前就开始让出可达域，
	# 落地前一两拍不会差一点够不着
	var support_n := 0
	var support_sum := 0.0
	var shift_sum := 0.0
	for f in host._feet:
		if _supports(f):
			support_n += 1
			# 临近落地的摆动脚按落点计（踝还在弧线上）
			support_sum += f.surface_y if f.planted else f.swing_to.y
			shift_sum += f.contact.x if f.planted else f.swing_to.x
	# 支撑面 = 支撑脚接触面的平均高度；腾空时保持，身体下方的地面更低时才跟随
	var support_target: float = host.pelvis_ground
	if support_n > 0:
		support_target = support_sum / support_n
	elif ground_y < host.pelvis_ground:
		support_target = ground_y
	var next_ground: float = lerpf(host.pelvis_ground, support_target,
			clampf(dt * ground_track_rate, 0.0, 1.0))
	host.pelvis_ground = clampf(next_ground,
			host.pelvis_ground - max_ground_rate * dt,
			host.pelvis_ground + max_ground_rate * dt)

	host.squash *= exp(-squash_recover * dt)
	var want: float = host.pelvis_ground - Skeleton.STAND_HIP_HEIGHT 			- crouch_run * host.run_blend + host.squash
	if host.moving:
		want += lerpf(bob_walk, -bob_run, host.run_blend) * cos(TAU * 2.0 * host.phase)
		want -= flight_arc()
	host.pelvis_dy_vel += (pelvis_omega * pelvis_omega * (want - host.pelvis.y)
			- 2.0 * pelvis_omega * host.pelvis_dy_vel) * dt
	host.pelvis.y += host.pelvis_dy_vel * dt

	# 重心偏移：向支撑脚（双支撑时取两脚中点），限幅并平滑
	var shift_target := 0.0
	if support_n > 0:
		shift_target = clampf((shift_sum / support_n - body_x) * pelvis_shift_gain,
				-pelvis_shift_max, pelvis_shift_max)
	host.pelvis_shift = lerpf(host.pelvis_shift, shift_target, clampf(dt * 10.0, 0.0, 1.0))

	var reach: float = Skeleton.LEG_REACH - reach_margin
	var min_len: float = Skeleton.LEG_REACH * min_leg_ratio
	var px: float = body_x + host.pelvis_shift
	var py: float = host.pelvis.y
	var spring_y := py
	var floor_y := -INF
	var crouch_y := INF
	# 两腿约束是耦合的：先按当前水平位置定竖直可行高度，再按这个高度定水平可行区间，
	# 两轮收干净。反过来（先水平）的话，落地前一拍摆动脚并入支撑集、踝已贴近地面，
	# 髋又恰在起伏低谷，可达半宽骤减，髋会被硬钳到脚边——单拍瞬移近 10px。
	for _pass in 2:
		floor_y = -INF
		crouch_y = INF
		for f in host._feet:
			if _supports(f):
				var dx: float = px - f.ankle.x
				# 横向已经超出该腿长能覆盖的范围时，竖直方向怎么调都够不着，
				# 这只脚不参与竖直约束（否则根号退化会把髋拉到脚的高度）
				if absf(dx) < reach:
					floor_y = maxf(floor_y, f.ankle.y
							- sqrt(reach * reach - dx * dx))
				if absf(dx) < min_len:
					crouch_y = minf(crouch_y, f.ankle.y
							- sqrt(min_len * min_len - dx * dx))
		# 竖直：任一腿不得被拉过头（髋比这更高就够不着）；也不无故深蹲
		py = maxf(minf(py, crouch_y), floor_y)
		# 水平：髋到任一支撑脚的横向偏移不超过当前高度下的可达半宽。
		# 两只脚都算时取可行区间的交集；交集为空（跨步瞬间）取折中点，
		# 按脚逐只覆盖会把髋甩向最后算的那只脚。
		var lo := -INF
		var hi := INF
		for f in host._feet:
			if _supports(f):
				var dy: float = py - f.ankle.y
				var half := sqrt(maxf(reach * reach - dy * dy, 0.0))
				lo = maxf(lo, f.ankle.x - half)
				hi = minf(hi, f.ankle.x + half)
		px = clampf(px, lo, hi) if lo <= hi else (lo + hi) * 0.5
	# 被钳制托住期间弹簧不能继续累积速度，否则约束一松骨盆会弹射
	if spring_y < floor_y:
		host.pelvis_dy_vel = maxf(host.pelvis_dy_vel, 0.0)
	elif spring_y > crouch_y:
		host.pelvis_dy_vel = minf(host.pelvis_dy_vel, 0.0)
	host.pelvis = Vector2(px, py)


## 是否计入支撑集：已落地的脚，或步态摆动已走到后 20%（马上落地）的脚。
func _supports(f) -> bool:
	return f.planted or (f.swing_kind == "gait" and f.swing_s > 0.8)


func flight_arc() -> float:
	if host.duty >= 0.5:
		return 0.0
	var span: float = 0.5 - host.duty
	var f := -1.0
	if host.phase >= host.duty and host.phase < 0.5:
		f = (host.phase - host.duty) / span
	elif host.phase >= host.duty + 0.5:
		f = (host.phase - host.duty - 0.5) / span
	if f < 0.0:
		return 0.0
	return (3.0 + 4.0 * host.run_blend) * 4.0 * f * (1.0 - f)


## 腾空：上升收腿、下落伸腿探地；脚够到地面即记为触地，落地时直接接地。
## 腾空时骨盆高度由行为层决定（air_height），这里只把水平位置对到身体。
func air_pose(body_x: float) -> void:
	var w: float = clampf(host.air_vy / 260.0, -1.0, 1.0)
	for f in host._feet:
		f.planted = false
		f.swing_kind = "air"
		f.touching = false
		var tuck: Vector2 = host.pelvis + Vector2(
				f.home * host.facing * 0.4 + 6.0 * host.facing, Skeleton.LEG_REACH * 0.62)
		var reach_down: Vector2 = host.pelvis + Vector2(
				f.home * host.facing * 0.8, Skeleton.LEG_REACH * 0.96)
		f.ankle = tuck.lerp(reach_down, (w + 1.0) * 0.5)
		f.pitch = 0.35
		if w > 0.2:
			var g: float = host.ground.height(f.ankle.x)
			f.ankle.y = minf(f.ankle.y, g)
			if f.ankle.y >= g - landing_reach:
				f.touching = true
				f.pitch = 0.0
	host.pelvis.x = body_x
	host.pelvis.y = host.pelvis_ground - host.air_height - Skeleton.STAND_HIP_HEIGHT
	host.pelvis_dy_vel = 0.0
