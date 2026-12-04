extends RefCounted
## hd2d_walls.gd —— HD-2D 城墙域组件（hd2d_world 职责拆分）。
##
## 构图：城市是沿主街切开的**半包围**——后墙在城市最远端横贯 ±墙线做整幅背景；
## 到左右城边拐 90°，侧墙沿纵深跑到城门为止；正面（镜头侧）敞开。
## 等于只看见靠城墙的那半座城。城门在侧墙尽头：朝镜头方向跑的墙，墙顶走道在
## 屏幕上会盖住它身后的一切——门洞开在墙里、近端再立塔，角色一进城门就消失在墙后。
## 所以侧墙到行走带远端为止，尽头立门塔，出城的土路从门塔前面走，角色沿街出城
## 全程不被遮挡；城门不再是摆在前排楼里的门楼卡。
##
## 为什么后墙在 bg3 之后另退 26 格：正交相机里"远"不靠透视缩小，靠三件事——
## 墙脚与楼群基线之间露出成片的空地（墙内后田）、细节尺度变细（砌石行高 0.4 格、
## 垛口周期 1.3 格）、按深度递增的大气透视（wall_stone 着色器按世界 z 连续算 haze）。
## 参考 `docs/images/gallery/03_city_town_top.png`：墙是城市最远处的背景，
## 楼与墙之间是一整片空地。后墙贴着 bg3（z=−16）时墙脚只比 bg3 基线高 1 格，
## 读成"楼后面横了一道墙"。
##
## 造型母题（城墙族三件套，与参考的教堂/钟楼/灯塔同一语言）：
##   深暖灰细砌石墙身 + 奶白石灰岩压顶/窗框 + 石板蓝尖顶 + 尖拱暖窗。
## 垛口排在后墙墙脸（朝镜头的正面）；侧墙外缘的垛口块给剪影留缺口；
## 侧墙顶是走道 + 内侧矮护墙——正交侧视下沿 z 排的垛口是一排横杠，不排。
##
## 墙体不吃场景光（wall_stone.gdshader），昼夜由 apply_light 写 night_mix；
## 墙脚路缘/夯土沿与接触影归 hd2d_walls_dressing，塔/窗/尖顶归 hd2d_walls_towers，
## 攻城墙段归 hd2d_siege_walls。

const Hd2dWallsDressing := preload("res://modules/hd2d/scripts/walls/hd2d_walls_dressing.gd")
const Hd2dWallsTowers := preload("res://modules/hd2d/scripts/walls/hd2d_walls_towers.gd")
const Hd2dSiegeWalls := preload("res://modules/hd2d/scripts/walls/hd2d_siege_walls.gd")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 后墙：城市最远端的大背景，落在 bg3 之后 26 格的空地尽头；横贯两侧墙内缘之间。
const BACK_WALL_Z := -40.0
const BACK_WALL_H := 12.0          # 台面起算；墙顶 = 侧墙顶（WALL_H）
const BACK_WALL_T := 1.6
## 墙内后田：bg3 楼根之后留 3.5 格石板后巷，再往后到墙脚是草甸
const BACK_LANE_Z := -17.2
const GROUND_FAR_Z := -48.0       # 城市地面远端：后墙之后、城外山脊（z=−46）脚下

## 垛口/压顶/勒脚/护墙的体量（格）。垛口比早期参考图的齿线（周期 ≈1 格）大一档：
## 后墙落在景深满档模糊带里，0.4 格高的齿整片糊平——0.62×0.75、周期 1.3 的齿在
## gameplay 视距下还读得出墙顶齿线（旧口径周期 1.8、宽 1.0 则是另一头：奶油大方块）
const MERLON_W := 0.62
const MERLON_H := 0.75
const MERLON_D := 0.60
const MERLON_STEP := 1.3
const CORNICE_H := 0.42             # 压顶石带：后墙在景深模糊带里，细线会糊没，给到 0.42 格
const CORNICE_OUT := 0.10
## 后墙扶壁垛：给整面长墙竖向节奏（糊掉的砌石读不出细节时，靠它读"墙"）
const BUTTRESS_STEP := 24.0
const BUTTRESS_W := 1.0
const BUTTRESS_OUT := 0.45
const PLINTH_H := 0.85
const PLINTH_OUT := 0.10
const PARAPET_W := 0.42            # 侧墙内侧矮护墙宽
const PARAPET_H := 0.46
const GATE_TOWER_D := 6.0          # 门塔进深（沿 z）
const GATE_PAD := 0.7              # 门塔前脸在行走带远端（GATE_Z0）之前 0.7 格
const SLIT_STEP := 12.0            # 后墙盲尖拱的间距

