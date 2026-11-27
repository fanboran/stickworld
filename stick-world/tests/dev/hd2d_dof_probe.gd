extends Node
## hd2d_dof_probe.gd —— 景深远焦起点的数值探针（tests/dev，城市建筑视觉 C7）。
##
## 职责：裸装配一个主街世界（与 city_live_shot 同一条生成链 `CityGen.generate_from_city`、
## 复用它的三档清单取终档），对倍率 1 / 0.8 / 0.6 / 0.45 / 0.3 / 2 各调一次 set_cam_zoom，
## 每档打印一行：相机位置、远焦起点（dof_blur_far_distance）、三个世界点沿相机视轴的深度——
##   depth(P) = (P − cam.global_position).dot(−cam.global_transform.basis.z)
## 三点＝天际线基线点 (cam.x, 0, SKYLINE_Z)、临街前排第一栋（Cards 根队首个节点的原点）、
## 第二排剪影第一栋的基线点。卡与相机同基（卡 quad 的 basis 与相机同源），卡面各点视深相同
## ——节点原点的深度即整张前排卡的深度（表头的 card_top-node_depth 应为 0）。
##
## 调用顺序从远倍率到近倍率（2 → 1 → … → 0.3）：近平面退避只把相机沿视轴往后推、推了不回，
## 相机位置带历史——这样每档的相机状态＝进图档 0.75 直接缩到该档，与出图工装同路径；
## 打印按 1 → 0.8 → 0.6 → 0.45 → 0.3 → 2。
##
## 判据：① 远焦起点钉在世界线上——far − 天际线点深度 六档相等（极差 < 0.01）；
## ② 临街一排锐利——far > 前排卡深度（各档）；③ 光照域 _apply_stage 重写后的 far 与缩放后同值
## （两处是同一个出口）。正交 KEEP_WIDTH 下视高 = 1080/(24·倍率)，与视口宽高比无关——
## headless 的方形视口只改变 cam.size 一列，相机位置与带窗 1920×1080 同值。
##
## 无窗跑法（只打印数值）::
##   godot --headless --path stick-world res://tests/dev/hd2d_dof_probe.tscn
## 自检模式（判据不过退出码 1，表照打；改相机取景 / 景深后的回归口）::
##   godot --headless --path stick-world res://tests/dev/hd2d_dof_probe.tscn -- --check

const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const HD2D_WORLD := preload("res://modules/hd2d/api.gd").WORLD_SCENE
const LiveShot := preload("res://tests/dev/city_live_shot.gd")

const ZOOMS: Array[float] = [1.0, 0.8, 0.6, 0.45, 0.3, 2.0]       # 表的行序（首档 = 进图默认倍率）
const CALL_ORDER: Array[float] = [2.0, 1.0, 0.8, 0.6, 0.45, 0.3]   # 调用序：远 → 近（见文件头）
const SLACK_TOL := 0.01     # 判据①：far − 天际线点深度 的六档极差上限（格）
const SANE_TOL := 0.01      # 判据③：光照域重写前后 far 的差上限（格）

var _check := false         # --check：判据不过退出码 1
var _fails: Array = []      # 自检失败项


