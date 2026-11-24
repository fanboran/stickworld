extends RefCounted
## 攻城视觉件 —— 器械木构件拼装与损毁 dressing（纯静态装配库，无状态）。
##
## 器械（云梯/攻城塔/冲车/投石车）不走烘卡库（无现成卡）：按 building_kit
## 构件词汇用 TextureGenAPI 木纹 CPU 贴图 + Polygon2D/Line2D 拼出可辨识剪影
## —— 木纹梁柱/板条、绳索扎结、轮辐、投石抛臂，尺寸按 HD-2D 比例
## （24px/格，人高 ~76px 对齐火柴人剪影）。
## 损毁 dressing：城墙/城门/房屋破坏后的**就地**碎块 + 破门洞（局部表现，
## 不做整屏染色——红矩形退场）。
##
## 纪律：只装配 CanvasItem 子节点返回给调用方挂载；不碰任何战斗逻辑/数值。

## 木色板（与 building_gen C_WOOD_BEAM 系同族）
const WOOD := Color(0.36, 0.25, 0.14)
const WOOD_D := Color(0.28, 0.19, 0.10)
const WOOD_L := Color(0.46, 0.33, 0.19)
const ROPE := Color(0.55, 0.46, 0.28)
const IRON := Color(0.22, 0.22, 0.25)
const STONE := Color(0.62, 0.60, 0.56)
const STONE_D := Color(0.48, 0.46, 0.43)

## 贴图缓存（同尺寸木纹共用；进程级，纯派生）
static var _tex_cache: Dictionary = {}


static func _wood_tex(w: int, h: int, pillar: bool) -> ImageTexture:
	var key: String = "%d_%d_%d" % [w, h, int(pillar)]
	if not _tex_cache.has(key):
		_tex_cache[key] = TextureGenAPI.make_wood_pillar(w, h, WOOD) if pillar \
				else TextureGenAPI.make_wood_plank(w, h, WOOD)
	return _tex_cache[key]


## 矩形木件（贴图 Sprite2D）
static func _wood(parent: Node2D, name: String, w: float, h: float,
		pos: Vector2, rot: float = 0.0, pillar: bool = false) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.name = name
	sp.texture = _wood_tex(maxi(int(w), 2), maxi(int(h), 2), pillar)
	# 贴图按 1px=1px 世界铺（不缩放），尺寸即贴图生成尺寸
	sp.position = pos
	sp.rotation = rot
	parent.add_child(sp)
	return sp


## 多边形件
static func _poly(parent: Node2D, name: String, pts: PackedVector2Array,
		color: Color) -> Polygon2D:
	var p := Polygon2D.new()
	p.name = name
	p.polygon = pts
	p.color = color
	parent.add_child(p)
	return p


## 线件（绳索/板缝/辐条）
static func _line(parent: Node2D, name: String, pts: PackedVector2Array,
		width: float, color: Color) -> Line2D:
	var l := Line2D.new()
	l.name = name
	l.points = pts
	l.width = width
	l.default_color = color
	l.joint_mode = Line2D.LINE_JOINT_ROUND
	parent.add_child(l)
	return l


## 木轮（轮圈 + 辐条 + 轴心）：HD-2D 比例 r 10~14px
static func _wheel(parent: Node2D, name: String, pos: Vector2, r: float) -> void:
	var n := Node2D.new()
	n.name = name
	n.position = pos
	parent.add_child(n)
	_line(n, "Rim", PackedVector2Array([
		Vector2(-r, 0), Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0)]),
		3.0, WOOD_D)
	for i in 4:
		var a: float = TAU * float(i) / 4.0 + 0.4
		_line(n, "Spoke%d" % i, PackedVector2Array([
			Vector2(0, 0), Vector2(cos(a) * r, sin(a) * r)]), 2.0, WOOD)
	_poly(n, "Hub", PackedVector2Array([
		Vector2(-2.5, -2.5), Vector2(2.5, -2.5), Vector2(2.5, 2.5), Vector2(-2.5, 2.5)]), IRON)


## 绳扎结（交叉缠绕 ×2）
static func _lash(parent: Node2D, name: String, pos: Vector2, w: float) -> void:
	_line(parent, name + "A", PackedVector2Array([
		Vector2(pos.x - w * 0.5, pos.y - 3.0), Vector2(pos.x + w * 0.5, pos.y + 3.0)]),
		2.0, ROPE)
	_line(parent, name + "B", PackedVector2Array([
		Vector2(pos.x - w * 0.5, pos.y + 3.0), Vector2(pos.x + w * 0.5, pos.y - 3.0)]),
		2.0, ROPE)


