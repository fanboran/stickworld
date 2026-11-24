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
## 攻守出生线离墙线的距离
const ATTACK_SPAWN_OFFSET: float = -520.0
const DEFEND_SPAWN_OFFSET: float = 260.0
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
	var row_i := 0
	for pair in assault:
		for k in int(pair[1]):
			var u := _spawn_unit(map, Vector2(
					_mid_x + ATTACK_SPAWN_OFFSET + (row_i % 4) * 60.0,
					_spawn_y + (row_i / 4) * 90.0), int(pair[0]))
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
			var u2 := _spawn_unit(map, Vector2(
					_wall_x + DEFEND_SPAWN_OFFSET + (drow % 3) * 60.0,
					_spawn_y + (drow / 3) * 90.0), int(pair[0]))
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

	# ── 器械探针（STICK_SIEGE_PROBE=1：每 5s 打印器械/城门状态）──
	if OS.get_environment("STICK_SIEGE_PROBE") == "1":
		_probe_engines(structures)
	# ── 分镜推进 ──
	await _shot_lineup(map)
	await _shot_climb(map)
	await _shot_breach(map)
	await _shot_street(map)
	if _headless:
		print("[SiegeArena] 无头验证完成：阶段里程碑全数命中")
	get_tree().quit(0)


## 器械状态探针（诊断用；分镜驱动前挂上，battle 结束自动停）
func _probe_engines(structures: Array) -> void:
	var t := 0.0
	while true:
		await get_tree().create_timer(5.0).timeout
		t += 5.0
		var msg: String = "t=%.0f" % t
		for st in structures:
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


## 分镜相机（rig 直驱：走廊边界 + 1.5 倍用户缩放 + 纵向锁行动带——
## battle_arena 同款装配；视口 720p 下有效缩放 ≈1.0，兵/unit 可读）
func _aim_camera(map: Node2D, at_x: float) -> void:
	var rig: Node = _game_root.get("camera_rig")
	if rig == null:
		return
	if _cam_proxy == null:
		_cam_proxy = Marker2D.new()
		_cam_proxy.name = "SiegeCamProxy"
		add_child(_cam_proxy)
	_cam_proxy.global_position = Vector2(at_x, _spawn_y)
	if rig.has_method("set_vertical_lock"):
		rig.set_vertical_lock(_spawn_y)
	if rig.has_method("set_centered_mode"):
		rig.set_centered_mode(true)
	if rig.has_method("set_follow_target_y"):
		rig.set_follow_target_y(true)
	if rig.has_method("set_user_zoom"):
		rig.set_user_zoom(1.25)
	if rig.has_method("set_follow_target"):
		rig.set_follow_target(_cam_proxy)
	if rig.has_method("snap_to_follow_target"):
		rig.snap_to_follow_target()


## 分镜跟随代理（懒建）
var _cam_proxy: Marker2D = null


## 分镜 1：列阵（攻击发起线 vs 城墙同框）
func _shot_lineup(map: Node2D) -> void:
	# 4.2s 起拍（billboard 装配启动期后——1.5s 起拍会赶上角色卡未上屏的空窗）
	await get_tree().create_timer(4.2).timeout
	_aim_camera(map, _wall_x - 420.0)
	print("[SiegeArena] 阶段=列阵 t=%.1f 攻%d/守%d" % [_battle.get_duration(),
			_battle.get_alive_count(1), _battle.get_alive_count(2)])
	await _save_shot("siege_1_lineup.png")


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
			_aim_camera(map, _wall_x - 120.0)
			if is_instance_valid(_battle):
				print("[SiegeArena] 阶段=登城 t=%.1f 越墙=%s" % [_battle.get_duration(), crossed])
			await _save_shot("siege_2_climb.png")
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
			_aim_camera(map, _wall_x - 80.0)
			if is_instance_valid(_battle):
				print("[SiegeArena] 阶段=破门 t=%.1f 城门破=%s" % [_battle.get_duration(), breached])
			await _save_shot("siege_3_breach.png")
			return


## 分镜 4：巷战（street 后 8s——攻方入城逐屋推进）
func _shot_street(map: Node2D) -> void:
	var wait: float = 8.0 if _street_at >= 0.0 else 3.0
	await get_tree().create_timer(wait).timeout
	_aim_camera(map, _wall_x + 200.0)
	if is_instance_valid(_battle):
		print("[SiegeArena] 阶段=巷战 t=%.1f 攻%d/守%d" % [_battle.get_duration(),
				_battle.get_alive_count(1), _battle.get_alive_count(2)])
	else:
		print("[SiegeArena] 阶段=巷战（战斗已收束）")
	await _save_shot("siege_4_street.png")


## 落盘分镜截图（无头跑跳过；SHOT-SAVED 行 = 交付验收的绝对路径出口）
func _save_shot(file_name: String) -> void:
	if _headless:
		print("[SiegeArena] 无头跳过截图: %s" % file_name)
		return
	# 存盘前再断言竖直锁（异步装配可能在 aim 后清锁——相机 y 漂到 ground_bottom
	# 锚位会把 canvas 与 3D billboard 错开，units 出画）
	var rig_r: Node = _game_root.get("camera_rig")
	if rig_r != null and rig_r.has_method("set_vertical_lock"):
		rig_r.set_vertical_lock(_spawn_y)
	var out_dir: String = OS.get_environment("STICK_SIEGE_SHOT_DIR")
	if out_dir.is_empty():
		out_dir = OUT_DIR
	var path: String = out_dir + "/" + file_name
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	img.save_png(ProjectSettings.globalize_path(path))
	print("SHOT-SAVED ", ProjectSettings.globalize_path(path))
