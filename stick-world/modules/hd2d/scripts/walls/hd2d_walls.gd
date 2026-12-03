extends RefCounted
## hd2d_walls.gd —— HD-2D 城墙域组件（hd2d_world 职责拆分）。
##
## 构图：城市是沿主街切开的**半包围**——后墙横贯城市最远端（bg3 之后）做整幅
## 背景；到左右城边拐 90°，侧墙沿纵深一直跑到画面前沿；正面（镜头侧）敞开。
## 等于我们只看见靠城墙的那半座城。门洞开在侧墙的行走带（GATE_Z0..GATE_Z1），
## 两座门塔夹住门洞；城门不再是摆在前排楼里的门楼卡。
##
## 为什么后墙放在 bg3 之后：参考早期 `docs/images/gallery/03_city_town_top.png`
## ——墙是城市最远处的背景，所有楼都在墙前；墙放在前排楼后（z=-2）会把 bg 排
## 挡在墙外，读成"城中间横着一道墙"。
##
## 墙脚路缘/夯土沿与接触影归子域助手 `hd2d_walls_dressing.gd`。墙脚不摆草、
## 不摆旗/灯——全图无 3D 草，墙根单独一撮草只会违和（创始人同日指正）。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）
const Hd2dWallsDressing := preload("res://modules/hd2d/scripts/walls/hd2d_walls_dressing.gd")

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

## 后墙：城市最远端的大背景，落在 bg3 之后；横贯 ±墙线。
const BACK_WALL_Z := -16.0
const BACK_WALL_H := 12.0
const BACK_WALL_T := 1.6
const BACK_BUTTRESS_STEP := 6.4

## 门塔/角塔：塔身 + 四坡顶。门洞上方留门楣墙，墙顶齿线在门上不断开。
const GATE_TOWER_W := 4.6
const GATE_TOWER_D := 4.0
const GATE_TOWER_H := 14.0
const GATE_TOWER_ROOF_H := 3.0
const GATE_OPEN_H := 8.0      # 门洞净高：其上是门楣墙，保住侧墙顶带连续

var _dressing := Hd2dWallsDressing.new()


## 城墙装配：后墙（最远背景）+ 两侧墙（从后墙跑到画面前沿，行走带留门洞）
## + 门塔/后角塔；墙脚收边交子域助手。
func _build_walls() -> void:
	var wx: float = w._wall_x()
	var mat := _wall_material(Color(0.45, 0.42, 0.37))
	var dark := _wall_material(Color(0.25, 0.23, 0.20))
	var cap := _wall_material(Color(0.60, 0.56, 0.49))
	var root := Node3D.new()
	root.name = "CityWalls"
	w.add_child(root)
	# 后墙：整座城市最远处的大背景
	_back_wall(root, wx, mat, dark, cap)
	for sx: float in [-1.0, 1.0]:
		var x: float = sx * wx
		# 侧墙：后段（后墙→门洞远端）+ 前段（门洞近端→画面前沿）。
		# 侧墙顶不排垛口：沿 z 的垛口在正交侧视里是一排横杠（读成梯子），
		# 参考图的侧墙回折也只有一条连续墙顶；垛口只留在后墙和门塔上。
		_wall_run(root, x, BACK_WALL_Z, w.GATE_Z0, w.WALL_H, mat, dark, cap, true, false)
		_wall_run(root, x, w.GATE_Z1, w.WALL_FRONT_Z, w.WALL_H, mat, dark, cap, true, false)
		# 门楣墙：门洞上方补回墙身与垛口，侧墙顶带不断开
		_gate_lintel(root, x, mat, dark, cap)
		# 门塔：只在门洞近端外一座，给街口一个竖向标记（不再沿线叠塔）
		_tower(root, x, w.GATE_Z1 + GATE_TOWER_D, GATE_TOWER_W, GATE_TOWER_D,
				GATE_TOWER_H, GATE_TOWER_ROOF_H, 0.0, mat, dark, cap)
	_dressing.w = w
	_dressing.build(root, wx, BACK_WALL_Z)


## 门楣墙：GATE_Z0..GATE_Z1 上方从 GATE_OPEN_H 到墙顶补回一段墙身 +
## 走道/垛口，让侧墙顶带在门洞上方连续；门洞净高以下保持通行。
func _gate_lintel(root: Node3D, x: float, mat: Material, dark: Material,
		cap: Material) -> void:
	var z0: float = w.GATE_Z0
	var z1: float = w.GATE_Z1
	var span: float = z1 - z0
	var h: float = w.WALL_H - GATE_OPEN_H
	if span <= 0.0 or h <= 0.0:
		return
	var zc: float = (z0 + z1) * 0.5
	# 门楣墙身 + 门楣下沿线
	_box(root, mat, Vector3(w.WALL_T, h, span),
			Vector3(x, GATE_OPEN_H + h * 0.5, zc))
	_box(root, cap, Vector3(w.WALL_T + 0.16, 0.22, span + 0.06),
			Vector3(x, GATE_OPEN_H + 0.11, zc))
	# 墙顶走道（侧墙不排垛口，与两侧 _wall_run 同高，顶带连续）
	_box(root, cap, Vector3(w.WALL_T + WALK_OUT * 2.0, WALK_H, span),
			Vector3(x, w.WALL_H + WALK_H * 0.5, zc))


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