# ─────────────────────────────── 器械装配 ────────────────────────────────

## 器械总装（原点 = 落地锚点，向上为 -y）：
##   ladder   云梯：双轨 + 横档 + 顶端搭钩，斜靠角 ~12°
##   tower    攻城塔：塔架层板 ×3 + 护板 + 前桥（deployed 时放平）+ 轮 ×4
##   ram      冲车：木棚顶（板条坡）+ 悬挂撞木（铁包头）+ 轮 ×4 + 棚柱
##   catapult 投石车：机架 + 抛臂（长杆 + 吊兜）+ 配重箱 + 绞盘 + 轮 ×2
## wide = 结构 half_w×2（px）；h = 结构 body_h（px）
static func build_engine(kind: String, wide: float, h: float) -> Node2D:
	var root := Node2D.new()
	root.name = "EngineVisual"
	match kind:
		"ladder":
			_build_ladder(root, h)
		"tower":
			_build_tower(root, wide, h)
		"ram":
			_build_ram(root, wide)
		"catapult":
			_build_catapult(root)
	return root


## 云梯：双轨竖梯（斜靠角）+ 横档 + 顶端双搭钩
static func _build_ladder(root: Node2D, h: float) -> void:
	var lean := 0.21  # 弧（≈12°）斜靠墙
	var rail_w := 5.0
	for sx in [-1.0, 1.0]:
		_wood(root, "Rail%d" % int(sx), rail_w, h,
				Vector2(sx * 11.0, -h * 0.5).rotated(lean), lean, true)
	var rungs := int(h / 26.0)
	for i in rungs:
		var t := (float(i) + 0.5) / float(rungs)
		var y := -h * t
		var x := (y + h * 0.5) * -tan(lean)
		_wood(root, "Rung%d" % i, 24.0, 4.0, Vector2(x, y), lean)
	# 顶端搭钩（越过墙垛的短臂）
	_wood(root, "HookL", 14.0, 4.0, Vector2(-6.0, -h + 4.0).rotated(lean), lean - 0.5)
	_wood(root, "HookR", 14.0, 4.0, Vector2(16.0, -h + 8.0).rotated(lean), lean - 0.5)
	_lash(root, "LashM", Vector2(2.0, -h * 0.45), 26.0)


## 攻城塔：层板塔架 + 前护板 + 可放平前桥 + 四轮
static func _build_tower(root: Node2D, wide: float, h: float) -> void:
	var hw := wide * 0.5
	# 四立柱（前后各一对其一，纵深省略——侧视剪影）
	for sx in [-1.0, 1.0]:
		_wood(root, "Post%d" % int(sx), 7.0, h, Vector2(sx * hw * 0.8, -h * 0.5), 0.0, true)
	# 层板 ×3 + 顶部平台
	var floors := 3
	for i in floors:
		var y := -h * (0.22 + 0.26 * float(i))
		_wood(root, "Floor%d" % i, wide, 6.0, Vector2(0, y))
		_lash(root, "Joint%d" % i, Vector2(-hw * 0.8, y + 4.0), 10.0)
		_lash(root, "JointR%d" % i, Vector2(hw * 0.8, y + 4.0), 10.0)
	_wood(root, "Deck", wide * 1.08, 7.0, Vector2(0, -h + 4.0))
	# 前护板（半高挡箭板，板条拼）
	for i in 3:
		_wood(root, "Shield%d" % i, wide * 0.92, 5.0, Vector2(0, -h + 10.0 + 7.0 * float(i)))
	# 前桥（放桥板——deployed 态搭上墙垛；默认竖收）
	var bridge := _wood(root, "Bridge", wide * 0.9, 6.0, Vector2(-2.0, -h + 8.0), -1.35)
	_lash(root, "BridgeLash", Vector2(-hw * 0.8, -h + 6.0), 8.0)
	# 背面斜撑 ×2
	_line(root, "BraceL", PackedVector2Array([
			Vector2(-hw * 0.7, -6.0), Vector2(-hw * 0.2, -h * 0.6)]), 3.0, WOOD_D)
	_line(root, "BraceR", PackedVector2Array([
			Vector2(hw * 0.7, -6.0), Vector2(hw * 0.2, -h * 0.6)]), 3.0, WOOD_D)
	_wheel(root, "WheelFL", Vector2(-hw * 0.66, 2.0), 11.0)
	_wheel(root, "WheelFR", Vector2(hw * 0.66, 2.0), 11.0)
	_wheel(root, "WheelBL", Vector2(-hw * 0.4, 10.0), 8.0)
	_wheel(root, "WheelBR", Vector2(hw * 0.4, 10.0), 8.0)
	root.set_meta("bridge", bridge)


