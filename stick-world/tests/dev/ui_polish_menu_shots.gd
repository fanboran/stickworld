extends Node
## 全界面质感审计出图（菜单域）—— 真实主菜单 + 常驻加载层，1920×1080。
##
## 用途：发行级观感审计的 before/after 基线；后续打磨同脚本复跑即可对照。
## 运行（须带窗；静音 + 屏幕外，防抢焦点）：
##   godot --path stick-world --audio-driver Dummy --position -3200,-2000 \
##       --resolution 1920x1080 res://tests/dev/ui_polish_menu_shots.tscn \
##       -- --out F:/VSCode/stickworld/temp/ui-polish/before
## 产物：<out>/01_main_menu.png · 02_loading.png

const _MenuScene: PackedScene = preload("res://modules/ui_global/scenes/menus/main_menu.tscn")
const _LoadingOverlayScript: GDScript = preload("res://modules/ui_global/scripts/overlays/world_loading_overlay.gd")

var _out_dir := ""


func _ready() -> void:
	_out_dir = _parse_out_dir("F:/VSCode/stickworld/temp/ui-polish/shots_menu")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run")


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	var menu: Control = _MenuScene.instantiate()
	add_child(menu)
	# 标题入场 0.7s + 呼吸首拍稳定（90 帧）
	await _frames(90)
	await _shot("01_main_menu")
	menu.queue_free()
	await _frames(4)
	# 常驻加载层（游戏内真加载屏；主菜单跳板期同一块层）
	var layer := CanvasLayer.new()
	layer.name = "ShotLoadingLayer"
	layer.layer = LayerOrder.BOOT_LOADING
	add_child(layer)
	var overlay: Control = _LoadingOverlayScript.new()
	overlay.name = "WorldLoadingOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(overlay)
	await _frames(3)
	overlay.call("show_loading", "正在生成地块…", 0.62, 0.35)
	await _frames(6)
	await _shot("02_loading")
	print("[UIPolishMenuShots] done -> %s" % _out_dir)
	get_tree().quit(0)


func _parse_out_dir(fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--out" and i + 1 < args.size():
			return args[i + 1]
	return fallback


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(tag: String) -> void:
	await _frames(2)
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out_dir, tag]
	var err := img.save_png(path)
	print("[UIPolishMenuShots] %s (err=%d)" % [path, err])
