extends Control
## 扩建候选卡（单控件自绘）：名 / 占宽·形制·材质 / 料单 / 工序链 / 拒因。
##
## 禁用态与开工校验同一真相源（CityModel.blocked → SimConstruction.build_blocked）：
## 建不了的原因挂在卡片上（未解锁 / 资源不足 / 卫星区只收仓库），悬停见逐环节明细。

signal chosen(btype: String)
signal hovered(btype: String)

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const CARD := Vector2(228.0, 66.0)
const PAD := 10.0

var panel: Control = null
var btype := ""
var blocked := ""

var _hover := false
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control, building_type: String) -> void:
	panel = p
	btype = building_type
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = CARD


func _ready() -> void:
	_boil.reset()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if blocked.is_empty():
			chosen.emit(btype)
		else:
			panel.notify("%s：%s" % [String(CityModel.DB.get_building(btype).get("name_zh", btype)), blocked], "bad")
		accept_event()


func _get_tooltip(_at_position: Vector2) -> String:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	var phases: Array = CityModel.plan_of(api, "shell", btype)
	var lines: PackedStringArray = [String(def.get("desc", ""))]
	var by_track := {"小工": 0.0, "木匠": 0.0, "瓦匠": 0.0}
	for ph in phases:
		lines.append("%s｜%s｜工作量 %d｜料 %s" % [String(ph.get("name", "")), String(ph.get("trade", "")),
				int(float(ph.get("vol", 0.0))), Model.cost_text(ph.get("cost", {}))])
		by_track[String(ph.get("trade", ""))] = float(by_track[String(ph.get("trade", ""))]) + float(ph.get("vol", 0.0))
	lines.append("各工种工作量——小工 %d / 木匠 %d / 瓦匠 %d；时长＝工作量÷作队出力（涌现值）" % [
			int(by_track["小工"]), int(by_track["木匠"]), int(by_track["瓦匠"])])
	if not blocked.is_empty():
		lines.append("建不了：" + blocked)
	return "\n".join(lines)


func _draw() -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	var r := Rect2(Vector2(1.0, 1.0), size - Vector2(2.0, 2.0))
	var dim := 0.4 if not blocked.is_empty() else 1.0
	var outline := StickTokens.BORDER_STRONG if _hover else StickTokens.BORDER
	SketchDraw.draw_panel(self, r, _boil.phase + int(r.position.x),
			Color(1.0, 1.0, 1.0, 0.06) if _hover else Color(StickTokens.WINDOW_BG_LIGHT, 0.55), outline,
			SketchDraw.OUTLINE_WIDTH, 6.0)
	var x := PAD
	var y := 7.0
	# 名 + 占宽·形制·材质
	Draw.text(self, Vector2(x, y), String(def.get("name_zh", btype)), StickTokens.FONT_BODY,
			Color(StickTokens.TEXT, dim), 18.0)
	var meta := "占%d格 · %s · %s" % [int(def.get("width", 8)), String(CityModel.FORM_LABEL.get(String(def.get("form", "")), "")),
			CityModel.material_name(def)]
	Draw.text_r(self, r.end.x - PAD, y, meta, StickTokens.FONT_TINY, Color(StickTokens.TEXT_DIM, dim), 18.0)
	y += 20.0
	# 料单合计
	var bill := CityModel.plan_total(CityModel.plan_of(api, "shell", btype))
	var can_pay: bool = api.can_pay(bill.get("cost", {}))
	Draw.text(self, Vector2(x, y), "料 " + Model.cost_text(bill.get("cost", {})), StickTokens.FONT_HINT,
			Color(StickTokens.TEXT_DIM if can_pay else StickTokens.DANGER, dim), 17.0)
	Draw.text_r(self, r.end.x - PAD, y, "工作量 %d" % int(float(bill.get("vol", 0.0))), StickTokens.FONT_TINY,
			Color(StickTokens.TEXT_DIM, dim), 17.0)
	y += 17.0
	# 工序链（环节名串）
	var names := PackedStringArray()
	for ph in CityModel.plan_of(api, "shell", btype):
		names.append(String(ph.get("name", "")))
	Draw.text(self, Vector2(x, y), Draw.fit("→".join(names), r.size.x - PAD * 2.0, StickTokens.FONT_TINY),
			StickTokens.FONT_TINY, Color(StickTokens.TEXT_FAINT, dim), 16.0)
	if not blocked.is_empty():
		Draw.glyph_lock(self, Vector2(r.end.x - PAD - 4.0, r.end.y - 9.0), 4.5, StickTokens.DANGER)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		if _hover:
			hovered.emit(btype)
		queue_redraw()