## 冲车：坡棚（板条）+ 悬挂撞木（铁包头）+ 棚柱 + 四轮
static func _build_ram(root: Node2D, wide: float) -> void:
	var hw := wide * 0.5
	var shed_h := 46.0
	# 棚柱 ×3
	for i in 3:
		var x: float = -hw * 0.7 + float(i) * hw * 0.7
		_wood(root, "Post%d" % i, 6.0, shed_h, Vector2(x, -shed_h * 0.5 - 8.0), 0.0, true)
	# 坡棚顶（前后两坡板条）
	_wood(root, "RoofL", wide * 0.62, 5.0, Vector2(-hw * 0.26, -shed_h - 6.0), -0.42)
	_wood(root, "RoofR", wide * 0.62, 5.0, Vector2(hw * 0.26, -shed_h - 6.0), 0.42)
	_wood(root, "Ridge", wide * 0.5, 4.0, Vector2(0, -shed_h - 10.0))
	# 悬挂撞木（粗梁 + 铁包头 + 吊索）
	_wood(root, "Beam", wide * 1.15, 9.0, Vector2(0, -26.0), 0.0, true)
	_poly(root, "Head", PackedVector2Array([
			Vector2(hw * 0.62, -31.0), Vector2(hw * 0.78, -26.0),
			Vector2(hw * 0.62, -21.0), Vector2(hw * 0.5, -26.0)]), IRON)
	for sx in [-1.0, 1.0]:
		_line(root, "Sling%d" % int(sx), PackedVector2Array([
				Vector2(sx * hw * 0.3, -shed_h - 2.0), Vector2(sx * hw * 0.22, -30.0)]),
				2.0, ROPE)
	_wheel(root, "WheelFL", Vector2(-hw * 0.6, 2.0), 10.0)
	_wheel(root, "WheelFR", Vector2(hw * 0.6, 2.0), 10.0)
	_wheel(root, "WheelBL", Vector2(-hw * 0.6, 12.0), 10.0)
	_wheel(root, "WheelBR", Vector2(hw * 0.6, 12.0), 10.0)


## 投石车：机架 + 长抛臂（吊兜）+ 配重箱 + 绞盘 + 双轮
static func _build_catapult(root: Node2D) -> void:
	var hw := 30.0
	# 机架（双纵梁 + 横档）
	for sy in [-1.0, 1.0]:
		_wood(root, "Frame%d" % int(sy), 8.0, 64.0, Vector2(sy * 14.0, -26.0), 0.0, true)
	_wood(root, "Axle", 40.0, 7.0, Vector2(0, -34.0), 0.0, true)
	# 抛臂（从轴向后上扬的长杆）
	var arm := Node2D.new()
	arm.name = "Arm"
	arm.position = Vector2(0, -34.0)
	root.add_child(arm)
	_wood(arm, "Pole", 92.0, 7.0, Vector2(-24.0, -16.0), -0.62, true)
	# 吊兜（臂端短索 + 兜袋）
	_line(arm, "Sling", PackedVector2Array([
			Vector2(-66.0, -38.0), Vector2(-58.0, -52.0)]), 2.0, ROPE)
	_poly(arm, "Pouch", PackedVector2Array([
			Vector2(-62.0, -52.0), Vector2(-52.0, -54.0), Vector2(-50.0, -46.0),
			Vector2(-60.0, -45.0)]), WOOD_D)
	# 配重箱（轴前短臂端：木箱）
	var box := Node2D.new()
	box.name = "Counter"
	box.position = Vector2(26.0, -30.0)
	root.add_child(box)
	_poly(box, "Box", PackedVector2Array([
			Vector2(-9.0, 0), Vector2(9.0, 0), Vector2(11.0, 18.0), Vector2(-11.0, 18.0)]), WOOD_D)
	_line(box, "Bind", PackedVector2Array([Vector2(-8.0, 9.0), Vector2(8.0, 9.0)]), 2.0, ROPE)
	# 绞盘（后端横摇柄）
	_wood(root, "Winch", 26.0, 5.0, Vector2(-16.0, -14.0))
	_line(root, "Crank", PackedVector2Array([
			Vector2(-28.0, -14.0), Vector2(-32.0, -20.0)]), 2.5, IRON)
	# 拉索（绞盘到臂尾）
	_line(root, "Rope", PackedVector2Array([
			Vector2(-27.0, -15.0), Vector2(-48.0, -24.0)]), 2.0, ROPE)
	_wheel(root, "WheelL", Vector2(-16.0, 4.0), 12.0)
	_wheel(root, "WheelR", Vector2(16.0, 4.0), 12.0)