## 后墙：城市最远端的连续背景墙（bg3 之后），横贯 ±墙线；勒脚/腰线/走道/
## 垛口/扶壁/箭孔，两端由后角塔压住接缝。
func _back_wall(root: Node3D, wx: float, mat: Material, dark: Material,
		cap: Material) -> void:
	var base: float = w.PLAT_H
	var zc: float = BACK_WALL_Z
	var span: float = wx * 2.0
	# 墙身 / 勒脚 / 腰线 / 走道
	_box(root, mat, Vector3(span, BACK_WALL_H, BACK_WALL_T),
			Vector3(0.0, base + BACK_WALL_H * 0.5, zc))
	_box(root, dark, Vector3(span, PLINTH_H, BACK_WALL_T + 0.20),
			Vector3(0.0, base + PLINTH_H * 0.5, zc))
	_box(root, cap, Vector3(span, COURSE_H, BACK_WALL_T + 0.20),
			Vector3(0.0, base + BACK_WALL_H * COURSE_Y, zc))
	_box(root, cap, Vector3(span, WALK_H, BACK_WALL_T + 0.28),
			Vector3(0.0, base + BACK_WALL_H + WALK_H * 0.5, zc))
	# 垛口沿 x 排布（墙顶齿线是"这是一道墙"的第一读法）
	var mx: float = -wx + 0.9
	while mx < wx - 0.6:
		_box(root, mat, Vector3(1.00, MERLON_H, BACK_WALL_T),
				Vector3(mx, base + BACK_WALL_H + WALK_H + MERLON_H * 0.5, zc))
		_box(root, cap, Vector3(1.08, MERLON_CAP_H, BACK_WALL_T + 0.10),
				Vector3(mx, base + BACK_WALL_H + WALK_H + MERLON_H
					+ MERLON_CAP_H * 0.5, zc))
		mx += MERLON_STEP
	# 扶壁：向相机侧凸出，读作墙面的竖向节奏；顶端压一块浅色帽
	var bx: float = -wx + 2.6
	while bx < wx - 1.0:
		var bh: float = BACK_WALL_H * 0.50
		_box(root, dark, Vector3(0.90, bh, BACK_WALL_T + 0.50),
				Vector3(bx, base + bh * 0.5, zc + 0.15))
		_box(root, cap, Vector3(0.98, 0.18, BACK_WALL_T + 0.60),
				Vector3(bx, base + bh + 0.09, zc + 0.15))
		bx += BACK_BUTTRESS_STEP
	# 箭孔：扶壁之间的墙面上一条深色竖缝，给整面灰墙比例尺与细节
	var ax: float = -wx + 2.6 + BACK_BUTTRESS_STEP * 0.5
	while ax < wx - 1.0:
		_box(root, dark, Vector3(0.18, 1.30, 0.06),
				Vector3(ax, base + BACK_WALL_H * 0.60,
					zc + BACK_WALL_T * 0.5 + 0.03))
		ax += BACK_BUTTRESS_STEP


## 墙塔：塔基/塔身/腰线/壁柱/箭孔/叠涩/出檐/四坡尖顶。参数化后门塔（base=0）
## 与后角塔（base=PLAT_H）共用。
func _tower(root: Node3D, x: float, front_z: float, tw: float, td: float,
		th: float, roof_h: float, base_y: float, mat: Material, dark: Material,
		cap: Material) -> void:
	var tz: float = front_z - td * 0.5
	# 塔基 + 塔身
	_box(root, dark, Vector3(tw + 0.30, 0.88, td + 0.30),
			Vector3(x, base_y + 0.44, tz))
	_box(root, mat, Vector3(tw, th, td), Vector3(x, base_y + th * 0.5, tz))
	# 腰线两道，塔身有横向分节
	for cy: float in [base_y + th * 0.42, base_y + th * 0.72]:
		_box(root, cap, Vector3(tw + 0.24, 0.22, td + 0.24),
				Vector3(x, cy, tz))
	# 正面壁柱：两道浅色竖带，破解整面平墙
	for bx: float in [-tw * 0.5 + 0.45, tw * 0.5 - 0.45]:
		_box(root, dark, Vector3(0.34, th * 0.78, 0.10),
				Vector3(x + bx, base_y + th * 0.39, front_z + 0.045))
	# 正面箭孔：两条深色竖缝
	for ax: float in [-1.05, 1.05]:
		_box(root, dark, Vector3(0.16, 1.30, 0.08),
				Vector3(x + ax, base_y + th * 0.56, front_z + 0.05))
	# 顶部叠涩 + 出檐 + 四坡尖顶
	_box(root, dark, Vector3(tw + 0.34, 0.40, td + 0.34),
			Vector3(x, base_y + th + 0.20, tz))
	_box(root, cap, Vector3(tw + 0.86, 0.18, td + 0.86),
			Vector3(x, base_y + th + 0.49, tz))
	var roof := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = (tw + 0.6) * 0.5 * sqrt(2.0)
	cm.height = roof_h
	cm.radial_segments = 4
	roof.mesh = cm
	roof.rotation.y = PI * 0.25
	roof.position = Vector3(x, base_y + th + 0.58 + roof_h * 0.5, tz)
	roof.material_override = _roof_material()
	roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(roof)
	# 屋脊宝顶
	var finial := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.16
	sph.height = 0.32
	finial.mesh = sph
	finial.position = Vector3(x, base_y + th + 0.58 + roof_h + 0.10, tz)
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
