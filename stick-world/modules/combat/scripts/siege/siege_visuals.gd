extends RefCounted
## 攻城视觉件 v2 —— 器械/损毁/远景的 **3D 装配库**（纯静态，无状态）。
##
## 为什么是 3D：单位（billboard）、城墙 run、城门/民居卡都在 hd2d 的 3D 世界
## 里；器械若留在 2D 画布（canvas 恒在 3D 之上、且画布 y ≠ 3D 地面投影线），
## 必然悬空/错层（创始人点名的"轮子离地、脚不贴地"）。本库全部经
## `attach_to_hd` 挂进地图 `_hd`（Node3D），世界格坐标（24px/格、纵深基线
## 516px），与单位/墙同层同地面——贴地由 3D 保证，遮挡由深度测试保证。
##
## 装配词汇（building_kit 同族）：木纹梁柱/板条（TextureGenAPI CPU 贴图 →
## StandardMaterial3D）、铁件、轮辐、绳索；器械剪影按 HD-2D 比例
## （24px/格、人高 ≈3.2 格）。损毁 dressing = 就地碎块/破门洞（无整屏染色）。
## 远景层 = 远山剪影 ×2 + 地平线雾带 + 草地远景压暗 + 夯土战道（供演练场
## 治"天地硬切/地面纯色"——同挂 _hd，单位带之外不遮任何角色）。
## 落位换算走 HD-2D 投影契约（Hd2dPlacement.to_3d，z=(y−516)/24，+z 朝镜头）。
##
## 纪律：只装配 3D 子节点返回给调用方（或直接 attach_to_hd 挂地图）；
## 不碰任何战斗逻辑/数值。

## 木/铁/石色板（building_gen C_WOOD_BEAM 系同族）
const WOOD := Color(0.42, 0.30, 0.17)
const WOOD_D := Color(0.30, 0.21, 0.12)
const IRON := Color(0.20, 0.20, 0.23)
const STONE := Color(0.62, 0.60, 0.56)
const STONE_D := Color(0.46, 0.44, 0.41)
## 远景色板（空气感：山青灰、雾白）
const HILL_FAR := Color(0.42, 0.48, 0.55)
const HILL_NEAR := Color(0.35, 0.42, 0.48)
const FOG := Color(0.80, 0.84, 0.88)

## 材质缓存（同键共用；进程级纯派生）
static var _mat_cache: Dictionary = {}


# ─────────────────────────────── 材质 ────────────────────────────────

## 木纹材质（pillar=竖纹梁柱 / plank=横纹板）
static func wood_mat(pillar: bool) -> StandardMaterial3D:
	var key: String = "wood_%d" % int(pillar)
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = TextureGenAPI.make_wood_pillar(64, 64, WOOD) if pillar \
				else TextureGenAPI.make_wood_plank(64, 64, WOOD)
		m.roughness = 0.9
		_mat_cache[key] = m
	return _mat_cache[key]


## 石材材质（碎块/配重）
static func stone_mat() -> StandardMaterial3D:
	if not _mat_cache.has("stone"):
		var m := StandardMaterial3D.new()
		m.albedo_texture = TextureGenAPI.make_stone_dark(64, 64, STONE)
		m.roughness = 0.95
		_mat_cache["stone"] = m
	return _mat_cache["stone"]


## 纯色材质（铁件/远山/雾底色；unshaded = 剪影/雾不受光照）
static func flat_mat(color: Color, unshaded: bool = false) -> StandardMaterial3D:
	var key: String = "flat_%s_%d" % [color.to_html(), int(unshaded)]
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.9
		if unshaded:
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_cache[key] = m
	return _mat_cache[key]


