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

## 连线拓扑（姿态表关节索引）；与 bake_character_pose_table.gd 的 JOINT_NAMES 同源。
const CHAIN_TORSO := [0, 2, 3, 4, 5]
const CHAIN_ARM_OUT := [5, 7, 8, 9, 10]
const CHAIN_ARM_IN := [5, 11, 12, 13, 14]
## 旧骨架小腿是 TYPE_ROUND_SEG，末端就是圆头，没有独立脚掌线段。
## 姿态表仍保留 toe 通道用于「脚掌按法线贴平」的运动学自检，但不参与绘制，
## 否则脚下会多出一条白色横线，和旧剪影不符。
const CHAIN_LEG_OUT := [0, 15, 16, 17]
const CHAIN_LEG_IN := [0, 19, 20, 21]
const HEAD_JOINT := 6
const NECK_JOINT := 5
const HAND_IN := 13
const FOREARM_IN := 12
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
	# ── 武器 / 阵营：同样按颜色合批 ──
	if not _weapons.is_empty():
		draw_multiline(_weapons, OUTLINE, 20.0 * rs)
		draw_multiline(_weapons, BODY, 16.0 * rs)
		debug_draw_calls += 2
	if not _guards.is_empty():
		draw_multiline(_guards, GUARD, 4.0 * rs)
		debug_draw_calls += 1
	for c in _shields:
		draw_circle(c, 15.0 * rs, OUTLINE)
		draw_circle(c, 12.0 * rs, GUARD)
		debug_draw_calls += 2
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
	var chains: Array = [CHAIN_TORSO, CHAIN_ARM_OUT, CHAIN_ARM_IN,
			CHAIN_LEG_OUT, CHAIN_LEG_IN]
	if level == 2:
		chains = [CHAIN_TORSO, [15, 16, 17], [19, 20, 21]]
	elif level == 1:
		chains = [CHAIN_TORSO, [7, 8, 9], [11, 12, 13],
				[15, 16, 17], [19, 20, 21]]
	for chain in chains:
		var c: Array = chain as Array
		for j in c.size() - 1:
			var a: Vector2 = p.call(int(c[j]))
			var b: Vector2 = p.call(int(c[j + 1]))
			_add_capsule_line(a, b, s)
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
func _add_capsule_line(a: Vector2, b: Vector2, s: float) -> void:
	var d: Vector2 = b - a
	if d.length_squared() < 0.0001:
		return
	var ext: Vector2 = d.normalized() * CAP_EXT * s
	_lines.append(a - ext)
	_lines.append(b + ext)


## 武器只从 hand_inner / hand_outer 派生，杜绝「剑飘在肩旁」。
## 剑身走 BODY 填充 + OUTLINE 描边（旧 sword.png 是深色带白边，不是亮银细线）。
func _collect_weapon(i: int, p: Callable, face: float, s: float) -> void:
	var act: String = str(kernel.table.action_name(kernel.soa.action_id[i]))
	var hand: Vector2 = p.call(HAND_IN)
	# 旧 sword.png：剑从握点向**前上方约 43°**斜持，不是沿小臂往下插进身体。
	# 局部 +x = 行进方向，face 负责镜像；攻击时剑更水平，招架时更竖。
	var dir: Vector2 = Vector2(0.72 * face, -0.69).normalized()
	if "attack" in act or "throw" in act:
		dir = Vector2(0.95 * face, -0.31).normalized()
	elif "block" in act:
		dir = Vector2(0.55 * face, -0.84).normalized()
	var length: float = 46.0 * s   ## 旧 sword.png 握点到剑尖约 46px
	if "spear" in act:
		length = 82.0 * s
	elif "staff" in act or "pickaxe" in act:
		length = 58.0 * s
	elif "bow" in act:
		_bows.append(p.call(HAND_OUT))
		_bows.append(Vector2.ZERO)
		var bow_hand: Vector2 = p.call(HAND_OUT)
		_weapons.append(bow_hand + Vector2(0, -26.0 * s))
		_weapons.append(bow_hand + Vector2(0, 26.0 * s))
		return
	if "block" in act:
		_shields.append(p.call(HAND_OUT))
	var tip: Vector2 = hand + dir * length
	_weapons.append(hand)
	_weapons.append(tip)
	var perp := Vector2(-dir.y, dir.x) * 7.0 * s
	var base: Vector2 = hand - dir * 6.0 * s
	_guards.append(base - perp)
	_guards.append(base + perp)
	if int(kernel.soa.lod[i]) == 0:
		var side: Vector2 = Vector2(-dir.y, dir.x)
		for k in 3:
			_nails.append(hand + dir * (10.0 + float(k) * 7.0) * s
					+ side * (4.0 if k % 2 == 0 else -4.0) * s)
