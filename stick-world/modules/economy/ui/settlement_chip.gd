extends Control
## 独立芯片（容器内摆放的小标签）：手绘小底 + 手写字 + 可选母题图标。
##
## 用在状态标签 / 关键数这类「摆在容器里、数值逐拍变」的位置——改 text 只重绘自身，
## 不重建节点。整行自绘的槽位行/工序列不用它（行内直接 Draw.chip 画，少节点）。
## 配色：中性（白系）＝细白描边浅灰白字；语义色（红缺 / 绿在编 / 琥珀关键）＝同色垫底
## 同色字（settlement_type.chip_style）。

const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")

## 芯片高：正文字号（FONT_BODY，行高 16）+ 上下各 4。放进 36 高的清单行（ROW_H）上下各留 6。
const H := 24.0
## 芯片左右内衬
const PAD_X := 8.0
## 母题图标边长
const ICON := 16.0

var text := "":
	set(v):
		text = v
		_fit()
		queue_redraw()
var tone := Color.WHITE:
	set(v):
		tone = v
		queue_redraw()
## 母题图标名（图标管线成品；空 = 无图标）
var icon := &"":
	set(v):
		icon = v
		_fit()
		queue_redraw()
var font_size := Draw.FS_BODY
## 宽度下限：同一列里逐拍变字的芯片（状态列）按最长的那句定宽，短文案时也占位——列对齐不跳。
var min_w := 0.0
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(label := "", color := Color(0.93, 0.94, 0.96), tooltip := "") -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	text = label
	tone = color
	tooltip_text = tooltip
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()
	_fit()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _fit() -> void:
	var w := Draw.text_w(text, font_size) + PAD_X * 2.0
	if not String(icon).is_empty():
		w += ICON
	custom_minimum_size = Vector2(maxf(maxf(w, min_w), H), H)


func _draw() -> void:
	var r := Rect2(Vector2(1.0, 2.0), size - Vector2(2.0, 5.0))
	var style := TypeFace.chip_style(tone)
	Draw.chip(self, r, _boil.phase, tone, style.x, style.y)
	var x := r.position.x + PAD_X
	if not String(icon).is_empty():
		var tex: Texture2D = StickIcons.tex(icon)
		if tex != null:
			draw_texture_rect(tex, Rect2(Vector2(x, r.get_center().y - ICON * 0.5), Vector2(ICON, ICON)),
					false, Color(1.0, 1.0, 1.0, 0.9))
		x += ICON
	Draw.text(self, Vector2(x, r.position.y), text, font_size,
			StickTokens.TEXT if style.x < 0.1 else StickTokens.TEXT.lerp(tone, 0.6), r.size.y)
