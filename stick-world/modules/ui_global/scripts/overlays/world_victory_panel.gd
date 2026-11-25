class_name WorldVictoryPanel
extends StickWindow
## 统合世界终局面板（完整版蓝图 §二终局）：玩家政权控制 80% 以上城市时弹出。
## 不结束进程——关闭后继续自由沙盒（世界仍会演化）。

var _body_text: String = ""
var _stats: Dictionary = {}


func setup(body_text: String, stats: Dictionary = {}) -> void:
	_body_text = body_text
	_stats = stats
	window_size = Vector2(640, 380)
	window_title = "统合世界"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	open()


func _build_content() -> void:
	# 印章：终局是情绪落点，给一个大字定版（不写「帝国」称呼，只陈述归一）
	var seal := StickKit.panel(_body)
	var seal_l := StickKit.label(seal, "定", StickKit.LabelKind.TITLE, StickTokens.ACCENT)
	seal_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_l.add_theme_font_size_override("font_size", 58)
	StickKit.label(_body, "终局 · 世界归一", StickKit.LabelKind.SECTION)
	var msg := StickKit.label(_body, _body_text, StickKit.LabelKind.BODY)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_add_stats_grid()
	StickKit.separator(_body)
	StickKit.label(_body, "世界仍会继续演化：AI 政权、移民、战争都不会因终局面板停下。",
			StickKit.LabelKind.HINT)
	var row := StickKit.row(_body, 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	StickKit.auto_button(row, "继续自由沙盒", close, StickKit.ButtonKind.ACCENT, 30.0)


## 终局统计（3 格：城市占比 / 历经天数 / 现存政权）——不再只有一行文字
func _add_stats_grid() -> void:
	if _stats.is_empty():
		return
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	_body.add_child(grid)
	var owned := int(_stats.get("owned", 0))
	var total := int(_stats.get("total", 0))
	var ratio := 0.0 if total <= 0 else 100.0 * float(owned) / float(total)
	for pair in [
		["城市", "%d / %d（%.0f%%）" % [owned, total, ratio]],
		["历经", "第 %d 天" % int(_stats.get("days", 0))],
		["现存政权", "%d 个" % int(_stats.get("factions", 0))],
	]:
		var card := StickKit.panel(grid)
		card.custom_minimum_size = Vector2(170, 54)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		card.add_child(box)
		StickKit.label(box, String(pair[0]), StickKit.LabelKind.HINT)
		StickKit.label(box, String(pair[1]), StickKit.LabelKind.SECTION)
