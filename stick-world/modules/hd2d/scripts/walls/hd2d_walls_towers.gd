extends RefCounted
## hd2d_walls_towers.gd —— 城墙塔段子域（hd2d_walls 子域助手）。
##
## 职责：后墙中央的远塔、侧墙尽头的门塔、侧墙沿线的两座塔，以及它们共用的
## 尖拱窗 / 石板蓝尖顶 / 后墙盲拱。造型母题见 hd2d_walls 类头。
##
## 正交无偏航视角下的摆位约束：
##   · 朝镜头的面（+z）是唯一看得全的立面——窗只开在 +z 面上；
##   · 朝镜头方向跑的墙，墙顶走道在屏幕上会盖住它身后的一切：门洞开在墙里、
##     近端再立塔，角色一进城门就消失在墙后（两版旧口径的病根）。所以侧墙到城门
##     为止，尽头立门塔，出城的土路从门塔**前面**走——角色沿街出城全程不被遮挡；
##   · 沿线塔比城外远景层（z ≤ −26）更靠近镜头，不被远景层盖住。

var w: Node3D = null
var h = null   # hd2d_walls 回引（材质 / 盒子件 / 常量）

## 远塔（后墙中央）：塔身 + 石板蓝尖顶，给天际线一个竖向落点
const KEEP_W := 8.4
const KEEP_D := 5.2
const KEEP_PROUD := 2.6          # 塔身前脸凸出后墙墙脸的深度
const KEEP_TOP := 16.4           # 塔身顶（世界 y）；尖顶再起 4 格，仍落在 zoom=1 画面内
const KEEP_ROOF := 4.0
## 门塔（侧墙尽头，每侧一座）：比沿线塔高大一圈，是城门在画面上的标记
const GATE_TOWER_W := 6.6
const GATE_TOWER_D := 6.0
const GATE_TOWER_TOP := 15.2
const GATE_TOWER_ROOF := 4.4
const GATE_PAD := 0.7            # 门塔前脸在行走带远端（GATE_Z0）之前 0.7 格
## 沿线塔（每侧两座）：外凸出墙线，给长直的侧墙节奏；front = 塔前脸 z
const FLANK_W := 6.0
const FLANK_D := 5.2
const FLANK_TOP := 14.4
const FLANK_ROOF := 3.8
const FLANK_FRONTS: Array[float] = [-7.4, -20.3]

var _window_mat: ShaderMaterial = null
var _roof_mat: Material = null


## 装配（hd2d_walls._build_walls 调；root = CityWalls 根）。
func build(root: Node3D, wx: float, tower: Material, dress: Material) -> void:
	var slit: Material = h.stone(h.TINT_SLIT, 1)
	_window_mat = h.stone(Color.WHITE, 2)
	_roof_mat = h.stone(h.TINT_ROOF, 1)
	_keep(root, tower, dress)
	for sx: float in [-1.0, 1.0]:
		for fz: float in FLANK_FRONTS:
			_tower(root, sx * wx, fz, FLANK_W, FLANK_D, FLANK_TOP, FLANK_ROOF,
					tower, dress, [[0.0, 4.4, 1.1], [0.0, 9.4, 1.1]])
		# 门塔：下层一扇高尖拱窗（读作门洞的影子），上层双窗
		_tower(root, sx * wx, h.gate_front_z(), GATE_TOWER_W, GATE_TOWER_D,
				GATE_TOWER_TOP, GATE_TOWER_ROOF, tower, dress,
				[[0.0, 3.4, 1.5], [-1.45, 9.8, 1.1], [1.45, 9.8, 1.1]])
	_wall_arcade(root, wx - w.WALL_T * 0.5, slit)


