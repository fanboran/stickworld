extends Node
## 角色 V2 展示台 —— 产出**给创始人验收**的各行为逐帧图与多单位战场截图。
##
## 这不是 AI 自检用的帧条：每个行为一个目录的连续 PNG，交给
## tools/animation/make_action_gifs.py 拼成可直接点开看的 GIF。
## 同时跑 196 单位战场，实测内核耗时、绘制命令数与帧时间。
##
## 用法：
##   bash tools/dev/shot.sh res://tests/dev/character_v2_showcase.tscn -- \
##     --out=F:/.../temp/anim_review/v2

const PoseTable := preload("res://modules/character/scripts/character_pose_table.gd")
const SoA := preload("res://modules/character/scripts/character_soa.gd")
const Kernel := preload("res://modules/character/scripts/character_kernel.gd")
const BatchRender := preload("res://modules/character/scripts/character_batch_render.gd")

const CELL := Vector2i(360, 520)
const CROWD_CELL := Vector2i(1920, 1080)
const GIF_FPS := 20.0
const TICKS_PER_FRAME := 3          # 3 × 1/60 = 1/20 s

## 覆盖创始人许愿的全部可见行为族
const ACTIONS: Array[String] = [
	"idle", "idle_v2", "walk", "run", "walk_carry",
	"attack", "attack_2", "attack_spear", "attack_pickaxe", "attack_staff",
	"attack_bow_hold", "attack_bow_release",
	"block", "hit_front", "hit_back", "dead", "dead_headshot",
	"build", "arrive", "work_hammer", "work_shake", "work_stir",
	"v2_walk", "v2_attack",
]

var _out_dir := "res://temp/anim_review/v2"
var _viewport: SubViewport
var _render: Node2D
var _caption: Label
var _table = null
var _gallery_kernel = null
var _gallery_soa = null
var _crowd_kernel = null
var _crowd_soa = null
var _manifest: Dictionary = {"fps": GIF_FPS, "actions": {}, "crowd": {}}
var _failures: Array[String] = []
var _anims: Array[String] = ACTIONS


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--anims="):
			var parts: PackedStringArray = \
					(arg.trim_prefix("--anims=") as String).split(",")
			_anims = []
			for p in parts:
				_anims.append(str(p))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	_table = PoseTable.new()
	if not _table.load_table():
		_failures.append("姿态表加载失败: " + _table.load_error)
		_finish()
		return
	_build_stage()
	await _run_gallery()
	await _run_crowd()
	_finish()


func _build_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.size = CELL
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	var bg := ColorRect.new()
	# 中灰底：火柴人是「深色填充 + 白描边」，纯黑底会把填充吃掉只剩线框
	# 与旧审查台 char_anim_review.gd 同一底色，before/after 才能直接对比画风。
	bg.color = Color(0.075, 0.085, 0.105)
	bg.size = Vector2(CELL)
	bg.z_index = -10
	_viewport.add_child(bg)
	_render = BatchRender.new()
	_render.position = Vector2(CELL.x * 0.5, 14.0)
	_render.scale = Vector2(1.25, 1.25)
	_viewport.add_child(_render)
	_caption = Label.new()
	_caption.position = Vector2(10, 8)
	_caption.add_theme_font_size_override("font_size", 16)
	_caption.add_theme_color_override("font_color", Color(0.86, 0.89, 0.94))
	_viewport.add_child(_caption)

	_gallery_soa = SoA.new(4)
	_gallery_kernel = Kernel.new()
	_gallery_kernel.setup(_table, _gallery_soa)
	_gallery_soa.spawn(0.0, 300.0, 0, 1.0, 0, 0.0, 0.0)
	_render.kernel = _gallery_kernel


func _run_gallery() -> void:
	_render.scale = Vector2(1.25, 1.25)
	_render.position = Vector2(CELL.x * 0.5, 14.0)
	_render.kernel = _gallery_kernel
	_caption.visible = true
	for anim_name in _anims:
		var id: int = int(_table.action_id(anim_name))
		if id < 0:
			_failures.append("缺动作: " + anim_name)
			continue
		await _capture_action(anim_name, id)
	print("[CharV2] GALLERY DONE actions=%d" % _anims.size())


func _capture_action(anim_name: String, id: int) -> void:
	var frames_dir := _out_dir.path_join("gifs").path_join(anim_name).path_join("frames")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(frames_dir))
	_gallery_soa.set_action(0, id, true)   # 单次动作不回落，完整播完
	_gallery_soa.speed[0] = 320.0 if anim_name.begins_with("run") else 160.0
	_gallery_kernel.tick_once()
	var length: float = float(_table.length_of(id))
	var count: int = maxi(2, ceili(length * GIF_FPS) + 1)
	var events: Array = _table.events_of(id)
	var event_frames: Array[int] = []
	for i in count:
		_caption.text = "%s   %.2f / %.2fs" % [anim_name,
				minf(float(i) / GIF_FPS, length), length]
		for e in events:
			var ev: Dictionary = e as Dictionary
			if absf(float(i) / GIF_FPS - float(ev.get("time", -1.0))) < 0.5 / GIF_FPS:
				event_frames.append(i)
				_caption.text += "   [%s]" % str(ev.get("name", ""))
		_render.queue_redraw()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img: Image = _viewport.get_texture().get_image()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		if img.save_png(frames_dir.path_join("%03d.png" % i)) != OK:
			_failures.append("保存失败 %s/%03d" % [anim_name, i])
			break
		for _s in TICKS_PER_FRAME:
			_gallery_kernel.tick_once()
	_manifest["actions"][anim_name] = {
		"frames": count, "length": length,
		"source": _source_of(id), "events": events,
		"event_frames": event_frames,
		"frames_dir": ProjectSettings.globalize_path(frames_dir),
	}
	print("[CharV2] %-20s frames=%-3d len=%.2f events=%s" % [
			anim_name, count, length, str(events)])


