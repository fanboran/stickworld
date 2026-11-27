extends RefCounted
## 聚落面板·自绘小件库：手绘字排版 + 状态图形 + 芯片底。
##
## 面板是高密度控制台，行内元素（人名芯片/岗位标签/读条）数量大且逐拍变值——
## 行用单控件 _draw 整行画出（少节点、零重建），线条与 SketchDraw 同源 boiling。
## StickHand 字体不含 ★ ⏸ ✓ 一类符号（has_char 实测全缺，系统字体兜底会破坏手绘
## 观感），状态图形一律矢量自绘（SketchGlyphButton 同款做法）。
## 排字纪律：行里放不下的说明文字不画（全文在悬停），不用省略号裁——ELLIPSIS 只留给
## 合规单测当「出现过的截断」的哨兵。

## 省略号哨兵（合规单测据此认「被截断」；本库不再产出它）
const ELLIPSIS := ".."
## 状态图形默认细线宽
const STROKE := 1.5
## 「一句话要点」的分句号：说明文字取到第一个分句号之前
const CLAUSE_MARKS: Array[String] = ["：", ":", "；", ";", "——", "（", "("]

# 字号阶梯（面板内唯一口径；引擎控件侧同值常量在 settlement_type.gd）——直接取全局 Token
## 面板标题
const FS_TITLE := StickTokens.FONT_TITLE
## 卡片标题（组织名 / 区块题 / 页签名）
const FS_CARD := StickTokens.FONT_HUD
## 正文（岗位名 / 人名 / 芯片）
const FS_BODY := StickTokens.FONT_BODY
## 辅助（计数 / 提示 / 角标）
const FS_AUX := StickTokens.FONT_HINT


## 面板自绘用字体（手写体；缺字体回引擎默认）
static func font(bold: bool = false) -> Font:
	var hand: Font = SketchFonts.bold() if bold else SketchFonts.hand()
	return hand if hand != null else ThemeDB.fallback_font


## 文字像素宽
static func text_w(s: String, size: int, bold: bool = false) -> float:
	return font(bold).get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## 字号对应的行高（按钮 / 芯片 / 行高的取值依据）
static func line_h(size: int) -> float:
	return font().get_height(size)


## 整句放得进 max_w 才算数（行内文字「放得下才画」的判据）
static func fits(s: String, max_w: float, size: int) -> bool:
	return not s.is_empty() and text_w(s, size) <= max_w



