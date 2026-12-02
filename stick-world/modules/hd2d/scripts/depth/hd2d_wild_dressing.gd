extends RefCounted
## hd2d_wild_dressing.gd —— 野外地面"土路与散落物"子域（hd2d_wild_backdrop 子域助手）。
##
## 职责：战场/资源图的地面过渡与近景杂物——
##   · 城门外土路：草土咬合带（grass_sparse 贴图）+ 不规则夯土路心 + 土肩 +
##     两道车辙 + 东端舌状收口 + 路缘草簇/碎石；
##   · 近景草簇/花丛/碎石撒布（纯景，无碰撞，factor 1.0 的 walk 层）。
## 背景层（树线/远林/山脊/雾）与视差仍在 hd2d_wild_backdrop；本文件只碰地面。
##
## 不规则轮廓用自建三角长条（z 沿 x 起伏 + 东端 taper），不是矩形 PlaneMesh——
## 草地→土路不出现一条横贯全屏的直边。贴图仍是现有 ground_tiles 资产。
##
## 约定：w = 宿主门面（hd2d_world）回引；节点落 w._ground_root / 传入的层根。

var w: Node3D = null

## 近景撒布范围（z 格）与密度
const SCATTER_Z0 := 4.0
const SCATTER_Z1 := 48.0
const SCATTER_COUNT := 64
## 0.65 落 ±72 格内（常规缩放看得见），其余铺到 ±300（缩小档边缘不空）
const SCATTER_NEAR_FRACTION := 0.65
const SCATTER_NEAR_HALF := 72.0
const SCATTER_SPAN := 300.0
const GROUND_CARDS: Array[String] = ["grass_clump", "bush", "mushrooms", "rubble",
		"stump", "reeds"]

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 20261204


## 城门外土路（战场西侧入口带）：草地 → 土路不是一条直线硬切，而是
##   草土咬合带（grass_sparse 贴图，本身带草斑）+ 主路面（夯土）+ 土肩 +
##   两道车辙 + 边缘草簇/碎石/泥斑。
## 东端在 x≈-8 处收成尖舌；路面本体进小地图地表账，车辙/泥斑只是贴花。
func build_road() -> void:
	# 草土咬合带：最宽一层，贴图本身就是草斑与土斑咬合——先把矩形边的观感打碎
	_irregular_band("grass_sparse_alb_128.png", -298.0, -8.0, 21.0, 6.2, 2.2,
			0.006, 5.0, Color(0.92, 0.90, 0.84), 30.0)
	# 土路本体：不规则轮廓的长条（z 沿 x 起伏），东端收成尖舌而不是一刀切
	_irregular_band("rammed_earth_128.png", -298.0, -20.0, 21.0, 3.2, 0.9,
			0.012, 6.0, Color(0.66, 0.63, 0.56), 24.0)
	# 土肩：路心两侧略深、略窄一层；与草土带之间留一圈草斑咬合
	_irregular_band("rammed_earth_128.png", -298.0, -26.0, 21.0, 4.2, 1.3,
			0.010, 6.5, Color(0.60, 0.58, 0.52), 18.0)
	# 小地图地表账：路面本体近似为一条西段长带（不规则轮廓不进面账）
	w.ground.note_strip("rammed_earth_128.png", -160.0, 276.0, Color(0.66, 0.63, 0.56))
	# 东端收口：三片舌状泥地叠在草地上（长短/高低错开，不是一刀切）
	_patch(-36.0, 22.4, 18.0, 4.2, 0.019, Color(0.72, 0.68, 0.59), 7.0)
	_patch(-27.0, 19.0, 9.0, 3.0, 0.021, Color(0.74, 0.70, 0.61), 6.0)
	_patch(-22.0, 24.8, 6.5, 2.4, 0.023, Color(0.76, 0.72, 0.63), 5.0)
	# 车辙：两道低对比暗痕（世界锚定脏旧遮罩，非直线）
	for z0: float in [19.1, 22.2]:
		_rut(-298.0, -28.0, z0, z0 + 0.9)
	# 泥斑/坑洼：沿路缘随机小块（只做 90° 旋转，保持俯角透视一致）
	for i in 14:
		var px: float = _rng.randf_range(-290.0, -24.0)
		var pz: float = 16.0 if _rng.randf() < 0.5 else 26.0
		pz += _rng.randf_range(-1.6, 1.6)
		var pw: float = _rng.randf_range(2.5, 7.0)
		var pd: float = _rng.randf_range(1.0, 2.2)
		_patch(px, pz, pw, pd, 0.022, Color(0.70, 0.66, 0.57), _rng.randf_range(4.0, 8.0))
	# 路缘草缝/碎石：草簇与碎石骑在土路两边（部分盖进路面）——过渡的主体
	var edge_cards: Array[String] = ["grass_clump", "rubble", "bush", "mushrooms"]
	for side: float in [-1.0, 1.0]:
		var x: float = -296.0
		while x < -18.0:
			var card: String = edge_cards[_rng.randi_range(0, edge_cards.size() - 1)]
			var z: float = (16.0 if side < 0.0 else 26.0) + side * _rng.randf_range(0.2, 2.0)
			w.cards.spawn_decor_card(card, x, z, 0.0, _rng.randf_range(0.45, 0.85), "")
			x += _rng.randf_range(2.5, 6.5)