func _source_of(id: int) -> String:
	return str(_table.source_of(id))


## 196 单位战场：一个 CanvasItem 画全场，测 CPU 姿态求值与绘制命令数。
func _run_crowd() -> void:
	_viewport.size = CROWD_CELL
	_render.position = Vector2.ZERO
	_render.scale = Vector2.ONE
	_caption.visible = false
	_crowd_soa = SoA.new(1024)
	_crowd_kernel = Kernel.new()
	_crowd_kernel.setup(_table, _crowd_soa)
	var walk_id: int = int(_table.action_id("walk"))
	var run_id: int = int(_table.action_id("run"))
	var attack_id: int = int(_table.action_id("attack"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	for i in 196:
		var col: int = i % 28
		var row: int = i / 28
		var x: float = 60.0 + float(col) * 66.0
		var gy: float = 300.0 + float(row) * 96.0
		var act: int = walk_id
		if i % 11 == 0:
			act = attack_id
		elif i % 3 == 0:
			act = run_id
		var u: int = int(_crowd_soa.spawn(x, gy, act, 1.0 if i % 2 == 0 else -1.0,
				0 if i < 32 else (1 if i < 128 else 2),
				rng.randf(), 0.0 if i % 2 == 0 else 1.0))
		_crowd_soa.set_action(u, act, act == attack_id)
		_crowd_soa.speed[u] = 320.0 if act == run_id else 160.0
	_render.kernel = _crowd_kernel
	# 纯 CPU 姿态求值耗时（196 单位 / 固定步）
	for _w in 30:
		_crowd_kernel.tick_once()
	var t0: int = Time.get_ticks_usec()
	for _k in 120:
		_crowd_kernel.tick_once()
	var t1: int = Time.get_ticks_usec()
	# 真实渲染帧：预热后测 60 帧墙钟
	for _w in 5:
		_render.queue_redraw()
		await get_tree().process_frame
	var f0: int = Time.get_ticks_usec()
	for _f in 60:
		for _s in TICKS_PER_FRAME:
			_crowd_kernel.tick_once()
		_render.queue_redraw()
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	var f1: int = Time.get_ticks_usec()
	var img: Image = _viewport.get_texture().get_image()
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	var shot: String = _out_dir.path_join("crowd_196.png")
	var err: Error = img.save_png(shot)
	if err != OK:
		_failures.append("战场截图保存失败")
	_manifest["crowd"] = {
		"units": _crowd_soa.count,
		"kernel_us_per_tick": float(t1 - t0) / 120.0,
		"render_ms_per_frame": float(f1 - f0) / 1000.0 / 60.0,
		"draw_commands_per_frame": _render.debug_draw_calls,
		"canvas_items": 1,
		"shot": ProjectSettings.globalize_path(shot),
	}
	# 1024 单位纯内核压测：远景 LOD 降频后是否仍在线性预算内。
	var big_soa = SoA.new(1024)
	var big_kernel = Kernel.new()
	big_kernel.setup(_table, big_soa)
	for i in 1024:
		var bu: int = int(big_soa.spawn(float(i % 64) * 30.0,
				300.0 + float(i / 64) * 60.0, walk_id,
				1.0, 2, float(i), 0.0))
		big_soa.speed[bu] = 160.0
	for _w in 20:
		big_kernel.tick_once()
	var b0: int = Time.get_ticks_usec()
	for _k in 120:
		big_kernel.tick_once()
	var b1: int = Time.get_ticks_usec()
	_manifest["crowd"]["scale_1024_us_per_tick"] = float(b1 - b0) / 120.0
	_manifest["crowd"]["scale_1024_units"] = big_soa.count
	print("[CharV2] CROWD units=%d kernel=%.1fus/tick frame=%.2fms draws=%d" % [
			_crowd_soa.count, _manifest["crowd"]["kernel_us_per_tick"],
			_manifest["crowd"]["render_ms_per_frame"],
			_render.debug_draw_calls])


func _finish() -> void:
	_manifest["failures"] = _failures
	_manifest["non_finite"] = _table.has_non_finite() if _table != null else true
	const LOOP_ANIMS: Array[String] = ["walk", "run", "v2_walk", "idle",
			"work_hammer", "work_shake", "work_stir"]
	for n in LOOP_ANIMS:
		if _table != null and _table.has_action(n) and _manifest["actions"].has(n):
			_manifest["actions"][n]["loop_closure"] = _table.loop_closure_error(n)
	var f: FileAccess = FileAccess.open(_out_dir.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_manifest, "  "))
		f.close()
	print("[CharV2] DONE out=%s failures=%d" % [
			ProjectSettings.globalize_path(_out_dir), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)
