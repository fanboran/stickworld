extends Control
## 自绘进度/容量条：ratio 目标值逐帧逼近（读条连续不跳格），可叠字。
##
## 筹建读条以外的横条（仓库容量 / 载具磨损 / 加层进度）用它；行内小读条直接
## SketchDraw.draw_progress（settlement_slot_row.gd）。

const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const H := 12.0

var ratio := 0.0:
	set(v):
		ratio = clampf(v, 0.0, 1.0)
var color := StickTokens.ACCENT
## 叠字（画在条内居中；空 = 不叠）
var label := ""
var _shown := 0.0
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(r := 0.0, tint := StickTokens.ACCENT, text := "") -> void:
	ratio = r
	_shown = r
	color = tint
	label = text
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()


func _process(delta: float) -> void:
	var visible_now := is_visible_in_tree()
	if not visible_now:
		return
	var redraw := _boil.tick(delta)
	if not is_equal_approx(_shown, ratio):
		_shown = lerpf(_shown, ratio, 1.0 - exp(-9.0 * delta))
		if absf(_shown - ratio) < 0.003:
			_shown = ratio
		redraw = true
	if redraw:
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2(1.0, 2.0), size - Vector2(2.0, 5.0))
	SketchDraw.draw_progress(self, r, _shown, _boil.phase, color, StickTokens.GROOVE_BG)
	if not label.is_empty():
		Draw.text_c(self, r.get_center().x, r.position.y - 2.0, label, StickTokens.FONT_TINY, StickTokens.TEXT, r.size.y + 4.0)
