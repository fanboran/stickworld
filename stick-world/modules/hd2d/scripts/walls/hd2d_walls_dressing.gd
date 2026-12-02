extends RefCounted
## hd2d_walls_dressing.gd —— 城墙接地收边与墙前/墙后视觉子域
## （hd2d_walls 子域助手）。
##
## 职责：墙脚路缘（城内）/土坡草沿（城外）、墙脚接触影、墙根杂草、
## 墙前灯/旗，以及墙后远郊剪影。墙身/门楼几何留在 hd2d_walls。
##
## 约定：w = 宿主门面（hd2d_world）回引；节点挂城墙根（随布局 relayout
## 整组释放）；灯/旗走既有道具卡出口（街景 placer._spawn_prop），不另造卡。

const WALL_CONTACT_SHADER := preload("res://modules/hd2d/shaders/wall_contact.gdshader")
const WILD_DIR := "res://modules/hd2d/assets/tex/proto_hd2d/wild/"

var w: Node3D = null

## 墙后远郊剪影 / 墙根杂草的昼夜色（远郊压成青灰，夜里只留一条夜蓝）
const SILHOUETTE_DAY := Color(0.52, 0.60, 0.72, 0.55)
const SILHOUETTE_NIGHT := Color(0.07, 0.09, 0.15, 0.70)
const WEED_DAY := Color(0.68, 0.78, 0.52, 1.0)
const WEED_NIGHT := Color(0.16, 0.20, 0.22, 1.0)
const FLAG_RED_DAY := Color(0.55, 0.12, 0.10, 1.0)
const FLAG_RED_NIGHT := Color(0.16, 0.05, 0.06, 1.0)
const FLAG_GOLD_DAY := Color(0.85, 0.68, 0.30, 1.0)
const FLAG_GOLD_NIGHT := Color(0.32, 0.25, 0.11, 1.0)

var _silhouette_mat: StandardMaterial3D = null
var _weed_sprites: Array[Sprite3D] = []
var _flag_mats: Array[StandardMaterial3D] = []   # [红, 金] 成对
var _lantern_mats: Array[StandardMaterial3D] = []
var _wall_lamps: Array[OmniLight3D] = []
var _tuft_tex: Texture2D = null


## 装配（_build_walls 末尾调；root = CityWalls 根）。
func build(root: Node3D, wall_x: float, wall_far_z: float) -> void:
	_silhouette_mat = null
	_weed_sprites.clear()
	_flag_mats.clear()
	_lantern_mats.clear()
	_wall_lamps.clear()
	_tuft_tex = load(WILD_DIR + "grass_tuft.png")
	_build_outskirts(root, wall_far_z)
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * wall_x
		# side = 从墙线指向城内（街心）的方向
		var side: float = -sx
		_add_base_strips(root, x, wall_far_z, side)
		_add_contacts(root, x, wall_far_z, side)
		_add_weeds(root, x, wall_far_z, side)
		_add_tower_dressing(root, x, side)
		_add_flags(root, x, side)
		_add_gate_lamp(root, x, side)


## 昼夜色档：远郊剪影/墙根草/旗帜/门灯（无光照材质/精灵要手动换色）。
func apply_light(mode: String) -> void:
	var night := mode == "night"
	if _silhouette_mat != null and is_instance_valid(_silhouette_mat):
		_silhouette_mat.albedo_color = SILHOUETTE_NIGHT if night else SILHOUETTE_DAY
	var tint: Color = WEED_NIGHT if night else WEED_DAY
	for s: Sprite3D in _weed_sprites:
		if s != null and is_instance_valid(s):
			s.modulate = tint
	for i in range(0, _flag_mats.size(), 2):
		var rm: StandardMaterial3D = _flag_mats[i]
		var gm: StandardMaterial3D = _flag_mats[i + 1]
		if rm != null and is_instance_valid(rm):
			rm.albedo_color = FLAG_RED_NIGHT if night else FLAG_RED_DAY
		if gm != null and is_instance_valid(gm):
			gm.albedo_color = FLAG_GOLD_NIGHT if night else FLAG_GOLD_DAY
	for m: StandardMaterial3D in _lantern_mats:
		if m != null and is_instance_valid(m):
			m.emission_energy_multiplier = 2.2 if night else 0.0
	for l: OmniLight3D in _wall_lamps:
		if l != null and is_instance_valid(l):
			l.light_energy = 1.6 if night else 0.0


