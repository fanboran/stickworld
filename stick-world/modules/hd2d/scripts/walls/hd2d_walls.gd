extends RefCounted
## hd2d_walls.gd —— HD-2D 城墙域组件（hd2d_world 职责拆分）。
##
## 职责：城墙**几何**——沿纵深方向的厚墙体（勒脚/腰线/墙顶走道/垛口/扶壁）
## 与墙线近端的角楼。墙线取值/碰撞带/城门表（_wall_x/get_gates/get_solid_rects）
## 归门面 solids 域——几何归本组件、数据归门面。
##
## 为什么墙体止于前排楼线（WALL_NEAR_Z）：正交相机沿 -z 看，沿 z 走向的墙体会
## 以"顶面竖带"的形式在屏幕上叠高；墙体一旦伸进行走带（原 19.5），就会挡在
## 门楼卡前面，把楼压掉、把门洞藏住——创始人 2026-12-02 指认的"建筑与城墙穿模"
## 主因。现在墙体只在前排楼线之后，墙端由角楼收口；城门立面交给门楼卡
## （gatehouse_w8：双塔 + 拱门 + 吊闸，城市生成与手摆主街都在街端摆这张卡），
## 墙体只负责"墙从门楼后面延伸出去"的体量与天际线。
##
## 墙脚路缘/夯土沿与接触影归子域助手 `hd2d_walls_dressing.gd`。墙脚不摆草、
## 不摆旗/灯——全图无 3D 草，墙根单独一撮草只会违和（创始人同日指正）。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）
const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dWallsDressing := preload("res://modules/hd2d/scripts/walls/hd2d_walls_dressing.gd")

## 勒脚/腰线/墙顶走道/垛口/扶壁的体量（格）。墙厚 2.8、墙高 10 是门面常量。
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

## 近端角楼（墙端收口，代替原先伸进行走带的门楼双塔）
const TOWER_W := 4.6          # 塔宽（x，格）
const TOWER_D := 4.0          # 塔深（z，格）
## 塔高：必须高过"墙顶带在远端投影出的高度"（正交俯视下 z 越远屏上越高），
## 否则墙顶从塔后露出，读成一个悬空灰盒子。14 + 3 格坡顶覆盖到 z=-13.7 的墙顶。
const TOWER_H := 14.0         # 塔身（格）
const TOWER_ROOF_H := 3.0     # 四坡顶高（格）
const TOWER_FRONT_Z := 0.4    # 塔前脸 z（同门楼卡平面，墙端在卡右侧收口）
## 门楼卡与墙端角楼之间的**连接墙**：正对相机的短段城墙，把"门楼卡"和
## "墙端角楼"接成一体。没有它，两者之间会露出一道草地缝，读成互不相干。
const GATE_WALL_H := 7.2      # 连接墙高（低于门楼卡与角楼）
const GATE_WALL_T := 1.6      # 连接墙厚（z）
const GATE_WALL_FRONT_Z := 0.4

var _dressing := Hd2dWallsDressing.new()


## 城墙装配：±墙线各一段厚墙体（从天际线到前排楼线）+ 近端角楼；墙脚收边
## 交子域助手。城门立面是街端门楼卡，本组件不再建门洞双塔/过梁/吊闸。
func _build_walls() -> void:
	var wx: float = w._wall_x()
	# 墙纵深贯通到后景地平线（创始人：包括城墙也是一直延伸到后景地平线）
	var wall_far_z: float = float(w._bg_base_z.get(w.BG_LAYERS - 1,
			Hd2dStageModel.back_row_z(w.BG_LAYERS - 1)))
	var mat := _wall_material(Color(0.62, 0.63, 0.57))
	var dark := _wall_material(Color(0.42, 0.43, 0.38))
	var cap := _wall_material(Color(0.72, 0.73, 0.66))
	var root := Node3D.new()
	root.name = "CityWalls"
	w.add_child(root)
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * wx
		_wall_run(root, x, wall_far_z, w.WALL_NEAR_Z, w.WALL_H, mat, dark, cap, true, true)
		_end_tower(root, x, mat, dark, cap)
		_gate_wall(root, sx, mat, dark, cap)
	_dressing.w = w
	_dressing.build(root, wx, wall_far_z)