## 近景草簇/碎石撒布：贴着实地表（factor 1.0 的 walk 层，无碰撞），
## 打断"一张绿纸"的均匀感；不给战场中心加密度（阵型与单位读法优先）。
func scatter(root: Node3D) -> void:
	for i in SCATTER_COUNT:
		var card: String = GROUND_CARDS[_rng.randi_range(0, GROUND_CARDS.size() - 1)]
		var near: bool = _rng.randf() < SCATTER_NEAR_FRACTION
		var x: float = _rng.randf_range(-SCATTER_NEAR_HALF, SCATTER_NEAR_HALF) if near \
				else _rng.randf_range(-SCATTER_SPAN, SCATTER_SPAN)
		# 中心列阵带留稀疏：|x|<18 时只落 z 靠前/靠后的边缘
		var z: float = _rng.randf_range(SCATTER_Z0, SCATTER_Z1)
		if absf(x) < 18.0 and z > 12.0 and z < 40.0:
			continue
		w.cards.spawn_decor_card(card, x, z, 0.0, _rng.randf_range(0.55, 0.95), "", root)


## 不规则轮廓的地皮长条：沿 x 每 4 格采一次中线，z 的上下缘各叠两层正弦 +
## 小抖动（不是矩形）；东端按 taper_len 收成尖舌。UV 按世界 (x,z)/tile 生成，
## 与其它地皮同一张全球网格；贴图仍是现有 ground_tiles 资产。
func _irregular_band(tex_name: String, x0: float, x1: float, z_center: float,
		half_w: float, wobble: float, y: float, tile: float, tint: Color,
		taper_len: float) -> void:
	if x1 <= x0:
		return
	var ph1: float = _rng.randf_range(0.0, TAU)
	var ph2: float = _rng.randf_range(0.0, TAU)
	var step := 4.0
	var cols: Array = []
	var x: float = x0
	while x <= x1 + 0.01:
		var wv: float = wobble * (0.6 * sin(x * 0.085 + ph1) + 0.4 * sin(x * 0.23 + ph2))
		wv += _rng.randf_range(-0.22, 0.22) * wobble
		var taper: float = 1.0
		if taper_len > 0.0:
			taper = clampf((x1 - x) / taper_len, 0.0, 1.0)
			# 收口处至少留一个窄尖，不让路在 x1 前突然断
			taper = maxf(taper, 0.08)
		cols.append([x, z_center - (half_w + wv) * taper, z_center + (half_w + wv) * taper])
		x += step
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var i := 0
	while i < cols.size() - 1:
		var a: Array = cols[i]
		var b: Array = cols[i + 1]
		var p0 := Vector3(float(a[0]), y, float(a[1]))
		var p1 := Vector3(float(b[0]), y, float(b[1]))
		var p2 := Vector3(float(b[0]), y, float(b[2]))
		var p3 := Vector3(float(a[0]), y, float(a[2]))
		# 两个三角形：p0-p1-p2 / p0-p2-p3（法线 +y；Godot 前向绕序按此面朝上）
		for v: Vector3 in [p0, p1, p2, p0, p2, p3]:
			st.set_normal(Vector3(0, 1, 0))
			st.set_uv(Vector2(v.x / tile, v.z / tile))
			st.add_vertex(v)
		i += 1
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var gm := StandardMaterial3D.new()
	var t: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "src/"
			+ tex_name.get_basename().replace("_128", "") + "_alb.png")
	if t == null:
		t = w._tex_abs_soft(w._temp + w.GROUND_DIR + tex_name)
	if t != null:
		gm.albedo_texture = t
	gm.albedo_color = tint
	gm.roughness = 0.95
	gm.uv1_scale = Vector3.ONE
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "RoadBand"
	w._ground_root.add_child(mi)


## 一块贴地泥斑（世界锚定 UV）
func _patch(cx: float, cz: float, wlen: float, dlen: float, y: float, tint: Color,
		tile_v: float) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(wlen, dlen)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3(cx, y, cz)
	var gm := StandardMaterial3D.new()
	var t: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "rammed_earth_128.png")
	if t != null:
		gm.albedo_texture = t
	gm.albedo_color = tint
	gm.roughness = 0.95
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / tile_v
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "RoadPatch"
	w._ground_root.add_child(mi)


## 车辙暗痕：脏旧遮罩的一窄条（unshaded alpha，色压深棕），世界锚定平铺
func _rut(x0: float, x1: float, z0: float, z1: float) -> void:
	var mask: Texture2D = w._tex_abs_soft(w._temp + w.GROUND_DIR + "wear_mask.png")
	if mask == null or x1 <= x0 or z1 <= z0:
		return
	var pm := PlaneMesh.new()
	pm.size = Vector2(x1 - x0, z1 - z0)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.position = Vector3((x0 + x1) * 0.5, 0.024, (z0 + z1) * 0.5)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.26, 0.20, 0.13, 1.0)
	gm.albedo_texture = mask
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3.ONE / 10.0
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "RoadRut"
	w._ground_root.add_child(mi)
