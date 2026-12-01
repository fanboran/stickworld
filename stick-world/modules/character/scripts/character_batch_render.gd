extends Node2D
## 单一批量绘制后端 —— 所有角色共用一个 CanvasItem，两次 draw_multiline 提交。
##
## 旧链每单位 30+ Node2D、87 draw、五个状态写入者；这里没有单位节点。
## 全场所有肢体线段收进一个 PackedVector2Array：
##   draw_multiline(描边) → 头描边 → draw_multiline(填充) → 头填充 → 武器
## 即「全局两遍」复刻旧 rig 的「只在剪影外轮廓出线」口径，
## 同时把 196 单位的 5704 次绘制命令压到 ~400 次。
##
## LOD：0 近景完整骨骼+武器，1 中景省末端，2 远景 4 段剪影。
## 武器握点唯一来源 = 姿态表的 hand_inner / hand_outer。

const BODY := Color(0.156, 0.156, 0.182, 1.0)
const OUTLINE := Color(1.0, 1.0, 1.0, 1.0)
const STEEL := Color(0.72, 0.74, 0.78, 1.0)
const GUARD := Color(0.65, 0.45, 0.18, 1.0)
const TEAM_A := Color(0.36, 0.62, 0.86, 1.0)
const TEAM_B := Color(0.86, 0.42, 0.36, 1.0)

## 白描边要留足宽度：填充 7 / 描边 12 → 单侧 2.5px 白边，
## 缩小观看时仍连续（旧实现 1px 白环经 mip 硬切会断成虚线）。
const FILL_W := 7.0
const STROKE_W := 12.0
const HEAD_R := 23.0

## 连线拓扑（姿态表关节索引）；与 bake_character_pose_table.gd 的 JOINT_NAMES 同源。
const CHAIN_TORSO := [0, 2, 3, 4, 5]
const CHAIN_ARM_OUT := [5, 7, 8, 9, 10]
const CHAIN_ARM_IN := [5, 11, 12, 13, 14]
const CHAIN_LEG_OUT := [0, 15, 16, 17, 18]
const CHAIN_LEG_IN := [0, 19, 20, 21, 22]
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


func _draw() -> void:
	last_draw_units = 0
	debug_draw_calls = 0
	if kernel == null or kernel.table == null or kernel.soa == null:
		return
	var ground_y: float = float(kernel.soa.ground_y[0]) \
			if kernel.soa.count > 0 else 131.0
	if show_ground:
		draw_line(Vector2(-4000, ground_y), Vector2(4000, ground_y),
				Color(0.62, 0.66, 0.72, 0.9), 1.5)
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
	for i in int(kernel.soa.count):
		_collect_unit(i)
		last_draw_units += 1
	# ── 全局两遍：所有描边先画，所有填充后画 ──
	draw_multiline(_lines, OUTLINE, STROKE_W)
	debug_draw_calls += 1
	for h in _heads.size():
		draw_circle(_heads[h], _head_rs[h] + 3.0, OUTLINE)
		debug_draw_calls += 1
	draw_multiline(_lines, BODY, FILL_W)
	debug_draw_calls += 1
	for h in _heads.size():
		draw_circle(_heads[h], _head_rs[h], BODY)
		debug_draw_calls += 1
	# ── 武器 / 阵营：同样按颜色合批 ──
	if not _weapons.is_empty():
		draw_multiline(_weapons, STEEL, 4.0)
		debug_draw_calls += 1
	if not _guards.is_empty():
		draw_multiline(_guards, GUARD, 3.0)
		debug_draw_calls += 1
	for c in _shields:
		draw_circle(c, 15.0, GUARD)
		debug_draw_calls += 1
	for i in range(0, _bows.size(), 2):
		var c: Vector2 = _bows[i]
		draw_arc(c, 26.0, -PI * 0.55, PI * 0.55, 10, STEEL, 3.0)
		debug_draw_calls += 1
	for c in _dots_a:
		draw_circle(c, 2.5, TEAM_A)
		debug_draw_calls += 1
	for c in _dots_b:
		draw_circle(c, 2.5, TEAM_B)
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
				[15, 16, 17, 18], [19, 20, 21, 22]]
	for chain in chains:
		var c: Array = chain as Array
		for j in c.size() - 1:
			_lines.append(p.call(int(c[j])))
			_lines.append(p.call(int(c[j + 1])))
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


## 武器只从 hand_inner / hand_outer 派生，杜绝「剑飘在肩旁」。
func _collect_weapon(i: int, p: Callable, face: float, s: float) -> void:
	var act: String = str(kernel.table.action_name(kernel.soa.action_id[i]))
	var hand: Vector2 = p.call(HAND_IN)
	var fore: Vector2 = p.call(FOREARM_IN)
	var dir: Vector2 = (hand - fore).normalized()
	if dir.length_squared() < 0.01:
		dir = Vector2(face, 0.0)
	var length: float = 46.0 * s
	if "spear" in act:
		length = 82.0 * s
	elif "staff" in act or "pickaxe" in act:
		length = 58.0 * s
	elif "bow" in act:
		_bows.append(p.call(HAND_OUT))
		_bows.append(Vector2.ZERO)
		_weapons.append(p.call(HAND_OUT) + Vector2(0, -26.0 * s))
		_weapons.append(p.call(HAND_OUT) + Vector2(0, 26.0 * s))
		return
	if "block" in act:
		_shields.append(p.call(HAND_OUT))
	_weapons.append(hand)
	_weapons.append(hand + dir * length)
	var perp := Vector2(-dir.y, dir.x) * 7.0 * s
	var base: Vector2 = hand - dir * 6.0
	_guards.append(base - perp)
	_guards.append(base + perp)
