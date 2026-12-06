extends Node
## 完整运动学审查台（V2 批渲染）：把 CharacterPoseSolver 的姿态**直接写进
## CharacterKernel 的 pose 缓冲**，由 CharacterBatchRender 出帧条——
## 审的是游戏内 V2 路径的真实画法（单 CanvasItem 胶囊批次），不经旧 Skeleton2D。
##
## 与 char_procedural_review.tscn 的分工：那边经骨角适配器审旧 rig；
## 这边同机位、同 CELL、同场景清单，可直接做新旧渲染对照。
##
## 用法：
##   bash tools/dev/shot.sh res://tests/dev/char_kinematics_review.tscn -- \
##     --out=<绝对路径>/temp/kinematics/v2
##
## 覆盖：步 / 跑 / 起步急停 / 转向 / 台阶 / 斜坡 / 路缘 / 跳跃落地 / 受击 /
## 瞄准持械 / 拉弓 / 举盾 / 注视 / 工具锚点 / 姿态表上半身分层。

const PoseTable := preload("res://modules/character/scripts/character_pose_table.gd")
const SoA := preload("res://modules/character/scripts/character_soa.gd")
const Kernel := preload("res://modules/character/scripts/character_kernel.gd")
const BatchRender := preload("res://modules/character/scripts/character_batch_render.gd")
const Solver := preload("res://modules/stick_rig/scripts/character/character_pose_solver.gd")
const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")

const CELL := Vector2i(260, 340)
const GROUND_Y := 300.0
const FPS := 15.0
## 一帧拆 8 个 1/60 子步：15fps 出图、60Hz 求值，弹簧与相位是游戏内行为
const SUBSTEPS := 8
const COLUMNS := 8
const HALF := 130.0
const BG := Color(0.075, 0.085, 0.105)
const GROUND_COLOR := Color(0.30, 0.33, 0.38)

## 场景清单：speed = 世界前进速度（rig px/s），frames 出图帧数。
## stop_at / reverse_at 按帧号切；terrain 见 _ground_y；hit_at 帧号整帧触发。
const SCENES: Array = [
	{"id": "walk_flat", "speed": 160.0, "frames": 16},
	{"id": "run_flat", "speed": 320.0, "frames": 16},
	{"id": "start_stop", "speed": 160.0, "frames": 16, "stop_at": 8},
	{"id": "turn", "speed": 160.0, "frames": 16, "reverse_at": 8},
	{"id": "step_up", "speed": 160.0, "frames": 16, "terrain": "step"},
	{"id": "slope", "speed": 160.0, "frames": 16, "terrain": "slope"},
	{"id": "kerb", "speed": 160.0, "frames": 16, "terrain": "kerb"},
	{"id": "jump_land", "speed": 0.0, "frames": 20, "jump": true},
	{"id": "hit_front", "speed": 0.0, "frames": 16, "hit_at": 5},
	{"id": "aim_spear", "speed": 0.0, "frames": 12},
	{"id": "aim_bow", "speed": 0.0, "frames": 12},
	{"id": "shield", "speed": 0.0, "frames": 12},
	{"id": "look_up", "speed": 0.0, "frames": 12},
	{"id": "tool_anchor", "speed": 0.0, "frames": 12},
	{"id": "upper_layer_walk", "speed": 160.0, "frames": 16},
]


## 地形层：世界 x → 屏幕 x 映射，逐 2px 采样地形高度画出剖面。
class TerrainLayer:
	extends Node2D
	var host = null

	func _draw() -> void:
		var cw: float = float(host.CELL.x)
		var ch: float = float(host.CELL.y)
		var gy: float = float(host.GROUND_Y)
		var half: float = float(host.HALF)
		var pts := PackedVector2Array()
		pts.append(Vector2(0.0, ch))
		var line := PackedVector2Array()
		var sx := 0.0
		while sx <= cw:
			var wx: float = host._x + (sx - half)
			var y: float = gy + host._ground_y(wx)
			pts.append(Vector2(sx, y))
			line.append(Vector2(sx, y))
			sx += 2.0
		pts.append(Vector2(cw, ch))
		draw_colored_polygon(pts, Color(0.30, 0.33, 0.38))
		# 地形上沿描一条浅线，坡/台阶的棱看得清
		draw_polyline(line, Color(0.44, 0.48, 0.54), 1.5)


