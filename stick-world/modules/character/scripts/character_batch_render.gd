extends Node2D
## 单一批量绘制后端 —— 所有角色共用一个 CanvasItem，肢体两次 triangle_array 提交。
##
## 画风 = 旧 stick_rig 的**等效转译**（不是近似）：
##   · 段 = 旧 SKELETON_DATA「父骨原点→子骨位置」，长度/父子关系逐项照抄
##   · 每段是 Line2D.LINE_CAP_ROUND 圆头胶囊：矩形 + 两端半圆扇形三角形
##   · OUTLINE_WIDTH 2px/侧 → 描边宽 27、填充宽 23；头 = id10 圆 r19
##   · 全局两遍：所有描边先提交、所有填充后提交，只在剪影外轮廓出白线
##   · 脚掌面恒按踏面切向（足底法线朝下），不随小腿翻转
##   · 武器贴图经 stick_rig api.gd 取 visual_spec，按材质合批一次提交
## 旧链每单位 30+ Node2D / 87 draw / 五写入者；这里没有单位节点。

const BODY := Color(0.1560398, 0.15568888, 0.18235794, 1.0)
const OUTLINE := Color(1.0, 1.0, 1.0, 1.0)
const STEEL := Color(0.72, 0.74, 0.78, 1.0)
const GUARD := Color(0.65, 0.45, 0.18, 1.0)
const TEAM_A := Color(0.36, 0.62, 0.86, 1.0)
const TEAM_B := Color(0.86, 0.42, 0.36, 1.0)

const FILL_W := 23.0
const STROKE_W := 27.0
const HEAD_R := 19.0
const OUTLINE_PX := 2.0
const CAP_SEGS := 4          ## 半圆扇形分段（8 段/端，缩小时轮廓仍圆）

## 旧骨架段：[起关节, 终关节, 旧骨长, 旧骨id]
## bone 16/17/18/19/9 是占位骨（与父同点、只传旋转），姿态表里
## thigh_outer(15)/upper_arm_outer(7) 就落在髋/肩同点——绝不能拿它们当
## 段起点，否则零长段+反曲。真正的大臂是 5→8（肩→肘）、大腿是 0→16。
const LIMB_SEGMENTS: Array = [
	[0, 2, 31.0, 6], [2, 3, 16.0, 22], [3, 4, 15.0, 7], [4, 5, 31.0, 20],
	[5, 8, 64.0, 18], [8, 9, 49.0, 1],
	[5, 12, 64.0, 19], [12, 13, 49.0, 14],
	[0, 16, 66.0, 3], [16, 17, 69.0, 4], [17, 18, 11.0, 5],
	[0, 20, 66.0, 11], [20, 21, 69.0, 12], [21, 22, 11.0, 13],
]
const HEAD_JOINT := 6
const NECK_JOINT := 5
const HAND_IN := 13
const HAND_OUT := 9

var kernel = null
var show_ground := true
var debug_draw_calls := 0
var last_draw_units := 0

# 圆头胶囊三角形批（描边/填充各一批，全场两次提交）
var _stroke_pts := PackedVector2Array()
var _stroke_idx := PackedInt32Array()
var _stroke_col := PackedColorArray()
var _fill_pts := PackedVector2Array()
var _fill_idx := PackedInt32Array()
var _fill_col := PackedColorArray()
# 头圆（描边/填充合批进各自三角形批，不逐圆 draw_circle）
var _head_centers := PackedVector2Array()
var _head_radii := PackedFloat32Array()
# 武器贴图按材质合批
var _weapon_batches: Dictionary = {}
var _bows := PackedVector2Array()
var _dots_a := PackedVector2Array()
var _dots_b := PackedVector2Array()

const CharAPI := preload("res://modules/character/api.gd")