# ─────────────────────────────── 墙脚 ────────────────────────────────

## 墙脚路缘/土沿：城内是石板镶边，城外是夯土/草沿，墙脚不再直接切进地面。
## 地面在 z≈1.95 由台面转到路面：后段再按台面/路面拆两截，避免镶边悬空。
func _add_base_strips(root: Node3D, x: float, wall_far_z: float, side: float) -> void:
	var split: float = w.BAND_SIDEWALK.y
	var kerb := _stone_material("band_kerb_stone_128.png", Color(0.82, 0.82, 0.80), 4.0)
	var verge := _stone_material("rammed_earth_128.png", Color(0.58, 0.55, 0.42), 3.0)
	# 城内：墙根镶边（台面段 / 路面段）
	_ground_strip(root, x + side * 1.10, 1.4, wall_far_z, split,
			w.PLAT_H + 0.024, kerb, "WallKerbPlateau")
	_ground_strip(root, x + side * 1.10, 1.4, split, w.GATE_Z0,
			0.024, kerb, "WallKerbFarRoad")
	_ground_strip(root, x + side * 1.10, 1.4, w.GATE_Z1, 19.5,
			0.024, kerb, "WallKerbNear")
	# 城外：墙根夯土/草沿（墙外始终是草地 y=0）
	_ground_strip(root, x - side * 1.00, 1.6, wall_far_z, w.GATE_Z0,
			0.024, verge, "WallVergeFar")
	_ground_strip(root, x - side * 1.00, 1.6, w.GATE_Z1, 19.5,
			0.024, verge, "WallVergeNear")


## 墙脚接触影：贴地窄面，靠墙线最浓、向外渐隐（世界 x 梯度）。
func _add_contacts(root: Node3D, x: float, wall_far_z: float, side: float) -> void:
	var split: float = w.BAND_SIDEWALK.y
	# 城内（宽 2.2）/ 城外（窄 1.4）
	_contact_strip(root, x + side * 1.10, 2.2, wall_far_z, split,
			w.PLAT_H + 0.030, x, side, 2.2, 0.20, "WallContactPlateau")
	_contact_strip(root, x + side * 1.10, 2.2, split, w.GATE_Z0,
			0.030, x, side, 2.2, 0.20, "WallContactFarRoad")
	_contact_strip(root, x + side * 1.10, 2.2, w.GATE_Z1, 19.5,
			0.030, x, side, 2.2, 0.20, "WallContactNear")
	_contact_strip(root, x - side * 0.70, 1.4, wall_far_z, w.GATE_Z0,
			0.030, x, -side, 1.4, 0.16, "WallContactOuterFar")
	_contact_strip(root, x - side * 0.70, 1.4, w.GATE_Z1, 19.5,
			0.030, x, -side, 1.4, 0.16, "WallContactOuterNear")


## 墙根杂草：Sprite3D billboard 草丛（无光照材质，昼夜由 apply_light 换色）。
## 门洞带跳过；后段在台面/路面按 z 找地面高，前段/城外落 y=0。
func _add_weeds(root: Node3D, x: float, wall_far_z: float, side: float) -> void:
	if _tuft_tex == null:
		return
	var split: float = w.BAND_SIDEWALK.y
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261203
	# 城内前段（最显眼）：墙根一条断续草线（外移到墙面之外，避免被墙吃掉）
	var z: float = w.GATE_Z1 + 1.0
	while z < 19.0:
		_tuft(root, x + side * (w.WALL_T * 0.5 + rng.randf_range(0.55, 0.95)),
				z, 0.0, rng)
		z += rng.randf_range(1.3, 2.6)
	# 城内后段（台面段/路面段各按地面高）
	z = wall_far_z + 3.0
	while z < w.GATE_Z0 - 1.5:
		var yy: float = w.PLAT_H if z < split else 0.0
		_tuft(root, x + side * (w.WALL_T * 0.5 + rng.randf_range(0.55, 0.90)),
				z, yy, rng)
		z += rng.randf_range(2.4, 4.0)
	# 城外前段/后段：草地边缘一圈更疏的草
	z = w.GATE_Z1 + 1.5
	while z < 19.0:
		_tuft(root, x - side * (w.WALL_T * 0.5 + rng.randf_range(0.60, 1.05)),
				z, 0.0, rng)
		z += rng.randf_range(1.8, 3.2)
	z = wall_far_z + 4.0
	while z < w.GATE_Z0 - 2.0:
		_tuft(root, x - side * (w.WALL_T * 0.5 + rng.randf_range(0.60, 1.00)),
				z, 0.0, rng)
		z += rng.randf_range(3.0, 4.8)


