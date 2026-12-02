extends Node2D
## 单一批量绘制后端 —— 所有角色共用一个 CanvasItem，两次 draw_multiline 提交。
##
## 画风契约（2026-12-02 创始人点正「和之前一样吗」）：**必须复刻旧 stick_rig
## 的火柴人剪影**，不是细线骨架图。口径直接取 stickman_skeleton.gd：
##   · 肢体 = SKELETON_DATA.thickness 23px 圆头胶囊（Line2D LINE_CAP_ROUND）
##   · 外描边 = OUTLINE_WIDTH 2px/侧 → 描边线宽 27px、填充线宽 23px
##   · 头 = id 10 的 TYPE_CIRCLE，r = length/2 = 19px，描边 r+2
##   · 身体色 / 武器色 / 护手色 = DEFAULT_BODY / DEFAULT_WEAPON / DEFAULT_GUARD
##   · 全局两遍：所有描边先画、所有填充后画，只在剪影外轮廓出白线
## 旧链每单位 30+ Node2D、87 draw、五个状态写入者；这里没有单位节点。
##
## 圆头实现：draw_multiline 只有平头，直接画粗线会在膝/肘转角留下楔形缺口。
## 每段沿自身方向两端各外扩 CAP_EXT（≈0.6×半径），相邻段互相盖住平头边缘，
## 视觉等价于圆头胶囊；仍是两次提交，不增加 draw call。
##
## LOD：0 近景完整骨骼+武器，1 中景省末端，2 远景 4 段剪影。
## 武器握点唯一来源 = 姿态表的 hand_inner / hand_outer。

const BODY := Color(0.1560398, 0.15568888, 0.18235794, 1.0)
const OUTLINE := Color(1.0, 1.0, 1.0, 1.0)
const STEEL := Color(0.72, 0.74, 0.78, 1.0)
const GUARD := Color(0.65, 0.45, 0.18, 1.0)
const TEAM_A := Color(0.36, 0.62, 0.86, 1.0)
const TEAM_B := Color(0.86, 0.42, 0.36, 1.0)

## 旧骨架：thickness 23 + OUTLINE_WIDTH 2×2
const FILL_W := 23.0
const STROKE_W := 27.0
const HEAD_R := 19.0
const OUTLINE_PX := 2.0
const CAP_EXT := 7.0

## 旧骨架部件链 —— 逐项照抄 stickman_skeleton.SKELETON_DATA / EXTRA_LIMBS 的
## length（骨长即部件长）与父子顺序，thickness 恒 23、type 恒 TYPE_ROUND_SEG。
## 每一项：[from_joint, to_joint, fixed_length]
## 方向由新姿态的关节链给出，长度恒定 = 旧 Line2D 刚体部件；起点从上一段
## 终点续接 = 旧 Bone2D 父子变换。这样形状与旧骨架逐像素同源，不再用
## 「关节坐标直接连线」的近似（那会把躯干画成 23px 直柱、手臂折成三角）。
const LIMB_CHAINS: Array = [
	# 躯干：骨 6(31) → 22(16) → 7(15) → EXTRA 20(31)
	[0, 2, 31.0], [2, 3, 16.0], [3, 4, 15.0], [4, 5, 31.0],
	# 外臂：骨 18(64) → 1(64) → 2(49)
	[5, 7, 64.0], [7, 9, 64.0], [9, 10, 49.0],
	# 内臂：骨 9(50) → 10(38) → 手(11)
	[5, 12, 50.0], [12, 13, 38.0], [13, 14, 11.0],
	# 外腿：骨 16(66) → 3(69) → 脚(11)
	[0, 15, 66.0], [15, 17, 69.0], [17, 18, 11.0],
	# 内腿：骨 17(66) → 11(69) → 脚(11)
	[0, 20, 66.0], [20, 21, 69.0], [21, 22, 11.0],
]
const HEAD_JOINT := 6
const NECK_JOINT := 5
const HAND_IN := 13
const HAND_OUT := 9

