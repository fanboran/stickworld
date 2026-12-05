extends Node
## 游戏内 HD-2D 主街景验收：角色 V2 后端接管真实单位后的实机出图。
##
## 与 char_outline_zoom_shot 同款装配（GameRoot），但开启
## CharacterV2API.set_enabled(true)：旧 billboard 同步整条跳过，
## 由 SoA + 姿态表 + 单一 CanvasItem 直接消费真实 StickmanEntity 状态。
##
## 运行：
##   bash tools/dev/shot.sh res://tests/dev/character_v2_ingame.tscn -- \
##     --out=F:/.../temp/anim_review/v2_ingame

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")
const CharacterV2API := preload("res://modules/character/api.gd")

var _out_dir := "res://temp/anim_review/v2_ingame"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))
	# 必须在地图 _process 首次同步前打开；静态开关，不写环境变量
	CharacterV2API.set_enabled(true)
	var root: Node = GameRootScene.instantiate()
	add_child(root)
	await get_tree().create_timer(6.0).timeout
	var layer: Node = get_tree().root.find_child("CharacterV2Layer", true, false)
	if layer == null:
		push_error("[CharV2Ingame] V2 层未挂载")
		get_tree().quit(1)
		return
	print("[CharV2Ingame] V2 层已挂载 units=%d" % int(layer.get("debug_units")))
	for i in 3:
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		var img: Image = get_viewport().get_texture().get_image()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var path: String = _out_dir.path_join("ingame_%02d.png" % i)
		var err: Error = img.save_png(path)
		print("[CharV2Ingame] shot=%d units=%d anim=%s err=%d -> %s" % [
				i, int(layer.get("debug_units")), str(layer.get("debug_anim")),
				err, ProjectSettings.globalize_path(path)])
	print("[CharV2Ingame] DONE")
	get_tree().quit(0)
