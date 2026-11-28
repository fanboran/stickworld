extends Control
## 街景条上方的停摆行（单控件自绘）：停摆的楼逐栋红字写原因。
##
## 与施工队列条同排（settlement_queue_bar.gd 管在办的施工，本件管停摆的楼）：「停摆 3」
## 之后逐栋「楼名：原因」。原因句（api.get_stall_info）整句偏长，行里只写到分句号之前；
## 放得下几栋写几栋，余下的并成「+N」，逐栋整句在悬停里。没有楼停摆时本件不占位。

const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 行高 = 清单行下限 ROW_H：这是一条可读的状态行，不是角标
const H := StickTokens.ROW_H
## 最宽：给施工队列条的环节小签留出大半行
const MAX_W := 620.0
## 「停摆 N」之后 / 各项之间的间隙
const GAP := 12.0
const SEP := " · "
const PAD := 8.0

var panel: Control = null
var _names: PackedStringArray = []   # 停摆楼的名与短标（街序）
var _whys: PackedStringArray = []    # 对应的整句原因（悬停用）
var _rests: Array = []               # 对应的「是否歇线」（歇线淡字，不停摆红字）
var _shown := 0
var _more := 0


func _init(p: Control) -> void:
	panel = p
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	panel.bind(_sync)


## 活回填：停摆随库存 / 在编逐拍变，行里的楼与原因跟着换（节点不重建）。
func _sync() -> void:
	_names.clear()
	_whys.clear()
	_rests.clear()
	for b in Overview.stalled_buildings(panel.api):
		_names.append("%s %s" % [String(b["name"]), Overview.stall_tag(String(b["why"]))])
		_whys.append("%s：%s" % [String(b["name"]), String(b["why"])])
		_rests.append(Overview.is_rest(String(b["why"])))
	var n := _names.size()
	visible = n > 0
	if n == 0:
		custom_minimum_size = Vector2(0, H)
		tooltip_text = ""
		queue_redraw()
		return
	var head := "停摆 %d" % n
	var w := PAD + Draw.text_w(head, Draw.FS_AUX) + GAP
	var shown := 0
	for i in n:
		var item_w := Draw.text_w(_names[i], Draw.FS_AUX) + (Draw.text_w(SEP, Draw.FS_AUX) if shown > 0 else 0.0)
		if w + item_w > MAX_W:
			break
		w += item_w
		shown += 1
	_shown = shown
	_more = n - shown
	if _more > 0:
		w += Draw.text_w("+%d" % _more, Draw.FS_AUX) + GAP
	custom_minimum_size = Vector2(w + PAD, H)
	tooltip_text = "停摆的楼（点楼看原因）\n" + "\n".join(_whys)
	queue_redraw()


func _draw() -> void:
	if _names.is_empty():
		return
	var head := "停摆 %d" % _names.size()
	Draw.text(self, Vector2(PAD, 0.0), head, Draw.FS_AUX, StickTokens.DANGER, H)
	var x := PAD + Draw.text_w(head, Draw.FS_AUX) + GAP
	for i in _shown:
		Draw.text(self, Vector2(x, 0.0), _names[i], Draw.FS_AUX,
				StickTokens.TEXT_DIM if bool(_rests[i]) else StickTokens.DANGER, H)
		x += Draw.text_w(_names[i], Draw.FS_AUX) + Draw.text_w(SEP, Draw.FS_AUX)
	if _more > 0:
		Draw.text_r(self, size.x - PAD, 0.0, "+%d" % _more, Draw.FS_AUX, StickTokens.TEXT_DIM, H)
