class_name HealthBarDraw
extends Node2D
## health_bar_draw.gd —— 头顶血条的视觉状态与绘制原语基类（行数棘轮口径，
## 从 health_bar_indicator 拆出）。
##
## 是什么：HealthBarIndicator 的基类——持"画什么"的视觉状态（血量比例/阵营/
## 军衔/展开度/残影/受击抖动/boiling 相位/指挥旗形态）与全部 _draw 原语
##（手绘横条/阵营点/军衔点/指挥小旗）。状态机、信号、显示门、LOD、快照协议
## 仍在子类 health_bar_indicator.gd。
##
## 分层理由：绘制原语只依赖本类字段 + CanvasItem 绘制 API；拆开后子类专注
## "何时画/画哪个形态"，基类专注"怎么画"。

## 圆点半径（px；2026-09-01 观察场反馈：0.55 缩放下 4.5px 只有 2.5 屏幕像素，
## 满血友军"像没血条"——微调放大可见性，设计语言不变（满血=点，掉血=条））
const DOT_RADIUS: float = 6.0
## 条高（px）
const BAR_HEIGHT: float = 7.0
## 条宽 = clamp(BASE + max_hp × K, MIN, MAX)：长度与血量上限成正比
const WIDTH_BASE: float = 34.0
const WIDTH_PER_HP: float = 0.42
const WIDTH_MIN: float = 34.0
const WIDTH_MAX: float = 96.0
## 描边宽（粗黑线 = 手绘实心线条感）
const OUTLINE_WIDTH: float = 1.6
## boiling line 抖动幅度（px，边缘扰动）与重掷间隔（s）
const WOBBLE_AMP: float = 0.9
const WOBBLE_INTERVAL: float = 0.12
## 受击抖动：最大水平偏移（px）与衰减速率
const SHAKE_MAX_OFFSET: float = 7.0
const SHAKE_FREQ: float = 46.0
## 白色掉血残影缓动速率
const TRAIL_LERP: float = 5.0
## 圆点 → 横条展开速率（每秒进度）
const EXPAND_SPEED: float = 7.0
## 阵营色（对齐 BattleInstance.FACTION_ATTACKER/DEFENDER；0 = 中性灰）
const FACTION_COLORS: Dictionary = {
	1: Color(0.38, 0.58, 0.98),  ## 蓝方（进攻）
	2: Color(0.98, 0.44, 0.35),  ## 红方（防守）；2026-09-05 提亮一档：暗光场景下
	                             ## 旧值 (0.88,0.32,0.26) 被压到 (100,28,27)，黑笔画旁不可辨
}
const COLOR_NEUTRAL := Color(0.75, 0.75, 0.72)
const COLOR_BG := Color(0.08, 0.07, 0.06, 0.72)
const COLOR_OUTLINE := Color(0.05, 0.04, 0.03, 0.95)
const COLOR_TRAIL := Color(1.0, 0.97, 0.9, 0.95)
## 低血闪烁（<30% 填充明度波动）
const LOW_THRESHOLD: float = 0.3
## ── 指挥标识（军衔小旗：未掉血时的紧凑替代形态）──
## 旗杆高（px，局部；血条槽位可见区约 [-12,+15]，旗整体在此窗内）
const PENNANT_POLE_H: float = 12.0
## 旗面三角（宽×高，px）：阵营色填充 + 黑描边
const PENNANT_FLAG_W: float = 10.0
const PENNANT_FLAG_H: float = 7.0
## 旗杆底部 y（相对血条锚点；向上画）
const PENNANT_BASE_Y: float = 4.0
## 旗杆水平位（略偏左，给军衔点留中缝）
const PENNANT_POLE_X: float = -4.0
## 指挥旗模式下军衔点行 y（旗下方，避开旗面）
const RANK_DOT_Y_PENNANT: float = 7.0
## ── 军衔标记（血条上侧方点：rank0 无 / 1=一点 / 2=两点 / 3=三点）──
## 方点边长（px，局部）：像素口径取整，缩放后仍可辨
const RANK_DOT_SIZE: float = 4.0
## 方点间距（px）
const RANK_DOT_GAP: float = 2.0
## 军衔点行中心 y：条顶 -3.5 / 圆点顶 -6.0 之上，留呼吸空隙
const RANK_DOT_Y: float = -9.0
## 军衔点颜色（白——阵营色条/暗色地面上可读；亮背景靠暗底垫层压底）
const COLOR_RANK := Color(1.0, 1.0, 1.0, 0.96)