var kernel = null
var show_ground := true
var debug_draw_calls := 0
var last_draw_units := 0

# 每帧复用，避免 Packed*Array 传参时的写时复制
var _lines := PackedVector2Array()
var _heads := PackedVector2Array()
var _head_rs := PackedFloat32Array()
var _weapons := PackedVector2Array()
var _guards := PackedVector2Array()
var _shields := PackedVector2Array()
var _bows := PackedVector2Array()
var _dots_a := PackedVector2Array()
var _dots_b := PackedVector2Array()
var _nails := PackedVector2Array()
## 武器贴图按材质合批：每个贴图一个 quad 批次，全场一次三角形提交，
## 不逐单位 draw_texture（那会把 196 单位的 draw 从 622 拉到 9600+）。
var _weapon_batches: Dictionary = {}

## 武器贴图 / 握点 / scale 经 stick_rig api.gd 的 visual_spec 查表取得
## （与 2D 实体 / HD-2D 镜像同一真相源），本文件不持有跨模块贴图路径。
const CharAPI := preload("res://modules/character/api.gd")


func _draw() -> void:
	last_draw_units = 0
	debug_draw_calls = 0
	if kernel == null or kernel.table == null or kernel.soa == null:
		return
	var ground_y: float = float(kernel.soa.ground_y[0]) \
			if kernel.soa.count > 0 else 131.0
	# 全场共用同一 rig→屏幕换算（接入层 RIG_TO_SCREEN=0.35625，展示台=1.0）。
	# 线宽必须和坐标一起缩，否则缩小后变成「矮胖粗线团」而不是火柴人。
	var rs: float = float(kernel.soa.unit_scale[0]) \
			if kernel.soa.count > 0 else 1.0
	if show_ground:
		draw_line(Vector2(-4000, ground_y), Vector2(4000, ground_y),
				Color(0.34, 0.37, 0.42, 0.8), 1.0)
		debug_draw_calls += 1
	_lines.clear()
	_heads.clear()
	_head_rs.clear()
	_weapons.clear()
	_guards.clear()
	_shields.clear()
	_bows.clear()
	_dots_a.clear()
	_dots_b.clear()
	_nails.clear()
	_weapon_batches.clear()
	for i in int(kernel.soa.count):
		_collect_unit(i)
		last_draw_units += 1
	# ── 全局两遍：所有描边先画，所有填充后画（旧 rig「只在剪影外轮廓出线」）──
	draw_multiline(_lines, OUTLINE, STROKE_W * rs)
	debug_draw_calls += 1
	for h in _heads.size():
		draw_circle(_heads[h], _head_rs[h] + OUTLINE_PX * rs, OUTLINE)
		debug_draw_calls += 1
	draw_multiline(_lines, BODY, FILL_W * rs)
	debug_draw_calls += 1
	for h in _heads.size():
		draw_circle(_heads[h], _head_rs[h], BODY)
		debug_draw_calls += 1
	# ── 武器贴图：同名贴图合批成一次 triangle_array（旧贴图原样+GripPoint落手）──
	for key in _weapon_batches.keys():
		var batch: Dictionary = _weapon_batches[key] as Dictionary
		var tex: Texture2D = batch["tex"] as Texture2D
		var pts: PackedVector2Array = batch["pts"] as PackedVector2Array
		var uvs: PackedVector2Array = batch["uvs"] as PackedVector2Array
		var idx: PackedInt32Array = batch["idx"] as PackedInt32Array
		var cols: PackedColorArray = batch["cols"] as PackedColorArray
		RenderingServer.canvas_item_add_triangle_array(
				get_canvas_item(), idx, pts, cols, uvs,
				PackedInt32Array(), PackedFloat32Array(), tex.get_rid(), -1)
		debug_draw_calls += 1
	# ── 阵营点 / 弓弦 ──
	for i in range(0, _bows.size(), 2):
		var c: Vector2 = _bows[i]
		draw_arc(c, 26.0 * rs, -PI * 0.55, PI * 0.55, 10, STEEL, 3.0 * rs)
		debug_draw_calls += 1
	for c in _dots_a:
		draw_circle(c, 2.5 * rs, TEAM_A)
		debug_draw_calls += 1
	for c in _dots_b:
		draw_circle(c, 2.5 * rs, TEAM_B)
		debug_draw_calls += 1
	# 旧 sword.png 柄部有一簇白色铆钉；仅近景补，远景不增 draw call。
	for c in _nails:
		draw_circle(c, 2.5 * rs, OUTLINE)
		debug_draw_calls += 1