## 远塔：塔身 / 压顶 / 前缘角柱 / 双尖拱窗 + 上部小窗 / 四坡尖顶。
func _keep(root: Node3D, tower: Material, dress: Material) -> void:
	var face: float = h.BACK_WALL_Z + h.BACK_WALL_T * 0.5 + KEEP_PROUD
	var base: float = w.PLAT_H
	var zc: float = face - KEEP_D * 0.5
	var th: float = KEEP_TOP - base
	_box(root, tower, Vector3(KEEP_W, th, KEEP_D), Vector3(0.0, base + th * 0.5, zc))
	_box(root, dress, Vector3(KEEP_W + 0.5, 0.42, KEEP_D + 0.5),
			Vector3(0.0, KEEP_TOP - 0.21, zc))
	for sx: float in [-1.0, 1.0]:
		_box(root, dress, Vector3(0.52, th - 1.1, 0.52),
				Vector3(sx * (KEEP_W * 0.5 - 0.26), base + (th - 1.1) * 0.5, face + 0.26))
	_window(root, -1.5, 8.6, face, 1.25)
	_window(root, 1.5, 8.6, face, 1.25)
	_window(root, 0.0, 13.1, face, 0.8)
	_roof(root, 0.0, KEEP_TOP, KEEP_W + 0.9, KEEP_ROOF, zc, dress)


## 塔：塔身 / 压顶 / 前缘角柱 / 尖顶。windows = [[x 偏移, 窗台 y, 缩放], ...]，
## 全部开在朝镜头的前脸（z = front_z）上。
func _tower(root: Node3D, x: float, front_z: float, tw: float, td: float, top: float,
		roof_h: float, tower: Material, dress: Material, windows: Array) -> void:
	var tz: float = front_z - td * 0.5
	_box(root, tower, Vector3(tw, top, td), Vector3(x, top * 0.5, tz))
	_box(root, dress, Vector3(tw + 0.44, 0.42, td + 0.44), Vector3(x, top - 0.21, tz))
	for sx: float in [-1.0, 1.0]:
		_box(root, dress, Vector3(0.48, top - 0.9, 0.48),
				Vector3(x + sx * (tw * 0.5 - 0.24), (top - 0.9) * 0.5, front_z + 0.24))
	for wd: Array in windows:
		_window(root, x + float(wd[0]), float(wd[1]), front_z, float(wd[2]))
	_roof(root, x, top, tw + 0.8, roof_h, tz, dress)


## 后墙盲拱：勒脚之上等距的深色尖竖槽，给整面长墙比例尺与节奏。
func _wall_arcade(root: Node3D, half: float, slit: Material) -> void:
	var y: float = w.PLAT_H + 8.6
	var zf: float = h.BACK_WALL_Z + h.BACK_WALL_T * 0.5 + 0.025
	var x: float = -half + h.SLIT_STEP * 0.5
	while x < half:
		# 远塔身位（x ±4.2）不排
		if absf(x) > 5.5:
			_box(root, slit, Vector3(0.62, 3.2, 0.05), Vector3(x, y, zf))
		x += h.SLIT_STEP


# ─────────────────────────────── 小件 ────────────────────────────────

func _box(root: Node3D, mat: Material, size: Vector3, pos: Vector3) -> void:
	h._box(root, mat, size, pos)


## 尖拱窗贴花：贴图 2x4 格（k 为缩放），窗台落在 y_sill；贴在 +z 立面前 0.03 格。
func _window(root: Node3D, x: float, y_sill: float, z: float, k: float) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(2.0 * k, 4.0 * k)
	mi.mesh = q
	# 贴图里窗台石底缘在距顶 0.945 高度处：quad 中心 = 窗台 + (0.945 − 0.5) × 4k
	mi.position = Vector3(x, y_sill + 1.78 * k, z + 0.03)
	mi.material_override = _window_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


## 四坡尖顶：4 段圆柱棱锥转 45° 对齐轴向，底边长 side；顶上一颗石灰岩宝顶。
func _roof(root: Node3D, x: float, y_base: float, side: float, roof_h: float,
		z: float, dress: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.0
	cm.bottom_radius = side * 0.5 * sqrt(2.0)
	cm.height = roof_h
	cm.radial_segments = 4
	cm.cap_top = false
	cm.cap_bottom = false
	mi.mesh = cm
	mi.rotation.y = PI * 0.25
	mi.position = Vector3(x, y_base + roof_h * 0.5, z)
	mi.material_override = _roof_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var finial := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.2
	sph.height = 0.4
	finial.mesh = sph
	finial.position = Vector3(x, y_base + roof_h + 0.1, z)
	finial.material_override = dress
	finial.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(finial)
