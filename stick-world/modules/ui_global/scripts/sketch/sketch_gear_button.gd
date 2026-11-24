class_name SketchGearButton
extends SketchButton
## 手绘正方形按钮（设置入口，ICON_SQUARE 变体的实现）：方底 + 沸腾方框描边，
## 图标走场景 icon 属性（管线三渲二齿轮，居中 expand 撑满）。
## 方形走 SketchDraw.draw_panel 同款 wobbly 矩形——与其他 Sketch 按钮同语言。
## 底/描边全自绘（kind = ICON_SQUARE 变体 self_draw 档：清贴图四态留内衬）。


## boiling 相位（种子+节拍公共件；_draw 读 _boil.phase）
var _boil := SketchBoil.new()
## 场景 icon 属性暂存：自绘底会把 native 图标盖住（draw 顺序：native 图标先、
## 脚本 _draw 后），故接管为 _draw 末尾手动绘制，图标永远在纸底之上。
var _icon_tex: Texture2D = null


func _ready() -> void:
	kind = Kind.ICON_SQUARE  # 变体查表：self_draw 档 + center 图标
	_boil.reset()
	_icon_tex = icon
	icon = null
	# 30 = 顶栏按钮行统一行高（单行等高不变式，见 test_ui_layout；原 31 与
	# 文字钮差 1px，无主题环境下恰被默认主题高度掩住）
	custom_minimum_size = Vector2(30, 30)
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var mode := get_draw_mode()
	# 底色：齿轮母题本身是深灰金属，深玻璃底会把它吞掉（亮天空/暗背景都试过）；
	# 反过来用暖纸签底 + 深墨描边，齿轮的深色轮廓才有对比——与主菜单纸面
	# 按钮同一"亮底用纸签"的形态规则（01-设计语言 §1.0）。
	var bg := Color(0.93, 0.89, 0.80, 0.92)
	var border := Color(0.10, 0.08, 0.06, 0.88)
	if mode == BaseButton.DRAW_HOVER:
		bg = Color(0.98, 0.94, 0.86, 0.96)
		border = Color(0.10, 0.08, 0.06, 1.0)
	elif mode == BaseButton.DRAW_PRESSED:
		bg = Color(0.95, 0.68, 0.25, 0.95)
		border = Color(0.10, 0.08, 0.06, 1.0)
	elif mode == BaseButton.DRAW_DISABLED:
		bg = Color(0.93, 0.89, 0.80, 0.45)
		border = Color(0.10, 0.08, 0.06, 0.35)
	if ink_skin:
		# 亮背景：深墨描边
		border = Color(0.05, 0.04, 0.03, 1.0) if border.a > 0.0 else border
	# 方形底 + 沸腾方框描边
	SketchDraw.draw_panel(self, r, _boil.phase, bg, border)
	# 图标最后画：纸底/描边在下，齿轮永远可见（见 _icon_tex 注释）
	if _icon_tex != null:
		var tex_size: Vector2 = _icon_tex.get_size()
		if tex_size.x > 0.0 and tex_size.y > 0.0:
			var s: float = minf((size.x - 8.0) / tex_size.x, (size.y - 8.0) / tex_size.y)
			var dst := tex_size * s
			draw_texture_rect(_icon_tex,
					Rect2((size - dst) * 0.5, dst), false)
