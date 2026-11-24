extends Control
## 待业名册行（单控件自绘）：姓名 / 五属性（最高一项琥珀）/ 会艺。
## 悬停见个体档与闲置钟（闲置满三天离乡谋生）。

const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const H := 22.0
const ATTRS: Array = [["str", "力"], ["int", "智"], ["agi", "敏"], ["cft", "巧"], ["cmd", "组"]]

var panel: Control = null
var person: Dictionary = {}
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control, per: Dictionary) -> void:
	panel = p
	person = per
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _get_tooltip(_at_position: Vector2) -> String:
	var a: Dictionary = person.get("attrs", {})
	var idle_h := float(person.get("idle_time", 0.0))
	return "力%d 智%d 敏%d 巧%d 组%d（力＝采集搬运 / 巧＝工序 / 智＝学习 / 组＝带兵）\n已闲置 %.0f 时——满 72 时离乡谋生" % [
			int(a.get("str", 5)), int(a.get("int", 5)), int(a.get("agi", 5)), int(a.get("cft", 5)),
			int(a.get("cmd", 5)), idle_h]


func _draw() -> void:
	var a: Dictionary = person.get("attrs", {})
	var best := ""
	var best_v := -1.0
	for pair in ATTRS:
		var v := float(a.get(String(pair[0]), 5))
		if v > best_v:
			best_v = v
			best = String(pair[0])
	Draw.text(self, Vector2(4.0, 0.0), String(person.get("name", "村民")), StickTokens.FONT_HINT,
			StickTokens.TEXT, H)
	var x := 60.0
	for pair2 in ATTRS:
		var key := String(pair2[0])
		var label := "%s%d" % [String(pair2[1]), int(a.get(key, 5))]
		var color := StickTokens.ACCENT if key == best else StickTokens.TEXT_DIM
		Draw.text(self, Vector2(x, 0.0), label, StickTokens.FONT_TINY, color, H)
		x += Draw.text_w(label, StickTokens.FONT_TINY) + 8.0
	var skills: Array = person.get("skills", [])
	if skills.is_empty():
		Draw.text_r(self, size.x - 4.0, 0.0, "无手艺", StickTokens.FONT_TINY, StickTokens.TEXT_FAINT, H)
		return
	var right := size.x - 4.0
	for i in range(skills.size() - 1, -1, -1):
		var s := String(skills[i])
		var w := Draw.text_w(s, StickTokens.FONT_TINY) + 10.0
		var r := Rect2(Vector2(right - w, (H - 17.0) * 0.5), Vector2(w, 17.0))
		Draw.chip(self, r, _boil.phase + i * 11, StickTokens.SUCCESS, 0.12, 0.4)
		Draw.text_c(self, r.get_center().x, r.position.y, s, StickTokens.FONT_TINY, StickTokens.TEXT, r.size.y)
		right -= w + 4.0
