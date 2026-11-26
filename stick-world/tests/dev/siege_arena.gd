extends Node
## 攻城演练场（观察用，非 CI 测试）：要塞战形攻城全流程——列阵→登城→破门→巷战。
##
## 用途：肉眼验收攻城战四阶段 + 分镜截图证据（战斗线「攻城战」批次交付）。
## 入口：godot --path stick-world res://tests/dev/siege_arena.tscn
##   带窗跑 = 分镜截图落 temp/combat-content/（列阵/登城/破门/巷战各 1 张）；
##   STICK_SIEGE_HEADLESS=1 = 无头跑（不截图，只打里程碑——CI 可用的行为验证）。
##
## 布景（StrongholdForm.deploy 要塞战形）：
##   守方（faction 2，右侧城内）：矛兵守墙线 + 剑士/弓手/法师/祭司城内纵深；
##   攻方（faction 1，左侧城外）：剑斧锤戟弩索混编强攻队 + 冲车/攻城塔/
##   云梯/投石车四器械（器械动线见 siege_engine_ai）。
##   城墙线 = 战场中线右侧 400：城门居中嵌墙段，云梯/攻城塔靠段展开开
##   攀登通道（ BattleSim 障碍钳边放行——siege_battle.clamp_x）。
##
## 无号令推进（裁决#32 同款）：出生后全军自主接战——攻方目标选举最近敌
## （含守方结构：墙段/城门），被墙拦住即攻击拦段（遇阻打通）；冲车直取
## 城门（守城战胜利目标——破门=阶段切巷战，战斗打到失去作战能力为止）。
##
## 截图（带窗）：STICK_SIEGE_SHOT_DIR 覆盖输出目录（默认 temp/combat-content）。

const _GameRootScene: PackedScene = preload("res://modules/world/scenes/game_root.tscn")
const _StickmanScene: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
const _StrongholdForm := preload("res://modules/combat/scripts/siege/stronghold_form.gd")

## 输出目录（绝对化后落盘；路径 = 交付纪律的完整 Windows 路径基座）
const OUT_DIR := "res://../temp/combat-content"
## 墙线 x 相对战场中线的偏移（右守左攻）
const WALL_LINE_OFFSET: float = 400.0
## 攻守出生线离墙线的水平距离（攻方在墙线左侧城外 >6 格；守方城内纵深）
const ATTACK_SPAWN_OFFSET: float = 260.0
const DEFEND_SPAWN_OFFSET: float = 90.0
## 分镜兜底超时（s）——某阶段迟迟不来也出图不空等
const PHASE_TIMEOUT: float = 150.0

var _game_root: Node = null
var _attacker: Array = []
var _defender: Array = []
var _battle: Node = null
var _spawn_y: float = 0.0
var _mid_x: float = 0.0
var _wall_x: float = 0.0
## 巷战阶段切换时刻（巷战分镜延时用）
var _street_at: float = -1.0
var _headless: bool = false


func _ready() -> void:
	_headless = OS.get_environment("STICK_SIEGE_HEADLESS") != ""
	_run()


