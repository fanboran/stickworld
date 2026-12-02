extends RefCounted
## hd2d_walls.gd —— HD-2D 城墙域组件（hd2d_world 职责拆分）。
##
## 职责：城墙**几何**——转角收边墙板（沿纵深方向，正交视角下呈"窄竖条 +
## 墙顶垛口"）、门洞带（两段墙板夹洞 + 门楼双塔/过梁/吊闸）、墙体石材材质。
## 墙线取值/碰撞带/城门表（_wall_x/get_gates/get_solid_rects）归门面 solids 域
## ——几何归本组件、数据归门面。
##
## 墙脚路缘/接触影/杂草、墙前灯/旗与墙后远郊剪影归子域助手
## `hd2d_walls_dressing.gd`（本文件只负责"墙是建筑本体"的体量）。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）
const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dWallsDressing := preload("res://modules/hd2d/scripts/walls/hd2d_walls_dressing.gd")

## 勒脚/腰线/墙顶走道/垛口/扶壁的体量（格）。城墙厚 1.2、高 10 是门面常量。
const PLINTH_H := 0.62
const PLINTH_OUT := 0.16
const COURSE_Y := 0.46
const COURSE_H := 0.22
const COURSE_OUT := 0.10
const WALK_H := 0.16
const WALK_OUT := 0.12
const MERLON_H := 0.55
const MERLON_D := 0.85
const MERLON_STEP := 1.7
const MERLON_CAP_H := 0.10
const MERLON_CAP_OUT := 0.10
const BUTTRESS_STEP := 5.1
const BUTTRESS_W := 0.55
const BUTTRESS_OUT := 0.26
const BUTTRESS_TOP := 0.66

var _dressing := Hd2dWallsDressing.new()


## 城墙转角收边（§4.5）：±墙线立石墙板（沿纵深方向，正交视角下呈窄竖条
## + 墙顶垛口），墙顶走道/垛口压顶/扶壁给体量；门洞开在路面纵深带
## GATE_Z0~Z1——门楼双塔夹洞、过梁与吊闸收顶，出城从门洞直穿。
func _build_walls() -> void:
	var wx: float = w._wall_x()
	# 墙纵深贯通到后景地平线（背景地面带远端，创始人：包括城墙也是一直
	# 延伸到后景地平线）
	var wall_far_z: float = float(w._bg_base_z.get(w.BG_LAYERS - 1,
			Hd2dStageModel.back_row_z(w.BG_LAYERS - 1)))
	var mat := _wall_material(Color(0.85, 0.83, 0.79))
	var dark := _wall_material(Color(0.58, 0.56, 0.53))
	var cap := _wall_material(Color(0.88, 0.86, 0.81))
	var root := Node3D.new()
	root.name = "CityWalls"
	w.add_child(root)
	for sx: float in [-1.0, 1.0]:
		# 两段墙板夹出门洞：**后段从天际线（z=-7，背景楼群根部）起**——
		# 城墙纵深贯通全场景（创始人：垂直向城墙不能只有道路带那么短），
		# 前段铺到行走带前缘外
		for seg: Variant in [[wall_far_z, w.GATE_Z0], [w.GATE_Z1, 19.5]]:
			var z0: float = float(seg[0])
			var z1: float = float(seg[1])
			_wall_run(root, sx * wx, z0, z1, w.WALL_H, mat, dark, cap, true, true)
		_gatehouse(root, sx * wx, mat, dark, cap)
	_dressing.w = w
	_dressing.build(root, wx, wall_far_z)
	apply_light(str(w.get("_last_light_mode")) if str(w.get("_last_light_mode")) != "" else "day")


## 昼夜：墙后远郊剪影与墙脚杂草的色档（子域助手持有材质与精灵）。
func apply_light(mode: String) -> void:
	_dressing.apply_light(mode)


