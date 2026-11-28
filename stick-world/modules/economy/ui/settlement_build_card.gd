extends Control
## 扩建候选卡（单控件自绘）：名 / 壳体（占宽·形制·材质·层数上限）/ 料单 / 工序链 / 拒因。
##
## 禁用态与开工校验同一真相源（CityModel.blocked → SimConstruction.build_blocked）：
## 建不了的原因写在卡上（未解锁 / 缺料缺哪几样 / 卫星区只收仓库），不藏进悬停；
## 悬停见逐环节明细。壳体 = 材质 × 层数 × 宽度（建筑外观与建材正交设计）：三者都读
## 经济 def（material / floors / width），建材链接上后壳体卡按同一组字段对号。
## 排字：名走正文档（伪粗），其余全是辅助档，一行一项不折行——料单与工序链各自独占一行
## （两项都只在这一张卡上成句，不在行里挤别的字）。行里放得下写整句，放不下写要点
## （料单→几样料、工序链→几道工序、拒因→第一个分句号之前），整句在悬停；不裁字。

signal chosen(btype: String)
signal hovered(btype: String)

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 卡内衬
const PAD := 10.0
## 卡宽下限：料单最长的一句「料 10原木 6木梁 4茅草 4木瓦 10木板 1门扇 1窗扇 2铁钉 2绳索」
## （辅助字号 311）单行放下 + 左右内衬 + 描边。列数见 settlement_build_menu.COLUMNS。
const CARD_W_MIN := 334.0
## 首行高（名 / 工作量 / 壳体）：正文字号行高 16 上下各留 2
const NAME_H := 20.0
## 辅助行高（料单 / 工序链 / 拒因）：辅助字号行高 13 上下各留 2
const AUX_H := 17.0
## 卡高：上内衬 8 + 首行 + 三个辅助行（拒因行平时空着，卡与卡等高）+ 下内衬 9
const CARD_H := 8.0 + NAME_H + AUX_H * 3.0 + 9.0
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
	custom_minimum_size = Vector2(CARD_W_MIN, CARD_H)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL   # 卡阵铺满模式区宽：列宽随面板宽，不写死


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
	var bill := CityModel.plan_total(phases)
	var lines: PackedStringArray = [String(def.get("desc", "")),
		"料单合计：料 %s｜工作量 %d" % [Model.cost_text(bill.get("cost", {})), int(float(bill.get("vol", 0.0)))]]
	var chain := PackedStringArray()
	var by_track := {"小工": 0.0, "木匠": 0.0, "瓦匠": 0.0}
	for ph in phases:
		chain.append(String(ph.get("name", "")))
		lines.append("%s｜%s｜工作量 %d｜料 %s" % [String(ph.get("name", "")), String(ph.get("trade", "")),
				int(float(ph.get("vol", 0.0))), Model.cost_text(ph.get("cost", {}))])
		by_track[String(ph.get("trade", ""))] = float(by_track[String(ph.get("trade", ""))]) + float(ph.get("vol", 0.0))
	lines.insert(1, "工序链：" + "→".join(chain))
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


## 卡面的一行：放得下写整句，放不下写要点，要点也放不下就不画（整句在悬停）。
func _put(y: float, full: String, gist: String, color: Color, max_w: float) -> void:
	var s := full if Draw.fits(full, max_w, Draw.FS_AUX) else gist
	if Draw.fits(s, max_w, Draw.FS_AUX):
		Draw.text(self, Vector2(PAD, y), s, Draw.FS_AUX, color, AUX_H)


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
	var right := r.end.x - PAD
	var y := 8.0
	# 首行：名（伪粗）+ 工作量 …… 壳体（占宽 · 形制 · 材质 · 层数上限，靠右）
	var phases: Array = CityModel.plan_of(api, "shell", btype)
	var bill := CityModel.plan_total(phases)
	var name := String(def.get("name_zh", btype))
	Draw.text_b(self, Vector2(x, y), name, Draw.FS_BODY, Color(StickTokens.TEXT, dim), NAME_H)
	var x2 := x + Draw.text_w(name, Draw.FS_BODY, true)
	var work := "工作量 %d" % int(float(bill.get("vol", 0.0)))
	var work_w := Draw.text_w(work, Draw.FS_AUX)
	var shell := CityModel.shell_text(def)
	var shell_w := Draw.text_w(shell, Draw.FS_AUX)
	# 右侧两项从右往左排：壳体、工作量；压到名的那一项不画（悬停有整句）
	if x2 + 8.0 + shell_w <= right:
		Draw.text_r(self, right, y, shell, Draw.FS_AUX, Color(StickTokens.TEXT_DIM, dim), NAME_H)
		right -= shell_w + 10.0
	if x2 + 8.0 + work_w <= right:
		Draw.text_r(self, right, y, work, Draw.FS_AUX, Color(StickTokens.TEXT_DIM, dim), NAME_H)
	y += NAME_H
	# 料单合计（付不起＝红）：独占一行
	var cost: Dictionary = bill.get("cost", {})
	_put(y, "料 " + Model.cost_text(cost), "料 %d 样" % cost.size(),
			Color(StickTokens.TEXT_DIM if api.can_pay(cost) else StickTokens.DANGER, dim), r.end.x - PAD - x)
	y += AUX_H
	# 工序链（环节名串）：独占一行；放不进写几道
	var names := PackedStringArray()
	for ph in phases:
		names.append(String(ph.get("name", "")))
	_put(y, "→".join(names), "%d 道工序" % phases.size(), Color(StickTokens.TEXT_FAINT, dim), r.end.x - PAD - x)
	y += AUX_H
	# 拒因：写在卡上（红字；放不进写要点，右侧让出锁形的位置）
	if not blocked.is_empty():
		_put(y, _short_reason(), Draw.gist(_short_reason()), StickTokens.DANGER, r.end.x - PAD - x - 12.0)
		Draw.glyph_lock(self, Vector2(r.end.x - PAD - 4.0, y + AUX_H * 0.5), 4.5, StickTokens.DANGER)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		if _hover:
			hovered.emit(btype)
		queue_redraw()