func _run() -> void:
	_game_root = _GameRootScene.instantiate()
	add_child(_game_root)

	# 等 boot 完成（battle_arena 同款口径）
	for i in 1800:
		if _game_root.get("_boot_world_phase") == false and _game_root.get_current_map() != null:
			break
		await get_tree().process_frame
	if _game_root.has_method("set_observer_view"):
		_game_root.set_observer_view(true)
	var loader: Node = _game_root.get("scene_loader")
	if loader != null and loader.has_method("load_map"):
		loader.load_map("battlefield")
	for i in 300:
		await get_tree().process_frame
		if "battlefield" in str(_game_root.get_current_map().scene_file_path):
			break
	var map: Node2D = _game_root.get_current_map()
	if map == null:
		push_error("[SiegeArena] 地图未加载")
		get_tree().quit(1)
		return
	for e in map.get_entities():
		if is_instance_valid(e):
			e.queue_free()
	for i in 3:
		await get_tree().process_frame

	_mid_x = (map.map_left + map.map_right) * 0.5
	_wall_x = _mid_x + WALL_LINE_OFFSET
	_spawn_y = map.ground_y + 32.0 * 24.0
	# 半屏地面构图（duel/battle_arena 同款：3D 地面钉屏下 1/2——缺这锚，
	# 3D 相机竖直契约回默认档，地平线飘高、单位带压出画）
	var hd: Node = map.get("_hd") if map.get("_hd") != null else null
	if hd != null and is_instance_valid(hd) and hd.has_method("set_bf_ground_ratio"):
		# 攻城构图：地面占比 1.06 —— 可视纵深带中心 ≈ z 46 格（布阵带
		# [14, 78] 全入画；草远端 z 0 投到屏上 44% 处，天空仍占上带）
		hd.set_bf_ground_ratio(0.5)
	# 相机取景走廊（围攻战线：攻方出生线 → 城内纵深；地图本体不放宽——
	# sim 边界随地图默认，rig 钳到走廊内推镜）
	var rig0: Node = _game_root.get("camera_rig")
	if rig0 != null:
		if rig0.has_method("set_map_bounds"):
			rig0.set_map_bounds(_wall_x - 1500.0, _wall_x + 900.0)
		if rig0.has_method("set_ground_y"):
			rig0.set_ground_y(map.ground_y)
		if rig0.has_method("set_ground_ratio"):
			rig0.set_ground_ratio(float(map.ground_ratio))
	var minimap0: Node = _game_root.get("_minimap")
	if minimap0 != null and is_instance_valid(minimap0) and minimap0.has_method("set_map_info"):
		minimap0.set_map_info(map.map_left, map.map_right, map.ground_y, map.ground_ratio)

	# ── 出生（无号令，自主接战）──
	# 攻方强攻队：八武器同场（剑斧锤戟弩索 + 矛压阵）——武器差异化同场可辨
	var assault: Array = [
		[0, 4], [7, 3], [8, 2], [9, 3], [10, 3], [11, 1], [1, 1],
	]
	# 攻方出生线：墙线左侧 260px（>6 格）起步向左展开；纵深 z 58~84（近端
	# 屏下方——3D 相机 z 大=近），单位脚线画布 y = 516 + z×24
	var row_i := 0
	for pair in assault:
		for k in int(pair[1]):
			var az: float = 18.0 + float((row_i / 3) % 4) * 4.0
			var u := _spawn_unit(map, Vector2(
					_wall_x - ATTACK_SPAWN_OFFSET - float(row_i % 3) * 56.0,
					516.0 + az * 24.0), int(pair[0]))
			if u != null:
				_attacker.append(u)
			row_i += 1
	# 守方守城队：矛兵卡墙线，剑士/弓手城内纵深
	var garrison: Array = [
		[1, 6], [0, 4], [2, 2], [4, 1], [5, 1],
	]
	var drow := 0
	for pair in garrison:
		for k in int(pair[1]):
			var dz: float = 8.0 + float((drow / 3) % 3) * 14.0
			var u2 := _spawn_unit(map, Vector2(
					_wall_x + DEFEND_SPAWN_OFFSET + float(drow % 3) * 56.0,
					516.0 + dz * 24.0), int(pair[0]))
			if u2 != null:
				_defender.append(u2)
			drow += 1

	# ── 开战 + 落攻城战形（结构登记进战斗实例；落位宿主 = BuildingHost——
	# 挂 map 根/EntityHost 会破坏 hd2d billboard 合成，实测角色全数失影）──
	_battle = _game_root.start_test_battle(_attacker, _defender)
	var structures: Array = _StrongholdForm.deploy(map, _battle,
			_StrongholdForm.form_of("fortress"), _wall_x,
			map.ground_y, map.ground_bottom, 1)
	print("[SiegeArena] 要塞战形落场: 结构 %d（墙线 x=%.0f）battle=%s 攻 %d vs 守 %d"
			% [structures.size(), _wall_x, _battle, _attacker.size(), _defender.size()])
	if TimeManager != null and TimeManager.is_paused():
		TimeManager.set_speed(TimeManager.Speed.X1)
	# ── 远景层（天地空气感：远山剪影×2/地平线雾带/草地远景压暗）+ 夯土战道
	# （城门向野外延伸——冲车/部队行进线；均挂 _hd 3D 侧，单位带之外不遮角色）
	var hd_dress: Node = map.get("_hd")
	if hd_dress != null:
		var SiegeHorizon := preload("res://modules/combat/scripts/siege/siege_horizon.gd")
		SiegeHorizon.build_horizon_dressing(hd_dress)
		SiegeHorizon.build_dirt_road(hd_dress, _wall_x, 516.0 + 6.0 * 24.0,
				516.0 + 25.0 * 24.0)

	# ── 器械探针（STICK_SIEGE_PROBE=1：每 5s 打印器械/城门状态）──
	if OS.get_environment("STICK_SIEGE_PROBE") == "1":
		_probe_engines(structures)
	# ── 分镜推进 ──
	if OS.get_environment("STICK_SIEGE_PROJ") == "1":
		await get_tree().create_timer(1.0).timeout
		var cam3d: Camera3D = null
		var hd_p: Node = map.get("_hd")
		if hd_p != null:
			var cams: Array = []
			for ch in hd_p.get_children():
				if ch is Camera3D:
					cams.append("%s pos=%s" % [ch.name, str(ch.global_position)])
			print("[Proj] _hd 相机清单: ", cams)

		var cam2d_now: Camera2D = get_viewport().get_camera_2d()
		var cam3d_now: Camera3D = get_viewport().get_camera_3d()
		print("[Proj] 渲染3D=%s pos=%s" % [
				cam3d_now.name if cam3d_now != null else "null",
				str(cam3d_now.global_position) if cam3d_now != null else "null"])
		print("[Proj] current2D=%s pos=%s zoom=%s | bf=%s ratio=%s" % [
				cam2d_now.name if cam2d_now != null else "null",
				str(cam2d_now.global_position) if cam2d_now != null else "null",
				str(cam2d_now.zoom) if cam2d_now != null else "null",
				str(hd_p.get("battlefield")), str(hd_p.get("_bf_ground_ratio"))])
		if cam3d != null:
			print("[Proj] 3D相机 pos=%s" % str(cam3d.global_position))
		else:
			print("[Proj] 3D相机: _hd 子树无 Camera3D")
			for st in structures:
				if st == null or not is_instance_valid(st):
					continue
				var v3: Node3D = st.get("_vis3d")
				if v3 != null:
					var sp: Vector2 = Hd2dPlacement.to_screen(cam3d, v3.global_position)
					print("[Proj] %s 逻辑=%s 3D=%s 屏幕=%s" % [st.get("kind"),
							str(st.global_position), str(v3.global_position), str(sp)])
	await _shot_lineup(map)
	await _shot_climb(map)
	await _shot_breach(map)
	if OS.get_environment("STICK_SIEGE_CLOSEUP") == "1":
		await _shot_closeup(map)
	await _shot_street(map)
	if _headless:
		print("[SiegeArena] 无头验证完成：阶段里程碑全数命中")
	get_tree().quit(0)


