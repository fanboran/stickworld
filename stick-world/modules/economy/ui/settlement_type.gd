extends RefCounted
## 聚落面板·排印口径（面板内标签 / 按钮的唯一装配入口）。
##
## 字号阶梯：面板标题 18 / 卡片标题 15 / 正文 13 / 辅助 11——自绘文字取
## settlement_draw 的同值常量；引擎控件经本文件落同一阶梯（全局主题的 Label 15 /
## Button 17 是全游戏口径，控制台面板密排，降一档）。
## 按钮：面板内一律 13；危险操作（解散 / 撤岗确认 / 拆卸确认）14 红字——毁损动作
## 比同级操作大一号，扫一眼分得出。
## 琥珀按钮只作主行动点（每屏至多一个）与开关的「开」态（＝选中态），其余中性。
## 语义色：正文浅灰白；琥珀＝选中 / ★ / 关键数值，红＝缺人·停摆·缺料，
## 绿＝在编·完成；类属（岗位三分类 / 材质）走内容色，不占语义色位。

enum Kind { TITLE, CARD, BODY, AUX }

## Kind → 字号（与 settlement_draw.FS_* 同值）
const SIZES: Array[int] = [18, 15, 13, 11]
const BTN_FS := 13
const DANGER_FS := 14
## 面板内按钮统一高度（13 字配 26 高）
const BTN_H := 26.0

const DRAW := preload("res://modules/economy/ui/settlement_draw.gd")


static func label(parent: Control, text: String, kind: int = Kind.BODY,
		color: Color = Color.TRANSPARENT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", SIZES[kind])
	if kind == Kind.TITLE or kind == Kind.CARD:
		var bold: Font = SketchFonts.bold()
		if bold != null:
			l.add_theme_font_override("font", bold)
	match kind:
		Kind.TITLE, Kind.CARD:
			l.modulate = color if color != Color.TRANSPARENT else StickTokens.TEXT
		Kind.AUX:
			l.modulate = color if color != Color.TRANSPARENT else StickTokens.TEXT_DIM
		_:
			if color != Color.TRANSPARENT:
				l.modulate = color
	parent.add_child(l)
	return l


## 自动换行的说明段（辅助字号）
static func note(parent: Control, text: String, color: Color = Color.TRANSPARENT) -> Label:
	var l := label(parent, text, Kind.AUX, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## 中性操作按钮（13 字）
static func button(parent: Control, text: String, callback: Callable = Callable(),
		kind: StickKit.ButtonKind = StickKit.ButtonKind.NORMAL, height: float = BTN_H) -> Button:
	var b := StickKit.auto_button(parent, text, callback, kind, height)
	_set_btn_font(b, BTN_FS)
	return b


## 危险操作按钮（14 红字）：解散 / 撤岗确认 / 拆卸确认
static func danger_button(parent: Control, text: String, callback: Callable = Callable(),
		height: float = BTN_H) -> Button:
	var b := StickKit.auto_button(parent, text, callback, StickKit.ButtonKind.DANGER, height)
	_set_btn_font(b, DANGER_FS)
	return b


## 点名派入下拉（13 字）
static func option(parent: Control, width: float) -> SketchOptionButton:
	var pick := SketchOptionButton.new()
	pick.custom_minimum_size = Vector2(width, BTN_H)
	pick.add_theme_font_size_override("font_size", BTN_FS)
	parent.add_child(pick)
	return pick


static func _set_btn_font(b: Button, size: int) -> void:
	(b as SketchButton).font_size = size


# ───────────────────────── 语义色 ─────────────────────────

## 中性芯片的底与描边强度：语义色芯片垫同色底，中性（白系）芯片只留细描边——
## 正文色不被一片片彩色底淹没。
static func chip_style(tone: Color) -> Vector2:
	var neutral := tone.is_equal_approx(StickTokens.TEXT) or tone.is_equal_approx(StickTokens.TEXT_DIM) \
			or tone.is_equal_approx(StickTokens.TEXT_FAINT)
	return Vector2(0.05, 0.26) if neutral else Vector2(0.14, 0.46)