## 一段城墙：墙身 + 勒脚 + 腰线 + 墙顶走道 + 垛口（含压顶）+ 扶壁。
## course / merlons 供攻城墙段按档裁剪（tier1 无垛口、tier3 有腰线）。
func _wall_run(root: Node3D, x: float, z0: float, z1: float, h: float,
		mat: Material, dark: Material, cap: Material,
		course: bool, merlons: bool) -> void:
	var len := z1 - z0
	if len <= 0.0:
		return
	var mid := (z0 + z1) * 0.5
	# 墙身：2.8 格厚，正交侧视下墙端有体量，不再读成一条纸片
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
		var mz: float = z0 + 0.9
		while mz < z1 - 0.6:
			_box(root, mat, Vector3(w.WALL_T, MERLON_H, MERLON_D),
					Vector3(x, h + WALK_H + MERLON_H * 0.5, mz))
			# 垛口压顶：浅色薄板，掠射光下把齿顶读出来
			_box(root, cap, Vector3(w.WALL_T + MERLON_CAP_OUT * 2.0, MERLON_CAP_H,
					MERLON_D + 0.12),
					Vector3(x, h + WALK_H + MERLON_H + MERLON_CAP_H * 0.5, mz))
			mz += MERLON_STEP
	# 扶壁：沿纵深每 4.8 格一道，给长墙节奏与投影；顶端收一块压顶
	var bz: float = z0 + 2.6
	while bz < z1 - 1.0:
		var bh: float = h * BUTTRESS_TOP
		_box(root, dark, Vector3(w.WALL_T + BUTTRESS_OUT * 2.0, bh, BUTTRESS_W),
				Vector3(x, bh * 0.5, bz))
		_box(root, cap, Vector3(w.WALL_T + BUTTRESS_OUT * 2.0 + 0.10, 0.18,
				BUTTRESS_W + 0.10), Vector3(x, bh + 0.09, bz))
		bz += BUTTRESS_STEP


## 门楼卡→墙端角楼连接墙：从 _front_occ 里找本侧最靠墙的门楼卡，卡缘到角楼
## 内缘之间拉一段正对相机的短墙（勒脚/腰线/走道/垛口），把两件接成一体。
## 没有这段，门楼卡和角楼之间会露出一道草地缝，读成两个互不相干的摆件。
func _gate_wall(root: Node3D, sx: float, mat: Material, dark: Material,
		cap: Material) -> void:
	var best: Array = []
	for e: Variant in w._front_occ:
		var arr: Array = e
		if str(arr[2]) != "gatehouse_w8":
			continue
		var cx: float = (float(arr[0]) + float(arr[1])) * 0.5
		if signf(cx) != sx:
			continue
		if best.is_empty() or absf(cx) < absf((float(best[0]) + float(best[1])) * 0.5):
			best = arr
	if best.is_empty():
		return
	var wx: float = w._wall_x()
	var tower_inner: float = sx * (wx - TOWER_W * 0.5)
	var card_edge: float = float(best[1]) if sx > 0.0 else float(best[0])
	var a: float = minf(card_edge, tower_inner)
	var b: float = maxf(card_edge, tower_inner)
	var seg_len: float = b - a
	if seg_len < 0.35:
		return
	_gate_wall_run(root, (a + b) * 0.5, seg_len, mat, dark, cap)


## 一段正对相机的矮墙：墙身 + 勒脚 + 腰线 + 走道 + 垛口（沿 x 排布）。
func _gate_wall_run(root: Node3D, cx: float, seg_len: float, mat: Material,
		dark: Material, cap: Material) -> void:
	var zc: float = GATE_WALL_FRONT_Z - GATE_WALL_T * 0.5
	_box(root, mat, Vector3(seg_len, GATE_WALL_H, GATE_WALL_T),
			Vector3(cx, GATE_WALL_H * 0.5, zc))
	_box(root, dark, Vector3(seg_len + 0.10, 0.62, GATE_WALL_T + 0.16),
			Vector3(cx, 0.31, zc))
	_box(root, cap, Vector3(seg_len + 0.10, 0.20, GATE_WALL_T + 0.14),
			Vector3(cx, GATE_WALL_H * 0.55, zc))
	_box(root, cap, Vector3(seg_len + 0.12, 0.16, GATE_WALL_T + 0.20),
			Vector3(cx, GATE_WALL_H + 0.08, zc))
	var mx: float = cx - seg_len * 0.5 + 0.55
	while mx < cx + seg_len * 0.5 - 0.55:
		_box(root, mat, Vector3(0.85, 0.62, 0.90),
				Vector3(mx, GATE_WALL_H + 0.16 + 0.31, GATE_WALL_FRONT_Z - 0.45))
		_box(root, cap, Vector3(0.93, 0.10, 0.98),
				Vector3(mx, GATE_WALL_H + 0.16 + 0.62 + 0.05,
					GATE_WALL_FRONT_Z - 0.45))
		mx += 1.30


