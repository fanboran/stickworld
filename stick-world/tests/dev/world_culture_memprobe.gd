extends Node
## 世界地图渲染内存 / 显存探针（tests/dev 工装）：裸装配一个视图渲染器，定住相机逐帧采样
## 进程常驻内存与渲染显存，跑满 PROBE_FRAMES 帧后输出首末 / 峰值——定位"哪条绘制路径在涨"。
##
## 用法（需真实渲染）：
##   godot --path . --audio-driver Dummy --position -3200,-2000 res://tests/dev/world_culture_memprobe.tscn
## 环境变量门控：
##   PROBE_VIEW     = l3 | l2 | l1（默认 l3）
##   PROBE_REGION   = L2 地区 label（l2 用，默认 13）
##   PROBE_ZOOM     = 相对整图适配 zoom 的倍率（默认 3.2）
##   PROBE_POLITICAL= 0 | 1（政治层开 / 关，默认 0）
##   PROBE_FRAMES   = 采样帧数（默认 240）
##   PROBE_EVERY    = 每 N 帧打一行采样（默认 30）
## 输出：PROBE 行（frame / static MB / vram MB / objects / nodes）+ 末行 PROBE_SUMMARY。

const SM_BASE := "res://config/strategic_map"
var _vp: Vector2


func _ready() -> void:
	var env := func(key: String, def: String) -> String:
		var v := OS.get_environment(key)
		return v if not v.is_empty() else def
	var frames := int(env.call("PROBE_FRAMES", "240"))
	var every := maxi(1, int(env.call("PROBE_EVERY", "30")))
	var political: bool = str(env.call("PROBE_POLITICAL", "0")) == "1"
	var zoom_mul := float(env.call("PROBE_ZOOM", "3.2"))
	_vp = get_viewport().get_visible_rect().size
	print("DRIVER ", RenderingServer.get_current_rendering_driver_name(), " view=", env.call("PROBE_VIEW", "l3"),
			" zoom=x", zoom_mul, " political=", political)

	var cam := MapCamera.new()
	cam.drag_enabled = false
	cam.zoom_enabled = false
	add_child(cam)
	var renderer: Node2D = null
	var center := Vector2.ZERO
	var fit := 1.0
	match env.call("PROBE_VIEW", "l3"):
		"l2":
			var rid := "region_%03d" % int(env.call("PROBE_REGION", "13"))
			var dir := SM_BASE + "/l2_packs/" + rid
			var data := L2WorldData.load_from(dir + "/l2_world.json", dir)
			renderer = L2MapRenderer.new()
			add_child(renderer)
			cam.target = renderer
			renderer.set_camera(cam)
			renderer.set_data(data)
			var ctx := Vector2(data.context_size)
			center = ctx * 0.5
			fit = minf(_vp.x / ctx.x, _vp.y / ctx.y)
		"l1":
			var data := L1WorldData.load_from(SM_BASE + "/l1_world.json", SM_BASE)
			renderer = MapRenderer.new()
			add_child(renderer)
			cam.target = renderer
			renderer.set_camera(cam)
			renderer.set_data(data)
			var ctx := Vector2(data.context_size)
			center = ctx * 0.5
			fit = minf(_vp.x / ctx.x, _vp.y / ctx.y)
		_:
			var data := L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
			renderer = L3MapRenderer.new()
			add_child(renderer)
			cam.target = renderer
			renderer.set_camera(cam)
			renderer.set_data(data)
			center = Vector2(data.size, data.size) * 0.5
			fit = (_vp.y - 128.0) / float(data.size)
	for layer in [MapModeManager.Layer.POLITICAL, MapModeManager.Layer.CITY,
			MapModeManager.Layer.TRAFFIC, MapModeManager.Layer.RESOURCE]:
		MapModeManager.set_layer_on(layer, political and layer == MapModeManager.Layer.POLITICAL)
		renderer.set_layer_on(layer, political and layer == MapModeManager.Layer.POLITICAL)
	# 等风格化底图 + 政治层就绪（各 600 帧上限）
	for i in 600:
		WorldStyle.poll()
		var fill_ok: bool = not political or renderer.get("_political_fill_meshes").is_empty() == false
		if (WorldStyle.is_ready() or WorldStyle.state() == WorldStyle.State.FAILED) and fill_ok:
			break
		await get_tree().process_frame
	cam.set_zoom(fit * zoom_mul)
	cam.set_offset(_vp * 0.5 - center * fit * zoom_mul)

	var first := _sample()
	var peak_static: int = first[0]
	var peak_vram: int = first[1]
	var last := first
	for f in frames:
		await get_tree().process_frame
		last = _sample()
		peak_static = maxi(peak_static, last[0])
		peak_vram = maxi(peak_vram, last[1])
		if (f + 1) % every == 0:
			print("PROBE frame=%d static=%dMB vram=%dMB orphans=%d" % [f + 1, last[0], last[1], last[2]])
	print("PROBE_SUMMARY style=%s static_first=%dMB static_last=%dMB static_peak=%dMB "
			% [WorldStyle.state(), first[0], last[0], peak_static]
			+ "vram_first=%dMB vram_last=%dMB vram_peak=%dMB orphans=%d"
			% [first[1], last[1], peak_vram, last[2]])
	get_tree().quit()


## (进程常驻内存 MB, 渲染显存 MB, 孤儿节点数)
func _sample() -> Array:
	return [
		int(OS.get_static_memory_usage() / 1048576.0),
		int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0),
		int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	]
