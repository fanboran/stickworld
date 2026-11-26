extends Control
## 扩建候选卡（单控件自绘）：名 / 壳体（占宽·形制·材质·层数上限）/ 料单 / 工序链 / 拒因。
##
## 禁用态与开工校验同一真相源（CityModel.blocked → SimConstruction.build_blocked）：
## 建不了的原因写在卡上（未解锁 / 缺料缺哪几样 / 卫星区只收仓库），不藏进悬停；
## 悬停见逐环节明细。壳体 = 材质 × 层数 × 宽度（建筑外观与建材正交设计）：三者都读
## 经济 def（material / floors / width），建材链接上后壳体卡按同一组字段对号。

signal chosen(btype: String)
signal hovered(btype: String)

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const CARD := Vector2(244.0, 82.0)
const PAD := 10.0
## 建不了时卡面的压暗系数（字仍要读得清——拒因是这张卡最要紧的信息）
const DIM := 0.62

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


## 卡面拒因短句：缺料只报缺哪几样（「缺 3铁矿」），比整张料单一眼看得清
func _short_reason() -> String:
	if blocked.begins_with("资源不足："):
		var lack: String = Model.shortage_text(panel.api,
				(CityModel.plan_total(CityModel.plan_of(panel.api, "shell", btype)).get("cost", {}) as Dictionary))
		if not lack.is_empty():
			return lack
	return blocked


func _draw() -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	var r := Rect2(Vector2(1.0, 1.0), size - Vector2(2.0, 2.0))
	var dim := DIM if not blocked.is_empty() else 1.0
	var outline := StickTokens.BORDER_STRONG if _hover else StickTokens.BORDER
	SketchDraw.draw_panel(self, r, _boil.phase + int(r.position.x),
			Color(1.0, 1.0, 1.0, 0.06) if _hover else Color(StickTokens.WINDOW_BG_LIGHT, 0.55), outline,
			SketchDraw.OUTLINE_WIDTH, 6.0)
	var x := PAD
	var y := 6.0
	# 名 + 壳体：占宽 · 形制 · 材质 · 层数上限
	Draw.text_b(self, Vector2(x, y), String(def.get("name_zh", btype)), Draw.FS_BODY, Color(StickTokens.TEXT, dim), 18.0)
	Draw.text_r(self, r.end.x - PAD, y, CityModel.shell_text(def), Draw.FS_AUX, Color(StickTokens.TEXT_DIM, dim), 18.0)
	y += 19.0
	# 料单合计（付不起＝红）
	var bill := CityModel.plan_total(CityModel.plan_of(api, "shell", btype))
	var can_pay: bool = api.can_pay(bill.get("cost", {}))
	# 料单在左、工作量在右；料单过长裁尾（逐环节料单另有悬停，缺哪几样写在拒因行）
	var work := "工作量 %d" % int(float(bill.get("vol", 0.0)))
	var work_w := Draw.text_w(work, Draw.FS_AUX)
	Draw.text(self, Vector2(x, y), Draw.fit("料 " + Model.cost_text(bill.get("cost", {})),
			r.size.x - PAD * 2.0 - work_w - 8.0, Draw.FS_AUX), Draw.FS_AUX,
			Color(StickTokens.TEXT_DIM if can_pay else StickTokens.DANGER, dim), 16.0)
	Draw.text_r(self, r.end.x - PAD, y, work, Draw.FS_AUX, Color(StickTokens.TEXT_DIM, dim), 16.0)
	y += 16.0
	# 工序链（环节名串）
	var names := PackedStringArray()
	for ph in CityModel.plan_of(api, "shell", btype):
		names.append(String(ph.get("name", "")))
	Draw.text(self, Vector2(x, y), Draw.fit("→".join(names), r.size.x - PAD * 2.0, Draw.FS_AUX),
			Draw.FS_AUX, Color(StickTokens.TEXT_FAINT, dim), 15.0)
	# 拒因：写在卡上（红字整句，放不下裁尾）
	if not blocked.is_empty():
		Draw.text(self, Vector2(x, CARD.y - 19.0), Draw.fit(_short_reason(), r.size.x - PAD * 2.0 - 12.0,
				Draw.FS_AUX), Draw.FS_AUX, StickTokens.DANGER, 16.0)
		Draw.glyph_lock(self, Vector2(r.end.x - PAD - 4.0, CARD.y - 11.0), 4.5, StickTokens.DANGER)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		if _hover:
			hovered.emit(btype)
		queue_redraw()
