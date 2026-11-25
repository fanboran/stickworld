extends Node
## 天气雨层验收出图探针（主街/战场，user://shots/）。
##
## 独立挂一张 hd2d_world（无 EnvironmentSystem 组），set_weather 直驱重雨，
## 白昼/夜档各出一张主街雨天图 + 一张战场雨天图——"一眼看出在下雨"的验收基线。
## 运行（带显示；headless 渲染不出画面）：
##   <godot> --path stick-world res://tests/dev/weather_rain_shots.tscn --resolution 1920x1080
## 可选参数（-- 之后）：
##   --mode=street|battle|all   出图范围（默认 all）
## 产物：
##   user://shots/weather_street_rain_day.png
##   user://shots/weather_street_rain_night.png
##   user://shots/weather_battlefield_rain_day.png
## （运行结束打印 user:// 的 Windows 绝对路径，可直接粘进资源管理器）

## 3D 世界场景经 Hd2dAPI 契约取（不跨模块 preload hd2d 内部路径，audit_deps 口径）
const _HD2D_WORLD_SCENE: PackedScene = preload("res://modules/hd2d/api.gd").WORLD_SCENE

## 每张图前静置秒数：雨强度淡入（FADE_RATE=0.9，0→重档约 1.1s）+ 相机/云稳定
const SETTLE_S := 1.8
## 换光照档后的静置秒数（光照切换即时，稍等一帧稳定即可）
const LIGHT_SETTLE_S := 0.6


func _ready() -> void:
	var mode := "all"
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--mode="):
			mode = s.get_slice("=", 1)
	var dir := DirAccess.open("user://")
	DirAccess.make_dir_recursive_absolute("user://shots")
	if dir == null:
		push_warning("[weather_shots] user:// 打不开，截图将失败")
	if mode == "street" or mode == "all":
		await _shoot_street()
	if mode == "battle" or mode == "all":
		await _shoot_battlefield()
	print("[weather_shots] done -> ", ProjectSettings.globalize_path("user://shots/"))
	get_tree().quit(0)


## 主街雨天：白昼一张（重雨）+ 夜档一张（夜间雨与光照叠加不穿帮的验收图）
func _shoot_street() -> void:
	var hd: Node = await _mount(false)
	hd.rain.set_weather("rain", "heavy")
	await _settle(SETTLE_S)
	await _snap("weather_street_rain_day")
	hd.set_light_mode("night")
	await _settle(LIGHT_SETTLE_S)
	await _snap("weather_street_rain_night")
	hd.queue_free()
	await get_tree().process_frame


## 战场雨天：白昼重雨一张（开阔野地无遮雨物，雨丝满屏可读）
func _shoot_battlefield() -> void:
	var hd: Node = await _mount(true)
	hd.rain.set_weather("rain", "heavy")
	await _settle(SETTLE_S)
	await _snap("weather_battlefield_rain_day")
	hd.queue_free()
	await get_tree().process_frame


## 挂一张 hd2d_world（battlefield 注入须在 add_child 前，Hd2dAPI 模式注入口径）；
## 静默常驻分支已点亮白昼全效档，这里不用再碰光照
func _mount(battlefield: bool) -> Node:
	var hd := _HD2D_WORLD_SCENE.instantiate()
	if battlefield:
		hd.set("battlefield", true)
	add_child(hd)
	await get_tree().process_frame
	await get_tree().process_frame
	return hd


## 等 sec 秒（雨淡入/相机稳定）
func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


## 截屏落盘 user://shots/<name>.png 并打印完整绝对路径
func _snap(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := "user://shots/%s.png" % shot_name
	var err := img.save_png(p)
	if err != OK:
		push_error("[weather_shots] 截图失败 %s (err=%d)" % [p, err])
	else:
		print("[weather_shots] %s  %dx%d" % [
				ProjectSettings.globalize_path(p), img.get_width(), img.get_height()])
