extends RefCounted
## 攻城远景层 —— 天地空气感装配（纯静态）：远山剪影 ×2 + 地平线雾带 +
## 草地远景压暗 + 夯土战道。全部挂地图 `_hd`（3D 侧），布阵带之外不遮角色。
##
## 地面贴图经地图 `_tex_abs` 检索链（temp 优先回 res 镜像；ground_tiles 库），
## 缺失回纯色 tint 兜底。落位换算走 Hd2dPlacement（投影契约）。

## 远景色板（山青灰、雾白）
const HILL_FAR := Color(0.42, 0.48, 0.55)
const HILL_NEAR := Color(0.35, 0.42, 0.48)
const FOG := Color(0.80, 0.84, 0.88)

## 材质缓存（同键共用；进程级纯派生）
static var _mat_cache: Dictionary = {}


## 纯色材质（unshaded = 剪影/雾不受光照；本地副本——器械侧的同名函数在
## siege_visuals，跨文件共用需公共底座，此处独立缓存避免循环 preload）
static func flat_mat(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var key: String = "hz_flat_%s_%d" % [color.to_html(), int(unshaded)]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_cache[key] = m
	return _mat_cache[key]


## 画布 px → 世界格（投影契约唯一出口 Hd2dPlacement.to_3d；y=0 踩地）
static func px_to_world(x_px: float, y_px: float) -> Vector3:
	return Hd2dPlacement.to_3d(Vector2(x_px, y_px))


## 地面贴图材质（ground_tiles 库；hd 供 _tex_abs 检索链——temp 优先回 res 副本）
static func ground_mat(tile: String, hd: Node, tint: Color = Color(1, 1, 1)) -> StandardMaterial3D:
	var key: String = "ground_" + tile
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		var tex: Texture2D = null
		if hd != null and hd.has_method("_tex_abs"):
			tex = hd.call("_tex_abs", String(hd.get("_temp")) + "ground_tiles/" + tile)
		if tex != null:
			m.albedo_texture = tex
		m.albedo_color = tint
		m.roughness = 0.95
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		_mat_cache[key] = m
	return _mat_cache[key]


## 雾带材质（垂直渐变：底浓顶透；unshaded）
static func fog_mat() -> StandardMaterial3D:
	if not _mat_cache.has("fog"):
		var g := Gradient.new()
		g.colors = PackedColorArray([Color(FOG, 0.0), Color(FOG, 0.75)])
		g.offsets = PackedFloat32Array([0.0, 1.0])
		var gt := GradientTexture2D.new()
		gt.gradient = g
		gt.fill_from = Vector2(0.5, 0.0)   # 底 → 顶
		gt.fill_to = Vector2(0.5, 1.0)
		var m := StandardMaterial3D.new()
		m.albedo_texture = gt
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_cache["fog"] = m
	return _mat_cache["fog"]


## 远景色板（空气感：山青灰、雾白）

# ─────────────────────────────── 远景层（天地空气感）────────────────────────────────

## 远景 dressing（治"天地硬切"）：远山剪影 ×2 层（错深错高）+ 地平线雾带
## （渐变竖面）+ 草地远景压暗带。全部挂在地面远端（z<0 侧），单位带之外。
static func build_horizon_dressing(hd: Node) -> Node3D:
	var root := Node3D.new()
	root.name = "HorizonDressing"
	hd.add_child(root)
	root.position = Vector3.ZERO
	# 远山剪影两层：错落盒拼山脊线（unshaded 青灰，越远越浅）
	var layers := [
		{"z": -18.0, "mat": flat_mat(HILL_FAR, true), "base": 2.4},
		{"z": -11.0, "mat": flat_mat(HILL_NEAR, true), "base": 1.4},
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125
	for layer in layers:
		var x: float = -70.0
		while x < 100.0:
			var w: float = rng.randf_range(26.0, 44.0)
			var h: float = rng.randf_range(float(layer["base"]), float(layer["base"]) + 3.0)
			var mi := MeshInstance3D.new()
			mi.name = "Hill_%.0f" % x
			var bm := BoxMesh.new()
			bm.size = Vector3(w, h, 1.0)
			mi.mesh = bm
			mi.position = Vector3(x + w * 0.5, h * 0.5 - 0.5, float(layer["z"]))
			mi.material_override = layer["mat"]
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)
			x += w * rng.randf_range(0.55, 0.85)
	# 地平线雾带（竖面渐变：底浓顶透，盖住山脚与草地远端的接缝）
	var fog := MeshInstance3D.new()
	fog.name = "FogBand"
	var fpm := PlaneMesh.new()
	fpm.size = Vector2(260.0, 26.0)
	fog.mesh = fpm
	fog.position = Vector3(20.0, 8.0, -12.0)
	fog.rotation = Vector3(deg_to_rad(-90), 0, 0)
	fog.material_override = fog_mat()
	fog.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fog)
	# 草地远景压暗带（贴地半透明深面：z 0~14 远端，单位带之外）
	var shade := MeshInstance3D.new()
	shade.name = "FarShade"
	var spm := PlaneMesh.new()
	spm.size = Vector2(260.0, 15.0)
	shade.mesh = spm
	shade.position = Vector3(20.0, 0.04, 7.0)
	var shm := StandardMaterial3D.new()
	shm.albedo_color = Color(0.16, 0.2, 0.14, 0.4)
	shm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shade.material_override = shm
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shade)
	return root


## 夯土战道（治"地面纯色"：城门向野外延伸的行军/冲车土道，生产夯土贴图）
static func build_dirt_road(hd: Node, x_px: float, z0_px: float, z1_px: float,
		width_cells: float = 7.0) -> Node3D:
	var root := Node3D.new()
	root.name = "DirtRoad"
	hd.add_child(root)
	var w0 := px_to_world(x_px, z0_px)
	var w1 := px_to_world(x_px, z1_px)
	var mid: Vector3 = (w0 + w1) * 0.5
	var mi := MeshInstance3D.new()
	mi.name = "RoadMesh"
	var pm := PlaneMesh.new()
	pm.size = Vector2(width_cells, absf(w1.z - w0.z))
	mi.mesh = pm
	mi.position = Vector3(mid.x, 0.02, mid.z)
	var m := ground_mat("rammed_earth_128.png", hd, Color(0.95, 0.9, 0.82))
	# PlaneMesh UV 0..1 → 按尺寸放大 repeat（~2.5 格一 repeat）
	m = m.duplicate()
	m.uv1_scale = Vector3(width_cells / 2.5, absf(w1.z - w0.z) / 2.5, 1.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return root