## 乘色档：**线性值**，直接乘在着色器解码后的砌石上。本管线不做贴图解码、输出才转
## sRGB、后处理曝光 ≈×1.14，所以不能按直觉给 0.6——数值按屏上目标色反推：
##   墙身朝阳面 ≈(104,96,88) 深暖灰 / 勒脚 ≈(92,85,79) / 塔身 ≈(150,143,130) /
##   石灰岩压顶 ≈(200,190,169) / 石板瓦 ≈(86,99,129)
const TINT_WALL := Color(0.478, 0.404, 0.335)
const TINT_PLINTH := Color(0.36, 0.31, 0.26)
const TINT_TOWER := Color(1.07, 0.95, 0.78)
const TINT_DRESS := Color(1.99, 1.78, 1.37)
const TINT_ROOF := Color(0.095, 0.13, 0.225)
const TINT_SLIT := Color(0.015, 0.015, 0.015)
const HAZE_FAR := 0.24             # 后墙所在深度的空气透视强度（侧墙/门楼按 z 递减）

var _dressing := Hd2dWallsDressing.new()
var _towers := Hd2dWallsTowers.new()
var _siege := Hd2dSiegeWalls.new()
## 本轮装配的全部城墙族材质（apply_light 遍历写昼夜参数；每次装配重置）
var _mats: Array[ShaderMaterial] = []
var _tex: Texture2D = null


## 城墙装配：后墙（最远背景）+ 两侧墙（从后墙跑到城门）+ 门塔/沿线塔/远塔；
## 墙脚收边交子域助手。
func _build_walls() -> void:
	var wx: float = w._wall_x()
	_mats.clear()
	var root := Node3D.new()
	root.name = "CityWalls"
	w.add_child(root)
	var body := stone(TINT_WALL)
	var plinth := stone(TINT_PLINTH)
	var dress := stone(TINT_DRESS)
	var tower := stone(TINT_TOWER)
	_back_wall(root, wx, body, plinth, dress, tower)
	for sx: float in [-1.0, 1.0]:
		_side_wall(root, sx, wx, body, dress)
	_towers.w = w
	_towers.h = self
	_towers.build(root, wx, tower, dress)
	_dressing.w = w
	_dressing.build(root, wx, BACK_WALL_Z, gate_front_z())
	apply_light(str(w._last_light_mode))


## 门塔前脸的 z：侧墙、墙脚收边、出城土路都以它为城门的界线。
func gate_front_z() -> float:
	return w.GATE_Z0 - GATE_PAD


## 昼夜档：全部城墙族材质写 night_mix / 大气色 / 窗光（光照域换档时调）。
func apply_light(mode: String) -> void:
	var night: float = 1.0 if mode == "night" else 0.0
	# 大气色给线性值（着色器在线性空间里混）； FAR_HAZE_* 常量是 sRGB 口径
	var haze: Color = Hd2dAtmosphere.far_haze(mode).srgb_to_linear()
	for m in _mats:
		m.set_shader_parameter("night_mix", night)
		m.set_shader_parameter("atmos_color", haze)
		m.set_shader_parameter("window_glow", night)


