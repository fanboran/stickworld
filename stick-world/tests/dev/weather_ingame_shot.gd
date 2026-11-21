extends Node
## 实机天气截图（真实 GameRoot，不是独立 HD-2D 场景）：
## 验证 EnvironmentSystem 组 → hd2d 雨层轮询 → 全屏雨丝 → 雨声 的正式链路。
## 运行（须带窗）：
##   <godot> --path stick-world res://tests/dev/weather_ingame_shot.tscn --resolution 1920x1080
## 产物：user://shots/weather_ingame.png

const SHOT_DIR := "user://shots"
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	var game_root: Node = GameRootScene.instantiate()
	add_child(game_root)
	# 等新开局地图/经济就绪（最多 60s；HD-2D 首帧烘制比纯 2D 慢）
	var api: Node = null
	for i in 900:
		await get_tree().process_frame
		api = get_tree().get_first_node_in_group("economy_api")
		if api != null and api.is_initialized():
			break
	if api == null or not api.is_initialized():
		print("[WeatherIngame] 经济未初始化（超时）")
		get_tree().quit(1)
		return
	var env: Node = get_tree().get_first_node_in_group("environment_system")
	if env == null or not env.has_method("set_weather"):
		print("[WeatherIngame] EnvironmentSystem 未装配")
		get_tree().quit(1)
		return
	env.set_weather("rain", "heavy")
	# 等雨层淡入（FADE_RATE=0.9 → 重雨约 1.1s）+ 相机稳定
	await get_tree().create_timer(2.2).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "%s/weather_ingame.png" % SHOT_DIR
	var err := img.save_png(path)
	if err != OK:
		print("[WeatherIngame] 截图失败 err=%d" % err)
		get_tree().quit(1)
		return
	print("[WeatherIngame] %s  %dx%d  weather=%s" % [
		ProjectSettings.globalize_path(path), img.get_width(), img.get_height(),
		env.get_weather()])
	get_tree().quit(0)