## 门楼墙脚：塔基前的石板/夯土小月台 + 接触影 + 塔脚杂草，塔不悬空。
func _add_tower_dressing(root: Node3D, x: float, side: float) -> void:
	var tw: float = w.WALL_T + 3.0
	var kerb := _stone_material("band_kerb_stone_128.png", Color(0.82, 0.82, 0.80), 4.0)
	var verge := _stone_material("rammed_earth_128.png", Color(0.58, 0.55, 0.42), 3.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261204
	for tz: float in [w.GATE_Z0 - 1.0, w.GATE_Z1 + 1.0]:
		# 城内塔脚小月台 / 城外土沿
		_ground_strip(root, x + side * (tw * 0.5 + 0.65), 1.2, tz - 1.7, tz + 1.7,
				0.024, kerb, "WallTowerApron")
		_ground_strip(root, x - side * (tw * 0.5 + 0.65), 1.2, tz - 1.7, tz + 1.7,
				0.024, verge, "WallTowerVerge")
		_contact_strip(root, x + side * (tw * 0.5 + 0.95), 1.8, tz - 1.7, tz + 1.7,
				0.030, x, side, 1.8, 0.20, "WallTowerContact")
		# 塔脚丛草：正面一排，压在月台/草沿上
		for i in 5:
			var txx: float = x + side * (tw * 0.5 + rng.randf_range(0.35, 1.05))
			_tuft(root, txx, tz + rng.randf_range(-1.4, 1.4), 0.0, rng)
		for i in 4:
			var txx2: float = x - side * (tw * 0.5 + rng.randf_range(0.35, 1.05))
			_tuft(root, txx2, tz + rng.randf_range(-1.4, 1.4), 0.0, rng)


## 门楼前旗：3D 旗杆 + 红底金条旗面（无光照，昼夜换色），城内/城外各一面。
func _add_flags(root: Node3D, x: float, side: float) -> void:
	_flag(root, x + side * 3.8, 6.0, side)
	_flag(root, x - side * 3.8, 6.0, -side)


func _flag(root: Node3D, px: float, z: float, dir: float) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.22, 0.16, 0.10)
	wood.roughness = 0.85
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.height = 4.6
	cm.top_radius = 0.055
	cm.bottom_radius = 0.075
	cm.radial_segments = 8
	pole.mesh = cm
	pole.position = Vector3(px, 2.3, z)
	pole.material_override = wood
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pole)
	# 旗面：QuadMesh 在 XY 平面，法线朝相机；挂在杆顶一侧
	var red := StandardMaterial3D.new()
	red.albedo_color = FLAG_RED_DAY
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.cull_mode = BaseMaterial3D.CULL_DISABLED
	red.metallic = 0.0
	var cloth := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.8, 1.05)
	cloth.mesh = qm
	cloth.position = Vector3(px + dir * 0.9, 3.95, z)
	cloth.material_override = red
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(cloth)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = FLAG_GOLD_DAY
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.cull_mode = BaseMaterial3D.CULL_DISABLED
	var stripe := MeshInstance3D.new()
	var sm := QuadMesh.new()
	sm.size = Vector2(1.8, 0.16)
	stripe.mesh = sm
	stripe.position = Vector3(px + dir * 0.9, 4.10, z + 0.012)
	stripe.material_override = gold
	stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(stripe)
	# 杆头金球
	var finial := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.09
	sph.height = 0.18
	finial.mesh = sph
	finial.position = Vector3(px, 4.63, z)
	finial.material_override = gold
	finial.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(finial)
	_flag_mats.append(red)
	_flag_mats.append(gold)


