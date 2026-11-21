class_name WorldVictoryPanel
extends StickWindow
## 统合世界终局面板（完整版蓝图 §二终局）：玩家政权控制 80% 以上城市时弹出。
## 不结束进程——关闭后继续自由沙盒（世界仍会演化）。

var _body_text: String = ""


func setup(body_text: String) -> void:
	_body_text = body_text
	window_size = Vector2(560, 320)
	window_title = "统合世界"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	open()


func _build_content() -> void:
	StickKit.label(_body, "终局", StickKit.LabelKind.SECTION)
	var msg := StickKit.label(_body, _body_text, StickKit.LabelKind.BODY)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	StickKit.separator(_body)
	StickKit.label(_body, "世界仍会继续演化：AI 政权、移民、战争都不会因终局面板停下。",
			StickKit.LabelKind.HINT)
	var row := StickKit.row(_body, 8)
	StickKit.auto_button(row, "继续自由沙盒", close, StickKit.ButtonKind.ACCENT, 30.0)
