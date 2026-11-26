extends Node
## 投影对账探针（headless 可跑）——把「谁在天上 / 谁在右侧」变成可机检的坐标表。
##
## 包着攻城演练场跑（siege_arena.tscn 原样实例化，布景/相机与分镜截图同源）：
## 落场后 0.3s（初始布局）与 4.2s（= 列阵分镜同刻，对应 siege_1_lineup.png）
## 各出一张对账表，随后退出。
##   godot --headless --path . res://tests/dev/probe_projection.tscn
##   godot --path . --audio-driver Dummy --position -3200,-2000 \
##       res://tests/dev/probe_projection.tscn      # 带窗：演练场照常落分镜图
##
## 三个空间（契约：docs/技术/架构/场景与战斗/HD-2D坐标与投影契约.md）：
##   画布域 G = 单位/结构的逻辑地面坐标（position，24px/格，y 大 = 近）
##   场景域 S = 3D 世界（x=G.x/24，z=(G.y−基线)/24，y=高度；角色/烘卡走这条）
##   视觉域 V = 2D 直绘件要对齐 3D 地面必须落到的画布位置（map.remap_fx_pos）
## 表中三列 = G → S → 地面投影（屏幕）；drawn = 节点实际画在哪；
## dy = drawn 相对其地面投影的屏幕差（负 = 悬空，正 = 沉地）。
##
## 判据（退出码 = A~D 的与；E 只报数）：
##   A 双相机对齐  remap_fx_pos（V）与 3D 相机 unproject（S）逐点误差 ≤ 1px
##   B 落地        2D 直绘件的绘制锚点贴其地面的 3D 投影 |dy| ≤ 4px；
##                 3D 视觉体包围盒底面贴 y=0
##   C 左攻右守    攻方单位/器械在墙线左侧；城内建筑左缘在墙线右侧；守方单位
##                 在墙线右侧。双方越线都只有落在已展开攀登通道的纵深带内才合法
##                 （攻方经通道登城、守军经通道出城；通道带口径同运动链放行）
##                 ——这部分按阵营各另计一行「经通道越线」（0 人也打），不判红；
##                 带外越线才算错侧
##   D 墙贯穿      墙段 z 并集覆盖 [地平线, 行走带前缘]，缝只允许门洞带
##   E 在画        双方单位落视口内的数量（构图裁量，不计退出码）

const ArenaScene := preload("res://tests/dev/siege_arena.tscn")

const T_INIT := 0.3
const T_LINEUP := 4.2
const ALIGN_TOL_PX := 1.0
const FLOAT_TOL_PX := 4.0
const GROUND_TOL := 0.15         # 3D 视觉体包围盒底面离 y=0 的容差（格）
const GATE_GAP_MAX := 6.0        # 门洞带宽上限（格）：墙段间不超过此宽的缝 = 门洞
const LEAN_PX := 24.0            # 贴墙余量（px）：离墙线不足此距算「贴墙」（器械靠墙身作业）
const ENGINE_KINDS: Array = ["ladder", "tower", "ram", "catapult"]
const RUN_SEED: int = 20261126   # 固定随机种子：验收需可复现——同一代码连跑判定行一致

var _arena: Node = null
var _fail: Array[String] = []