## 门楼壁灯与门洞暖光：塔面小灯箱（自发光）+ 门洞内一盏 OmniLight，
## 白天全灭、夜里点亮；灯与墙体同组释放。
func _add_gate_lamp(root: Node3D, x: float, side: float) -> void:
	var tw: float = w.WALL_T + 3.0
	for tz: float in [w.GATE_Z0 - 1.0, w.GATE_Z1 + 1.0]:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.78, 0.45)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.62, 0.28)
		m.emission_energy_multiplier = 0.0
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.28, 0.36, 0.28)
		mi.mesh = bm
		mi.position = Vector3(x + side * (tw * 0.5 + 0.18), 3.2, tz + 1.55)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		_lantern_mats.append(m)
	var l := OmniLight3D.new()
	l.position = Vector3(x, 3.2, (w.GATE_Z0 + w.GATE_Z1) * 0.5)
	l.light_color = Color(1.0, 0.72, 0.45)
	l.light_energy = 0.0
	l.omni_range = 12.0
	l.shadow_enabled = false
	root.add_child(l)
	_wall_lamps.append(l)


# ─────────────────────────────── 墙后剪影 ────────────────────────────────

## 墙后远郊剪影：低层屋顶/树冠/塔尖 matte，立在城墙远端之后；挡住墙外
## 空白天空，给"墙外还有世界"的读法。夜色由 apply_light 换 tint。
func _build_outskirts(root: Node3D, wall_far_z: float) -> void:
	var tex: Texture2D = load(WILD_DIR + "outskirts_silhouette.png")
	if tex == null:
		return
	var h: float = float(tex.get_height()) / 24.0
	var pm := QuadMesh.new()
	pm.size = Vector2(560.0, h)
	var mi := MeshInstance3D.new()
	mi.name = "OutskirtsSilhouette"
	mi.mesh = pm
	mi.position = Vector3(0.0, h * 0.5, wall_far_z - 1.2)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = SILHOUETTE_DAY
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# 纹理 2048px = 85.33 格；quad 560 格 → 平铺 6.56 次（远郊剪影周期足够长）
	m.uv1_scale = Vector3(560.0 / (float(tex.get_width()) / 24.0), 1.0, 1.0)
	mi.material_override = m
	root.add_child(mi)
	_silhouette_mat = m


# ─────────────────────────────── 几何小件 ────────────────────────────────

func _ground_strip(root: Node3D, x: float, width: float, z0: float, z1: float,
		y: float, mat: Material, nm: String) -> void:
	var len := z1 - z0
	if len <= 0.0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, len)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = pm
	mi.position = Vector3(x, y, (z0 + z1) * 0.5)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


func _contact_strip(root: Node3D, x: float, width: float, z0: float, z1: float,
		y: float, wall_x: float, side: float, fade: float, alpha: float,
		nm: String) -> void:
	var len := z1 - z0
	if len <= 0.0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(width, len)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = pm
	mi.position = Vector3(x, y, (z0 + z1) * 0.5)
	var m := ShaderMaterial.new()
	m.shader = WALL_CONTACT_SHADER
	m.set_shader_parameter("contact_color", Color(0.02, 0.02, 0.03, alpha))
	m.set_shader_parameter("wall_x", wall_x)
	m.set_shader_parameter("side", side)
	m.set_shader_parameter("fade", fade)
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


## 一丛草：96px 贴图按 pixel_size=1/48 落位（约 0.64~1.1 格高），底部贴地。
func _tuft(root: Node3D, x: float, z: float, y: float, rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.45, 0.75)
	var px := 1.0 / 48.0
	var sp := Sprite3D.new()
	sp.name = "WallWeed"
	sp.texture = _tuft_tex
	sp.pixel_size = px
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.shaded = false
	sp.double_sided = true
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	sp.modulate = WEED_DAY
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sp.scale = Vector3(s, s, s)
	var h: float = float(_tuft_tex.get_height()) * px * s
	sp.position = Vector3(x + rng.randf_range(-0.18, 0.18), y + h * 0.5,
			z + rng.randf_range(-0.22, 0.22))
	root.add_child(sp)
	_weed_sprites.append(sp)