## 后墙：城市最远端的连续背景墙，横贯两侧墙内缘之间（墙顶面在转角与侧墙顶
## 相接而不重叠）；勒脚 / 压顶石带 / 扶壁垛 / 贴墙脸的垛口（盲拱归 hd2d_walls_towers）。
func _back_wall(root: Node3D, wx: float, body: Material, plinth: Material,
		dress: Material, tower: Material) -> void:
	var base: float = w.PLAT_H
	var zc: float = BACK_WALL_Z
	var half: float = wx - w.WALL_T * 0.5
	var span: float = half * 2.0
	var top: float = base + BACK_WALL_H
	var h_body: float = BACK_WALL_H - PLINTH_H
	_box(root, body, Vector3(span, h_body, BACK_WALL_T),
			Vector3(0.0, base + PLINTH_H + h_body * 0.5, zc))
	_box(root, plinth, Vector3(span, PLINTH_H, BACK_WALL_T + PLINTH_OUT * 2.0),
			Vector3(0.0, base + PLINTH_H * 0.5, zc))
	# 压顶石带：墙顶一道略微出挑的石灰岩檐，垛口立在它上面
	_box(root, dress, Vector3(span, CORNICE_H, BACK_WALL_T + CORNICE_OUT * 2.0),
			Vector3(0.0, top - CORNICE_H * 0.5, zc))
	# 扶壁垛：比墙身亮一档的竖带（塔身同料），顶上一块石灰岩帽；与盲拱交错布置
	var bt: Material = tower
	var bx: float = -half + BUTTRESS_STEP - 6.0
	while bx < half:
		if absf(bx) > 6.5:
			var bh: float = BACK_WALL_H - CORNICE_H
			_box(root, bt, Vector3(BUTTRESS_W, bh, BUTTRESS_OUT),
					Vector3(bx, base + bh * 0.5, zc + BACK_WALL_T * 0.5 + BUTTRESS_OUT * 0.5))
			_box(root, dress, Vector3(BUTTRESS_W + 0.14, 0.26, BUTTRESS_OUT + 0.14),
					Vector3(bx, base + bh + 0.13, zc + BACK_WALL_T * 0.5 + BUTTRESS_OUT * 0.5))
		bx += BUTTRESS_STEP
	# 垛口：贴墙脸（朝镜头的正面）立在压顶上，齿间露出走道
	var batch := BoxBatch.new()
	var front: float = zc + BACK_WALL_T * 0.5 - MERLON_D * 0.5
	var mx: float = -half + MERLON_STEP * 0.5
	while mx + MERLON_W * 0.5 <= half:
		batch.box(Vector3(MERLON_W, MERLON_H, MERLON_D),
				Vector3(mx, top + MERLON_H * 0.5, front))
		mx += MERLON_STEP
	_batch_mesh(root, batch, body)


## 侧墙：墙身（顶面 = 走道）+ 内侧矮护墙 + 外缘垛口块，从后墙跑到城门。
## 墙身收进门塔脸后 0.5 格（塔脸盖住接缝）；护墙与垛口到门塔背后 0.5 格为止
## （收进塔身体积里）。门塔归 hd2d_walls_towers。
func _side_wall(root: Node3D, sx: float, wx: float, body: Material,
		dress: Material) -> void:
	var x: float = sx * wx
	var z0: float = BACK_WALL_Z
	var front: float = gate_front_z()
	var inner: float = x - sx * (w.WALL_T * 0.5 - PARAPET_W * 0.5)
	var outer: float = x + sx * (w.WALL_T * 0.5 - MERLON_D * 0.5)
	var len: float = front - 0.5 - z0
	_box(root, body, Vector3(w.WALL_T, w.WALL_H, len),
			Vector3(x, w.WALL_H * 0.5, z0 + len * 0.5))
	var len_t: float = front - GATE_TOWER_D + 0.5 - z0
	var mid_t: float = z0 + len_t * 0.5
	_box(root, dress, Vector3(PARAPET_W, PARAPET_H, len_t),
			Vector3(inner, w.WALL_H + PARAPET_H * 0.5, mid_t))
	# 外缘垛口块：剪影带缺口，齿间露出墙外大地
	var batch := BoxBatch.new()
	var mz: float = z0 + MERLON_STEP * 0.5
	while mz <= z0 + len_t - MERLON_STEP * 0.5:
		batch.box(Vector3(MERLON_D, MERLON_H, MERLON_W),
				Vector3(outer, w.WALL_H + MERLON_H * 0.5, mz))
		mz += MERLON_STEP
	_batch_mesh(root, batch, body)


# ─────────────────────────────── 材质 / 几何小件 ───────────────────────────────