func _ready() -> void:
	# 验收需可复现：战斗 AI、器械作业节拍的 randf* 都走全局 RNG，不固定种子则
	# 每次跑的走位都不同，判据没法当验收门。本探针独占进程，改全局种子无副作用。
	# 管得到的只有走全局 RNG 的随机——战斗链里按实体实例 id 派生的每单位骰子种子、
	# 走墙钟的判定不在其内：可复现的是判定行，逐单位坐标仍会逐次微差
	seed(RUN_SEED)
	if DisplayServer.get_name() == "headless":
		OS.set_environment("STICK_SIEGE_HEADLESS", "1")   # 演练场跳过截图
	_arena = ArenaScene.instantiate()
	add_child(_arena)
	_run()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	for i in 2400:
		if _arena.get("_battle") != null:
			break
		await get_tree().process_frame
	if _arena.get("_battle") == null:
		print("[PROJ] FAIL 演练场未落场（%d ms）" % (Time.get_ticks_msec() - t0))
		get_tree().quit(1)
		return
	# 取样前让 2D→3D 相机镜像落定：演练场的分镜相机是瞬时吸附，地图把 2D 相机
	# 位镜像进 3D 要到下一帧 _process——同帧取样会读到「2D 已到位、3D 还在旧位」的假错位
	await get_tree().create_timer(T_INIT).timeout
	await _settle()
	_audit("初始布局")
	await get_tree().create_timer(T_LINEUP - T_INIT).timeout
	await _settle()
	_audit("列阵分镜")
	await _save_shot("projection_lineup.png")
	var ok := _fail.is_empty()
	print("[PROJ] %s %s" % ["PASS" if ok else "FAIL",
			"" if ok else "← " + ", ".join(_fail)])
	get_tree().quit(0 if ok else 1)


## 记一项判据失败（两次取样共用一张清单，去重）
func _flag(name: String) -> void:
	if not _fail.has(name):
		_fail.append(name)


func _settle() -> void:
	for i in 3:
		await get_tree().process_frame


