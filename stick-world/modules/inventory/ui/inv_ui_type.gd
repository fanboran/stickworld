class_name InvUiType
extends RefCounted
## 背包·角色屏的排版小件：把 StickTokens 的字号 / 字色贴到场景里已声明好的 Label
## 与纸签按钮上。
##
## 分工（UI 布局单一真相源）：节点结构与几何在 .tscn；字号与颜色一律运行时从
## StickTokens 取——.tscn 引用不了常量，项目惯例是进树时贴 override
## （同 modules/formation/ui/squad_member_row.gd）。业务脚本里不写字面量字号与颜色。


## 贴字号与字色。bold = 伪粗手写体（SketchFonts.bold；要压住一块的标题字用）
static func label(l: Label, font_size: int, color: Color = StickTokens.TEXT,
		bold: bool = false) -> void:
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	var font: Font = SketchFonts.bold() if bold else null
	if font != null:
		l.add_theme_font_override("font", font)


## 只换字色（字号与字体不动）
static func ink(l: Label, color: Color) -> void:
	l.add_theme_color_override("font_color", color)


## 手绘纸签（SketchButton PAPER 档当标签底用）：贴 Token 字号
static func chip(b: SketchButton, font_size: int) -> void:
	b.font_size = font_size


## 手绘按钮 hover 的微缩放（与 StickKit 装配的同款手感，上限 1.05 见设计语言 §五）
const HOVER_SCALE := 1.03


## 场景里声明的手绘按钮不经 StickKit 装配：hover 音与微缩放这里自己挂，皮肤仍全归
## 变体表。click_sound = 再挂统一点击音（自带专属音的行动钮不重复挂）。
static func button_feel(b: Button, click_sound: bool = false) -> void:
	if click_sound:
		b.pressed.connect(func() -> void: sfx("ui_click"))
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(func() -> void:
		sfx("ui_hover")
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE * HOVER_SCALE, StickTokens.T_FADE))
	b.mouse_exited.connect(func() -> void:
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2.ONE, StickTokens.T_FADE))


## 音效唯一入口是 AudioManager.play_event（事件登记见其 SFX_EVENTS）
static func sfx(event: String) -> void:
	if AudioManager != null and AudioManager.has_method("play_event"):
		AudioManager.play_event(event)