func _collect_unit(i: int) -> void:
	var off: int = i * int(kernel.table.channels)
	var buf: PackedFloat32Array = kernel.pose
	if off + int(kernel.table.channels) > buf.size():
		return
	var ox: float = kernel.soa.world_x[i]
	var s: float = kernel.soa.unit_scale[i]
	var oy: float = kernel.soa.ground_y[i] - 131.0 * s
	var face: float = kernel.soa.facing[i]
	var level: int = int(kernel.soa.lod[i])
	var p := func(idx: int) -> Vector2:
		var k: int = off + idx * 2
		return Vector2(ox + buf[k] * face * s, oy + buf[k + 1] * s)
	# 照旧骨架逐部件绘制：长度固定、起点续接父段终点、方向取关节链。
	# 与「关节坐标直接连线」不同，这是刚体线段，形状与旧 Line2D 同源。
	var cursor: Vector2 = Vector2.ZERO
	var last_to: int = -1
	var prev_angle: float = -PI * 0.5
	for spec in LIMB_CHAINS:
		var sc: Array = spec as Array
		var from: int = int(sc[0])
		var to: int = int(sc[1])
		var fixed_len: float = float(sc[2])
		if level >= 2 and fixed_len <= 16.0:
			continue
		var a: Vector2 = p.call(from)
		if from == last_to:
			a = cursor
		else:
			cursor = a
		var b: Vector2 = p.call(to)
		var d: Vector2 = b - a
		var ang: float = d.angle() if d.length_squared() > 0.001 else prev_angle
		prev_angle = ang
		var seg: Vector2 = Vector2(cos(ang), sin(ang)) * fixed_len * s
		# 短段（脚/手末端 11px）自身已≈圆头，再延长会拉成尖刺。
		_add_capsule_line(cursor, cursor + seg, s, fixed_len > 20.0)
		cursor += seg
		last_to = to
	# 头圆：圆心由颈→头方向反推 HEAD_R，随低头/仰头转动
	var neck: Vector2 = p.call(NECK_JOINT)
	var head: Vector2 = p.call(HEAD_JOINT)
	var up: Vector2 = -(head - neck).normalized() if head.distance_squared_to(neck) > 1.0 \
			else Vector2.UP
	_heads.append(head + up * HEAD_R * s)
	_head_rs.append(HEAD_R * s)
	if level >= 2:
		return
	_collect_weapon(i, p, face, s)
	var feet: Vector2 = p.call(17)
	var dot := Vector2(feet.x, oy + 133.0 * s)
	if level <= 1:
		if kernel.soa.team[i] < 0.5:
			_dots_a.append(dot)
		else:
			_dots_b.append(dot)


## 平头粗线 → 圆头胶囊的等价近似：两端沿轴向外扩，相邻段互相盖住平头边缘。
func _add_capsule_line(a: Vector2, b: Vector2, s: float,
		do_cap: bool = true) -> void:
	var d: Vector2 = b - a
	if d.length_squared() < 0.0001:
		return
	var ext: Vector2 = d.normalized() * CAP_EXT * s if do_cap else Vector2.ZERO
	_lines.append(a - ext)
	_lines.append(b + ext)