## 墙端角楼：前脸正对相机，给墙端一个"到此为止"的体量；城门的拱脸仍是
## 门楼卡，角楼只做墙端收口（不再重复建门洞/吊闸）。门楼卡在角楼左侧，
## 两者之间留 ≥1.5 格空档，卡片互不压边。
func _end_tower(root: Node3D, x: float, mat: Material, dark: Material,
		cap: Material) -> void:
	var tz: float = TOWER_FRONT_Z - TOWER_D * 0.5
	# 塔基 + 塔身
	_box(root, dark, Vector3(TOWER_W + 0.30, 0.88, TOWER_D + 0.30),
			Vector3(x, 0.44, tz))
	_box(root, mat, Vector3(TOWER_W, TOWER_H, TOWER_D), Vector3(x, TOWER_H * 0.5, tz))
	# 腰线两道，塔身有横向分节
	for cy: float in [TOWER_H * 0.42, TOWER_H * 0.72]:
		_box(root, cap, Vector3(TOWER_W + 0.24, 0.22, TOWER_D + 0.24),
				Vector3(x, cy, tz))
	# 正面壁柱：两道浅色竖带，破解整面平墙
	for bx: float in [-TOWER_W * 0.5 + 0.45, TOWER_W * 0.5 - 0.45]:
		_box(root, dark, Vector3(0.34, TOWER_H * 0.78, 0.10),
				Vector3(x + bx, TOWER_H * 0.39, TOWER_FRONT_Z + 0.045))
	# 正面箭孔：两条深色竖缝
	for ax: float in [-1.05, 1.05]:
		_box(root, dark, Vector3(0.16, 1.30, 0.08),
				Vector3(x + ax, TOWER_H * 0.56, TOWER_FRONT_Z + 0.05))
	# 顶部叠涩 + 出檐 + 四坡尖顶：城楼读法。平顶方盒在正交侧视下会读成
	# "石柱/纸盒"，加屋顶后与城里坡顶建筑同一建筑语言（创始人 2026-12-02：
	# 墙端要有质量，不能是一根方柱）。
	_box(root, dark, Vector3(TOWER_W + 0.34, 0.40, TOWER_D + 0.34),
			Vector3(x, TOWER_H + 0.20, tz))
	_box(root, cap, Vector3(TOWER_W + 0.86, 0.18, TOWER_D + 0.86),
			Vector3(x, TOWER_H + 0.49, tz))
	var roof := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = (TOWER_W + 0.6) * 0.5 * sqrt(2.0)
	cm.height = TOWER_ROOF_H
	cm.radial_segments = 4
	roof.mesh = cm
	roof.rotation.y = PI * 0.25
	roof.position = Vector3(x, TOWER_H + 0.58 + TOWER_ROOF_H * 0.5, tz)
	roof.material_override = _roof_material()
	roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(roof)
	# 屋脊宝顶
	var finial := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.16
	sph.height = 0.32
	finial.mesh = sph
	finial.position = Vector3(x, TOWER_H + 0.58 + TOWER_ROOF_H + 0.10, tz)
	finial.material_override = cap
	finial.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(finial)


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


## 城楼坡顶：深红褐瓦色（与城里坡顶同一暖色族，但压暗一档，墙端不抢楼群）
func _roof_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.19, 0.15)
	m.roughness = 0.88
	m.metallic = 0.0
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
	var mat := _wall_material(Color(0.74, 0.71, 0.66) if t > 1 else Color(0.62, 0.55, 0.43))
	var dark := _wall_material(Color(0.48, 0.46, 0.43) if t > 1 else Color(0.47, 0.40, 0.31))
	var cap := _wall_material(Color(0.88, 0.85, 0.78) if t > 1 else Color(0.74, 0.66, 0.52))
	var root := Node3D.new()
	root.name = "SiegeWallT%d" % t
	w.add_child(root)
	_wall_run(root, x, z0, z1, h, mat, dark, cap, t == 3, t >= 2)
	return root