## 地面贴图材质（ground_tiles 库；hd 供 _tex_abs 检索链——temp 优先回 res 副本）
static func ground_mat(tile: String, hd: Node, tint: Color = Color(1, 1, 1)) -> StandardMaterial3D:
	var key: String = "ground_" + tile
	if not _mat_cache.has(key):
		var m := StandardMaterial3D.new()
		var tex: Texture2D = null
		if hd != null and hd.has_method("_tex_abs"):
			tex = hd.call("_tex_abs", String(hd.get("_temp")) + "ground_tiles/" + tile)
		if tex == null:
			tex = load("res://modules/hd2d/assets/tex/ground_tiles/" + tile)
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


# ─────────────────────────────── 装配原语 ────────────────────────────────

## 盒件（木纹/石/铁；size 单位=格）
static func _box(parent: Node3D, name: String, size: Vector3, pos: Vector3,
		mat: StandardMaterial3D, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.rotation = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi


## 轮（圆柱侧放，轴沿 x）：r=半径，thick=轮厚
static func _wheel(parent: Node3D, name: String, pos: Vector3, r: float,
		thick: float = 0.22) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r
	cm.height = thick
	mi.mesh = cm
	mi.position = pos
	mi.rotation = Vector3(0, 0, PI / 2.0)
	mi.material_override = wood_mat(true)
	parent.add_child(mi)
	return mi


## 绳/索（细木色杆近似——3D 无 Line2D，细长盒替代）
static func _rope(parent: Node3D, name: String, from: Vector3, to: Vector3,
		thick: float = 0.05) -> void:
	var mid: Vector3 = (from + to) * 0.5
	var len: float = from.distance_to(to)
	var dir: Vector3 = (to - from).normalized()
	var mi := MeshInstance3D.new()
	mi.name = name
	var bm := BoxMesh.new()
	bm.size = Vector3(thick, len, thick)
	mi.mesh = bm
	mi.position = mid
	# 盒沿 y 长轴 → 对齐 dir
	if dir.length_squared() > 0.001:
		var up := Vector3.UP
		var axis := up.cross(dir)
		if axis.length_squared() > 0.0001:
			mi.basis = Basis(Quaternion(axis.normalized(),
					acos(clampf(dir.dot(up), -1.0, 1.0))))
	mi.material_override = flat_mat(Color(0.55, 0.46, 0.28))
	parent.add_child(mi)


## 画布 px → 世界格（投影契约唯一出口 Hd2dPlacement.to_3d；y=0 踩地）
static func px_to_world(x_px: float, y_px: float) -> Vector3:
	return Hd2dPlacement.to_3d(Vector2(x_px, y_px))


## 挂进地图 HD-2D 世界（本库唯一挂载出口）
static func attach_to_hd(hd: Node, node: Node3D, world_pos: Vector3) -> void:
	hd.add_child(node)
	node.position = world_pos


# ─────────────────────────────── 器械装配 ────────────────────────────────

## 器械总装（世界格坐标，原点=落地锚点，+x 朝墙面向）：
## ladder 云梯（双轨+横档+搭钩，斜倚）/ tower 攻城塔（层板塔架+前桥+四轮）/
## ram 冲车（坡棚+悬挂铁包撞木+四轮）/ catapult 投石车（机架+抛臂+配重+绞盘）。
## wide_cells/h_cells = 逻辑宽高（格；仅用于比例参考，剪影尺寸按 HD-2D 定格）。
static func build_engine(kind: String, hd: Node, x_px: float, y_px: float,
		wide_cells: float = 3.0, h_cells: float = 6.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Engine_" + kind
	attach_to_hd(hd, root, px_to_world(x_px, y_px))
	match kind:
		"ladder":
			_build_ladder(root)
		"tower":
			_build_tower(root)
		"ram":
			_build_ram(root)
		"catapult":
			_build_catapult(root)
	return root


## 云梯：双轨斜倚（≈14°朝 +x 倾）+ 横档 + 顶端搭钩 + 中部绳扎
static func _build_ladder(root: Node3D) -> void:
	var lean := 0.24
	var h := 6.2
	var pivot := Node3D.new()
	pivot.name = "Lean"
	pivot.position = Vector3(-0.4, 0, 0)
	pivot.rotation = Vector3(0, 0, -lean)
	root.add_child(pivot)
	for sz in [-1.0, 1.0]:
		_box(pivot, "Rail%d" % int(sz), Vector3(0.1, h, 0.14),
				Vector3(sz * 0.22, h * 0.5, 0), wood_mat(true))
	var rungs := 8
	for i in rungs:
		var y: float = h * (float(i) + 0.5) / float(rungs)
		_box(pivot, "Rung%d" % i, Vector3(0.5, 0.06, 0.07),
				Vector3(0, y, 0), wood_mat(false))
	# 顶端搭钩（越过垛口的短臂）
	_box(pivot, "Hook", Vector3(0.7, 0.09, 0.12), Vector3(0.5, h - 0.15, 0), wood_mat(false))
	_rope(pivot, "Lash", Vector3(-0.24, h * 0.55, 0), Vector3(0.24, h * 0.55, 0.02))


## 攻城塔：四柱层板塔架 + 顶部平台 + 前护板 + 可放平前桥 + 四轮
static func _build_tower(root: Node3D) -> void:
	var h := 7.2
	var hw := 1.05
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_box(root, "Post%d%d" % [int(sx), int(sy)],
					Vector3(0.16, h, 0.16), Vector3(sx * hw, h * 0.5, sy * 0.7),
					wood_mat(true))
	# 层板 ×3 + 顶台
	for i in 3:
		_box(root, "Floor%d" % i, Vector3(2.5, 0.1, 1.7),
				Vector3(0, h * (0.25 + 0.22 * float(i)), 0), wood_mat(false))
	_box(root, "Deck", Vector3(2.8, 0.12, 1.9), Vector3(0, h - 0.05, 0), wood_mat(false))
	# 前护板（x+ 面，挡箭板条 ×3）
	for i in 3:
		_box(root, "Shield%d" % i, Vector3(0.07, 0.26, 1.6),
				Vector3(hw + 0.06, h - 0.5 + 0.3 * float(i), 0), wood_mat(false))
	# 前桥（pivot 在塔顶前缘，deployed 后由宿主放平指向 +x）
	var bridge_pivot := Node3D.new()
	bridge_pivot.name = "BridgePivot"
	bridge_pivot.position = Vector3(hw, h - 0.3, 0)
	bridge_pivot.rotation = Vector3(0, 0, -1.25)   # 收起（斜竖）
	root.add_child(bridge_pivot)
	_box(bridge_pivot, "Bridge", Vector3(2.6, 0.1, 1.3),
			Vector3(1.3, 0, 0), wood_mat(false))
	root.set_meta("bridge", bridge_pivot)
	# 斜撑 + 轮 ×4
	_rope(root, "BraceL", Vector3(-hw * 0.8, 0.1, -0.7), Vector3(-0.3, h * 0.55, -0.3))
	_rope(root, "BraceR", Vector3(hw * 0.8, 0.1, 0.7), Vector3(0.3, h * 0.55, 0.3))
	_wheel(root, "WheelFL", Vector3(-hw, 0.45, -0.7), 0.45)
	_wheel(root, "WheelFR", Vector3(hw, 0.45, -0.7), 0.45)
	_wheel(root, "WheelBL", Vector3(-hw, 0.45, 0.7), 0.45)
	_wheel(root, "WheelBR", Vector3(hw, 0.45, 0.7), 0.45)


## 冲车：坡棚（两坡板条+脊梁）+ 悬挂撞木（铁包头）+ 棚柱 + 四轮
static func _build_ram(root: Node3D) -> void:
	var hl := 1.7
	var shed_h := 1.75
	# 棚柱 ×3
	for i in 3:
		var x: float = -hl * 0.7 + float(i) * hl * 0.7
		_box(root, "Post%d" % i, Vector3(0.13, shed_h, 0.13),
				Vector3(x, shed_h * 0.5 + 0.35, 0), wood_mat(true))
	# 坡棚顶（前后两坡 + 脊梁）
	_box(root, "RoofL", Vector3(hl * 0.75, 0.09, 1.15),
			Vector3(-hl * 0.3, shed_h + 0.42, 0), wood_mat(false), Vector3(0, 0, 0.4))
	_box(root, "RoofR", Vector3(hl * 0.75, 0.09, 1.15),
			Vector3(hl * 0.3, shed_h + 0.42, 0), wood_mat(false), Vector3(0, 0, -0.4))
	_box(root, "Ridge", Vector3(hl * 0.6, 0.1, 1.25),
			Vector3(0, shed_h + 0.62, 0), wood_mat(true))
	# 悬挂撞木（粗梁 + 铁包头 + 吊索 ×2）
	_box(root, "Beam", Vector3(3.4, 0.28, 0.28), Vector3(0.1, 0.95, 0), wood_mat(true))
	_box(root, "Head", Vector3(0.3, 0.4, 0.4), Vector3(1.75, 0.95, 0), flat_mat(IRON))
	_rope(root, "SlingL", Vector3(-0.5, shed_h + 0.3, 0), Vector3(-0.7, 1.1, 0))
	_rope(root, "SlingR", Vector3(0.7, shed_h + 0.3, 0), Vector3(0.85, 1.1, 0))
	_wheel(root, "WheelFL", Vector3(-1.05, 0.42, -0.55), 0.42)
	_wheel(root, "WheelFR", Vector3(1.05, 0.42, -0.55), 0.42)
	_wheel(root, "WheelBL", Vector3(-1.05, 0.42, 0.55), 0.42)
	_wheel(root, "WheelBR", Vector3(1.05, 0.42, 0.55), 0.42)


## 投石车：双纵梁机架 + 横轴 + 上扬抛臂（吊兜）+ 配重箱 + 绞盘拉索 + 双轮
static func _build_catapult(root: Node3D) -> void:
	for sy in [-1.0, 1.0]:
		_box(root, "Frame%d" % int(sy), Vector3(0.22, 0.16, 2.4),
				Vector3(sy * 0.32, 0.32, -0.2), wood_mat(true))
	_box(root, "Axle", Vector3(1.0, 0.14, 0.14), Vector3(0, 0.72, -0.2), wood_mat(true))
	# 抛臂（pivot 在横轴；尾低头高，臂端吊兜）
	var arm := Node3D.new()
	arm.name = "Arm"
	arm.position = Vector3(0, 0.72, -0.2)
	arm.rotation = Vector3(0, 0, 0.5)
	root.add_child(arm)
	_box(arm, "Pole", Vector3(0.18, 3.1, 0.18), Vector3(0, 0.9, 0), wood_mat(true))
	_box(arm, "Pouch", Vector3(0.34, 0.26, 0.3), Vector3(0, 2.35, 0), wood_mat(false))
	_rope(arm, "ArmSling", Vector3(-0.16, 2.2, 0), Vector3(0.16, 2.2, 0))
	# 配重箱（轴后短臂端）
	_box(root, "Counter", Vector3(0.66, 0.7, 0.55), Vector3(0, 0.75, 0.55), wood_mat(false))
	_rope(root, "CounterBind", Vector3(-0.33, 1.0, 0.55), Vector3(0.33, 1.0, 0.55))
	# 绞盘 + 拉索（绞盘到臂尾）
	_box(root, "Winch", Vector3(0.4, 0.16, 0.16), Vector3(-0.5, 0.5, 0.5), wood_mat(false))
	_rope(root, "Rope", Vector3(-0.55, 0.55, 0.5), Vector3(-0.75, 0.85, -0.2))
	_wheel(root, "WheelL", Vector3(-0.5, 0.5, -0.35), 0.5)
	_wheel(root, "WheelR", Vector3(0.5, 0.5, -0.35), 0.5)


# ─────────────────────────────── 损毁 dressing ────────────────────────────────

## 破碎 dressing（就地碎块，无整屏染色）：wall/house=石块堆+断梁；gate=门板
## 碎块（木）+石块；器械=木料散落+脱落轮。挂 _hd（世界地面）。
static func build_debris(kind: String, hd: Node, x_px: float, y_px: float,
		wide_cells: float = 3.0) -> Node3D:
	var root := Node3D.new()
	root.name = "Debris_" + kind
	attach_to_hd(hd, root, px_to_world(x_px, y_px))
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125
	var hw := wide_cells * 0.5
	if kind == "gate" or kind == "house":
		for i in 5:
			_box(root, "Plank%d" % i,
					Vector3(rng.randf_range(0.5, 0.9), 0.08, 0.14),
					Vector3(rng.randf_range(-hw * 0.8, hw * 0.8), 0.06,
							rng.randf_range(-0.5, 0.5)),
					wood_mat(false),
					Vector3(0, rng.randf_range(-0.5, 0.5), rng.randf_range(-0.12, 0.12)))
	if kind != "ram" and kind != "catapult":
		for i in 6:
			var sx2: float = rng.randf_range(-hw, hw)
			var sz2: float = rng.randf_range(-0.8, 0.8)
			var r: float = rng.randf_range(0.14, 0.3)
			_box(root, "Rock%d" % i, Vector3(r, r * 0.7, r),
					Vector3(sx2, r * 0.3, sz2), stone_mat(),
					Vector3(0, rng.randf_range(0.0, 1.5), 0))
	else:
		for i in 4:
			_box(root, "Scrap%d" % i,
					Vector3(rng.randf_range(0.4, 0.8), 0.08, 0.12),
					Vector3(rng.randf_range(-hw, hw), 0.05,
							rng.randf_range(-0.6, 0.6)),
					wood_mat(false), Vector3(0, rng.randf_range(0, 1.2), 0))
		_wheel(root, "FallWheel",
				Vector3(rng.randf_range(-hw * 0.6, hw * 0.6), 0.32, 0.3), 0.3)
	return root


## 破门洞 dressing（城门毁后门洞表现，局部小件）：拱洞熏黑薄面 + 歪斜断门板
## + 残框横木。挂 _hd，锚点 = 门楼基线（x 对齐、z 对齐门洞）。
static func build_breach(wide_cells: float, hd: Node, x_px: float, y_px: float) -> Node3D:
	var root := Node3D.new()
	root.name = "Breach"
	attach_to_hd(hd, root, px_to_world(x_px, y_px))
	var hw := wide_cells * 0.42
	# 拱洞熏黑（竖薄片，半透明深色）
	var scorch := MeshInstance3D.new()
	scorch.name = "Scorch"
	var pm := PlaneMesh.new()
	pm.size = Vector2(hw * 2.0, 2.6)
	scorch.mesh = pm
	scorch.position = Vector3(0, 1.3, 0.1)
	scorch.rotation = Vector3(deg_to_rad(-90), 0, 0)
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.08, 0.07, 0.06, 0.85)
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	scorch.material_override = sm
	root.add_child(scorch)
	# 歪斜断门板（一扇内倒、一扇外斜）+ 残框横木
	_box(root, "DoorFall", Vector3(hw * 1.5, 1.6, 0.1),
			Vector3(-hw * 0.4, 0.6, 0.05), wood_mat(false),
			Vector3(0.25, 0.3, 1.15))
	_box(root, "DoorLean", Vector3(hw * 1.3, 1.5, 0.1),
			Vector3(hw * 0.5, 0.55, -0.05), wood_mat(false),
			Vector3(-0.2, 0, -0.55))
	_box(root, "Lintel", Vector3(wide_cells * 0.8, 0.16, 0.16),
			Vector3(0, 2.3, 0), wood_mat(true), Vector3(0, 0, 0.06))
	return root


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
