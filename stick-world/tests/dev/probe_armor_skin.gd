extends Node2D
## probe_armor_skin.gd —— 装备皮肤 2D 画布对照探针（开发工装，不进 CI）。
##
## 跑法：
##   godot --path stick-world res://tests/dev/probe_armor_skin.tscn
##
## 四档并排（无甲 / 布 / 皮 / 锁子），每档都走真 StickmanRig 的矢量/批渲染
## 链路（工程默认批渲染开；STICK_BATCH_RIG=0 可切矢量路径对照）。
## 产物：res://temp/armor_probe_{batch|vector}.png（1440×520）。

const RIG_SCENE := "res://modules/stick_rig/scenes/stickman_test.tscn"
const SKINS := [
	{"head": 0, "chest": 0, "legs": 0},
	{"head": 1, "chest": 1, "legs": 1},
	{"head": 2, "chest": 2, "legs": 2},
	{"head": 3, "chest": 3, "legs": 3},
]
const LABELS := ["裸 / 民兵", "布", "皮", "锁子"]


func _ready() -> void:
	# 无相机：世界坐标 = 视口像素（默认 root viewport 原点在左上）
	DisplayServer.window_set_size(Vector2i(1400, 640))
	var bg := ColorRect.new()
	bg.size = Vector2(1400, 640)
	bg.position = Vector2(0, 0)
	bg.color = Color(0.10, 0.11, 0.14)
	bg.z_index = -10
	add_child(bg)
	var rigs: Array = []
	for i in SKINS.size():
		var inst: Node2D = load(RIG_SCENE).instantiate()
		inst.set_script(null)
		inst.position = Vector2(210.0 + i * 330.0, 380.0)
		add_child(inst)
		var rig: Node2D = inst.get_node("OutlineGroup/StickmanRig")
		rig.scale = Vector2(2.2, 2.2)
		rig.play("idle")
		rig.apply_equip_skin(SKINS[i])
		rigs.append(rig)
		var l := Label.new()
		l.text = LABELS[i]
		l.position = Vector2(120.0 + i * 330.0, 40.0)
		l.add_theme_font_size_override("font_size", 28)
		l.add_theme_color_override("font_color", Color(1, 1, 1))
		add_child(l)
	# 等动画/批渲染首帧稳定
	await get_tree().create_timer(1.2).timeout
	# 报告各档可见护甲件数（隐藏件不计）
	for i in rigs.size():
		var rig: Node2D = rigs[i]
		var armor: Dictionary = rig.get("_armor")
		var n := 0
		for k in armor:
			if (armor[k]["cont"] as Node2D).visible:
				n += 1
		print("[armor_probe] tier=%d visible=%d" % [i, n])
	var mode := "vector" if OS.get_environment("STICK_BATCH_RIG") == "0" else "batch"
	var out := "res://temp/armor_probe_%s.png" % mode
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://temp"))
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(out)
	print("[armor_probe] -> %s err=%d" % [ProjectSettings.globalize_path(out), err])
	get_tree().quit(0 if err == OK else 1)