## 当前血量比例 [0,1]
var _ratio: float = 1.0
## 血量上限（决定条宽）
var _max_hp: float = 1.0
## 阵营 ID（0=未参战 → 灰点）
var _faction: int = 0
## 军衔（0=兵/1=班长/2=排长/3=指挥官）：拉取式读实体，决定上侧方点数
var _rank: int = 0
## 显著受伤（掉到 DAMAGE_SHOW_RATIO 以下）：显示门的核心条件，同时是
## 圆点→横条展开动画的开关——小伤害（擦伤/一格血）不展开、不显示
var _ever_damaged: bool = false
## 展开进度 0(圆点)~1(全宽横条)
var _expand: float = 0.0
## 白色残影跟随比例
var _trail_ratio: float = 1.0
## 受击抖动能量 [0,1]
var _shake_energy: float = 0.0
## boiling line 相位（每 WOBBLE_INTERVAL 重掷）
var _wobble_seed: int = 0
var _wobble_timer: float = 0.0
## 抖动/展开动画计时
var _anim_time: float = 0.0
## 指挥旗形态（有军衔但未到横条显示门：画小旗不画横条）
var _marker: bool = false
## 显示系数 0~1（显示门渐显/渐隐，modulate.a 驱动；子类状态机写入）
var _shown: float = 0.0

# ─────────────────────────────── 绘制 ────────────────────────────────

func _draw() -> void:
	if not visible or _ratio <= 0.0 or _shown <= 0.01:
		return
	# 驱动模式的可见门在 apply_bar_state（_active）里，其余绘制路径共用
	var color: Color = FACTION_COLORS.get(_faction, COLOR_NEUTRAL)
	# 低血：填充明度闪烁（不用红色——红=低血会与红方语义撞色，改暗化+闪）
	if _ratio <= LOW_THRESHOLD:
		var flicker: float = 0.72 + 0.28 * sin(_anim_time * 10.0)
		color = color.darkened(1.0 - flicker)
	if _marker:
		# 军衔单位未掉血：只画小旗 + 军衔点（混战里可辨指挥节点，不占横条面积）
		_draw_pennant(color)
		_draw_rank_dots_at(RANK_DOT_Y_PENNANT)
		return
	_draw_bar(color)
	# 展开未完成时叠加阵营圆点（渐隐）
	if _expand < 0.999:
		_draw_dot(color)
	# 军衔方点（血条上侧，最上层）
	_draw_rank_dots()


## 阵营色小圆点（展开进度越完整越淡出）
func _draw_dot(color: Color) -> void:
	var alpha: float = 1.0 - _expand
	var c := Color(color.r, color.g, color.b, color.a * alpha)
	var o := Color(COLOR_OUTLINE.r, COLOR_OUTLINE.g, COLOR_OUTLINE.b, COLOR_OUTLINE.a * alpha)
	var pts := _wobbled_circle(DOT_RADIUS, 10)
	draw_colored_polygon(pts, c)
	# 闭合手绘描边（跳过自动闭合的重复末点）
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, o, OUTLINE_WIDTH)


## 从所属实体拉取军衔（0=兵/1=班长/2=排长/3=指挥官）。
## rank 正式字段由编制侧（stickman_entity）落地，此处三级兜底读取：
## get_rank() → rank 属性 → "rank" meta——字段一立好即自动接通，无需再改本类。
func _resolve_rank() -> int:
	var entity := get_parent()
	if entity == null or not is_instance_valid(entity):
		return 0
	if entity.has_method("get_rank"):
		return clampi(int(entity.get_rank()), 0, 3)
	if "rank" in entity:
		return clampi(int(entity.get("rank")), 0, 3)
	if entity.has_meta("rank"):
		return clampi(int(entity.get_meta("rank")), 0, 3)
	return 0


## 军衔方点：血条上侧横排居中（rank0 无标记；1/2/3 = 1/2/3 点）。
## 像素口径取整、不参与 boiling 扰动——信息层清晰优先；白点下垫暗底，
## 亮背景（天空/浅色地面）下也可读。
func _draw_rank_dots() -> void:
	_draw_rank_dots_at(RANK_DOT_Y)


## 军衔方点（指定行 y）：指挥旗模式把点放到旗下方（r 行避开旗面）。
func _draw_rank_dots_at(row_y: float) -> void:
	if _rank <= 0:
		return
	var s: float = RANK_DOT_SIZE
	var x: float = -(_rank * s + (_rank - 1) * RANK_DOT_GAP) * 0.5
	for i in _rank:
		var cx: float = x + i * (s + RANK_DOT_GAP)
		# 暗底垫层（四周外扩 1px，压亮背景）
		draw_rect(Rect2(cx - 1.0, row_y - s * 0.5 - 1.0, s + 2.0, s + 2.0), COLOR_BG)
		draw_rect(Rect2(cx, row_y - s * 0.5, s, s), COLOR_RANK)


## 指挥小旗：旗杆 + 阵营色三角旗（黑描边）。未掉血军衔单位的紧凑标识——
## 混战里能读出班长/排长所在，不用一整根横条占画面。
func _draw_pennant(color: Color) -> void:
	var pole_x: float = PENNANT_POLE_X
	var top_y: float = PENNANT_BASE_Y - PENNANT_POLE_H
	# 旗杆（暗色，细）
	draw_line(Vector2(pole_x, PENNANT_BASE_Y), Vector2(pole_x, top_y),
			COLOR_OUTLINE, 1.6)
	# 旗面三角（朝右飘；顶点 = 杆顶，右尖中点，杆顶下沿）
	var pts := PackedVector2Array([
		Vector2(pole_x, top_y),
		Vector2(pole_x + PENNANT_FLAG_W, top_y + PENNANT_FLAG_H * 0.5),
		Vector2(pole_x, top_y + PENNANT_FLAG_H),
	])
	draw_colored_polygon(pts, color)
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, COLOR_OUTLINE, 1.4)


