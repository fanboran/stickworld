extends RefCounted
## hd2d_siege_walls.gd —— 攻城城墙段（hd2d_walls 的攻城子域）。
##
## Hd2dAPI duck 契约 spawn_wall_run 的本体：勒脚 + 墙身 + 墙顶走道 + 垛口（+ 大墙
## 腰线）词汇，按档选高（对齐 building_gen wall_tier 系列身位）：
##   tier 1 = 夯土矮墙 64px≈2.7 格（无垛口，土色）
##   tier 2 = 标准石墙 128px≈5.3 格（垛口）
##   tier 3 = 大型石墙 192px=8.0 格（垛口 + 腰线石带）
## 墙沿纵深（z）走向：x_px = 墙线画布 x；z0_px/z1_px = 段两端画布 y
## （z1>z0，近端更大）。这类墙段贴在战场纵深带上、被镜头近距离看侧面，沿用吃
## 场景光的 StandardMaterial 与大号垛口；城市半包围城墙的造型在
## hd2d_walls / hd2d_walls_towers（不吃光、细砌石、按深度的大气透视）。

var w: Node3D = null   # 门面回引（注入；禁循环 preload 故不标门面类型）

## 勒脚/腰线/墙顶走道/垛口/扶壁的体量（格）
const PLINTH_H := 0.72
const PLINTH_OUT := 0.22
const COURSE_Y := 0.46
const COURSE_H := 0.24
const COURSE_OUT := 0.12
const WALK_H := 0.20
const WALK_OUT := 0.14
const MERLON_H := 0.70
const MERLON_D := 1.00
const MERLON_STEP := 1.80
const MERLON_CAP_H := 0.11
const MERLON_CAP_OUT := 0.10
const BUTTRESS_STEP := 4.80
const BUTTRESS_W := 0.70
const BUTTRESS_OUT := 0.26
const BUTTRESS_TOP := 0.60


## 攻城城墙段：返回段根 Node3D（调用方持有引用管理损毁 visible）。
func spawn_wall_run(x_px: float, z0_px: float, z1_px: float, tier: int) -> Node3D:
	var t: int = clampi(tier, 1, 3)
	var h: float = [2.7, 5.3, 8.0][t - 1]
	var x: float = Hd2dPlacement.px_to_cells(x_px)
	var z0: float = Hd2dPlacement.ground_z(z0_px)
	var z1: float = Hd2dPlacement.ground_z(z1_px)
	var mat := _wall_material(Color(0.74, 0.71, 0.66) if t > 1 else Color(0.62, 0.55, 0.43))
	var dark := _wall_material(Color(0.48, 0.46, 0.43) if t > 1 else Color(0.47, 0.40, 0.31))
	var cap := _wall_material(Color(0.88, 0.85, 0.78) if t > 1 else Color(0.74, 0.66, 0.52))
	var root := Node3D.new()
	root.name = "SiegeWallT%d" % t
	w.add_child(root)
	_wall_run(root, x, z0, z1, h, mat, dark, cap, t == 3, t >= 2)
	return root


## 一段城墙：墙身 + 勒脚 + 腰线 + 墙顶走道 + 垛口（含压顶）+ 扶壁。
## course / merlons 供攻城墙段按档裁剪（tier1 无垛口、tier3 有腰线）。
func _wall_run(root: Node3D, x: float, z0: float, z1: float, h: float,
		mat: Material, dark: Material, cap: Material,
		course: bool, merlons: bool) -> void:
	var len := z1 - z0
	if len <= 0.0:
		return
	var mid := (z0 + z1) * 0.5
	var thick: float = w.WALL_T
	# 墙身
	_box(root, mat, Vector3(thick, h, len), Vector3(x, h * 0.5, mid))
	# 勒脚：比墙身外扩一档、压暗，墙脚不再是一条直切边
	_box(root, dark, Vector3(thick + PLINTH_OUT * 2.0, PLINTH_H, len),
			Vector3(x, PLINTH_H * 0.5, mid))
	# 腰线石带（大墙/生产墙）
	if course:
		_box(root, cap, Vector3(thick + COURSE_OUT * 2.0, COURSE_H, len),
				Vector3(x, h * COURSE_Y, mid))
	# 墙顶走道：垛口立在一条略微出挑的压顶上
	_box(root, cap, Vector3(thick + WALK_OUT * 2.0, WALK_H, len),
			Vector3(x, h + WALK_H * 0.5, mid))
	if merlons:
		var mz: float = z0 + 0.9
		while mz < z1 - 0.6:
			_box(root, mat, Vector3(thick, MERLON_H, MERLON_D),
					Vector3(x, h + WALK_H + MERLON_H * 0.5, mz))
			# 垛口压顶：浅色薄板，掠射光下把齿顶读出来
			_box(root, cap, Vector3(thick + MERLON_CAP_OUT * 2.0, MERLON_CAP_H,
					MERLON_D + 0.12),
					Vector3(x, h + WALK_H + MERLON_H + MERLON_CAP_H * 0.5, mz))
			mz += MERLON_STEP
	# 扶壁：沿纵深每 4.8 格一道，给长墙节奏与投影；顶端收一块压顶
	var bz: float = z0 + 2.6
	while bz < z1 - 1.0:
		var bh: float = h * BUTTRESS_TOP
		_box(root, dark, Vector3(thick + BUTTRESS_OUT * 2.0, bh, BUTTRESS_W),
				Vector3(x, bh * 0.5, bz))
		_box(root, cap, Vector3(thick + BUTTRESS_OUT * 2.0 + 0.10, 0.18,
				BUTTRESS_W + 0.10), Vector3(x, bh + 0.09, bz))
		bz += BUTTRESS_STEP


## 墙体石材：程序化砌石贴图（墙块料），三平面投射免逐面 UV；tint 分档。
func _wall_material(tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var tex: Texture2D = load("res://modules/hd2d/assets/tex/proto_hd2d/wild/wall_stone.png")
	if tex != null:
		m.albedo_texture = tex
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		# 512px 一张铺 3 格：块料约 0.4~0.7 格宽、0.3~0.4 格高
		m.uv1_scale = Vector3.ONE / 3.0
	m.albedo_color = tint
	m.roughness = 0.93
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _box(root: Node3D, mat: Material, size: Vector3, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
