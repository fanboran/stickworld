extends RefCounted
## hd2d_walls_dressing.gd —— 城墙接地收边子域（hd2d_walls 子域助手）。
##
## 职责只有两件：墙脚**地面材质过渡**（城内石板镶边 / 城外夯土沿）与墙脚
## **接触影**。墙身/垛口/塔的几何留在 hd2d_walls / hd2d_walls_towers。
##
## 口径（创始人 2026-12-02 指正）：城墙不是长草的地方——全图没有 3D 草，
## 只在墙根摆草丛既违和又难看；墙脚只用"石板/夯土"两种地面材质收边，
## 不摆任何草簇/旗帜/灯箱/远郊剪影。城外远景交给城郊原野层（hd2d_wild_backdrop 城市分支），
## 墙前不摆街具。
##
## 约定：w = 宿主门面（hd2d_world）回引；节点挂城墙根（随布局 relayout
## 整组释放）。

const WALL_CONTACT_SHADER := preload("res://modules/hd2d/shaders/wall_contact.gdshader")

var w: Node3D = null


## 装配（_build_walls 末尾调；root = CityWalls 根）。只铺墙脚两条材质带 + 接触影。
## front_z = 城门界线（门塔前脸 z）：收边随墙在此收头，门前的出城土路不压墙脚带。
func build(root: Node3D, wall_x: float, wall_far_z: float, front_z: float) -> void:
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * wall_x
		# side = 从墙线指向城内（街心）的方向
		var side: float = -sx
		_add_base_strips(root, x, wall_far_z, front_z, side)
		_add_contacts(root, x, wall_far_z, front_z, side)


# ─────────────────────────────── 墙脚 ────────────────────────────────

## 墙脚材质带：城内石板镶边、城外夯土沿。侧墙从后墙跑到城门（front_z）；
## 城内段先沿台面（z≤前排楼线）再落到街面，两段各自贴地。
func _add_base_strips(root: Node3D, x: float, wall_far_z: float, front_z: float,
		side: float) -> void:
	var half_t: float = w.WALL_T * 0.5
	var inner_face: float = x + side * half_t
	var outer_face: float = x - side * half_t
	var kerb := _stone_material("band_kerb_stone_128.png", Color(0.82, 0.82, 0.80), 4.0)
	var verge := _stone_material("rammed_earth_128.png", Color(0.58, 0.55, 0.42), 3.0)
	# 城内：后段落在台面标高，前段（前排楼线→街沿）落到街面
	_ground_strip(root, inner_face + side * 0.70, 1.4, wall_far_z, 0.4,
			w.PLAT_H + 0.024, kerb, "WallKerbBack")
	_ground_strip(root, inner_face + side * 0.70, 1.4, 0.4, front_z,
			0.024, kerb, "WallKerbFront")
	# 城外：墙根夯土沿（街面标高）
	_ground_strip(root, outer_face - side * 0.80, 1.6, wall_far_z, front_z,
			0.024, verge, "WallVerge")


## 墙脚接触影：贴地窄面，靠墙线最浓、向外渐隐（世界 x 梯度）。
func _add_contacts(root: Node3D, x: float, wall_far_z: float, front_z: float,
		side: float) -> void:
	var half_t: float = w.WALL_T * 0.5
	var inner_face: float = x + side * half_t
	var outer_face: float = x - side * half_t
	# 城内：台面段 + 街面段；城外一条
	_contact_strip(root, inner_face + side * 1.10, 2.2, wall_far_z, 0.4,
			w.PLAT_H + 0.030, inner_face, side, 2.2, 0.20, "WallContactInnerBack")
	_contact_strip(root, inner_face + side * 1.10, 2.2, 0.4, front_z,
			0.030, inner_face, side, 2.2, 0.20, "WallContactInnerFront")
	_contact_strip(root, outer_face - side * 0.70, 1.4, wall_far_z, front_z,
			0.030, outer_face, -side, 1.4, 0.16, "WallContactOuter")


# ─────────────────────────────── 几何小件 ────────────────────────────────

## 条带几何件按远场剖面铺（远场段逐格斜面，见 hd2d_far_field.planes）；件名 = nm，
## 远场拆出的额外件带 _ff 序号（由远及近递增，最近的一件保留本名）
func _name_pieces(nm: String, pieces: Array[MeshInstance3D]) -> void:
	for i in pieces.size():
		pieces[i].name = nm if i == pieces.size() - 1 else nm + "_ff%d" % i


func _ground_strip(root: Node3D, x: float, width: float, z0: float, z1: float,
		y: float, mat: Material, nm: String) -> void:
	if z1 - z0 <= 0.0:
		return
	var pieces: Array[MeshInstance3D] = w.far_field.planes(x, width, z0, z1, y)
	_name_pieces(nm, pieces)
	for mi: MeshInstance3D in pieces:
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)


func _contact_strip(root: Node3D, x: float, width: float, z0: float, z1: float,
		y: float, wall_x: float, side: float, fade: float, alpha: float,
		nm: String) -> void:
	if z1 - z0 <= 0.0:
		return
	var m := ShaderMaterial.new()
	m.shader = WALL_CONTACT_SHADER
	m.set_shader_parameter("contact_color", Color(0.02, 0.02, 0.03, alpha))
	m.set_shader_parameter("wall_x", wall_x)
	m.set_shader_parameter("side", side)
	m.set_shader_parameter("fade", fade)
	var pieces: Array[MeshInstance3D] = w.far_field.planes(x, width, z0, z1, y)
	_name_pieces(nm, pieces)
	for mi: MeshInstance3D in pieces:
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)


func _stone_material(tex_name: String, tint: Color, tile: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var tex: Texture2D = w._tex_abs(w._temp + w.GROUND_DIR + tex_name)
	if tex != null:
		m.albedo_texture = tex
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / tile
	m.albedo_color = tint
	m.roughness = 0.95
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m
