extends Node3D
## 静默 3D 出图管线自检（tests/dev 工装，不依赖业务模块/资产）。
##
## 用途：验证 tools/shot_3d.sh 的静默宿主（Windows 不可见桌面 / Linux xvfb-run）与 Godot
## 侧渲染链能真正产出 1920×1080 非空 PNG；业务街景场景尚未落地或正在重构时仍可自检工位。
##
## 参数：--out=<目录>（输出 shot3d_smoke.png；缺省 <工程根>/../temp/shots/smoke3d）
## 由 tools/shot_3d.sh smoke3d 调用；自检不过退出码 1。

const SHOT_NAME := "shot3d_smoke"


func _ready() -> void:
	var out_dir := ""
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--out="):
			out_dir = s.trim_prefix("--out=")
	if out_dir.is_empty():
		out_dir = ProjectSettings.globalize_path("res://").path_join("../temp/shots/smoke3d")
	out_dir = out_dir.replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(out_dir)

	_build_fixed_scene()
	# 等固定几帧让首帧着色器/阴影/后处理就位后再取帧
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		push_error("[shot3d-smoke] 视口纹理为空")
		get_tree().quit(1)
		return
	var path := out_dir.path_join(SHOT_NAME + ".png")
	var err := img.save_png(path)
	if err != OK:
		push_error("[shot3d-smoke] 保存失败 %s (err=%d)" % [path, err])
		get_tree().quit(1)
		return
	print("[shot3d-smoke] saved %s %dx%d" % [path, img.get_width(), img.get_height()])
	get_tree().quit(0)


## 固定机位与场景参数：正交相机看三色几何体+地面+平行光，供出图哈希回归。
func _build_fixed_scene() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.13, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.50, 0.60)
	env.ambient_light_energy = 0.6
	env_node.environment = env
	add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	sun.light_energy = 1.2
	add_child(sun)

	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 6.0
	cam.position = Vector3(0.0, 6.0, 8.0)
	add_child(cam)
	cam.look_at(Vector3.ZERO, Vector3.UP)
	cam.current = true

	_add_mesh(BoxMesh.new(), Vector3.ZERO, Vector3(2.0, 2.0, 2.0), Color(0.85, 0.45, 0.20))
	var sphere := SphereMesh.new()
	_add_mesh(sphere, Vector3(-2.2, 0.0, 0.3), Vector3.ONE, Color(0.25, 0.55, 0.90))
	var capsule := CapsuleMesh.new()
	_add_mesh(capsule, Vector3(2.2, 0.0, -0.3), Vector3.ONE, Color(0.30, 0.80, 0.45))
	var ground := PlaneMesh.new()
	ground.size = Vector2(14.0, 12.0)
	_add_mesh(ground, Vector3(0.0, -1.5, 0.0), Vector3.ONE, Color(0.22, 0.24, 0.28))


func _add_mesh(mesh: Mesh, pos: Vector3, scale_v: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.scale = scale_v
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mi.material_override = mat
	add_child(mi)