## 与对账表同帧的截图（带窗跑才有；无头跳过）——读数与画面逐项对应的证据图
func _save_shot(file_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var out_dir := "res://../temp/probe"
	var path: String = ProjectSettings.globalize_path(out_dir + "/" + file_name)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT-SAVED ", path)


func _audit(tag: String) -> void:
	var gr: Node = _arena.get("_game_root")
	var map: Node2D = gr.get_current_map()
	var hd: Node3D = map.get("_hd")
	var vp: Viewport = map.get_viewport()
	var cam3: Camera3D = hd.get("_cam")
	var cam2: Camera2D = vp.get_camera_2d()
	if cam3 == null or cam2 == null:
		print("[PROJ] FAIL 相机缺失 cam3=%s cam2=%s" % [cam3, cam2])
		_flag("相机缺失")
		return
	var base: float = map.depth_y_min
	var wall_x: float = float(_arena.get("_wall_x"))
	var vps: Vector2 = vp.get_visible_rect().size
	var zc: float = float(hd.call("get_view_center_ground_z"))
	# 屏幕竖直方向每格地面的像素数（>0：z 大 = 屏幕下）→ 反解屏幕上下沿的地面 z
	var p0: Vector2 = Hd2dPlacement.to_screen(cam3, Vector3(cam3.position.x, 0.0, zc))
	var p1: Vector2 = Hd2dPlacement.to_screen(cam3, Vector3(cam3.position.x, 0.0, zc + 1.0))
	var px_per_cell: float = p1.y - p0.y
	var z_top: float = zc + (0.0 - p0.y) / px_per_cell
	var z_bottom: float = zc + (vps.y - p0.y) / px_per_cell
	var horizon: float = float(hd.get_script().get_script_constant_map().get("BF_HORIZON_Z", 0.0))
	var t: float = float(_arena.get("_battle").call("get_duration")) \
			if _arena.get("_battle").has_method("get_duration") else -1.0
	print("")
	print("[PROJ] ══ %s ══ 开战 t=%.1fs 视口 %.0fx%.0f 缩放 %.3f" % [tag, t, vps.x, vps.y, cam2.zoom.x])
	print("[PROJ] 2D相机 (%.0f, %.0f) | 3D相机 (%.1f, %.1f, %.1f) 取景中心地面 z=%.2f"
			% [cam2.global_position.x, cam2.global_position.y, cam3.position.x,
			cam3.position.y, cam3.position.z, zc])
	print("[PROJ] 屏幕可见地面 z ∈ [%.1f, %.1f] 格（地平线 %.1f，%.1f px/格）| 墙线 x=%.0f（2D 相机 %+.0f px）"
			% [z_top, z_bottom, horizon, px_per_cell, wall_x, wall_x - cam2.global_position.x])
	# 相机镜像诊断：地图 _process 把 2D 相机 x/缩放镜像进 3D（Hd2dMapBase._process）——
	# 镜像链断在这里时 3D 停在旧位，下面一行的各量一眼可辨是哪一环没跟上
	# 导演相机（siege_director_cam）没有 user_zoom 属性，get 回 null——null 进 %f 会报格式化错误，先判空
	var uz: Variant = cam2.get("user_zoom")
	var luz: Variant = hd.get("_last_user_zoom")
	var mirror_diag: String = "paused=%s map可处理=%s | 2D x/24=%.1f 格、user_zoom=%s" % [
			get_tree().paused, map.can_process(),
			cam2.global_position.x / Hd2dPlacement.CELL_PX,
			"n/a" if uz == null else "%.2f" % float(uz)]
	mirror_diag += " | 3D x=%.1f 格、size=%.1f 格、last_user_zoom=%s、current=%s" % [
			cam3.position.x, cam3.size,
			"n/a" if luz == null else "%.2f" % float(luz), cam3.is_current()]
	print("[PROJ] 镜像链: " + mirror_diag)
	_check_alignment(map, hd, cam3, cam2, base, vps, z_top, z_bottom)
	_check_structures(map, hd, cam3, base, wall_x, vps, horizon)
	_check_units(map, cam3, base, wall_x, vps)


## A：双相机对齐——同一地面点，2D 画布经 remap_fx_pos 的呈现 vs 3D 相机投影
func _check_alignment(map: Node2D, hd: Node3D, cam3: Camera3D, cam2: Camera2D,
		base: float, vps: Vector2, z_top: float, z_bottom: float) -> void:
	var xf: Transform2D = map.get_viewport().get_canvas_transform()
	var max_d := 0.0
	var n := 0
	for iz in 7:
		var z: float = lerpf(maxf(z_top, 0.0), z_bottom, float(iz) / 6.0)
		for ix in 7:
			var g := Vector2(cam2.global_position.x
					+ (float(ix) / 6.0 - 0.5) * vps.x / cam2.zoom.x * 0.96,
					base + z * Hd2dPlacement.CELL_PX)
			var lift: float = float(hd.call("get_ground_lift_world", g.x / Hd2dPlacement.CELL_PX, z))
			var s3: Vector2 = Hd2dPlacement.to_screen(cam3, Hd2dPlacement.to_3d(g, lift, base))
			var sv: Vector2 = xf * (map.remap_fx_pos(g) as Vector2)
			max_d = maxf(max_d, (s3 - sv).length())
			n += 1
	var ok := max_d <= ALIGN_TOL_PX
	if not ok:
		_flag("A 双相机对齐")
	print("[PROJ] A 双相机对齐: %s  %d 采样点 max误差 %.2f px（容差 %.0f）"
			% ["PASS" if ok else "FAIL", n, max_d, ALIGN_TOL_PX])


## B/C/D：结构逐项对账 + 墙贯穿
func _check_structures(map: Node2D, hd: Node3D, cam3: Camera3D, base: float,
		wall_x: float, vps: Vector2, horizon: float) -> void:
	var siege: RefCounted = _arena.get("_battle").call("get_siege")
	print("[PROJ] ── 结构 ── 名称 | 画布域 G (x, y) px | 场景域 S (x, z) 格 | 地面投影 屏幕 px"
			+ " | 绘制锚点 屏幕 px | dy | 侧 | 3D 底面 y | 判定")
	var walls: Array = []          # 墙段 z 区间 [z0, z1]（格）
	var n_float := 0
	var n_side := 0
	var n_ground := 0
	var n_2d := 0
	for s in siege.structures:
		if s == null or not is_instance_valid(s):
			continue
		var g: Vector2 = (s as Node2D).global_position
		var kind: String = str(s.get("kind"))
		var z: float = Hd2dPlacement.ground_z(g.y, base)
		var e: Vector2 = Hd2dPlacement.to_screen(cam3, Hd2dPlacement.to_3d(g))
		var vis3d: Node3D = s.get("_vis3d")
		var vis2d: Node2D = s.get_node_or_null("EngineVisual")
		var drawn := e
		var how := "3D"
		var dy := 0.0
		var bottom := ""
		if vis2d != null:
			how = "2D直绘"
			drawn = vis2d.get_global_transform_with_canvas().origin
			dy = drawn.y - e.y
			n_2d += 1
		elif vis3d == null:
			how = "无视觉"
		var half_card: float = 0.0
		if kind == "house" or kind == "gate":
			half_card = _card_half_px(hd, str(s.get("house_card")) if kind == "house"
					else str(s.get_script().get_script_constant_map().get("GATE_CARD", "")))
		var side := _side_of(kind, int(s.get("faction_id")), g.x - wall_x, half_card)
		var verdict := "ok"
		if how == "2D直绘" and absf(dy) > FLOAT_TOL_PX:
			verdict = "悬空" if dy < 0.0 else "沉地"
			n_float += 1
		elif how == "3D":
			var bb: AABB = _vis_bounds(vis3d)
			if bb.size != Vector3.ZERO:
				bottom = "%.2f (z %.1f~%.1f)" % [bb.position.y, bb.position.z, bb.end.z]
				if absf(bb.position.y) > GROUND_TOL:
					verdict = "悬空" if bb.position.y > 0.0 else "沉地"
					n_ground += 1
		elif how == "无视觉":
			verdict = "无视觉"
		if side.ends_with("!"):
			verdict = "错侧"
			n_side += 1
		print("[PROJ]   %-8s (%6.0f,%5.0f) (%6.1f,%5.1f) (%6.0f,%5.0f) (%6.0f,%5.0f) %+6.0f  %-4s %-5s %s %s"
				% [kind, g.x, g.y, g.x / Hd2dPlacement.CELL_PX, z, e.x, e.y,
				drawn.x, drawn.y, dy, side, how, bottom, verdict])
		if kind == "wall":
			var z0: float = Hd2dPlacement.ground_z(float(s.get("vis_z0_px")), base)
			var z1: float = Hd2dPlacement.ground_z(float(s.get("vis_z1_px")), base)
			if z0 == z1:
				z0 = z - 3.0
				z1 = z + 3.0
			walls.append([minf(z0, z1), maxf(z0, z1)])
	if n_float + n_ground > 0:
		_flag("B 落地")
	if n_side > 0:
		_flag("C 左攻右守")
	print("[PROJ] B 落地: %s  2D 直绘件 %d 个，悬空/沉地 %d；3D 体离地 %d（容差 dy %.0f px / 底面 %.2f 格）"
			% ["PASS" if n_float + n_ground == 0 else "FAIL", n_2d, n_float, n_ground,
			FLOAT_TOL_PX, GROUND_TOL])
	print("[PROJ] C 左攻右守: %s  错侧 %d" % ["PASS" if n_side == 0 else "FAIL", n_side])
	_check_wall_span(map, walls, base, horizon)


## D：墙段 z 并集 vs [地平线, 行走带前缘]——贯穿整片大地
func _check_wall_span(map: Node2D, walls: Array, base: float, horizon: float) -> void:
	if walls.is_empty():
		print("[PROJ] D 墙贯穿: 无墙段（野战/巷战战形），跳过")
		return
	walls.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var merged: Array = []
	for iv in walls:
		var last: Array = merged.back() if not merged.is_empty() else []
		if not last.is_empty() and iv[0] <= last[1] + 0.01:
			last[1] = maxf(last[1], iv[1])
		else:
			merged.append([iv[0], iv[1]])
	var lo: float = horizon
	var hi: float = Hd2dPlacement.ground_z(float(map.get("ground_bottom")), base)
	var gaps: Array = []
	var cur := lo
	for iv in merged:
		if iv[0] > cur:
			gaps.append([cur, minf(iv[0], hi)])
		cur = maxf(cur, iv[1])
	if cur < hi:
		gaps.append([cur, hi])
	var bad: Array = []
	var gates: Array = []
	for gp in gaps:
		var w: float = gp[1] - gp[0]
		# 贴目标区间两端的缝 = 墙没铺到头（地平线侧/近端）；中段窄缝 = 门洞
		if w > 0.05 and (absf(gp[0] - lo) < 0.05 or absf(gp[1] - hi) < 0.05 or w > GATE_GAP_MAX):
			bad.append(gp)
		else:
			gates.append(gp)
	if not bad.is_empty():
		_flag("D 墙贯穿")
	var parts: Array = []
	for iv in merged:
		parts.append("[%.1f~%.1f]" % [iv[0], iv[1]])
	var gap_txt: Array = []
	for gp in bad:
		gap_txt.append("[%.1f~%.1f] 宽 %.1f 格" % [gp[0], gp[1], gp[1] - gp[0]])
	print("[PROJ] D 墙贯穿: %s  墙段 %s 目标 [%.1f~%.1f] 缺口 %d 处 %s 门洞 %d 处"
			% ["PASS" if bad.is_empty() else "FAIL", "".join(parts), lo, hi,
			bad.size(), "；".join(gap_txt) if not gap_txt.is_empty() else "无", gates.size()])


## 单位：侧别 / 在画 / billboard 跟手。越线 = 攻方到了墙线右、守方到了墙线左。
## 越线且落在已展开通道纵深带内的记「经通道越线」（攻方登城、守军出城；按阵营
## 各另计一行，0 人也打），其余越线为错侧
func _check_units(map: Node2D, cam3: Camera3D, base: float, wall_x: float, vps: Vector2) -> void:
	var char_map: Dictionary = map.get("_char_map")
	var n_bad := 0
	for pair in [[1, _arena.get("_attacker"), "攻"], [2, _arena.get("_defender"), "守"]]:
		var faction: int = pair[0]
		var want_left: bool = faction == 1
		var rows: Array = []
		var alive := 0
		var onscreen := 0
		var max_lag := 0.0
		var n_via := 0            # 本方经通道越线的人数（合法，不判红）
		var via_z: Array = []     # 这些单位越线处所属通道的 z（格），去重
		for u in pair[1]:
			if u == null or not is_instance_valid(u) or u.is_dead():
				continue
			alive += 1
			var g: Vector2 = (u as Node2D).global_position
			var e: Vector2 = Hd2dPlacement.to_screen(cam3, Hd2dPlacement.to_3d(g, 0.0, base))
			var inside: bool = e.x >= 0.0 and e.x <= vps.x and e.y >= 0.0 and e.y <= vps.y
			onscreen += 1 if inside else 0
			var lag := 0.0
			var ch: Node3D = char_map.get(u.get_instance_id())
			if ch != null and is_instance_valid(ch):
				lag = (Hd2dPlacement.to_screen(cam3, ch.get("_pos")) - e).length()
				max_lag = maxf(max_lag, lag)
			# 错侧 = 越线且不在任何已展开通道的纵深带内；越线且在带内 = 经通道越线。
			# 判据是取样时刻的快照：只看单位此刻在墙线哪一侧、此刻在不在通道纵深
			# 带内——适用时刻 = 列阵分镜 4.2s（云梯已架、城门未破）。越线后走出
			# 通道纵深带的单位、破门后经门洞越线的单位都会被记成错侧，更晚取样
			# 会误报
			var left: bool = g.x < wall_x
			var bad: bool = left != want_left
			var mark: String = ""
			if bad:
				var via: Node = _passage_at_depth(g.y)
				if via != null:
					bad = false
					mark = "^"
					n_via += 1
					var z: float = Hd2dPlacement.ground_z((via as Node2D).global_position.y, base)
					if not via_z.has(z):
						via_z.append(z)
			if bad:
				mark = "!"
			n_bad += 1 if bad else 0
			rows.append("%s%s(%5.0f,%4.0f→z%4.1f)" % [mark, "" if inside else "°",
					g.x, g.y, Hd2dPlacement.ground_z(g.y, base)])
		print("[PROJ] E %s方 在画 %d/%d  距墙线 x∈[%+.0f,%+.0f]  billboard 最大滞后 %.1f px"
				% [pair[2], onscreen, alive, _min_max_x(pair[1], wall_x, true),
				_min_max_x(pair[1], wall_x, false), max_lag])
		print("[PROJ]     " + " ".join(rows))
		# 经通道越线另计一行、不判红——双方各一行，0 人也打（验收按这一行机检人数）
		var z_txt: String = ""
		if not via_z.is_empty():
			var z_parts: Array = []
			for z in via_z:
				z_parts.append("%.1f" % z)
			z_txt = "（通道 z=%s）" % "、".join(z_parts)
		print("[PROJ]     %s方经通道越线 %d 人%s" % [pair[2], n_via, z_txt])
	if n_bad > 0:
		_flag("C 左攻右守")
	print("[PROJ]   (! = 错侧，^ = 经通道越线，° = 出画；双方越线都须落在已展开通道纵深带内，带外越线为错侧)")


## 纵深 y（画布 px）上已展开的攀登通道器械（活云梯/已展开攻城塔），没有则 null。
## 直接借运动链放行口径 is_passage_at_depth（「活云梯或已展开塔 ∧ 落在其纵深带
## 内」——钳边按它找被挡障碍那一纵深上的通道器械），判据与 clamp_x 同源，不会
## 各说各话
func _passage_at_depth(y: float) -> Node:
	var battle: Node = _arena.get("_battle")
	if battle == null or not is_instance_valid(battle) or not battle.has_method("get_siege"):
		return null
	var siege: RefCounted = battle.call("get_siege")
	if siege == null:
		return null
	for s in siege.structures:
		if s == null or not is_instance_valid(s):
			continue
		if s.is_passage_at_depth(y):
			return s
	return null


func _min_max_x(units: Array, wall_x: float, want_min: bool) -> float:
	var out := INF if want_min else -INF
	for u in units:
		if u == null or not is_instance_valid(u) or u.is_dead():
			continue
		var dx: float = (u as Node2D).global_position.x - wall_x
		out = minf(out, dx) if want_min else maxf(out, dx)
	return 0.0 if is_inf(out) else out


## 侧别判定：墙=墙上；攻方一切在墙线左（器械可贴墙身，不得压过墙线）；
## 守方城门嵌墙线；城内建筑左缘须在墙线右
func _side_of(kind: String, faction: int, rel: float, half_card: float) -> String:
	if kind == "wall":
		return "墙上"
	if faction == 1:
		if rel < -LEAN_PX:
			return "左"
		return "贴墙" if rel < 0.0 else "右!"
	if kind == "gate":
		return "门"
	if rel - half_card > 0.0:
		return "右"
	return "跨墙!" if rel + half_card > 0.0 else "城外!"


## 烘卡半宽（画布 px）：cards.json units[0] = 32px 记账的卡面宽
func _card_half_px(hd: Node3D, card: String) -> float:
	var meta: Dictionary = hd.get("_cards").get(card, {})
	if meta.is_empty():
		return 0.0
	return float(meta["units"][0]) * 0.75 * 0.5


## 3D 视觉体的世界包围盒（空 = 无网格）
func _vis_bounds(vis: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in vis.find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() == null or not (mi.get_parent() is Node3D):
			continue
		var bb: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		out = bb if first else out.merge(bb)
		first = false
	return out
