class_name SubtitleOverlay
extends Control
## 字幕条 —— 叙事容器的字幕版式消费端：屏幕下方逐条淡入淡出的一句话。
##
## 定位归 zone（UIRoot 装配时经 place_in_zone 钉进 bottom_center，本部件不自算
## 坐标）；不拦截输入。队列上限内逐条播放：淡入 → 停留 → 淡出 → 下一条。
## 数据源 = NarrativeStore 的字幕条目（NarrativeService 转发 push_caption）。

const FADE_IN := 0.25
const FADE_OUT := 0.4
const MAX_QUEUE := 4

var _queue: Array = []   ## 待播文本（超出上限丢最旧）
var _panel: PanelContainer = null
var _label: Label = null
var _playing := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_panel = SketchPanel.new()
	_panel.tone = SketchPanel.Tone.LIGHT
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_label = StickKit.label(_panel, "", StickKit.LabelKind.BODY)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## 压入一条字幕（超出上限丢最旧，防高速推进刷屏积压）。
func push_caption(text: String) -> void:
	if text.is_empty():
		return
	while _queue.size() >= MAX_QUEUE:
		_queue.pop_front()
	_queue.append(text)
	if not _playing:
		_play_next()


## 逐条播放队列（异步链；部件出树即断）。
func _play_next() -> void:
	if _queue.is_empty() or not is_inside_tree():
		_playing = false
		visible = false
		return
	_playing = true
	_label.text = _queue.pop_front()
	visible = true
	modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 1.0, FADE_IN)
	tween.tween_interval(StickTokens.T_TOAST)
	tween.tween_property(self, "modulate:a", 0.0, FADE_OUT)
	tween.tween_callback(_play_next)
