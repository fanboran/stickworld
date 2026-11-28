extends Control
## 自绘进度/容量条：ratio 目标值逐帧逼近（读条连续不跳格）。
##
## 仓库容量 / 载具磨损这类横条用它；行内小读条直接 SketchDraw.draw_progress
## （settlement_slot_row.gd / settlement_queue_bar.gd）。条内不叠字——数值写在旁边的芯片里。

const H := 12.0

var ratio := 0.0:
	set(v):
		ratio = clampf(v, 0.0, 1.0)
var color := StickTokens.ACCENT
var _shown := 0.0
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(r := 0.0, tint := StickTokens.ACCENT) -> void:
	ratio = r
	_shown = r
	color = tint
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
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