## 一段城墙：墙身 + 勒脚 + 腰线 + 墙顶走道 + 垛口（含压顶）+ 扶壁。
## course / merlons 供攻城墙段按档裁剪（tier1 无垛口、tier3 有腰线）。
func _wall_run(root: Node3D, x: float, z0: float, z1: float, h: float,
		mat: Material, dark: Material, cap: Material,
		course: bool, merlons: bool) -> void:
	var len := z1 - z0
	if len <= 0.0:
		return
	var mid := (z0 + z1) * 0.5
	# 墙身
	_box(root, mat, Vector3(w.WALL_T, h, len), Vector3(x, h * 0.5, mid))
	# 勒脚：比墙身外扩一档、压暗，墙脚不再是一条直切边
	_box(root, dark, Vector3(w.WALL_T + PLINTH_OUT * 2.0, PLINTH_H, len),
			Vector3(x, PLINTH_H * 0.5, mid))
	# 腰线石带（大墙/生产墙）
	if course:
		_box(root, cap, Vector3(w.WALL_T + COURSE_OUT * 2.0, COURSE_H, len),
				Vector3(x, h * COURSE_Y, mid))
	# 墙顶走道：垛口立在一条略微出挑的压顶上
	_box(root, cap, Vector3(w.WALL_T + WALK_OUT * 2.0, WALK_H, len),
			Vector3(x, h + WALK_H * 0.5, mid))
	if merlons:
		var z: float = z0 + 0.7
		while z < z1 - 0.4:
			_box(root, mat, Vector3(w.WALL_T, MERLON_H, MERLON_D),
					Vector3(x, h + WALK_H + MERLON_H * 0.5, z))
			# 垛口压顶：浅色薄板，掠射光下把齿顶读出来
			_box(root, cap, Vector3(w.WALL_T + MERLON_CAP_OUT * 2.0, MERLON_CAP_H,
					MERLON_D + 0.12),
					Vector3(x, h + WALK_H + MERLON_H + MERLON_CAP_H * 0.5, z))
			z += MERLON_STEP
	# 扶壁：沿纵深每 5.1 格一道，给长墙节奏与投影；顶端收一块压顶
	var bz: float = z0 + 2.6
	while bz < z1 - 1.0:
		var bh: float = h * BUTTRESS_TOP
		_box(root, dark, Vector3(w.WALL_T + BUTTRESS_OUT * 2.0, bh, BUTTRESS_W),
				Vector3(x, bh * 0.5, bz))
		_box(root, cap, Vector3(w.WALL_T + BUTTRESS_OUT * 2.0 + 0.10, 0.18,
				BUTTRESS_W + 0.10), Vector3(x, bh + 0.09, bz))
		bz += BUTTRESS_STEP


## 门楼：门洞两侧各一座方塔（勒脚/腰线/叠涩/垛口），洞顶过梁，洞内吊闸。
## 塔体比墙厚一档，正交视角下把"门"从一条缝读成一座塔。
func _gatehouse(root: Node3D, x: float, mat: Material, dark: Material,
		cap: Material) -> void:
	var gate_mid: float = (w.GATE_Z0 + w.GATE_Z1) * 0.5
	# 门洞门槛：一块压在地面上的长条石，门洞不再直接切进路面
	_box(root, cap, Vector3(2.4, 0.06, w.GATE_Z1 - w.GATE_Z0),
			Vector3(x, 0.03, gate_mid))
	for tz: float in [w.GATE_Z0 - 1.0, w.GATE_Z1 + 1.0]:
		# 塔身加宽到 4.2 格（比墙厚 1.2 多出三格）：正交视角下是一座门楼，
		# 而不是一根竖条；塔在门洞两侧，不挡通行带。
		var tw: float = w.WALL_T + 3.0
		var th: float = w.WALL_H + 2.2
		_box(root, dark, Vector3(tw + 0.2, 0.85, 3.0), Vector3(x, 0.425, tz))
		_box(root, mat, Vector3(tw, th, 3.0), Vector3(x, th * 0.5, tz))
		_box(root, cap, Vector3(tw + 0.15, 0.22, 3.1),
				Vector3(x, w.WALL_H * 0.55, tz))
		# 叠涩（corbel）：塔顶外挑一圈，承托上部垛口
		_box(root, dark, Vector3(tw + 0.4, 0.45, 3.2),
				Vector3(x, w.WALL_H + 1.1, tz))
		_box(root, cap, Vector3(tw + 0.2, WALK_H, 3.1),
				Vector3(x, w.WALL_H + 2.2 + WALK_H * 0.5, tz))
		# 叠涩下的托石：正面三个小挑块，把"外挑"的受力读出来
		for bx: float in [-1.25, 0.0, 1.25]:
			_box(root, dark, Vector3(0.36, 0.34, 0.42),
					Vector3(x + bx, w.WALL_H + 0.78, tz + 1.62))
		# 正面箭孔：两条深色竖缝
		for ax: float in [-0.9, 0.9]:
			_box(root, dark, Vector3(0.13, 1.15, 0.06),
					Vector3(x + ax, 7.1, tz + 1.53))
		for mz: float in [tz - 0.9, tz, tz + 0.9]:
			_box(root, mat, Vector3(tw, MERLON_H, 0.8),
					Vector3(x, w.WALL_H + 2.2 + WALK_H + MERLON_H * 0.5, mz))
			_box(root, cap, Vector3(tw + 0.2, MERLON_CAP_H, 0.9),
					Vector3(x, w.WALL_H + 2.2 + WALK_H + MERLON_H
							+ MERLON_CAP_H * 0.5, mz))
	# 洞顶过梁（两道叠涩），把门洞压成"门"而不是缺口
	_box(root, dark, Vector3(w.WALL_T + 0.6, 0.9, w.GATE_Z1 - w.GATE_Z0),
			Vector3(x, 5.0 + 0.45, gate_mid))
	_box(root, cap, Vector3(w.WALL_T + 0.3, 0.35, w.GATE_Z1 - w.GATE_Z0 + 0.4),
			Vector3(x, 5.0 + 0.9 + 0.175, gate_mid))
	# 吊闸：升起的铁栅（底缘 4.6 格，角色从下方通过），给门洞一个可读的"闸"
	var iron := _iron_material()
	var z: float = w.GATE_Z0 + 0.4
	while z < w.GATE_Z1 - 0.3:
		_box(root, iron, Vector3(0.06, 1.8, 0.06), Vector3(x, 5.5, z))
		_box(root, iron, Vector3(0.09, 0.28, 0.09), Vector3(x, 4.46, z))
		z += 0.5
	for hy: float in [4.8, 5.5, 6.2]:
		_box(root, iron, Vector3(0.10, 0.08, w.GATE_Z1 - w.GATE_Z0 - 0.5),
				Vector3(x, hy, gate_mid))