## 手绘风横条：背景条 + 白残影 + 阵营填充 + 粗黑手绘描边。
## 水平受击抖动在此应用（左右来回，幅度 = 能量 × 最大偏移）。
func _draw_bar(color: Color) -> void:
	var width: float = clampf(WIDTH_BASE + _max_hp * WIDTH_PER_HP, WIDTH_MIN, WIDTH_MAX)
	var shake_x: float = sin(_anim_time * SHAKE_FREQ) * _shake_energy * SHAKE_MAX_OFFSET \
			+ sin(_anim_time * SHAKE_FREQ * 2.3) * _shake_energy * SHAKE_MAX_OFFSET * 0.3
	var h: float = BAR_HEIGHT
	var half: float = width * 0.5 * _expand
	if half < 1.0:
		return
	var left: float = -half + shake_x
	var bg := Rect2(left, -h * 0.5, half * 2.0, h)
	# 背景条（暗底）
	_draw_wobbly_rect(bg, COLOR_BG, COLOR_OUTLINE)
	# 白色掉血残影（长度按 trail 比例）
	if _trail_ratio > _ratio + 0.005:
		var trail_w: float = half * 2.0 * _trail_ratio
		var trail := Rect2(left, -h * 0.5, trail_w, h)
		_draw_wobbly_rect(trail, COLOR_TRAIL, Color(0, 0, 0, 0))
	# 阵营色填充（长度 = 血量）
	var fg_w: float = half * 2.0 * _ratio
	if fg_w > 0.5:
		var fg := Rect2(left, -h * 0.5, fg_w, h)
		_draw_wobbly_rect(fg, color, Color(0, 0, 0, 0))
	# 整体手绘描边盖在最上
	_draw_wobbly_rect(bg, Color(0, 0, 0, 0), COLOR_OUTLINE)


## 画一个"手绘感"实心矩形：上下边缘各 6 段、端头半圆、顶点带 boiling 扰动。
func _draw_wobbly_rect(r: Rect2, fill: Color, outline: Color) -> void:
	# 过窄矩形（展开动画起步 / 低血填充 / 残影尾端）加端帽与扰动后会自相交，
	# canvas 三角化失败报 Invalid polygon——细到看不出手绘感时退回普通矩形
	if r.size.x < 6.0 or r.size.y < 4.0:
		if fill.a > 0.0:
			draw_rect(r, fill, true)
		if outline.a > 0.0:
			draw_rect(r, outline, false, OUTLINE_WIDTH)
		return
	var pts := PackedVector2Array()
	var seg := 6
	var rad: float = r.size.y * 0.5
	# 上边缘（左→右）
	for i in seg + 1:
		var t: float = float(i) / float(seg)
		var x: float = r.position.x + r.size.x * t
		var ny: float = _wobble(i) * WOBBLE_AMP
		pts.append(Vector2(x, r.position.y + ny))
	# 右端外凸圆头（手绘收笔）：向外凸不向内凹——内凹会在端点形成
	# 针尖状退化细针，earclip 三角化直接失败（Invalid polygon）
	pts.append(Vector2(r.end.x + rad * 0.6 + _wobble(20) * WOBBLE_AMP,
			r.position.y + r.size.y * 0.5))
	# 下边缘（右→左）
	for i in seg + 1:
		var t: float = 1.0 - float(i) / float(seg)
		var x: float = r.position.x + r.size.x * t
		var ny: float = _wobble(i + 40) * WOBBLE_AMP
		pts.append(Vector2(x, r.end.y + ny))
	# 左端外凸圆头
	pts.append(Vector2(r.position.x - rad * 0.6 + _wobble(60) * WOBBLE_AMP,
			r.position.y + r.size.y * 0.5))
	if fill.a > 0.0:
		draw_colored_polygon(pts, fill)
	if outline.a > 0.0:
		var loop := pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, outline, OUTLINE_WIDTH)


## 确定性伪噪声（-0.5~0.5）：seed 变化 = boiling 逐帧重掷
func _wobble(i: int) -> float:
	var v: float = sin(float(i) * 127.1 + float(_wobble_seed) * 0.3117) * 43758.5453
	return fposmod(v, 1.0) - 0.5

## 手绘感圆点轮廓（半径带扰动）
func _wobbled_circle(radius: float, seg: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in seg:
		var a: float = TAU * float(i) / float(seg)
		var r: float = radius + _wobble(i) * WOBBLE_AMP
		pts.append(Vector2(cos(a), sin(a)) * r)
	return pts
