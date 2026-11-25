extends Node
## 经济岗位可见性出图工装（E7 验收截图，tests/dev 不进 CI）。
##
## 用法（窗口运行，约 40~60 秒自动退出）：
##   godot --path stick-world res://tests/dev/economy_work_shots.tscn \
##       -- --out=F:/VSCode/stickworld/temp/worksites-shots --tag=e7
##
## 流程：
##   1. 起 GameRoot → 等地图装配完成；
##   2. 载入经济完全体样板（55 人/六厂/锻造坊满编），等实体桥补齐场景人口；
##   3. 定 10:00 上班轴 → 等锻造坊/锯木坊/药剂坊工人走到工作点 → 机位对准
##      建筑中心出「白天劳作」图；
##   4. 定 21:00 夜间轴 → 等工人归家 → 出「夜间归巢休息」图。
## 产图 1920×1080 PNG（绝对路径输出），并打印岗位/到位人数作为文字证据。
##
## 工装纪律：只观测，不改经济规则；调的是公开 API（load_demo / WorldState
## 时钟 / 相机机位），岗位分派由生产链 SettlementWorkforce 自己跑。

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const DESIGN_SIZE := Vector2i(1920, 1080)
const WORK_HOUR := 10.0
const NIGHT_HOUR := 21.0
## 出图机位（px 世界坐标的横向位置）取自岗位分派里的 building_x / home_point
## 相邻簇；一屏可视宽约 80 格（1920px / 24），对准中心即可。

var _gr: Node = null
var _economy: Node = null
var _out_dir: String = "F:/VSCode/stickworld/temp/worksites-shots"
var _tag: String = "e7"


func _ready() -> void:
	_parse_args()
	DisplayServer.window_set_size(DESIGN_SIZE)
	_gr = GameRootScene.instantiate()
	add_child(_gr)
	if not await _wait_for_map(40.0):
		push_error("[E7Shots] 地图装配超时")
		get_tree().quit(1)
		return
	await _wait_s(1.5)
	_economy = get_tree().get_first_node_in_group("economy_api")
	if not await _wait_economy(15.0):
		push_error("[E7Shots] 经济 API 未初始化")
		get_tree().quit(1)
		return
	# 完全体样板：锻造坊/锯木坊/药剂坊满编，才有「人在建筑里干活」可拍
	_economy.load_demo()
	var want: int = maxi(1, int(_economy.get_population()) - 1)
	if not await _wait_entity_count(want, 25.0):
		push_warning("[E7Shots] 场景人口补齐超时（want=%d）" % want)
	await _wait_s(1.0)
	_set_hour(WORK_HOUR)
	TimeManager.set_speed(TimeManager.Speed.X4)
	if not await _wait_workers_at_work(30.0):
		push_warning("[E7Shots] 工人到位等待超时，按现状出图")
	# 到位后再给 1.2 秒让动作动画进入循环中段（定帧截到劳作姿态而非起步帧）
	await _wait_s(1.2)
	var wf0 := _workforce()
	print("[E7Shots] 投影状态: plan=%d scenes=%d homes=%d orders=%d engine_t=%s" % [
		(wf0.get_last_plan() as Dictionary).size() if wf0 != null else -1,
		wf0.get_scene_building_count() if wf0 != null else -1,
		wf0.get_home_anchor_count() if wf0 != null else -1,
		wf0.get_order_count() if wf0 != null else -1,
		TimeManager.current_speed])
	var map0: Node2D = _gr.get_current_map() if _gr.has_method("get_current_map") else null
	if map0 != null:
		print("[E7Shots] map=%s left=%.1f right=%.1f gy=%.1f plan_n=%d" % [
			str(map0.name), float(map0.get("map_left")), float(map0.get("map_right")),
			float(map0.get("ground_y")), (map0.get_plan_buildings() as Array).size()
					if map0.has_method("get_plan_buildings") else -1])
		for e_v: Variant in map0.get_plan_buildings() if map0.has_method("get_plan_buildings") else []:
			print("[E7Shots]   plan def=%s x=%.2f cells=%.2f zone=%s" % [
				str(e_v.get("def", "")), float(e_v.get("x", 0.0)),
				float(e_v.get("cells", 0.0)), str(e_v.get("zone", ""))])
	_dump_workers(10)
	await _wait_s(0.5)
	await _capture_focus("smithy", _tag + "_01_smithy_work")
	await _capture_focus("sawmill", _tag + "_02_sawmill_work")
	await _capture_focus("alchemy", _tag + "_03_alchemy_work")
	# 夜间：归家锚点（住屋/街市）选人最多的簇出图
	await _capture_night(_tag + "_04_night_rest")
	print("[E7Shots] DONE -> %s" % _out_dir)
	await _wait_frames(3)
	get_tree().quit(0)