func _ready() -> void:
	_check = OS.get_cmdline_user_args().has("--check")
	var w: Node3D = _build_world()
	await get_tree().process_frame

	var cam: Camera3D = w._cam
	var attrs: CameraAttributesPractical = w._cam_attrs
	var front: MeshInstance3D = w._card_root.get_child(0)   # Cards 根队首 = 前排第一栋（布局场景域挪的）
	# 第二排剪影第一栋（plan row==1）：卡底贴地于台面标高、落在天际线基线上
	var bg1 := Vector3.ZERO
	for b: Variant in w.layout_data["buildings"]:
		if int(b.get("row", 0)) == 1:
			bg1 = Vector3(float(b["x"]), w.PLAT_H, w.SKYLINE_Z)
			break
	var card_top: Vector3 = front.global_position \
			+ front.global_transform.basis.y * ((front.mesh as QuadMesh).size.y * 0.5)
	var p0: Vector3 = cam.global_position   # 进图档 0.75 之后的相机位置（近平面退避已发生）
	print(("[dof_probe] viewport=%s tilt=%.1f skyline_z=%.4f front=%s node=(%.2f, %.2f, %.2f) "
			+ "card_top-node_depth=%.6f bg1_base=(%.2f, %.2f, %.2f) cam_after_ready=(%.2f, %.2f, %.2f)") % [
			str(cam.get_viewport().get_visible_rect().size), float(w.TILT_DEG), float(w.SKYLINE_Z),
			str(front.name), front.global_position.x, front.global_position.y, front.global_position.z,
			_depth(card_top, cam) - _depth(front.global_position, cam), bg1.x, bg1.y, bg1.z, p0.x, p0.y, p0.z])
	var rows: Dictionary = {}   # 倍率 → 一行记录（按调用序量，按 ZOOMS 序打印）
	for z: float in CALL_ORDER:
		w.set_cam_zoom(z)
		var p: Vector3 = cam.global_position
		var far: float = attrs.dof_blur_far_distance
		var d_sky: float = _depth(Vector3(p.x, 0.0, w.SKYLINE_Z), cam)
		var d_front: float = _depth(front.global_position, cam)
		rows[z] = [far, d_sky, d_front, _depth(bg1, cam), cam.size, p]
		_expect(far > d_front, "zoom %.2f 前排锐利：far %.4f > 前排卡 %.4f" % [z, far, d_front])
	print("[dof_probe] zoom  cam_pos                 size     far |   d_sky  d_front    d_bg1 |  far-d_sky far-d_front")
	var slacks: Array[float] = []
	for z: float in ZOOMS:
		var r: Array = rows[z]
		var p: Vector3 = r[5]
		slacks.append(float(r[0]) - float(r[1]))
		print("[dof_probe] %-5.2f (%6.2f,%7.2f,%8.2f) %6.2f %7.3f | %7.3f %7.3f %7.3f | %10.6f %11.4f" % [
				z, p.x, p.y, p.z, r[4], r[0], r[1], r[2], r[3], float(r[0]) - float(r[1]), float(r[0]) - float(r[2])])
	# 判据③：光照域档位应用是远焦起点的另一个写入口，须与缩放后同值
	var far_zoom: float = attrs.dof_blur_far_distance
	w.light._apply_stage("c")
	var far_stage: float = attrs.dof_blur_far_distance
	print("[dof_probe] far-d_sky: min=%.6f max=%.6f spread=%.6f | stage_far=%.4f zoom_far=%.4f diff=%.6f" % [
			slacks.min(), slacks.max(), slacks.max() - slacks.min(), far_stage, far_zoom, far_stage - far_zoom])
	_expect(slacks.max() - slacks.min() < SLACK_TOL,
			"far − 天际线点深度 六档极差 %.4f（应 < %.2f）" % [slacks.max() - slacks.min(), SLACK_TOL])
	_expect(absf(far_stage - far_zoom) < SANE_TOL, "光照域重写的 far 与缩放后一致（差 %.6f）" % (far_stage - far_zoom))

	remove_child(w)
	w.free()
	if _check:
		for f: String in _fails:
			print("[dof_probe] [FAIL] ", f)
		print("[dof_probe] 自检: %s" % ("通过" if _fails.is_empty() else "%d 项不过" % _fails.size()))
	get_tree().quit(1 if (_check and not _fails.is_empty()) else 0)


## 建主街世界并挂进树：清单与座号取自 city_live_shot（三档逐档追加，终档 = +8 栋）；
## 开局仓库在它的 _ready 里单列，这里补上
func _build_world() -> Node3D:
	var src: Node = LiveShot.new()
	var left: Array = []
	var right: Array = [{"type": "warehouse", "instance_id": "b002", "storeys": 1}]
	for stage: Dictionary in src._stages:
		for t: String in stage["add_left"]:
			left.append(src._entry(t))
		for t: String in stage["add_right"]:
			right.append(src._entry(t))
	src.free()
	var hall := {"type": "town_hall", "instance_id": "b001", "storeys": 1}
	var plan: Dictionary = CityGen.generate_from_city(left, right, hash("city:hd2d_street"),
			CityGen.prop_names(), hall, "townlet")
	var w: Node3D = HD2D_WORLD.instantiate()
	w.set("layout_data", plan)
	add_child(w)
	return w


## 世界点沿相机视轴的深度（相机本地距离）：视轴前向 = −basis.z
func _depth(p: Vector3, cam: Camera3D) -> float:
	return (p - cam.global_position).dot(-cam.global_transform.basis.z)


func _expect(ok: bool, what: String) -> void:
	if not ok:
		_fails.append(what)
