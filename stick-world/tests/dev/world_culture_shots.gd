extends Node
## 世界地图风格化与文化视觉截图工装（tests/dev 工装，三视图裸渲染器装配 + 旗帜/种族图组）。
##
## 用法（需真实渲染，不能 headless；窗口摆到屏外）：
##   godot --path . --audio-driver Dummy --position -3200,-2000 \
##         res://tests/dev/world_culture_shots.tscn
## 环境变量门控（全部可选）：
##   WC_GROUP = map | flags | races | all（默认 map）——拍哪一组
##   WC_OUT   = 输出目录（默认 res://temp/world-culture，gitignored）
##   WC_TAG   = 文件名前缀（base / after …，默认 shot）——改前改后对拍不互相覆盖
##   WC_ZOOM  = L3 特写倍率（相对 fit；默认 3.2）
## 产物：WC_OUT/<TAG>_l3_terrain_fit.png / _l3_political_fit.png / _l3_<region>_*.png /
##       _l2_<region>_*.png / _l1_<pack>_<layer>.png / _flags.png / _races.png
##
## 装配口径与 r8_feedback_capture 同款：裸渲染器 + 裸 MapCamera（禁拖拽缩放），
## 不经控制器/HUD——只看地图本体。层开关直接写 MapModeManager 静态表再喂渲染器。

const SM_BASE := "res://config/strategic_map"
const WAIT_FRAMES := 900  # 异步解码等待上限（帧）
## L3 特写地区（覆盖全部群系：极地/高山/炎热/森林/荒漠/干草原/群岛/温带平原）
const REGIONS := [1, 4, 6, 7, 8, 10, 11, 13]

var _vp_size: Vector2
var _out_dir := "res://temp/world-culture"
var _tag := "shot"
var _zoom_mul := 3.2


func _ready() -> void:
	# 交付口径 = 1920×1080 实像素截图：窗口摆屏外后 OS 可能把它夹到较小尺寸（实测 1280×720），
	# 这里显式钉回项目基准分辨率并等一帧让视口跟上（WC_SHOT_W/H 可覆盖）
	var w := OS.get_environment("WC_SHOT_W")
	var h := OS.get_environment("WC_SHOT_H")
	var want := Vector2i(1920 if w.is_empty() else int(w), 1080 if h.is_empty() else int(h))
	DisplayServer.window_set_size(want)
	await get_tree().process_frame
	await get_tree().process_frame
	_vp_size = get_viewport().get_visible_rect().size
	var env := OS.get_environment("WC_OUT")
	if not env.is_empty():
		_out_dir = env
	env = OS.get_environment("WC_TAG")
	if not env.is_empty():
		_tag = env
	env = OS.get_environment("WC_ZOOM")
	if not env.is_empty():
		_zoom_mul = float(env)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	print("DRIVER ", RenderingServer.get_current_rendering_driver_name(),
			" vp=", _vp_size, " out=", _out_dir, " tag=", _tag)
	var group := OS.get_environment("WC_GROUP")
	if group.is_empty():
		group = "map"
	match group:
		"map":
			await _shot_maps()
		"flags":
			await _shot_flags()
		"races":
			await _shot_races()
		"all":
			await _shot_maps()
			await _shot_flags()
			await _shot_races()
	print("WC_SHOTS_DONE")
	get_tree().quit()


# ══════════════════════════ 地图组 ══════════════════════════

func _shot_maps() -> void:
	await _shot_l3()
	await _shot_l2()
	await _shot_l1()


## L3：地形/政治 × 整图适配 + 各群系地区特写
func _shot_l3() -> void:
	var data := L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	var renderer := L3MapRenderer.new()
	add_child(renderer)
	var cam := _make_camera(renderer)
	renderer.set_data(data)
	var fit := (_vp_size.y - 128.0) / float(data.size)
	var center := Vector2(data.size, data.size) * 0.5
	# 地形层（政治关）：等底图异步解码
	_renderer_set_layers(renderer, [])
	await _wait_until(func() -> bool:
		return WorldStyle.is_ready() or WorldStyle.state() == WorldStyle.State.FAILED)
	await _hold(10)
	_place(cam, fit, center)
	await _hold(8)
	await _capture("l3_terrain_fit")
	for rl in REGIONS:
		_place(cam, fit * _zoom_mul, _region_center(data, rl))
		await _hold(8)
		await _capture("l3_r%03d_terrain" % rl)
	# 政治层：等矢量 fill 就绪
	_renderer_set_layers(renderer, [MapModeManager.Layer.POLITICAL])
	await _wait_until(func() -> bool:
		return not renderer._political_fill_meshes.is_empty() 			or renderer._political_layer != null)
	await _hold(10)
	_place(cam, fit, center)
	await _hold(8)
	await _capture("l3_political_fit")
	for rl in REGIONS:
		_place(cam, fit * _zoom_mul, _region_center(data, rl))
		await _hold(8)
		await _capture("l3_r%03d_political" % rl)
	_apply_layers([MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY])
	await _teardown([renderer, cam])


## L2：各地区地形/政治（控制器默认视角 = 适配 × 1.75）
func _shot_l2() -> void:
	for rl in REGIONS:
		var rid := "region_%03d" % rl
		var dir := SM_BASE + "/l2_packs/" + rid
		var data := L2WorldData.load_from(dir + "/l2_world.json", dir)
		var renderer := L2MapRenderer.new()
		add_child(renderer)
		var cam := _make_camera(renderer)
		renderer.set_data(data)
		_renderer_set_layers(renderer, [])
		await _wait_until(func() -> bool:
			return WorldStyle.is_ready() or WorldStyle.state() == WorldStyle.State.FAILED)
		var ctx := Vector2(float(data.context_size.x), float(data.context_size.y))
		var fit: float = minf(_vp_size.x / ctx.x, _vp_size.y / ctx.y) * 0.92
		await _hold(10)
		_place(cam, fit, ctx * 0.5)
		await _hold(8)
		await _capture("l2_r%03d_terrain" % rl)
		_renderer_set_layers(renderer, [MapModeManager.Layer.POLITICAL])
		await _wait_until(func() -> bool:
			return not renderer._political_fill_meshes.is_empty() 				or renderer._political_layer != null)
		await _hold(8)
		_place(cam, fit, ctx * 0.5)
		await _hold(8)
		await _capture("l2_r%03d_political" % rl)
		_apply_layers([MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY])
		await _teardown([renderer, cam])


