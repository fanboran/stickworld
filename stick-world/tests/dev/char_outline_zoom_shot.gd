extends Node
## 游戏内 HD-2D 描边缩放验收：原生/0.75×/0.5× 三档连拍。
## 只改相机缩放，不改描边参数；用于检查白环缩小时是否连续。
## 运行：bash tools/dev/shot.sh res://tests/dev/char_outline_zoom_shot.tscn -- \
##   --out=F:/.../temp/anim_review/ingame

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const ZOOMS: Array[float] = [1.0, 0.75, 0.5]
var _out := "res://temp/anim_review/ingame"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	var root: Node = GameRootScene.instantiate()
	add_child(root)
	await get_tree().create_timer(6.0).timeout
	var cam := get_viewport().get_camera_2d()
	var hd: Node = get_tree().root.find_child("HD2DWorld", true, false)
	for z in ZOOMS:
		_set_zoom(cam, hd, z)
		await get_tree().create_timer(0.6).timeout
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var path := _out + "/zoom_%s.png" % str(z).replace(".", "p")
		var err := img.save_png(path)
		# 角色在战场/街景下只有几十像素；另出 3× 最近邻局部图，专看白环
		# 在非原生缩放下是否连续，避免整屏预览把虚线插值成实线。
		var cw := int(img.get_width() * 0.50)
		var ch := int(img.get_height() * 0.20)
		var crop := img.get_region(Rect2i(
				int(img.get_width() * 0.25), int(img.get_height() * 0.78), cw, ch))
		crop.resize(cw * 3, ch * 3, Image.INTERPOLATE_NEAREST)
		var crop_path := _out + "/zoom_%s_crop.png" % str(z).replace(".", "p")
		var crop_err := crop.save_png(crop_path)
		print("[OutlineZoom] zoom=%s err=%d crop_err=%d -> %s" % [
				z, err, crop_err, ProjectSettings.globalize_path(path)])
	print("[OutlineZoom] DONE")
	get_tree().quit(0)


func _set_zoom(cam: Camera2D, hd: Node, z: float) -> void:
	if cam != null:
		var base: float = float(cam.get("base_zoom")) if "base_zoom" in cam else 1.0
		cam.zoom = Vector2(base * z, base * z)
		if "user_zoom" in cam:
			cam.set("user_zoom", z)
	if hd != null and hd.has_method("set_cam_zoom"):
		hd.call("set_cam_zoom", z)
