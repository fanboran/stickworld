extends Control
## 施工队列条（单控件自绘）：当前单 + 逐环节状态 + 总进度 + 排队数 + 各工种在岗。
##
## 只推进队首（SimConstruction.advance_construction），条上把队首的环节 DAG 摊开：
## 完成 ✓ / 施工中 ▶ / 等料 ⚠ / 缺工种 ⛔ / 待前置·排队 淡字——卡在哪一道一眼可见。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const H := 34.0
const BAR_W := 90.0

var panel: Control = null
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control) -> void:
	panel = p
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()
	panel.bind(queue_redraw)


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _get_tooltip(_at_position: Vector2) -> String:
	var crews := CityModel.Orgs.collect_crews(panel.api.state)
	return "在岗施工人力——木匠 %d（构架/铺椽/门窗，吃巧）/ 瓦匠 %d（砌墙/屋面/抹灰，吃巧）/ 小工 %d（备料/场地/夯地，吃力气）\n对应工种无人＝该环节停摆；时长＝工作量÷出力" % [
			(crews.get("木匠", []) as Array).size(), (crews.get("瓦匠", []) as Array).size(),
			(crews.get("小工", []) as Array).size()]


func _draw() -> void:
	var api: Node = panel.api
	var orders: Array = api.get_build_orders()
	var y := (H - 18.0) * 0.5
	var x := 8.0
	Draw.text(self, Vector2(x, 0.0), "施工", StickTokens.FONT_HINT, StickTokens.TEXT_DIM, H)
	x += Draw.text_w("施工", StickTokens.FONT_HINT) + 8.0
	if orders.is_empty():
		Draw.text(self, Vector2(x, 0.0), "无在办施工——点街带两端的扩建位开工，或点建筑块加层/装设备",
				StickTokens.FONT_HINT, StickTokens.TEXT_FAINT, H)
	else:
		var order: Dictionary = orders[0]
		var def: Dictionary = CityModel.DB.get_building(String(order.get("type", "")))
		var kind := String(order.get("kind", "shell"))
		var title := String(def.get("name_zh", ""))
		match kind:
			"floor":
				title += "第%d座·加层" % (int(order.get("idx", -1)) + 1)
			"interior":
				title += "第%d座·装%s" % [int(order.get("idx", -1)) + 1, String(order.get("item", ""))]
			_:
				title += "·新座"
		Draw.text(self, Vector2(x, 0.0), title, StickTokens.FONT_HINT, StickTokens.TEXT, H)
		x += Draw.text_w(title, StickTokens.FONT_HINT) + 8.0
		var phases: Array = order.get("phases", [])
		var room := size.x - x - BAR_W - 190.0
		var seg_w := minf(64.0, room / maxf(1.0, float(phases.size())))
		for i in phases.size():
			var ph: Dictionary = phases[i]
			var code := CityModel.phase_state(api, order, phases, ph)
			var r := Rect2(Vector2(x, y), Vector2(seg_w - 3.0, 18.0))
			var color := CityModel.state_color(String(CityModel.PHASE_STATE[code]["color"]))
			var alpha := 0.45 if code == "wait" or code == "queue" else 1.0
			Draw.chip(self, r, _boil.phase + i * 7, color, 0.2 if code == "run" else 0.08, 0.5)
			Draw.glyph_phase(self, code, Vector2(r.position.x + 9.0, r.get_center().y), 3.6, Color(color, alpha))
			Draw.text(self, Vector2(r.position.x + 16.0, y), Draw.fit(String(ph.get("name", "")), seg_w - 20.0,
					StickTokens.FONT_TINY), StickTokens.FONT_TINY, Color(color, alpha), 18.0)
			x += seg_w
		x = size.x - BAR_W - 182.0
		var ratio := float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))
		SketchDraw.draw_progress(self, Rect2(Vector2(x, H * 0.5 - 4.0), Vector2(BAR_W, 8.0)), ratio,
				_boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
		x += BAR_W + 6.0
		Draw.text(self, Vector2(x, 0.0), "%d%%" % int(ratio * 100.0), StickTokens.FONT_TINY, StickTokens.ACCENT, H)
		x += 32.0
		var queued := "排队 %d" % (orders.size() - 1)
		Draw.text(self, Vector2(x, 0.0), queued, StickTokens.FONT_TINY, StickTokens.TEXT_DIM, H)
		x += Draw.text_w(queued, StickTokens.FONT_TINY) + 14.0
		var crews := CityModel.Orgs.collect_crews(api.state)
		for trade in ["木匠", "瓦匠", "小工"]:
			var n := (crews.get(trade, []) as Array).size()
			Draw.text(self, Vector2(x, 0.0), "%s%d" % [trade, n], StickTokens.FONT_TINY,
					StickTokens.TEXT_DIM if n > 0 else StickTokens.DANGER, H)
			x += Draw.text_w("%s%d" % [trade, n], StickTokens.FONT_TINY) + 8.0
