extends RefCounted
## 聚落面板·排印口径（面板内标签 / 按钮的唯一装配入口）。
##
## 字号阶梯 = 全局 Token 四档（StickTokens，设计语言 §三）：面板标题 FONT_TITLE / 卡片标题
## FONT_HUD（伪粗）/ 正文 FONT_BODY / 辅助与提示 FONT_HINT——面板里最小的字就是 FONT_HINT，
## TINY 档（角标 / 调试图例）不进这个面板。自绘文字取 settlement_draw 的同值常量（FS_*），
## 引擎控件经本文件落同一阶梯；两边都直接引用 StickTokens，不各写一份数字。
## 按钮：FONT_BODY；危险操作（解散 / 撤下确认 / 拆卸确认）FONT_HUD——毁损动作比同级操作
## 大一号，扫一眼分得出。
## 琥珀按钮只作主行动点（每屏至多一个）与开关的「开」态（＝选中态），其余中性。
## 语义色：正文浅灰白；琥珀＝选中 / ★ / 关键数值，红＝缺人·停摆·缺料，
## 绿＝在编·完成；类属（岗位三分类 / 材质）走内容色，不占语义色位。

enum Kind { TITLE, CARD, BODY, AUX }

## Kind → 字号（与 settlement_draw.FS_* 同值）
const SIZES: Array[int] = [StickTokens.FONT_TITLE, StickTokens.FONT_HUD, StickTokens.FONT_BODY,
	StickTokens.FONT_HINT]
const BTN_FS := StickTokens.FONT_BODY
const DANGER_FS := StickTokens.FONT_HUD
## 面板内按钮统一高度。取值：全面板按钮同高（同一排混排不参差），按最大的按钮字号定——
## 危险钮 FONT_HUD 的行高 18 + 上下 PAD_Y（6 × 2）= 30；普通钮 FONT_BODY 行高 16，
## 上下各留 7。设计语言 §1.5「按钮文字 ≥ 控件高的 1/2」：15 / 30 = 0.5、17 / 30 ≈ 0.57。
const BTN_H := 30.0

const DRAW := preload("res://modules/economy/ui/settlement_draw.gd")


## 建一枚标签。node_name 给「读得最多的字」点名（Title / Name / Value——卡片题、名称、数值），
## 合规单测按这些名字查它们不低于正文档；不给名字的是辅助文字，只受 FONT_HINT 下限约束。
static func label(parent: Control, text: String, kind: int = Kind.BODY,
		color: Color = Color.TRANSPARENT, node_name: String = "") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", SIZES[kind])
	if kind == Kind.TITLE or kind == Kind.CARD:
		var bold: Font = SketchFonts.bold()
		if bold != null:
			l.add_theme_font_override("font", bold)
	if not node_name.is_empty():
		l.name = node_name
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


## 自动换行的说明段（辅助字号）：放不下就换行，不截字。
static func note(parent: Control, text: String, color: Color = Color.TRANSPARENT, node_name: String = "") -> Label:
	var l := label(parent, text, Kind.AUX, color, node_name)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## 清单行（一项一行的读数 / 操作行）：行高取清单行下限 ROW_H（36）——与组织页槽位行同口径，
## 行自带上下留白，行与行之间不再另加间距（容器 separation 记 0）。消息流一类的紧凑行
## 另给 height（正文字号行高 16 + 上下各 4 = 24）。成员间距 8。
static func row(parent: Control, node_name: String = "", height: float = StickTokens.ROW_H) -> HBoxContainer:
	var r := HBoxContainer.new()
	if not node_name.is_empty():
		r.name = node_name
	r.add_theme_constant_override("separation", 8)
	r.custom_minimum_size.y = height
	parent.add_child(r)
	return r


## 行内成员垂直居中：标签靠 vertical_alignment（标签默认撑满行高），其余控件（芯片 / 读条 /
## 按钮）不拉伸、居中放。
static func mid(c: Control) -> Control:
	if c is Label:
		(c as Label).vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	else:
		c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c


## 网格里的读数格（键 / 值两枚标签并排）：最小宽按列定（同列对齐），格高 = ROW_H，字在格内居中。
static func cell(l: Label, min_x: float) -> Label:
	l.custom_minimum_size = Vector2(min_x, StickTokens.ROW_H)
	return mid(l) as Label


## 中性操作按钮
static func button(parent: Control, text: String, callback: Callable = Callable(),
		kind: StickKit.ButtonKind = StickKit.ButtonKind.NORMAL, height: float = BTN_H) -> Button:
	var b := StickKit.auto_button(parent, text, callback, kind, height)
	_set_btn_font(b, BTN_FS)
	return b


## 危险操作按钮：解散 / 撤下确认 / 拆卸确认
static func danger_button(parent: Control, text: String, callback: Callable = Callable(),
		height: float = BTN_H) -> Button:
	var b := StickKit.auto_button(parent, text, callback, StickKit.ButtonKind.DANGER, height)
	_set_btn_font(b, DANGER_FS)
	return b


## 点名派入下拉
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


## 货物图标占位：26px 对齐格；无匹配或空 motif 时保留空位，不改变行内原有名称与文字。
static func goods_icon(parent: Control, gid: String = "") -> TextureRect:
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.custom_minimum_size = Vector2(26.0, 26.0)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)
	set_goods_icon(icon, gid)
	return icon


## 运单和回执共用行。每次重绑覆盖旧纹理，防止未知货物沿用上笔货物图标。
static func set_goods_icon(icon: TextureRect, gid: String) -> void:
	var motif := StickIcons.goods(gid)
	icon.texture = StickIcons.tex(motif) if not motif.is_empty() else null
