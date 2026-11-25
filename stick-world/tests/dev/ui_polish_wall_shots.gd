extends Node
## 成就墙出图（真实 UIRoot + AchievementAPI 静态清单；不依赖 GameRoot 启动链）。
##
## 用途：成就墙当前被图鉴接管（collection 预设冲突）导致游戏内不可达，
## 本工装直接按面板装配路径出图，供布局/质感判读与 before/after 对照。
## 运行（须带窗）：
##   godot --path stick-world --audio-driver Dummy --position -3200,-2000 \
##       --resolution 1920x1080 res://tests/dev/ui_polish_wall_shots.tscn \
##       -- --out F:/VSCode/stickworld/temp/ui-polish/before
## 产物：<out>/20_achievement_wall.png

const UiRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const WallScript: GDScript = preload("res://modules/achievement/ui/achievement_wall_panel.gd")

var _out_dir := ""


func _ready() -> void:
	_out_dir = _parse_out_dir("F:/VSCode/stickworld/temp/ui-polish/shots_wall")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	call_deferred("_run")


func _run() -> void:
	get_window().size = Vector2i(1920, 1080)
	await _frames(4)
	var ui: CanvasLayer = UiRootScene.instantiate()
	add_child(ui)
	await _frames(4)
	var modal: Control = ui.get_node_or_null("ModalOverlay") as Control
	if modal == null:
		push_error("[UIPolishWall] ModalOverlay 缺失")
		get_tree().quit(1)
		return
	# 解锁四枚真实图章做已得/未得对照（公共 API；叙事/通知生产端随装配缺失静默）
	for def_id in ["ach_first_blood", "ach_first_capture", "ach_first_takeover", "ach_townfolk"]:
		AchievementAPI.unlock(def_id)
	await _frames(4)
	var wall: Control = UIKit.full_rect(WallScript, "AchievementWallPanel")
	UIAPI.present_empire_screen(modal, wall)
	await _frames(12)
	await _shot("20_achievement_wall")
	print("[UIPolishWall] done -> %s" % _out_dir)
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
	print("[UIPolishWall] %s (err=%d)" % [path, err])