func _draw() -> void:
	last_draw_units = 0
	debug_draw_calls = 0
	if kernel == null or kernel.table == null or kernel.soa == null:
		return
	var ground_y: float = float(kernel.soa.ground_y[0]) \
			if kernel.soa.count > 0 else 131.0
	var rs: float = float(kernel.soa.unit_scale[0]) \
			if kernel.soa.count > 0 else 1.0
	if show_ground:
		draw_line(Vector2(-4000, ground_y), Vector2(4000, ground_y),
				Color(0.34, 0.37, 0.42, 0.8), 1.0)
		debug_draw_calls += 1
	_reset_batches()
	for i in int(kernel.soa.count):
		_collect_unit(i)
		last_draw_units += 1
	# ── 圆头胶囊全局两遍 ──
	_flush_capsule_batch(_stroke_pts, _stroke_idx, _stroke_col, OUTLINE)
	_flush_capsule_batch(_fill_pts, _fill_idx, _fill_col, BODY)
	# ── 武器贴图（按材质合批） ──
	_flush_weapons()
	# ── 弓弦 / 阵营点 ──
	for i in range(0, _bows.size(), 2):
		draw_arc(_bows[i], 26.0 * rs, -PI * 0.55, PI * 0.55, 10, STEEL, 3.0 * rs)
		debug_draw_calls += 1
	for c in _dots_a:
		draw_circle(c, 2.5 * rs, TEAM_A)
		debug_draw_calls += 1
	for c in _dots_b:
		draw_circle(c, 2.5 * rs, TEAM_B)
		debug_draw_calls += 1


func _reset_batches() -> void:
	_stroke_pts.clear()
	_stroke_idx.clear()
	_stroke_col.clear()
	_fill_pts.clear()
	_fill_idx.clear()
	_fill_col.clear()
	_head_centers.clear()
	_head_radii.clear()
	_weapon_batches.clear()
	_bows.clear()
	_dots_a.clear()
	_dots_b.clear()


func _flush_capsule_batch(pts: PackedVector2Array, idx: PackedInt32Array,
		cols: PackedColorArray, color: Color) -> void:
	if pts.is_empty():
		return
	if cols.size() != pts.size():
		cols.resize(pts.size())
		cols.fill(color)
	RenderingServer.canvas_item_add_triangle_array(
			get_canvas_item(), idx, pts, cols, PackedVector2Array(),
			PackedInt32Array(), PackedFloat32Array(), RID(), -1)
	debug_draw_calls += 1


## 填充胶囊只画矩形：外轮廓由圆头描边决定，填充矩形两端各内缩，
## 完全落在描边圆头内部 → 外观与双层圆头胶囊一致，顶点数从 16 降到 4。
func _add_fill_rect(a: Vector2, b: Vector2, r: float,
		pts: PackedVector2Array, idx: PackedInt32Array) -> void:
	var d: Vector2 = b - a
	var len: float = d.length()
	if len < 0.0001:
		_add_disc(a, r, pts, idx)
		return
	var dir: Vector2 = d / len
	var nrm: Vector2 = Vector2(-dir.y, dir.x)
	var base: int = pts.size()
	pts.append(a + nrm * r)
	pts.append(b + nrm * r)
	pts.append(b - nrm * r)
	pts.append(a - nrm * r)
	idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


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
	# 描边胶囊半径 / 填充胶囊半径（旧 thickness 23，单侧描边 2）
	var rs: float = s
	var r_out: float = STROKE_W * 0.5 * rs
	var r_in: float = FILL_W * 0.5 * rs
	for seg in LIMB_SEGMENTS:
		var sg: Array = seg as Array
		var fixed_len: float = float(sg[2]) * s
		if level >= 2 and fixed_len < 16.0 * s:   # 远景省手脚短段
			continue
		var a: Vector2 = p.call(int(sg[0]))
		var b: Vector2 = p.call(int(sg[1]))
		# 描边与填充都用圆头胶囊：填充矩形会在末端露出方角、破坏圆头剪影，
		# 形状正确性优先（创始人明确要求完美形状复刻，不接受平头近似）。
		_add_capsule(a, b, r_out, _stroke_pts, _stroke_idx)
		_add_capsule(a, b, r_in, _fill_pts, _fill_idx)
	# 头圆：圆心由颈→头方向反推 HEAD_R，随低头/仰头转动
	var neck: Vector2 = p.call(NECK_JOINT)
	var head: Vector2 = p.call(HEAD_JOINT)
	var up: Vector2 = -(head - neck).normalized() if head.distance_squared_to(neck) > 1.0 \
			else Vector2.UP
	_head_centers.append(head + up * HEAD_R * s)
	_head_radii.append(HEAD_R * s)
	# 头圆也做成圆头胶囊（零长胶囊 = 圆），合批进同两遍
	_add_disc(_head_centers[_head_centers.size() - 1], _head_radii[_head_radii.size() - 1] \
			+ OUTLINE_PX * s, _stroke_pts, _stroke_idx)
	_add_disc(_head_centers[_head_centers.size() - 1], _head_radii[_head_radii.size() - 1],
			_fill_pts, _fill_idx)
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


