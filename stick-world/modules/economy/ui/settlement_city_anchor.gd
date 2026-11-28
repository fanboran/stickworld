extends Control
## 街景条两端的常驻扩建位（左翼端 / 右翼端，单控件自绘）：虚线空位 + 加号 + 端名。
##
## 街景条横向滚动，翼端的「下一块空地」会随内容滚出一屏——扩建位做成滚动区两侧的独立控件，
## 永远在眼前：点开＝选定这一翼（armed），之后右栏「下一步能建」里点「建」就落到这一端；
## 再点一次取消。卫星区端的扩建位画在街景条内容末尾（settlement_city_strip.gd）。

signal pressed(side: String)

const Block := preload("res://modules/economy/ui/settlement_city_block.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 位宽：装得下「左翼端」三字（辅助字号 34）+ 两侧留边
const W := 48.0

var side := ""
var label := ""
## 已点开（扩建位在选）：琥珀描边与加号
var armed := false:
	set(v):
		armed = v
		_update_tip()
		queue_redraw()
var hot := false
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(side_: String, label_: String) -> void:
	side = side_
	label = label_
	custom_minimum_size = Vector2(W, Block.STRIP_H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_update_tip()


func _ready() -> void:
	_boil.reset()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		pressed.emit(side)
		accept_event()


func _update_tip() -> void:
	tooltip_text = "扩建位·%s：点开后在「下一步能建」里选楼，新楼落到这一端%s" % [label,
			"；再点一次取消" if armed else ""]


func _draw() -> void:
	var color := StickTokens.ACCENT if armed else (StickTokens.TEXT if hot else StickTokens.TEXT_DIM)
	var r := Rect2(Vector2(5.0, 4.0), Vector2(size.x - 10.0, size.y - 10.0))
	if armed:
		draw_rect(r, Color(StickTokens.ACCENT, 0.08))
		SketchDraw.draw_panel(self, r, _boil.phase, Color.TRANSPARENT, color, 1.5, 5.0)
	else:
		Draw.dashed_rect(self, r, Color(color, 0.55), 5.0, 4.0, 1.3)
	var c := Vector2(size.x * 0.5, r.get_center().y - 8.0)
	Draw.glyph_plus(self, c, 7.0, color)
	Draw.text_c(self, size.x * 0.5, c.y + 16.0, label, Draw.FS_AUX,
			color if armed or hot else StickTokens.TEXT_DIM, 16.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		hot = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