# ─────────────────────────── 参数/等待 ────────────────────────────

func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_dir = a.get_slice("=", 1)
		elif a.begins_with("--tag="):
			_tag = a.get_slice("=", 1)


func _wait_s(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _wait_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait_for_map(timeout: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await _wait_frames(5)
		var sl: Node = _gr.get("scene_loader") if "scene_loader" in _gr else null
		if sl != null and sl.get_current_map() != null:
			return true
	return false


func _wait_economy(timeout: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if _economy != null and _economy.is_initialized():
			return true
		_economy = get_tree().get_first_node_in_group("economy_api")
		await _wait_frames(5)
	return false


func _wait_entity_count(want: int, timeout: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var map: Node2D = _gr.get_current_map() if _gr.has_method("get_current_map") else null
		var host: Node = map.get("entity_host") if map != null and "entity_host" in map else null
		if host != null and host.get_child_count() >= want:
			return true
		await _wait_frames(5)
	return false


## 等三类经济建筑的工人到位（工作点附近 40px）；已到人数打印作证据。
func _wait_workers_at_work(timeout: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var stats := _work_stats()
		if int(stats.get("smithy_arrived", 0)) >= 3 \
				and int(stats.get("sawmill_arrived", 0)) >= 1 \
				and int(stats.get("alchemy_arrived", 0)) >= 1:
			print("[E7Shots] 到位: %s" % str(stats))
			return true
		await _wait_frames(5)
	print("[E7Shots] 到位超时: %s" % str(_work_stats()))
	_dump_workers(12)
	return false


## 诊断：打印前 N 名分派工人的实体位置/目标/行为（排查“人没到位”用）。
func _dump_workers(limit: int) -> void:
	var wf := _workforce()
	var plan: Dictionary = wf.get_last_plan() if wf != null else {}
	var n := 0
	for pid_v: Variant in plan:
		if n >= limit:
			break
		var a: Dictionary = plan[pid_v]
		var ent := _entity_of_person(String(pid_v))
		var ai: Node = ent.get_ai_controller() if ent != null and ent.has_method("get_ai_controller") else null
		print("[E7Shots]   %s org=%s phase=%s wp=%v ent=%s pos=%v anim=%s locked=%s beh=%s order=%s" % [
			String(pid_v), String(a.get("org_id", "")), String(a.get("phase", "")),
			a.get("work_point", Vector2.ZERO), str(ent != null), ent.global_position if ent != null else Vector2.ZERO,
			str(ent.get_current_anim()) if ent != null and ent.has_method("get_current_anim") else "-",
			str(ent.get("_action_locked")) if ent != null else "-",
			ai.get_current_behavior() if ai != null and ai.has_method("get_current_behavior") else "?",
			str(ai.has_order()) if ai != null and ai.has_method("has_order") else "?"])
		n += 1


# ─────────────────────────── 岗位观测 ────────────────────────────

## 从 workforce 的最近规划读分派，统计各家族已到位人数。
func _work_stats() -> Dictionary:
	var wf := _workforce()
	var plan: Dictionary = wf.get_last_plan() if wf != null else {}
	var out: Dictionary = {"smithy": 0, "smithy_arrived": 0, "sawmill": 0,
			"sawmill_arrived": 0, "alchemy": 0, "alchemy_arrived": 0}
	if plan.is_empty():
		return out
	var family_of_org: Dictionary = {}
	if _economy != null:
		for oid_v: Variant in _economy.get_order():
			var o: Dictionary = _economy.get_org(String(oid_v))
			var tpl := String(o.get("template", ""))
			if tpl == "smithy_shop":
				family_of_org[String(oid_v)] = "smithy"
			elif tpl == "sawmill_shop":
				family_of_org[String(oid_v)] = "sawmill"
			elif tpl == "alchemy_shop":
				family_of_org[String(oid_v)] = "alchemy"
	for pid_v: Variant in plan:
		var a: Dictionary = plan[pid_v]
		if String(a.get("phase", "")) != "work":
			continue
		var family := String(family_of_org.get(String(a.get("org_id", "")), ""))
		if family.is_empty():
			continue
		out[family] = int(out.get(family, 0)) + 1
		var ent := _entity_of_person(String(pid_v))
		if ent == null:
			continue
		var wp: Vector2 = a.get("work_point", Vector2.ZERO)
		if ent.global_position.distance_to(wp) <= 40.0:
			out[family + "_arrived"] = int(out.get(family + "_arrived", 0)) + 1
	return out


func _workforce() -> Node:
	return get_tree().get_first_node_in_group("settlement_workforce") \
			if get_tree().get_first_node_in_group("settlement_workforce") != null \
			else _gr.get_node_or_null("SettlementWorkforce")


func _entity_of_person(pid: String) -> Node2D:
	if _economy == null:
		return null
	var p: Dictionary = _economy.get_person(pid)
	var eid := String(p.get("entity_id", ""))
	if eid.is_empty():
		return null
	var inst: Object = instance_from_id(int(eid))
	return inst as Node2D if inst != null and is_instance_valid(inst) else null


# ─────────────────────────── 出图 ────────────────────────────

## 白天：机位对准某家族分派最多的一栋建筑店前。
func _capture_focus(family: String, shot: String) -> void:
	var focus := _family_focus_point(family)
	if focus.x == 0.0 and focus.y == 0.0:
		push_warning("[E7Shots] %s 无可拍建筑（跳过）" % family)
		return
	await _focus_and_shot(focus, shot)


## 家族工作点最密集的建筑店前点（x=建筑中心，y=该工作点站位线）。
func _family_focus_point(family: String) -> Vector2:
	var wf := _workforce()
	var plan: Dictionary = wf.get_last_plan() if wf != null else {}
	var centers: Dictionary = {}
	for pid_v: Variant in plan:
		var a: Dictionary = plan[pid_v]
		if String(a.get("phase", "")) != "work":
			continue
		if _org_family(String(a.get("org_id", ""))) != family:
			continue
		var bx := float(a.get("building_x", 0.0))
		if bx == 0.0:
			continue
		if not centers.has(bx):
			centers[bx] = [0, a.get("work_point", Vector2.ZERO)]
		var row: Array = centers[bx]
		row[0] = int(row[0]) + 1
	var best := Vector2.ZERO
	var best_n := 0
	for bx_v: Variant in centers:
		var row: Array = centers[bx_v]
		if int(row[0]) > best_n:
			best_n = int(row[0])
			var wp: Vector2 = row[1]
			best = Vector2(float(bx_v), wp.y)
	return best


## 组织 id → 场景家族（按组织模板判；与经济建筑 type 映射同义）。
func _org_family(oid: String) -> String:
	if _economy == null or oid.is_empty():
		return ""
	var o: Dictionary = _economy.get_org(oid)
	match String(o.get("template", "")):
		"smithy_shop":
			return "smithy"
		"sawmill_shop":
			return "sawmill"
		"alchemy_shop":
			return "alchemy"
		"warehouse_office", "transport_team":
			return "warehouse"
		_:
			return ""


func _capture_night(shot: String) -> void:
	# 时钟真相在 EnvironmentSystem.time_of_day（WorldState 是其投影，下帧会被
	# 覆盖）——夜间必须经环境系统设钟，否则暂停/恢复后弹回白天
	_set_hour(NIGHT_HOUR)
	TimeManager.set_speed(TimeManager.Speed.X4)
	await _wait_s(0.6)
	# 等归家：至少 10 人在各自 home x 附近
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		if _night_arrived() >= 10:
			break
		await _wait_frames(5)
	print("[E7Shots] 夜间归家到位: %d" % _night_arrived())
	var focus := _night_focus_point()
	await _focus_and_shot(focus, shot)


## 设游戏内小时（环境系统为时钟真相源；WorldState 同步投影）。
func _set_hour(hour: float) -> void:
	var env := get_tree().get_first_node_in_group("environment_system")
	if env != null and env.has_method("set_time_of_day"):
		env.set_time_of_day(hour)
	WorldState.game_time = hour


func _night_arrived() -> int:
	var wf := _workforce()
	var plan: Dictionary = wf.get_last_plan() if wf != null else {}
	var n := 0
	for pid_v: Variant in plan:
		var a: Dictionary = plan[pid_v]
		if String(a.get("phase", "")) != "rest":
			continue
		var ent := _entity_of_person(String(pid_v))
		if ent == null:
			continue
		var hp: Vector2 = a.get("home_point", Vector2.ZERO)
		if ent.global_position.distance_to(hp) <= 40.0:
			n += 1
	return n


## 夜间机位：归家锚点最密集的横向簇（中位锚点）+ 该锚点站位 y。
func _night_focus_point() -> Vector2:
	var wf := _workforce()
	var plan: Dictionary = wf.get_last_plan() if wf != null else {}
	var pts: Array = []
	for pid_v: Variant in plan:
		var a: Dictionary = plan[pid_v]
		if String(a.get("phase", "")) != "rest":
			continue
		pts.append(a.get("home_point", Vector2.ZERO))
	if pts.is_empty():
		return Vector2.ZERO
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	return pts[pts.size() / 2]


## 把相机（2D + 3D 镜像）对到世界点（店前/家门前），定帧后截屏。
## 相机跟随在本拍内临时关掉（CameraRig 是 ALWAYS，暂停也跟人），直接摆位
##（x=建筑中心，y=站位线略上，zoom=1.5 拉近看劳作姿态）。
func _focus_and_shot(focus: Vector2, shot: String) -> void:
	# 定帧：暂停世界（相机随后手动摆位，不跟玩家）
	TimeManager.set_speed(TimeManager.Speed.PAUSED)
	await _wait_frames(3)
	var cam2d := get_viewport().get_camera_2d()
	if cam2d != null:
		cam2d.set_physics_process(false)
		cam2d.global_position = Vector2(focus.x, focus.y - 70.0)
		if cam2d.has_method("set_user_zoom"):
			cam2d.set_user_zoom(1.5)
	var hd := _find_hd(_gr)
	if hd != null and hd.has_method("set_cam_x"):
		hd.set_cam_x(focus.x / 24.0)
	if hd != null and hd.has_method("set_cam_zoom"):
		hd.set_cam_zoom(1.5)
	await _wait_frames(6)
	await _shot(shot)
	if cam2d != null:
		cam2d.set_physics_process(true)
	TimeManager.set_speed(TimeManager.Speed.X4)


func _find_hd(root: Node) -> Node:
	if root is Node3D and root.has_method("get_building_rects"):
		return root
	for child in root.get_children():
		var found := _find_hd(child)
		if found != null:
			return found
	return null


func _shot(shot_name: String) -> void:
	# HUD 隐去（只留世界画面；验收看人在建筑前干活，不看面板）
	_hide_canvas_layers(get_tree().root)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var path := "%s/%s.png" % [_out_dir, shot_name]
	var err := img.save_png(path)
	if err == OK:
		print("[E7Shots] SAVED %s (%dx%d)" % [path, img.get_width(), img.get_height()])
	else:
		push_error("[E7Shots] SAVE FAILED %s err=%d" % [path, err])


func _hide_canvas_layers(root: Node) -> void:
	for child in root.get_children():
		if child is CanvasLayer:
			child.visible = false
		else:
			_hide_canvas_layers(child)