## 圆头胶囊 = 一个矩形 + 两端各 CAP_SEGS 段半圆扇形。
## 与 Line2D(LINE_CAP_ROUND, width=2r) 的光栅形状同源。
func _add_capsule(a: Vector2, b: Vector2, r: float,
		pts: PackedVector2Array, idx: PackedInt32Array) -> void:
	var d: Vector2 = b - a
	var len: float = d.length()
	if len < 0.0001:
		_add_disc(a, r, pts, idx)
		return
	var dir: Vector2 = d / len
	var nrm: Vector2 = Vector2(-dir.y, dir.x)
	# 用向量插值构造圆头外缘：中心 + r*(nrm*cos + dir*sin)，
	# 起点端 sin ∈ [-1,0]（朝 -dir 凸），终点端 sin ∈ [0,1]（朝 +dir 凸）。
	var base: int = pts.size()
	pts.append(a + nrm * r)                 # 0: a+n
	pts.append(b + nrm * r)                 # 1: b+n
	pts.append(b - nrm * r)                 # 2: b-n
	pts.append(a - nrm * r)                 # 3: a-n
	idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	# 起点半圆：从 a+n (sin=0) 经 a-dir (sin=-1) 到 a-n (sin=0)
	_add_half_cap(a, r, nrm, dir, -1.0, pts, idx)
	# 终点半圆：从 b+n (sin=0) 经 b+dir (sin=+1) 到 b-n (sin=0)
	_add_half_cap(b, r, nrm, dir, 1.0, pts, idx)


## 半圆扇形：v(s) = center + r*(nrm*cos(t) + dir*sign*sin(t))，t∈[0,PI]
func _add_half_cap(center: Vector2, r: float, nrm: Vector2, dir: Vector2,
		sign: float, pts: PackedVector2Array, idx: PackedInt32Array) -> void:
	var center_idx: int = pts.size()
	pts.append(center)
	var first: int = pts.size()
	for k in CAP_SEGS + 1:
		var t: float = PI * float(k) / float(CAP_SEGS)
		var v: Vector2 = nrm * cos(t) + dir * (sign * sin(t))
		pts.append(center + v * r)
	for k in CAP_SEGS:
		idx.append_array([center_idx, first + k, first + k + 1])


func _add_disc(center: Vector2, r: float,
		pts: PackedVector2Array, idx: PackedInt32Array) -> void:
	# 圆用 CAP_SEGS*2 段闭合成正多边形（8 段可见棱角，16 段圆润）
	var center_idx: int = pts.size()
	pts.append(center)
	var first: int = pts.size()
	var n: int = 16   # 头圆单独 16 段（4 段在展示尺寸下可见棱角）
	for k in n + 1:
		var ang: float = TAU * float(k) / float(n)
		pts.append(center + Vector2(cos(ang), sin(ang)) * r)
	for k in n:
		idx.append_array([center_idx, first + k, first + k + 1])


## 武器贴图 / 握点经 stick_rig api.gd 取，按贴图合批成 quad。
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
	var dir: Vector2 = Vector2(0.72 * face, -0.69).normalized()
	if kind == "spear" or kind == "pickaxe" or kind == "staff":
		dir = Vector2(0.14 * face, -0.99).normalized()
	elif kind == "shield":
		dir = Vector2(0.10 * face, -0.995).normalized()
	elif kind == "bow":
		dir = Vector2(0.58 * face, -0.815).normalized()
	if "attack" in act or "throw" in act:
		dir = Vector2(0.95 * face, -0.31).normalized()
	var visual: Dictionary = CharAPI.weapon_visual(kind)
	if visual.is_empty():
		return
	var tex: Texture2D = visual["texture"] as Texture2D
	var grip: Vector2 = visual["grip"] as Vector2
	var spr_scale: Vector2 = visual["sprite_scale"] as Vector2
	var scl: float = spr_scale.x * s
	var sz: Vector2 = tex.get_size()
	var half: Vector2 = sz * 0.5
	var origin: Vector2 = -half - grip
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
		_bows.append(p.call(HAND_OUT))
		_bows.append(Vector2.ZERO)


func _flush_weapons() -> void:
	for key in _weapon_batches.keys():
		var batch: Dictionary = _weapon_batches[key] as Dictionary
		var tex: Texture2D = batch["tex"] as Texture2D
		RenderingServer.canvas_item_add_triangle_array(
				get_canvas_item(), batch["idx"], batch["pts"],
				batch["cols"], batch["uvs"], PackedInt32Array(),
				PackedFloat32Array(), tex.get_rid(), -1)
		debug_draw_calls += 1