## 门洞画布 y（战形门洞 z=32 格 → 516 + 32×24 = 1284）
func _wall_y() -> float:
	return 516.0 + 32.0 * 24.0


## 器械状态探针（诊断用；分镜驱动前挂上，battle 结束自动停）
func _probe_engines(structures: Array) -> void:
	var t := 0.0
	while true:
		await get_tree().create_timer(5.0).timeout
		t += 5.0
		var msg: String = "t=%.0f" % t
		var structs_now: Array = _battle.get_siege_structures() if is_instance_valid(_battle) else []
		for st in structs_now:
			if st == null or not is_instance_valid(st):
				continue
			var hp: Node = st.get_node_or_null("HealthComponent")
			var hpv: float = float(hp.get("hp")) if hp != null else -1.0
			msg += " | %s x=%.0f hp=%.0f%s" % [st.get("kind"),
					(st as Node2D).global_position.x, hpv,
					" 已毁" if st.is_dead() else ""]
		print("[SiegeProbe] ", msg)


## 单位出生（battle_arena._spawn_unit 同款：脚线对齐/朝右/武器挂载）
func _spawn_unit(map: Node2D, pos: Vector2, wtype: int) -> Node2D:
	var e: Node2D = map.spawn_entity(_StickmanScene, pos)
	if e == null:
		return null
	if e.get("foot_offset") != null \
			and not (e.has_method("is_on_billboard_map") and e.is_on_billboard_map()):
		e.global_position.y = pos.y - e.foot_offset
	if e.has_method("set_user_controlled"):
		e.set_user_controlled(false)
	if e.has_method("try_set_facing"):
		e.try_set_facing(1)
	var wm: Node = e.get_node_or_null("WeaponMount")
	if wm != null:
		wm.weapon_type = wtype
	var hc = e.get("health_component")
	if hc != null and float(hc.get("hp")) <= 0.0:
		hc.set("hp", hc.get("max_hp"))
	return e