## 城墙族石材：中性灰砌石 × tint（finish 见 wall_stone.gdshader）。
func stone(tint: Color, finish: int = 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://modules/hd2d/shaders/wall_stone.gdshader")
	m.set_shader_parameter("finish", finish)
	if finish == 2:
		m.set_shader_parameter("albedo_tex",
				load("res://modules/hd2d/assets/tex/proto_hd2d/wild/wall_lancet.png"))
	elif finish == 0:
		if _tex == null:
			_tex = load("res://modules/hd2d/assets/tex/proto_hd2d/wild/wall_ashlar.png")
		m.set_shader_parameter("albedo_tex", _tex)
		m.set_shader_parameter("tile_units", 8.0)
	else:
		# 石板瓦：按模型局部 y 分行，行高 0.3 格；盲拱凹槽要的是纯暗面，行高拉满不分行
		m.set_shader_parameter("row_height", 0.3 if tint == TINT_ROOF else 2.0)
	# 三种 finish 都按所在墙身的 z 取同一套 haze：窗/瓦贴在墙面上不比墙身更远或更近
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("haze_far", HAZE_FAR)
	m.set_shader_parameter("haze_z_near", w.WALL_FRONT_Z)
	m.set_shader_parameter("haze_z_far", BACK_WALL_Z)
	# 抬暗部的系数必须小：深暖灰墙身的线性亮度只有 ~0.1，向 0.5 每混 0.1 就亮一倍
	m.set_shader_parameter("atmos_desat", 0.30)
	m.set_shader_parameter("atmos_contrast", 0.12)
	_mats.append(m)
	return m


## 盒子件（不投影）
func _box(root: Node3D, mat: Material, size: Vector3, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## 合批盒子网格 → 单个 MeshInstance（垛口等成排小件一次画完）
func _batch_mesh(root: Node3D, batch: BoxBatch, mat: Material) -> void:
	if batch._pos.is_empty():
		return
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = batch._pos
	arrays[Mesh.ARRAY_NORMAL] = batch._nrm
	arrays[Mesh.ARRAY_INDEX] = batch._idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Batch"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## 轴对齐盒子合批器：把许多盒子并进一个网格（每面 4 顶点 2 三角）。
## 顶点按 Godot 正面顺时针约定排（从法线一侧看顺时针）。
class BoxBatch:
	extends RefCounted
	var _pos := PackedVector3Array()
	var _nrm := PackedVector3Array()
	var _idx := PackedInt32Array()

	func box(size: Vector3, pos: Vector3) -> void:
		var h := size * 0.5
		# [法线, u 边方向, v 边方向, 起点角]：u × v = −法线（正面顺时针）
		var faces: Array = [
			[Vector3.RIGHT, Vector3.BACK, Vector3.UP, Vector3(1, -1, -1)],
			[Vector3.LEFT, Vector3.UP, Vector3.BACK, Vector3(-1, -1, -1)],
			[Vector3.UP, Vector3.RIGHT, Vector3.BACK, Vector3(-1, 1, -1)],
			[Vector3.DOWN, Vector3.BACK, Vector3.RIGHT, Vector3(-1, -1, -1)],
			[Vector3.BACK, Vector3.UP, Vector3.RIGHT, Vector3(-1, -1, 1)],
			[Vector3.FORWARD, Vector3.RIGHT, Vector3.UP, Vector3(-1, -1, -1)],
		]
		for f: Array in faces:
			var n: Vector3 = f[0]
			var u: Vector3 = f[1] * size
			var v: Vector3 = f[2] * size
			var c: Vector3 = pos + f[3] * h
			var base: int = _pos.size()
			for k: int in 4:
				var a: bool = (k == 1) or (k == 2)
				var b: bool = (k == 2) or (k == 3)
				_pos.append(c + (u if a else Vector3.ZERO) + (v if b else Vector3.ZERO))
				_nrm.append(n)
			_idx.append_array(PackedInt32Array([base, base + 1, base + 2, base, base + 2, base + 3]))


# ─────────────────────────────── 外部城墙段（攻城 duck 面）────────────────────────────────

## 攻城城墙段（Hd2dAPI duck 契约 spawn_wall_run）：本体在 hd2d_siege_walls。
func spawn_wall_run(x_px: float, z0_px: float, z1_px: float, tier: int) -> Node3D:
	_siege.w = w
	return _siege.spawn_wall_run(x_px, z0_px, z1_px, tier)
