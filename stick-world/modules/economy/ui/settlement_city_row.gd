extends HBoxContainer
## 可点清单行（建造页左栏「现有建筑」与右栏「下一步能建」共用）：手绘悬停底 + 整行可点 + 置灰。
##
## 行高 = 清单行下限 ROW_H（36），成员间距 8。鼠标进来画一圈手绘底（沸腾同源），整行可点
## （row_pressed）；行里的按钮各管各的点击。「建不了 / 缺前提」的行整行置灰但保留可见——
## 玩家要知道路线。行内说明文字按列宽取最长放得下的一句（fit_text），全文另有悬停。

signal row_pressed

const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 置灰行的整行不透明度：字仍要读得清——缺什么是这一行最要紧的信息
const DIM_A := 0.5

var _hovered := false
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init() -> void:
	add_theme_constant_override("separation", 8)
	custom_minimum_size.y = StickTokens.ROW_H
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _ready() -> void:
	_boil.reset()


func _process(delta: float) -> void:
	if _hovered and is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		row_pressed.emit()
		accept_event()


## 整行置灰（建不了 / 缺前提）：字与按钮统一压暗，光标回普通箭头。
func set_dimmed(dimmed: bool) -> void:
	modulate = Color(1.0, 1.0, 1.0, DIM_A) if dimmed else Color.WHITE
	mouse_default_cursor_shape = Control.CURSOR_ARROW if dimmed else Control.CURSOR_POINTING_HAND


## 行内说明文字按列宽取最长放得下的一句：variants 自长到短（可含空句），可随时换一组重调。
## 未排版时标签宽度是 0——长句会把行撑宽，所以先落最短的一句；标签拿到列宽（resized）后再换长的。
## 放不下就换短句，不裁字不出省略号；全文由调用处放进悬停。
static func fit_text(l: Label, variants: Array) -> void:
	l.set_meta("fit_variants", variants)
	if not l.has_meta("fit_wired"):
		l.set_meta("fit_wired", true)
		l.resized.connect(func() -> void: _pick(l))
	_pick(l)


static func _pick(l: Label) -> void:
	var variants: Array = l.get_meta("fit_variants", [])
	var room := l.size.x - 2.0
	var chosen := String(variants[variants.size() - 1]) if not variants.is_empty() else ""
	for v in variants:
		var s := String(v)
		if not s.is_empty() and Draw.text_w(s, l.get_theme_font_size("font_size")) <= room:
			chosen = s
			break
	if l.text != chosen:
		l.text = chosen


func _draw() -> void:
	if not _hovered:
		return
	SketchDraw.draw_panel(self, Rect2(Vector2(1.0, 1.0), size - Vector2(2.0, 2.0)), _boil.phase,
			Color(1.0, 1.0, 1.0, 0.05), Color(StickTokens.BORDER_STRONG, 0.7), 1.2, 4.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hovered = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
