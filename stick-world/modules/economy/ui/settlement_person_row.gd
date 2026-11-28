extends Control
## 待业名册行（单控件自绘）：姓名 / 五属性（最高一项琥珀＝关键数值）/ 会艺（中性芯片）。
## 悬停见个体档与闲置钟（闲置满三天离乡谋生）。
## 行里放不下的手艺芯片不出（从右往左排到属性右侧为止），全部手艺在悬停——不截字、不相叠。

const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 行高 = ROW_H（36）：名册的一条清单行，取行高下限；内含 24 高的手艺芯片。
const H := StickTokens.ROW_H
const CHIP_H := 24.0
## 芯片左右内衬 / 间距
const CHIP_PAD := 8.0
const CHIP_GAP := 5.0
const PAD := 4.0
## 五属性区左缘：姓名最多三字（42）之后留白
const ATTRS_X := 72.0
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
	var skills: Array = person.get("skills", [])
	return "力%d 智%d 敏%d 巧%d 组%d（力＝采集搬运 / 巧＝工序 / 智＝学习 / 组＝带兵）\n会艺：%s\n已闲置 %.0f 时——满 72 时离乡谋生" % [
			int(a.get("str", 5)), int(a.get("int", 5)), int(a.get("agi", 5)), int(a.get("cft", 5)),
			int(a.get("cmd", 5)), "、".join(skills) if not skills.is_empty() else "无手艺", idle_h]


func _draw() -> void:
	var a: Dictionary = person.get("attrs", {})
	var best := ""
	var best_v := -1.0
	for pair in ATTRS:
		var v := float(a.get(String(pair[0]), 5))
		if v > best_v:
			best_v = v
			best = String(pair[0])
	Draw.text(self, Vector2(PAD, 0.0), String(person.get("name", "村民")), Draw.FS_BODY, StickTokens.TEXT, H)
	var x := ATTRS_X
	for pair2 in ATTRS:
		var key := String(pair2[0])
		var label := "%s%d" % [String(pair2[1]), int(a.get(key, 5))]
		Draw.text(self, Vector2(x, 0.0), label, Draw.FS_AUX,
				StickTokens.ACCENT if key == best else StickTokens.TEXT_DIM, H)
		x += Draw.text_w(label, Draw.FS_AUX) + 10.0
	# 手艺芯片：从右缘往左排，排到属性区右侧就停（放不下的在悬停里看全）
	var skills: Array = person.get("skills", [])
	if skills.is_empty():
		Draw.text_r(self, size.x - PAD, 0.0, "无手艺", Draw.FS_AUX, StickTokens.TEXT_FAINT, H)
		return
	var y := (H - CHIP_H) * 0.5
	var right := size.x - PAD
	for i in range(skills.size() - 1, -1, -1):
		var s := String(skills[i])
		var w := Draw.text_w(s, Draw.FS_BODY) + CHIP_PAD * 2.0
		if right - w < x + 8.0:
			break
		var r := Rect2(Vector2(right - w, y), Vector2(w, CHIP_H))
		Draw.chip(self, r, _boil.phase + i * 11, StickTokens.TEXT_DIM, 0.05, 0.26)
		Draw.text_c(self, r.get_center().x, r.position.y, s, Draw.FS_BODY, StickTokens.TEXT, r.size.y)
		right -= w + CHIP_GAP