## 卡片标题（伪粗手写体）：卡片名 / 页签名这类要压过正文的题
static func text_b(c: CanvasItem, pos: Vector2, s: String, size: int, color: Color,
		row_h: float = -1.0) -> void:
	if s.is_empty() or color.a <= 0.0:
		return
	var f := font(true)
	var baseline := pos.y + (row_h - f.get_height(size)) * 0.5 + f.get_ascent(size) if row_h > 0.0 else pos.y
	c.draw_string(f, Vector2(pos.x, baseline), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
	if audit_on:
		_audit(c, pos.x, baseline, s, size, f)


## 【过渡】超宽裁字（尾缀省略号）：只剩建造页街带 / 剖视图 / 扩建卡的旧调用点还在用，
## 建造页提档后删除——面板不再用省略号裁字（放不下就不画，全文在悬停）。
static func fit(s: String, max_w: float, size: int) -> String:
	if text_w(s, size) <= max_w:
		return s
	var out := s
	while out.length() > 1 and text_w(out + ELLIPSIS, size) > max_w:
		out = out.substr(0, out.length() - 1)
	return out + ELLIPSIS


## 说明文字的一句话要点：取到第一个分句号（：；——（ 之前，没有分句号就是原文。
## 行里只放要点，全文在悬停。
static func gist(text: String) -> String:
	var cut := -1
	for mark in CLAUSE_MARKS:
		var i := text.find(mark)
		if i > 0 and (cut < 0 or i < cut):
			cut = i
	return (text.substr(0, cut) if cut > 0 else text).strip_edges()


## 画一行文字。pos = 行左上角；row_h > 0 时在行高内垂直居中，否则 pos.y 即基线。
static func text(c: CanvasItem, pos: Vector2, s: String, size: int, color: Color,
		row_h: float = -1.0, align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	if s.is_empty() or color.a <= 0.0:
		return
	var f := font()
	var baseline := pos.y
	if row_h > 0.0:
		baseline = pos.y + (row_h - f.get_height(size)) * 0.5 + f.get_ascent(size)
	c.draw_string(f, Vector2(pos.x, baseline), s, align, width, size, color)
	if audit_on:
		_audit(c, pos.x, baseline, s, size, f)


# ───────────────────────── 自绘文字审计（仅单测打开） ─────────────────────────

## 审计开关：true 时 text / text_b 每画一笔登记一条到 audit。
## static var 生命周期：进程级，默认 false；只有 tests/unit/test_settlement_ui_tokens 打开——
## 它自己开关并在收尾清空 audit。生产路径永不置 true（只多一次布尔判断，零分配）。
static var audit_on := false
## 登记条目 [{item, rect（控件局部坐标的文字行盒）, size, text}]；生命周期同 audit_on（单测自己清）。
static var audit: Array = []


static func _audit(c: CanvasItem, x: float, baseline: float, s: String, size: int, f: Font) -> void:
	audit.append({"item": c, "rect": Rect2(x, baseline - f.get_ascent(size), f.get_string_size(
			s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x, f.get_height(size)), "size": size, "text": s})


## 右对齐（right_x = 文字右缘）
static func text_r(c: CanvasItem, right_x: float, y: float, s: String, size: int, color: Color,
		row_h: float = -1.0) -> void:
	text(c, Vector2(right_x - text_w(s, size), y), s, size, color, row_h)


## 居中（center_x = 文字中心）
static func text_c(c: CanvasItem, center_x: float, y: float, s: String, size: int, color: Color,
		row_h: float = -1.0) -> void:
	text(c, Vector2(center_x - text_w(s, size) * 0.5, y), s, size, color, row_h)


## 芯片底：手绘圆角小底（语义色按 alpha 垫底 + 同色描边）
static func chip(c: CanvasItem, r: Rect2, seed: int, color: Color, fill_a: float = 0.16,
		line_a: float = 0.42) -> void:
	SketchDraw.draw_panel(c, r, seed,
			Color(color, clampf(fill_a, 0.0, 1.0)) if fill_a > 0.0 else Color.TRANSPARENT,
			Color(color, clampf(line_a, 0.0, 1.0)) if line_a > 0.0 else Color.TRANSPARENT,
			1.2, minf(4.5, r.size.y * 0.38))


## 虚线框（待建块/加层虚影/未解锁区）
static func dashed_rect(c: CanvasItem, r: Rect2, color: Color, dash: float = 5.0,
		gap: float = 4.0, width: float = 1.3) -> void:
	var corners := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end,
			Vector2(r.position.x, r.end.y), r.position])
	for i in corners.size() - 1:
		_dashed_line(c, corners[i], corners[i + 1], color, dash, gap, width)


static func _dashed_line(c: CanvasItem, from: Vector2, to: Vector2, color: Color, dash: float,
		gap: float, width: float) -> void:
	var len := from.distance_to(to)
	if len < 1.0:
		return
	var dir := (to - from) / len
	var t := 0.0
	while t < len:
		var t2 := minf(t + dash, len)
		c.draw_line(from + dir * t, from + dir * t2, color, width)
		t = t2 + gap


# ───────────────────────── 状态图形（矢量自绘） ─────────────────────────

## 五角星（主管岗 ★，士官式主管——自己也干活）
static func glyph_star(c: CanvasItem, center: Vector2, r: float, color: Color, seed: int = 0) -> void:
	if color.a <= 0.0:
		return
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + TAU * float(i) / 10.0
		var rr := r if i % 2 == 0 else r * 0.46
		rr += SketchDraw.wobble(i, seed) * 0.25
		pts.append(center + Vector2(cos(a), sin(a)) * rr)
	c.draw_colored_polygon(pts, color)


## 暂停双竖条（停摆 ⏸）
static func glyph_pause(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	var w := maxf(1.4, r * 0.5)
	for k in 2:
		var x := center.x + (r * 0.5 if k == 1 else -r * 0.5)
		c.draw_line(Vector2(x, center.y - r), Vector2(x, center.y + r), color, w)


## 挂锁（锁页/锁槽）
static func glyph_lock(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	var body := Rect2(center + Vector2(-r, -r * 0.15), Vector2(r * 2.0, r * 1.5))
	SketchDraw.draw_panel(c, body, 7, Color(color, color.a * 0.3), color, 1.3, 2.0)
	var shackle := PackedVector2Array()
	for i in 9:
		var a := PI + PI * float(i) / 8.0
		shackle.append(center + Vector2(0.0, -r * 0.15) + Vector2(cos(a), sin(a)) * r * 0.58)
	c.draw_polyline(shackle, color, 1.4, true)


## 对勾
static func glyph_check(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	var w := maxf(1.4, r * 0.42)
	var pts := PackedVector2Array([center + Vector2(-r * 0.9, r * 0.05),
			center + Vector2(-r * 0.25, r * 0.7), center + Vector2(r * 0.95, -r * 0.7)])
	c.draw_polyline(pts, color, w, true)
	for p in pts:
		c.draw_circle(p, w * 0.5, color)


## 加号（扩建位 / 放人）
static func glyph_plus(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	var w := maxf(1.4, r * 0.4)
	c.draw_line(center + Vector2(-r, 0.0), center + Vector2(r, 0.0), color, w)
	c.draw_line(center + Vector2(0.0, -r), center + Vector2(0.0, r), color, w)


## 叉（撤出/缺）
static func glyph_cross(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	var w := maxf(1.4, r * 0.4)
	c.draw_line(center + Vector2(-r, -r), center + Vector2(r, r), color, w)
	c.draw_line(center + Vector2(-r, r), center + Vector2(r, -r), color, w)


## 警三角（等料/不足 ⚠）
static func glyph_warn(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	var pts := PackedVector2Array([center + Vector2(0.0, -r), center + Vector2(r, r * 0.82),
			center + Vector2(-r, r * 0.82), center + Vector2(0.0, -r)])
	c.draw_polyline(pts, color, 1.4, true)
	c.draw_line(center + Vector2(0.0, -r * 0.3), center + Vector2(0.0, r * 0.28), color, 1.6)
	c.draw_circle(center + Vector2(0.0, r * 0.56), 0.9, color)


## 禁止圈（环节缺工种 ⛔）
static func glyph_ban(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	c.draw_arc(center, r, 0.0, TAU, 24, color, 1.4, true)
	var k := r * 0.7
	c.draw_line(center + Vector2(-k, -k), center + Vector2(k, k), color, 1.4)


## 工位人点：实心 = 工序岗（站在设备格上），空心 = 非工序岗（散层内）
static func glyph_dot(c: CanvasItem, center: Vector2, r: float, color: Color, filled: bool) -> void:
	if color.a <= 0.0:
		return
	if filled:
		c.draw_circle(center, r, color)
	else:
		c.draw_arc(center, r * 0.85, 0.0, TAU, 14, color, 1.3, true)


## 右向三角（运转 ▶）
static func glyph_play(c: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	if color.a <= 0.0:
		return
	c.draw_colored_polygon(PackedVector2Array([center + Vector2(r * 0.9, 0.0),
			center + Vector2(-r * 0.6, -r * 0.8), center + Vector2(-r * 0.6, r * 0.8)]), color)


## 施工环节态图形：完成 ✓ / 施工中 ▶ / 等料 ⚠ / 缺工种 ⛔ / 待前置·排队 空心点
static func glyph_phase(c: CanvasItem, code: String, center: Vector2, r: float, color: Color) -> void:
	match code:
		"done":
			glyph_check(c, center, r, color)
		"run":
			glyph_play(c, center, r, color)
		"material":
			glyph_warn(c, center, r, color)
		"crew":
			glyph_ban(c, center, r, color)
		_:
			glyph_dot(c, center, r * 0.8, color, false)