## 墙体石材：程序化砌石贴图（墙块料），三平面投射免逐面 UV；tint 分档。
func _wall_material(tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var tex: Texture2D = load("res://modules/hd2d/assets/tex/proto_hd2d/wild/wall_stone.png")
	if tex != null:
		m.albedo_texture = tex
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		# 512px 一张铺 4 格：块料约 0.6~1 格宽、0.4~0.5 格高
		m.uv1_scale = Vector3.ONE / 4.0
	m.albedo_color = tint
	m.roughness = 0.93
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## 吊闸/铁件：冷灰近黑，带一点金属感；不吃墙石贴图
func _iron_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.15, 0.16, 0.18)
	m.metallic = 0.55
	m.roughness = 0.45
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


# ─────────────────────────────── 外部城墙段（攻城 duck 面）────────────────────────────────

## 攻城城墙段（Hd2dAPI duck 契约 spawn_wall_run 的本体）：生产城墙同款
## 勒脚 + 墙身 + 墙顶走道 + 垛口（+ 大墙腰线）词汇，按档选高（对齐
## building_gen wall_tier 系列身位）：
##   tier 1 = 夯土矮墙 64px≈2.7 格（无垛口，土色）
##   tier 2 = 标准石墙 128px≈5.3 格（垛口）
##   tier 3 = 大型石墙 192px=8.0 格（垛口 + 腰线石带）
## 墙沿纵深（z）走向：x_px = 墙线画布 x；z0_px/z1_px = 段两端画布 y
## （z1>z0，近端更大）。返回段根 Node3D（调用方持有引用管理损毁 visible）。
func spawn_wall_run(x_px: float, z0_px: float, z1_px: float, tier: int) -> Node3D:
	var t: int = clampi(tier, 1, 3)
	var h: float = [2.7, 5.3, 8.0][t - 1]
	var x: float = Hd2dPlacement.px_to_cells(x_px)
	var z0: float = Hd2dPlacement.ground_z(z0_px)
	var z1: float = Hd2dPlacement.ground_z(z1_px)
	var mat := _wall_material(Color(0.85, 0.83, 0.79) if t > 1 else Color(0.72, 0.64, 0.50))
	var dark := _wall_material(Color(0.58, 0.56, 0.53) if t > 1 else Color(0.55, 0.47, 0.36))
	var cap := _wall_material(Color(0.94, 0.91, 0.85) if t > 1 else Color(0.80, 0.71, 0.55))
	var root := Node3D.new()
	root.name = "SiegeWallT%d" % t
	w.add_child(root)
	_wall_run(root, x, z0, z1, h, mat, dark, cap, t == 3, t >= 2)
	return root