## L1：出生包 + 两个异群系包，地形/政治+城市两档
func _shot_l1() -> void:
	var packs := {"spawn": SM_BASE + "/l1_world.json", "002": SM_BASE + "/l1_packs/l1_002/l1_world.json"}
	for key in packs:
		var path: String = packs[key]
		var data := L1WorldData.load_from(path, path.get_base_dir())
		var renderer := MapRenderer.new()
		add_child(renderer)
		var cam := _make_camera(renderer)
		renderer.set_data(data)
		_renderer_set_layers(renderer, [])
		await _wait_until(func(): return renderer._base_tex != null)
		var ctx := Vector2(float(data.context_size.x), float(data.context_size.y))
		var fit: float = minf(_vp_size.x / ctx.x, _vp_size.y / ctx.y) * 0.92
		await _hold(10)
		_place(cam, fit, ctx * 0.5)
		await _hold(8)
		await _capture("l1_%s_terrain" % key)
		_renderer_set_layers(renderer, [MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY])
		await _hold(12)
		await _capture("l1_%s_political" % key)
		_apply_layers([MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY])
		await _teardown([renderer, cam])


func _region_center(data: L3WorldData, label: int) -> Vector2:
	for r in data.regions:
		if int(r.get("label", 0)) != label:
			continue
		var c: Variant = r.get("centroid", null)
		if c is Array and (c as Array).size() >= 2:
			# 地区质心 = 2048 级 [x, y]（l3_world.json；运行时 l3_map_renderer 同序）→ 8192 级 [x, y]
			return Vector2(float(c[0]), float(c[1])) * (float(data.size) / 2048.0)
	return Vector2(data.size, data.size) * 0.5


# ══════════════════════════ 旗帜 / 种族图组（交付 2/3 的图板；运行时加载，缺板即跳过） ══════════════════════════
## 图板 = tests/dev 下的自绘 Control（旗帜：world_culture_flag_board.gd；种族：world_culture_race_lineup.gd）。
## 运行时 load 而非 preload：板未实现时地图组照常可拍，工装不被未完工子板卡死。

func _shot_flags() -> void:
	await _shot_board("res://tests/dev/world_culture_flag_board.gd", "flags")


func _shot_races() -> void:
	await _shot_board("res://tests/dev/world_culture_race_lineup.gd", "races")


func _shot_board(path: String, shot_name: String) -> void:
	if not ResourceLoader.exists(path):
		push_warning("WC_SHOTS board missing, skip: " + path)
		return
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		push_warning("WC_SHOTS board not instantiable, skip: " + path)
		return
	var host: Node
	if script.get_instance_base_type() == "Control":
		# 代码建全屏 UI 的合规出口（脚本 new() 出来的 Control 没有 anchor，尺寸为零、静默不可见）
		host = UIKit.full_rect(script, "Board")
	else:
		host = script.new()
	add_child(host)
	# 图板自带的就绪协程（等纹理/字体/3D 视口就绪）；没有就直接拍
	if host.has_method("ready_board"):
		await host.ready_board()
	await _hold(6)
	await _capture(shot_name)
	host.queue_free()
	await _hold(2)


# ══════════════════════════ 公共件 ══════════════════════════

func _make_camera(renderer: Node2D) -> MapCamera:
	var cam := MapCamera.new()
	cam.drag_enabled = false
	cam.zoom_enabled = false
	add_child(cam)
	cam.target = renderer
	renderer.set_camera(cam)
	return cam


## 把地图点 center 摆到屏幕中心（screen = offset + map × zoom）
func _place(cam: MapCamera, zoom: float, center: Vector2) -> void:
	cam.set_zoom(zoom)
	cam.set_offset(_vp_size * 0.5 - center * zoom)


func _capture(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path("%s/%s_%s.png" % [_out_dir, _tag, shot_name])
	img.save_png(path)
	print("SHOT ", shot_name, " ", img.get_size(), " -> ", path)


## 应用层开关预设（未列出的层全关；全局静态表）
func _apply_layers(on_layers: Array) -> void:
	for layer in [MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY,
			MapModeManager.Layer.TRAFFIC, MapModeManager.Layer.RESOURCE]:
		MapModeManager.set_layer_on(layer, on_layers.has(layer))


## 层开关喂给裸渲染器：裸装配没有 MapModeManager 实例，静态表变化不会经 layer_toggled
## 触达渲染器——必须显式 set_layer_on（控制器在真实链路里替我们做这步）+ 强制重绘
func _renderer_set_layers(renderer: Node2D, on_layers: Array) -> void:
	_apply_layers(on_layers)
	for layer in [MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY,
			MapModeManager.Layer.TRAFFIC, MapModeManager.Layer.RESOURCE]:
		renderer.set_layer_on(layer, on_layers.has(layer))
	renderer.queue_redraw()


func _wait_until(cond: Callable) -> void:
	for i in WAIT_FRAMES:
		if cond.call():
			return
		await get_tree().process_frame
	push_warning("WC_SHOTS wait timeout")


func _hold(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _teardown(nodes: Array) -> void:
	for n in nodes:
		n.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