var _out_dir := "res://temp/anim_review/kinematics"
var _viewport: SubViewport
var _render: Node2D
var _terrain: TerrainLayer
var _caption: Label
var _table = null
var _soa = null
var _kernel = null
var _solver = null
var _upper_frame := PackedFloat32Array()
var _manifest: Dictionary = {"fps": FPS, "scenes": {}}
var _failures: Array[String] = []
var _scene: Dictionary = {}
var _x := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	_build_table()
	_build_stage()
	await _run()
	_write_manifest()
	print("[KinReview] DONE out=%s failures=%d" % [
			ProjectSettings.globalize_path(_out_dir), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _build_table() -> void:
	_table = PoseTable.new()
	if not _table.load_table():
		_failures.append("姿态表加载失败: " + str(_table.load_error))
		return
	# 姿态表帧与求值器同一局部系约定（原点 = 髋站立位置），整帧交给分层接管
	_upper_frame.resize(_table.channels)
	_table.sample(_table.action_id("block"), 0.0, _upper_frame, 0)
	_soa = SoA.new(8)
	_soa.spawn(HALF, GROUND_Y, _table.action_id("idle"), 1.0, 0)
	_kernel = Kernel.new()
	_kernel.setup(_table, _soa)


func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.size = CELL
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = Vector2(CELL)
	bg.z_index = -10
	_viewport.add_child(bg)
	_terrain = TerrainLayer.new()
	_terrain.host = self
	_terrain.z_index = -5
	_viewport.add_child(_terrain)
	_render = BatchRender.new()
	_render.kernel = _kernel
	_render.show_ground = false
	_viewport.add_child(_render)
	_caption = Label.new()
	_caption.position = Vector2(7, 314)
	_caption.add_theme_font_size_override("font_size", 12)
	_caption.add_theme_color_override("font_color", Color(0.8, 0.84, 0.9))
	_viewport.add_child(_caption)


## 世界 x → 脚底世界 y（y 向下为正）。地形剖面统一在这里定义：
## 台阶棱在 x=40 抬 24px；斜坡从 40 起 0.35 斜率抬到 70px 封顶；
## 路缘是 10px 缓变的 14px 石坎（与主地图街面石坎同量级）。
func _ground_y(wx: float) -> float:
	match str(_scene.get("terrain", "")):
		"step":
			return -24.0 if wx >= 40.0 else 0.0
		"slope":
			return -clampf((wx - 40.0) * 0.35, 0.0, 70.0)
		"kerb":
			var t := clampf((wx - 40.0) / 10.0, 0.0, 1.0)
			return -14.0 * t * t * (3.0 - 2.0 * t)
	return 0.0


func _run() -> void:
	for scene in SCENES:
		await _capture(scene)


func _capture(scene: Dictionary) -> void:
	_scene = scene
	var id := str(scene["id"])
	var frames: int = int(scene["frames"])
	_x = 0.0
	_solver = Solver.new()
	_solver.set_ground_sampler(Callable(self, "_ground_y"))
	_solver.reset(0.0, _ground_y(0.0))
	_configure_scene(id)

	var frames_dir := _out_dir.path_join(id).path_join("frames")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(frames_dir))
	var rows := ceili(float(frames) / float(COLUMNS))
	var sheet := Image.create(COLUMNS * CELL.x, rows * CELL.y, false, Image.FORMAT_RGBA8)
	sheet.fill(BG.darkened(0.25))
	var pelvis_trace: Array[float] = []
	var sub_dt := 1.0 / FPS / float(SUBSTEPS)
	var total_subs := frames * SUBSTEPS
	var buf = null
	for f in frames:
		for s in SUBSTEPS:
			var gi := f * SUBSTEPS + s
			var loco := _locomotion_at(f)
			var v := _speed_at(f)
			_apply_scene_events(id, scene, gi, total_subs)
			_x += v * sub_dt
			buf = _solver.step(sub_dt, _x, _ground_y(_x), loco, "walk", [])
		pelvis_trace.append(buf.pelvis_ground)
		_render_frame(buf, f, id, frames_dir, sheet)
		_caption.text = "%s  f=%d ph=%.2f hip=%.0f planted=%d" % [
				id, f, buf.phase, buf.pelvis_ground - buf.pelvis_position.y,
				buf.planted_foot_count()]
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := _viewport.get_texture().get_image()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		if img.save_png(frames_dir.path_join("%03d.png" % f)) != OK:
			_failures.append("保存失败 %s/%03d" % [id, f])
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL),
				Vector2i((f % COLUMNS) * CELL.x, (f / COLUMNS) * CELL.y))
	var sheet_path := _out_dir.path_join(id + "_sheet.png")
	if sheet.save_png(sheet_path) != OK:
		_failures.append("帧条保存失败 " + id)
	_manifest["scenes"][id] = {
		"speed": float(scene.get("speed", 0.0)),
		"frames": frames,
		"pelvis_ground": pelvis_trace,
		"sheet": ProjectSettings.globalize_path(sheet_path),
		"frames_dir": ProjectSettings.globalize_path(frames_dir),
	}
	print("[KinReview] %s frames=%d sheet=%s" % [
			id, frames, ProjectSettings.globalize_path(sheet_path)])