# ─────────────────────────────── 损毁 dressing ────────────────────────────────

## 破碎 dressing（就地碎块，不整屏染色）：kind 决定碎块语汇——
## wall/house = 石块堆 + 断梁；gate = 门板碎块（木）+ 石块；engine = 木料散落。
## wide = 结构宽（px）。原点 = 落地锚点。
static func build_debris(kind: String, wide: float) -> Node2D:
	var root := Node2D.new()
	root.name = "Debris"
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261125
	var hw := wide * 0.5
	if kind == "gate" or kind == "house":
		# 木料碎块（破门板/梁）
		for i in 5:
			var x: float = rng.randf_range(-hw * 0.8, hw * 0.8)
			_wood(root, "Plank%d" % i, rng.randf_range(16.0, 30.0), 4.0,
					Vector2(x, -3.0 - float(i) * 1.5), rng.randf_range(-0.5, 0.5))
	if kind != "ram" and kind != "catapult":
		# 石块堆（墙/门/房）
		for i in 6:
			var sx: float = rng.randf_range(-hw, hw)
			var r: float = rng.randf_range(4.0, 9.0)
			var shade: Color = STONE if i % 2 == 0 else STONE_D
			_poly(root, "Rock%d" % i, PackedVector2Array([
					Vector2(sx - r, -1.0), Vector2(sx - r * 0.4, -r * 1.4),
					Vector2(sx + r * 0.5, -r * 1.1), Vector2(sx + r, -1.0)]), shade)
	else:
		# 器械：散落木料 + 脱落轮
		for i in 4:
			_wood(root, "Scrap%d" % i, rng.randf_range(14.0, 26.0), 4.0,
					Vector2(rng.randf_range(-hw, hw), -2.0 - float(i)),
					rng.randf_range(-0.6, 0.6))
		_wheel(root, "FallWheel", Vector2(rng.randf_range(-hw * 0.6, hw * 0.6), 4.0), 9.0)
	return root


## 破门洞 dressing（城门毁后的门洞表现，局部小件）：拱洞熏黑 + 残留门框 +
## 歪斜断门板。挂城门锚点（wide = 门逻辑宽）。
static func build_breach(wide: float) -> Node2D:
	var root := Node2D.new()
	root.name = "Breach"
	var hw := wide * 0.42
	# 拱洞熏黑（半透明暗色拱形——叠在门洞位置，非整屏）
	var arch := Polygon2D.new()
	arch.name = "Scorch"
	var pts := PackedVector2Array()
	for i in 13:
		var a: float = PI * float(i) / 12.0
		pts.append(Vector2(-cos(a) * hw, -34.0 - sin(a) * 30.0))
	for i in 12:
		var a: float = PI * float(i) / 12.0
		pts.append(Vector2(cos(a) * hw, -34.0 - sin(a) * 30.0))
	pts.append(Vector2(hw, -2.0))
	pts.append(Vector2(-hw, -2.0))
	arch.polygon = pts
	arch.color = Color(0.07, 0.06, 0.05, 0.82)
	root.add_child(arch)
	# 歪斜断门板（一扇内倒、一扇外斜）
	_wood(root, "DoorFall", hw * 0.9, 40.0, Vector2(-hw * 0.3, -16.0), 1.15)
	_wood(root, "DoorLean", hw * 0.8, 38.0, Vector2(hw * 0.42, -14.0), -0.55)
	# 断框横木
	_wood(root, "Lintel", wide * 0.5, 5.0, Vector2(0, -58.0), 0.06)
	return root
