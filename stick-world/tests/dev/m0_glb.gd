extends Node3D
## 读外部 GLB，直接对照 Blender 源网格，避免误用编辑器旧导入缓存。
const HouseProbe := preload("res://tests/dev/m0_house_probe.gd")
var _rooms: Array[HouseProbe] = []
var _width := 0.0
var _height := 0.0
var _depth := 0.0


func _ready() -> void:
	var folder := ProjectSettings.globalize_path("res://../temp/m0_mesh")
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			folder = arg.trim_prefix("--models=")
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	var records = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("buildings.json")))
	if not records is Array or records.is_empty():
		_fail("建筑清单缺失或为空")
		return
	var failed := PackedStringArray()
	for item in records:
		if not _place(folder, item):
			failed.append(item.file)
	if not failed.is_empty():
		_fail("网格、变换或材质不符 %s" % ", ".join(failed))
		return
	if not _rooms.is_empty():
		await get_tree().physics_frame
		await get_tree().physics_frame
		for probe in _rooms:
			if not probe.check():
				_fail("住宅通行校验失败")
				return
	if not out.is_empty():
		var camera := _light_stage()
		if "--cutaway" in OS.get_cmdline_user_args():
			for probe in _rooms:
				probe.cutaway()
			var target := Vector3((_width - 0.6) / 2, 0.9, -_depth / 2)
			camera.position = target + Vector3(3, 24, 13)
			camera.look_at(target)
			camera.size = maxf(camera.size, _depth + 2.0)
		for i in 5:
			await RenderingServer.frame_post_draw
		var frame := get_viewport().get_texture().get_image()
		if frame == null or frame.save_png(out.path_join("gallery.png")) != OK:
			_fail("画廊截图失败")
			return
	print("[glb] verified=", records.size())
	get_tree().quit()


func _fail(message: String) -> void:
	push_error(message)
	get_tree().quit(1)


func _place(folder: String, item: Dictionary) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(folder.path_join(item.file), state) != OK:
		return false
	var root := doc.generate_scene(state) as Node3D
	if root == null:
		return false
	add_child(root)
	var nodes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		nodes.append(root)
	if nodes.size() != 1:
		return false
	var model := nodes[0] as MeshInstance3D
	if not model.global_transform.is_equal_approx(Transform3D.IDENTITY):
		return false
	var bounds := model.get_aabb()
	for axis in 3:
		if absf(bounds.position[axis] - item.minimum[axis]) > 0.001 or absf(bounds.end[axis] - item.maximum[axis]) > 0.001:
			return false
	var mesh := model.mesh
	var triangles := 0
	for surface in mesh.get_surface_count():
		if mesh.surface_get_material(surface) == null:
			return false
		var indices: PackedInt32Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX]
		triangles += int(indices.size() / 3.0)
	print("[glb] ", item.file, " size=", bounds.size, " tris=", triangles, " materials=", mesh.get_surface_count())
	if triangles != int(item.triangles) or mesh.get_surface_count() != int(item.materials):
		return false
	root.position = Vector3(_width - bounds.position.x, -bounds.position.y, -bounds.end.z)
	if item.has("room"):
		_rooms.append(HouseProbe.new(model, item.room))
	_width += bounds.size.x + 0.6
	_height = maxf(_height, bounds.size.y)
	_depth = maxf(_depth, bounds.size.z)
	return true


func _light_stage() -> Camera3D:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("bfced8")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d4e1f5")
	env.ambient_light_energy = 0.65
	var key := DirectionalLight3D.new()
	add_child(key)
	key.rotation_degrees = Vector3(-44, -36, 0)
	key.light_color = Color("ffead1")
	key.light_energy = 1.45
	key.shadow_enabled = true
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	floor_mesh.scale = Vector3.ONE * (_width + _depth + 15)
	var ground := StandardMaterial3D.new()
	ground.albedo_color = Color("abb0a7")
	floor_mesh.material_override = ground
	add_child(floor_mesh)
	var camera := Camera3D.new()
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var viewport := get_viewport().get_visible_rect().size
	camera.size = maxf(_height + _depth * 0.4, (_width + _depth * 0.3) * viewport.y / viewport.x) * 1.08
	add_child(camera)
	var target := Vector3((_width - 0.6) / 2, _height * 0.44, -_depth / 2)
	camera.position = target + Vector3(5, 8, 25)
	camera.look_at(target)
	return camera