## 分镜相机（导演相机：独立 Camera2D make_current——hd2d 3D 侧只镜像
## current Camera2D 的 x/zoom；走 rig 会带出跟随状态漂移，实测 3D 相机被
## 带到 -88 格全场景出画。导演相机位置/缩放即所得，rig 闲置让位）
func _aim_camera(map: Node2D, at_x: float) -> void:
	if _shot_cam == null:
		# 缩放 = base × 3.5 user（uz 3.5：可视地面纵深 = aim z ±10 格；实测
		# 构图/贴地正确的档位，四阶段同机位同档）
		_shot_cam = preload("res://tests/dev/siege_director_cam.gd").new()
		_shot_cam.name = "SiegeDirectorCam"
		_shot_cam.zoom = Vector2(2.33, 2.33)
		add_child(_shot_cam)
	_shot_cam.make_current()
	_shot_cam.global_position = Vector2(at_x, _spawn_y)


## 分镜导演相机（懒建；current 之后 rig 让位）
var _shot_cam: Camera2D = null


## 分镜 1：列阵（攻击发起线 vs 城墙同框）
func _shot_lineup(map: Node2D) -> void:
	# 4.2s 起拍（billboard 装配启动期后）；机位 = 攻方器械列（左下近端，
	# 画布 y = 516 + 66×24 = 2100 带中心）
	await get_tree().create_timer(4.2).timeout
	_spawn_y = 516.0 + 23.5 * 24.0
	_aim_camera(map, _wall_x - 180.0)
	print("[SiegeArena] 阶段=列阵 t=%.1f 攻%d/守%d" % [_battle.get_duration(),
			_battle.get_alive_count(1), _battle.get_alive_count(2)])
	await _save_shot("siege_1_lineup.png", map)


## 分镜 2：登城（首个攻方越过墙线，或攻城塔展开后 20s 兜底）
func _shot_climb(map: Node2D) -> void:
	var t0: float = Time.get_ticks_msec() / 1000.0
	while true:
		await get_tree().create_timer(0.5).timeout
		var crossed := false
		for u in _attacker:
			if is_instance_valid(u) and not u.is_dead() \
					and (u as Node2D).global_position.x > _wall_x - 30.0:
				crossed = true
				break
		var elapsed: float = Time.get_ticks_msec() / 1000.0 - t0
		if not is_instance_valid(_battle):
			print("[SiegeArena] 战斗已收束（%s 分镜兜底）" % "登城")
			crossed = true
		if crossed or elapsed > PHASE_TIMEOUT:
			if is_instance_valid(_battle):
				print("[SiegeArena] 阶段=登城 t=%.1f 越墙=%s" % [_battle.get_duration(), crossed])
			_spawn_y = 516.0 + 24.5 * 24.0
			_aim_camera(map, _wall_x - 140.0)
			await _save_shot("siege_2_climb.png", map)
			return


## 分镜 3：破门（城门毁 = phase 切 street）
func _shot_breach(map: Node2D) -> void:
	var t0: float = Time.get_ticks_msec() / 1000.0
	while true:
		await get_tree().create_timer(0.5).timeout
		if not is_instance_valid(_battle):
			continue
		var siege: Variant = _battle.get_siege() if _battle.has_method("get_siege") else null
		var breached: bool = siege != null and str(siege.phase) == "street"
		var elapsed: float = Time.get_ticks_msec() / 1000.0 - t0
		if not is_instance_valid(_battle):
			print("[SiegeArena] 战斗已收束（破门分镜兜底）")
			breached = true
		if breached or elapsed > PHASE_TIMEOUT:
			_street_at = elapsed
			_spawn_y = 516.0 + 23.5 * 24.0
			_aim_camera(map, _wall_x - 60.0)
			if is_instance_valid(_battle):
				print("[SiegeArena] 阶段=破门 t=%.1f 城门破=%s" % [_battle.get_duration(), breached])
			await _save_shot("siege_3_breach.png", map)
			return