## 武器完美形状复刻：不画近似粗线，直接用旧 tscn 的原贴图 + GripPoint。
## 握点唯一来源仍是姿态表的 innerhand / outerhand，杜绝「剑飘在肩旁」。
func _collect_weapon(i: int, p: Callable, face: float, s: float) -> void:
	var act: String = str(kernel.table.action_name(kernel.soa.action_id[i]))
	var kind: String = "sword"
	if "spear" in act:
		kind = "spear"
	elif "pickaxe" in act:
		kind = "pickaxe"
	elif "staff" in act:
		kind = "staff"
	elif "bow" in act:
		kind = "bow"
	elif "block" in act:
		kind = "shield"
	var hand: Vector2 = p.call(HAND_OUT) if kind == "shield" else p.call(HAND_IN)
	# 贴图的剑轴原始朝上(-PI/2)，故 transform 旋转 = dir.angle()+PI/2。
	# 各武器的默认持握方向与旧参考帧一致：剑斜前上、矛几乎竖、盾正面。
	var dir: Vector2 = Vector2(0.72 * face, -0.69).normalized()
	if kind == "spear" or kind == "pickaxe" or kind == "staff":
		dir = Vector2(0.14 * face, -0.99).normalized()
	elif kind == "shield":
		dir = Vector2(0.10 * face, -0.995).normalized()
	elif kind == "bow":
		dir = Vector2(0.58 * face, -0.815).normalized()
	if "attack" in act or "throw" in act:
		dir = Vector2(0.95 * face, -0.31).normalized()
	# 把贴图 quad 变换后塞进同名贴图批次：一次 canvas_item_add_triangle_array
	# 画完全场同类武器，不再每单位 draw_texture。
	var visual: Dictionary = CharAPI.weapon_visual(kind)
	if visual.is_empty():
		return
	var tex: Texture2D = visual["texture"] as Texture2D
	var grip: Vector2 = visual["grip"] as Vector2
	var spr_scale: Vector2 = visual["sprite_scale"] as Vector2
	var scl: float = spr_scale.x * s
	var sz: Vector2 = tex.get_size()
	var half: Vector2 = sz * 0.5
	var origin: Vector2 = -half - grip       # 贴图左上角（对应 draw_texture 位置）
	var ang: float = dir.angle() + PI * 0.5
	var ca: float = cos(ang)
	var sa: float = sin(ang)
	var key: String = tex.resource_path
	if not _weapon_batches.has(key):
		_weapon_batches[key] = {"tex": tex, "pts": PackedVector2Array(),
				"uvs": PackedVector2Array(), "idx": PackedInt32Array(),
				"cols": PackedColorArray()}
	var batch: Dictionary = _weapon_batches[key] as Dictionary
	var pts: PackedVector2Array = batch["pts"] as PackedVector2Array
	var uvs: PackedVector2Array = batch["uvs"] as PackedVector2Array
	var idx: PackedInt32Array = batch["idx"] as PackedInt32Array
	var cols: PackedColorArray = batch["cols"] as PackedColorArray
	var base: int = pts.size()
	var corners: Array = [Vector2(0.0, 0.0), Vector2(sz.x, 0.0),
			sz, Vector2(0.0, sz.y)]
	var uv_corners: Array = [Vector2(0.0, 0.0), Vector2(1.0, 0.0),
			Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	for c in corners:
		var lp: Vector2 = (origin + (c as Vector2)) * scl
		pts.append(hand + Vector2(ca * lp.x - sa * lp.y,
				sa * lp.x + ca * lp.y))
	for uv in uv_corners:
		uvs.append(uv as Vector2)
		cols.append(Color.WHITE)
	idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	batch["pts"] = pts
	batch["uvs"] = uvs
	batch["idx"] = idx
	batch["cols"] = cols
	if kind == "bow":
		# bow.png 只有弓身，弓弦仍解析画一条细线
		_bows.append(p.call(HAND_OUT))
		_bows.append(Vector2.ZERO)