## 场景初始化：上肢约束只发意图，求值器每拍持续求解。
func _configure_scene(id: String) -> void:
	match id:
		"aim_spear":
			_solver.set_grip("shaft")
			_solver.set_aim(Vector2(1.0, -0.25).normalized())
		"aim_bow":
			_solver.set_grip("bow")
			_solver.set_aim(Vector2(1.0, -0.18).normalized())
			_solver.set_bow_draw(1.0)
		"shield":
			_solver.set_grip("shield")
		"upper_layer_walk":
			_solver.set_upper_pose(_upper_frame, "block", 1.0)


## 逐子步事件：跳跃弧线 / 受击 / 注视目标 / 工具锚点（世界坐标随身体走）。
func _apply_scene_events(id: String, scene: Dictionary, gi: int, total_subs: int) -> void:
	if bool(scene.get("jump", false)):
		# 站立 3 帧（不喂腾空）→ 8 帧跳跃弧线 → 之后落地站定。
		# 站立期若也调 set_air(0)，会被当成 AIRBORNE 高度 0 而卡在空中
		var stand := 3 * SUBSTEPS
		var air_subs := 8 * SUBSTEPS
		if gi >= stand and gi < stand + air_subs:
			var u := float(gi - stand) / float(air_subs - 1)
			_solver.set_air(maxf(60.0 * sin(PI * u), 2.0), -565.0 * cos(PI * u))
		elif gi >= stand + air_subs:
			_solver.set_air(0.0, 300.0)
	elif scene.has("hit_at") and gi == int(scene["hit_at"]) * SUBSTEPS:
		_solver.notify_hit(Vector2(-1.0, 0.0), 1.0)
	if id == "look_up":
		_solver.set_look_target(Vector2(_x - 300.0, -400.0), 1.0)
	elif id == "tool_anchor":
		_solver.set_hand_target(0, Vector2(_x + 52.0, -150.0), 1.0)


func _locomotion_at(f: int) -> bool:
	if _scene.has("stop_at"):
		return f < int(_scene["stop_at"])
	return float(_scene.get("speed", 0.0)) != 0.0


func _speed_at(f: int) -> float:
	var v := float(_scene.get("speed", 0.0))
	if _scene.has("stop_at") and f >= int(_scene["stop_at"]):
		return 0.0
	if _scene.has("reverse_at") and f >= int(_scene["reverse_at"]):
		return -v
	return v


## 渲染一拍：单位画位固定屏幕中线，世界位移由 pose 局部坐标吃下（髋=shift、
## 脚=contact-x）；脚底屏幕 y 取平滑后的支撑面，跨阶时与地形剖面对得上。
func _render_frame(buf, f: int, id: String, frames_dir: String, sheet: Image) -> void:
	_soa.world_x[0] = HALF
	_soa.ground_y[0] = GROUND_Y + buf.pelvis_ground
	_soa.facing[0] = buf.facing
	_soa.unit_scale[0] = 1.0
	var pose: PackedFloat32Array = _kernel.pose
	buf.write_pose(pose, 0)
	_kernel.pose = pose
	_terrain.queue_redraw()
	_render.queue_redraw()


func _write_manifest() -> void:
	_manifest["failures"] = _failures
	var file := FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(_manifest, "  "))
		file.close()
	else:
		push_error("[KinReview] manifest 写入失败")
