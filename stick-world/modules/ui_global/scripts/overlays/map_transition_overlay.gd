class_name MapTransitionOverlay
extends CanvasLayer
## 地图切换转场遮罩（Demo P3）—— travel_started 渐黑 → travel_completed 渐明。
##
## 两种驱动方式：
##   1. 信号驱动（默认）：只监听 EventBus 的旅行信号做 0.15s 渐黑 / 0.45s 渐明，
##      适合不需要"先黑住再换图"的普通旅行（战略图快速旅行等）。
##   2. 编排驱动（orchestrated）：城门链 GateTravelFlow 经 fade_to_black /
##      set_route_card / fade_from_black 接管节奏——同步换图期间保持全黑 +
##      路线卡（目的地名 + 方向箭头），换完再淡入；此期间信号驱动的淡变被忽略。
## layer = 1.5（在 UIRoot 之上）：切换瞬间整屏压暗，读图感更"成品"。

var _rect: ColorRect = null
## 路线卡：目的地名 + 方向箭头（文字最少化；过渡画面本身承担"正在路上"的语义）
var _route: Label = null
## 编排驱动中（忽略 EventBus 信号的自动淡入淡出）
var _orchestrated: bool = false
var _tween: Tween = null


func _ready() -> void:
	layer = 1.5
	_rect = ColorRect.new()
	_rect.name = "TransitionRect"
	_rect.color = Color(0.05, 0.03, 0.02, 0.0)
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_rect)
	_route = Label.new()
	_route.name = "RouteCard"
	_route.set_anchors_preset(Control.PRESET_FULL_RECT)
	_route.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_route.grow_vertical = Control.GROW_DIRECTION_BOTH
	_route.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_route.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_route.add_theme_font_size_override("font_size", 30)
	_route.add_theme_color_override("font_color", Color(0.93, 0.89, 0.80, 1.0))
	_route.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_route.visible = false
	add_child(_route)
	if EventBus != null:
		if EventBus.has_signal("travel_started"):
			EventBus.travel_started.connect(_on_travel_started)
		if EventBus.has_signal("travel_completed"):
			EventBus.travel_completed.connect(_on_travel_completed)


# ─────────────────────────────── 编排驱动接口（GateTravelFlow）───────────────────────────────

## 渐黑并等待完成；进入编排态（此后的旅行信号不再自动淡变）
func fade_to_black(sec: float) -> void:
	_orchestrated = true
	_kill_tween()
	if _rect == null:
		return
	_tween = _rect.create_tween()
	_tween.tween_property(_rect, "color:a", 1.0, sec)
	await _tween.finished


## 路线卡上屏（换图同步块期间保持可见 = 玩家看到的过渡画面）
func set_route_card(text: String) -> void:
	if _route == null:
		return
	_route.text = text
	_route.visible = not text.is_empty()


func clear_route_card() -> void:
	if _route != null:
		_route.visible = false


## 渐明并等待完成；退出编排态，恢复信号驱动
func fade_from_black(sec: float) -> void:
	_kill_tween()
	if _rect == null:
		_orchestrated = false
		return
	_tween = _rect.create_tween()
	_tween.tween_property(_rect, "color:a", 0.0, sec).set_ease(Tween.EASE_OUT)
	await _tween.finished
	_orchestrated = false


func _kill_tween() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


# ─────────────────────────────── 信号驱动（默认）───────────────────────────────

func _on_travel_started(_from_id: String, _to_id: String, _mode: int) -> void:
	if _orchestrated or _rect == null:
		return
	var tw := _rect.create_tween()
	tw.tween_property(_rect, "color:a", 1.0, 0.15)


func _on_travel_completed(_to_id: String) -> void:
	if _orchestrated or _rect == null:
		return
	var tw := _rect.create_tween()
	tw.tween_interval(0.08)
	tw.tween_property(_rect, "color:a", 0.0, 0.45).set_ease(Tween.EASE_OUT)