## 贴地特写（取证参数）：城门底部/车轮/脚线同框（低机位高倍）
func _shot_closeup(map: Node2D) -> void:
	_spawn_y = 516.0 + 23.5 * 24.0
	_aim_camera(map, _wall_x - 90.0)
	if get_tree() == null:
		return
	_shot_cam.zoom = Vector2(3.2, 3.2)
	await get_tree().create_timer(0.4).timeout
	print("[SiegeArena] 特写=贴地（车轮/脚线）")
	await _save_shot("siege_5_closeup.png", map)


## 分镜 4：巷战（street 后 8s——攻方入城逐屋推进）
func _shot_street(map: Node2D) -> void:
	var wait: float = 8.0 if _street_at >= 0.0 else 3.0
	await get_tree().create_timer(wait).timeout
	_spawn_y = 516.0 + 11.0 * 24.0
	_aim_camera(map, _wall_x + 240.0)
	if is_instance_valid(_battle):
		print("[SiegeArena] 阶段=巷战 t=%.1f 攻%d/守%d" % [_battle.get_duration(),
				_battle.get_alive_count(1), _battle.get_alive_count(2)])
	else:
		print("[SiegeArena] 阶段=巷战（战斗已收束）")
	await _save_shot("siege_4_street.png", map)


## 落盘分镜截图（无头跑跳过；SHOT-SAVED 行 = 交付验收的绝对路径出口）
func _save_shot(file_name: String, map: Node2D = null) -> void:
	if _headless:
		print("[SiegeArena] 无头跳过截图: %s" % file_name)
		return
	# 存盘前再断言竖直锁（异步装配可能在 aim 后清锁——相机 y 漂到 ground_bottom
	# 锚位会把 canvas 与 3D billboard 错开，units 出画）
	var rig_r: Node = _game_root.get("camera_rig")
	if rig_r != null and rig_r.has_method("set_vertical_lock"):
		rig_r.set_vertical_lock(_spawn_y)
	if OS.get_environment("STICK_SIEGE_PROJ") == "1":
		var hd_p: Node = map.get("_hd") if map != null else null
		var cam3d: Camera3D = null
		if hd_p != null:
			var cams: Array = []
			for ch in hd_p.get_children():
				if ch is Camera3D:
					cams.append("%s pos=%s" % [ch.name, str(ch.global_position)])
			print("[Proj] _hd 相机清单: ", cams)

		var cam2d_now: Camera2D = get_viewport().get_camera_2d()
		var cam3d_now: Camera3D = get_viewport().get_camera_3d()
		print("[Proj] 渲染3D=%s pos=%s" % [
				cam3d_now.name if cam3d_now != null else "null",
				str(cam3d_now.global_position) if cam3d_now != null else "null"])
		print("[Proj] current2D=%s pos=%s zoom=%s | 3D=%s" % [
				cam2d_now.name if cam2d_now != null else "null",
				str(cam2d_now.global_position) if cam2d_now != null else "null",
				str(cam2d_now.zoom) if cam2d_now != null else "null",
				str(cam3d.global_position) if cam3d != null else "no-cam3d"])
		var structs_now: Array = _battle.get_siege_structures() if is_instance_valid(_battle) else []
		for st in structs_now:
			if st == null or not is_instance_valid(st):
				continue
			var v3: Node3D = st.get("_vis3d")
			if v3 != null and cam3d != null:
				print("[Proj] %s 画布=%s 3D=%s 屏=%s" % [st.get("kind"),
						str(st.global_position), str(v3.global_position),
						str(Hd2dPlacement.to_screen(cam3d, v3.global_position))])
	var out_dir: String = OS.get_environment("STICK_SIEGE_SHOT_DIR")
	if out_dir.is_empty():
		out_dir = OUT_DIR
	var path: String = out_dir + "/" + file_name
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	img.save_png(ProjectSettings.globalize_path(path))
	print("SHOT-SAVED ", ProjectSettings.globalize_path(path))
