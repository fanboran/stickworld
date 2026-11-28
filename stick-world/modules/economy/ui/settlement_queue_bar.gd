extends Control
## 施工队列条（单控件自绘）：当前单 + 逐环节状态 + 总进度 + 排队数 + 各工种在岗。
##
## 只推进队首（SimConstruction.advance_construction），条上把队首的环节 DAG 摊开：
## 完成 ✓ / 施工中 ▶ / 等料 ⚠ / 缺工种 ⛔ / 待前置·排队 空心点——卡在哪一道一眼可见。
## 环节名放不进小签时只留状态图形（悬停见逐环节名与状态）。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 条高：清单行下限 ROW_H（36）——这是一条可读的状态行，不是角标；内含 24 高的环节小签。
const H := 36.0
## 环节小签高：辅助字号（行高 13）上下各留 5.5
const CHIP_H := 24.0
## 小签宽上限（七道环节在 1500 宽的面板里放得下；再多就按余位均分）
const SEG_MAX := 72.0
const BAR_W := 90.0
const PAD := 8.0
const TRADES: Array[String] = ["木匠", "瓦匠", "小工"]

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
	var lines: PackedStringArray = []
	lines.append("在岗施工人力——木匠 %d（构架/铺椽/门窗，吃巧）/ 瓦匠 %d（砌墙/屋面/抹灰，吃巧）/ 小工 %d（备料/场地/夯地，吃力气）\n对应工种无人＝该环节停摆；时长＝工作量÷出力" % [
			(crews.get("木匠", []) as Array).size(), (crews.get("瓦匠", []) as Array).size(),
			(crews.get("小工", []) as Array).size()])
	var orders: Array = panel.api.get_build_orders()
	if not orders.is_empty():
		var order: Dictionary = orders[0]
		var eta_text := CityModel.order_eta_text(panel.api, order)
		if eta_text.begins_with("停"):
			lines.append("%s——补上缺的工种 / 料才继续（同时只推进队首一单）" % eta_text)
		elif not eta_text.is_empty():
			lines.append("预计：" + eta_text + "（按当前在岗人力与料况空推的近似值）")
		var phases: Array = order.get("phases", [])
		for ph in phases:
			var code := CityModel.phase_state(panel.api, order, phases, ph)
			lines.append("%s：%s" % [String(ph.get("name", "")), String(CityModel.PHASE_STATE[code]["label"])])
		if orders.size() > 1:
			lines.append("排队 %d 单：只推进队首，前单完工才轮得到" % (orders.size() - 1))
	return "\n".join(lines)


func _draw() -> void:
	var api: Node = panel.api
	var orders: Array = api.get_build_orders()
	var x := PAD
	Draw.text(self, Vector2(x, 0.0), "施工", Draw.FS_AUX, StickTokens.TEXT_DIM, H)
	x += Draw.text_w("施工", Draw.FS_AUX) + 8.0
	if orders.is_empty():
		Draw.text(self, Vector2(x, 0.0), "无在办施工——点街带两端的扩建位开工，或点建筑块加层/装设备",
				Draw.FS_AUX, StickTokens.TEXT_FAINT, H)
		return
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
	Draw.text(self, Vector2(x, 0.0), title, Draw.FS_BODY, StickTokens.TEXT, H)
	x += Draw.text_w(title, Draw.FS_BODY) + 12.0
	# ── 右侧块：从右缘往左排——工种在岗 / 排队数 / 总进度% / 总进度条（宽度逐项量出来，不写死余量） ──
	var right := size.x - PAD
	var crews := CityModel.Orgs.collect_crews(api.state)
	for i in range(TRADES.size() - 1, -1, -1):
		var trade := TRADES[i]
		var n := (crews.get(trade, []) as Array).size()
		var crew := "%s%d" % [trade, n]
		Draw.text_r(self, right, 0.0, crew, Draw.FS_AUX, StickTokens.TEXT_DIM if n > 0 else StickTokens.DANGER, H)
		right -= Draw.text_w(crew, Draw.FS_AUX) + 10.0
	var queued := "排队 %d" % (orders.size() - 1)
	Draw.text_r(self, right, 0.0, queued, Draw.FS_AUX, StickTokens.TEXT_DIM, H)
	right -= Draw.text_w(queued, Draw.FS_AUX) + 14.0
	# 时间预期：紧挨总进度（「约 N 时」/「停：<环节>等料」）。余位不够塞下所有环节小签时不画，
	# 让位给逐环节的状态——小签是诊断卡在哪一道的主视图，估算只是补充。
	var phases: Array = order.get("phases", [])
	var eta_text := CityModel.order_eta_text(api, order)
	var eta_w := Draw.text_w(eta_text, Draw.FS_AUX)
	if not eta_text.is_empty() and right - x > eta_w + 12.0 + float(phases.size()) * CHIP_H:
		var eta_color := StickTokens.DANGER if eta_text.begins_with("停") else StickTokens.ACCENT
		Draw.text_r(self, right, 0.0, eta_text, Draw.FS_AUX, eta_color, H)
		right -= eta_w + 12.0
	var ratio := float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))
	var pct := "%d%%" % int(ratio * 100.0)
	Draw.text_r(self, right, 0.0, pct, Draw.FS_AUX, StickTokens.ACCENT, H)
	right -= Draw.text_w(pct, Draw.FS_AUX) + 8.0
	SketchDraw.draw_progress(self, Rect2(Vector2(right - BAR_W, H * 0.5 - 4.0), Vector2(BAR_W, 8.0)), ratio,
			_boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
	right -= BAR_W + 12.0
	# ── 环节小签：余位均分（有上限），放不下的只留状态图形 ──
	var seg_w := minf(SEG_MAX, (right - x) / maxf(1.0, float(phases.size())))
	var y := (H - CHIP_H) * 0.5
	for i in phases.size():
		var ph: Dictionary = phases[i]
		var code := CityModel.phase_state(api, order, phases, ph)
		var r := Rect2(Vector2(x, y), Vector2(maxf(seg_w - 4.0, CHIP_H), CHIP_H))
		var color := CityModel.state_color(String(CityModel.PHASE_STATE[code]["color"]))
		var alpha := 0.45 if code == "wait" or code == "queue" else 1.0
		Draw.chip(self, r, _boil.phase + i * 7, color, 0.2 if code == "run" else 0.08, 0.5)
		Draw.glyph_phase(self, code, Vector2(r.position.x + 11.0, r.get_center().y), 4.0, Color(color, alpha))
		var name := String(ph.get("name", ""))
		if Draw.fits(name, r.end.x - (r.position.x + 21.0), Draw.FS_AUX):
			Draw.text(self, Vector2(r.position.x + 21.0, r.position.y), name, Draw.FS_AUX, Color(color, alpha), r.size.y)
		x += seg_w
