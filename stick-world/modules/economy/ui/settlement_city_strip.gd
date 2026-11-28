extends Control
## 城市街景条（横向滚动内容，单控件自绘）：一横排建筑块 + 市政厅 + 矿井卫星区 + 落位预览。
##
## 城市一排（03 §八）：市政厅居中，向两翼扩建；卫星区单独一段接在右翼之后。
## 每栋楼一块定宽的块：楼名写在顶层的匾位上，块底一行材质与状态——块宽不按占格数缩
## （二十来栋楼各占几十像素时楼名放不下、鼠标点不中），占格数进了悬停。画法与几何在
## settlement_city_block.gd，本件只管排布、命中与悬停。
## 楼多过一屏时整条横向滚动（滚轮即滚），两翼的扩建位是常驻在滚动区两侧的独立控件
## （settlement_city_anchor.gd），不随内容滚走；卫星区端的扩建位画在内容末尾。
## 落位预览：点了扩建位（armed_side）后，右栏清单里悬停一行＝街景条对应一端出占地虚影；
## 虚影占的位置在排版时留出来（落到哪端，哪端多出一块的空位），滚动区由页面滚到它。
## 块面只画外壳——内部结构归剖视图（建筑详情），不在这里漏。

signal block_clicked(btype: String, idx: int)
signal anchor_clicked(side: String)        # 卫星区端（画在内容里的那个扩建位）
signal placement_cancelled

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Block := preload("res://modules/economy/ui/settlement_city_block.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

var panel: Control = null
var selected_type := ""
var selected_idx := -1
## 落位预览：placing_type 非空＝待预览的楼型；armed_side＝点开的扩建位（空 = 没点开）
var placing_type := ""
var armed_side := ""

var _hover_block := -1              # hits 下标（-1 = 无）
var _hover_anchor := ""
var _geo: Dictionary = {}           # 最近一帧的几何（命中区 / 扩建位 / 厅心 / 翼尾）
var _boil := SketchBoil.new()       # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control) -> void:
	panel = p
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(0, Block.STRIP_H)


func _ready() -> void:
	_boil.reset()
	panel.bind(queue_redraw)


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


## 进入 / 退出落位预览（扩建位点开与右栏清单悬停时由建造页调）。
func set_placing(btype: String, side: String = "") -> void:
	placing_type = btype
	if not side.is_empty():
		armed_side = side
	queue_redraw()


## 市政厅块的中心横坐标（内容坐标）：页面首开时把街滚到厅居中。
func hall_center() -> float:
	return float(_geo.get("hall_c", 0.0))


## 某座楼的块面命中区（内容坐标；找不到返回空矩形）——页面按它把街滚到选中的楼。
func block_rect(btype: String, idx: int) -> Rect2:
	for h in (_geo.get("hits", []) as Array):
		var entry: Dictionary = (h as Dictionary).get("entry", {})
		if String(entry.get("type", "")) == btype and int(entry.get("idx", -2)) == idx:
			return (h as Dictionary).get("rect", Rect2())
	return Rect2()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_track((event as InputEventMouse).position)
		queue_redraw()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var button := (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN:
			# 竖向滚轮＝横向滚街（楼是一横排），一格两栋；内容没超出一屏时不拦，事件照常往上走
			var scroll := get_parent() as ScrollContainer
			if scroll != null and scroll.get_h_scroll_bar().max_value > scroll.size.x:
				scroll.scroll_horizontal += (-2 if button == MOUSE_BUTTON_WHEEL_UP else 2) * int(Block.BLOCK_W + Block.GAP)
				accept_event()
		elif button == MOUSE_BUTTON_RIGHT:
			if not armed_side.is_empty():
				placement_cancelled.emit()
				accept_event()
		elif button == MOUSE_BUTTON_LEFT:
			if not _hover_anchor.is_empty():
				anchor_clicked.emit(_hover_anchor)
			elif _hover_block >= 0:
				var hits: Array = _geo.get("hits", [])
				if _hover_block < hits.size():
					var entry: Dictionary = (hits[_hover_block] as Dictionary).get("entry", {})
					if String(entry.get("kind", "")) != "pending" and int(entry.get("idx", -1)) >= 0:
						block_clicked.emit(String(entry.get("type", "")), int(entry.get("idx", -1)))
			accept_event()


func _track(pos: Vector2) -> void:
	_hover_anchor = ""
	for a in (_geo.get("anchors", []) as Array):
		if (Vector2((a as Dictionary)["c"]) - pos).length() <= Block.ANCHOR_R + 5.0:
			_hover_anchor = String((a as Dictionary)["side"])
	_hover_block = -1
	var hits: Array = _geo.get("hits", [])
	for i in hits.size():
		if ((hits[i] as Dictionary).get("rect", Rect2()) as Rect2).has_point(pos):
			_hover_block = i


func _get_tooltip(at_position: Vector2) -> String:
	for a in (_geo.get("anchors", []) as Array):
		if (Vector2((a as Dictionary)["c"]) - at_position).length() <= Block.ANCHOR_R + 5.0:
			return "扩建位·%s：卫星区只收仓库（矿场堆容 +80 的分布式仓，集中短驳）" % String(
					(a as Dictionary)["label"])
	var hits: Array = _geo.get("hits", [])
	if _hover_block >= 0 and _hover_block < hits.size():
		return _block_tip((hits[_hover_block] as Dictionary).get("entry", {}) as Dictionary)
	if not armed_side.is_empty():
		return "在「下一步能建」里悬停一行＝这里出占地预览；右键 / ESC 取消"
	return "城市一排：市政厅居中，向两翼扩建；点楼看内部结构 / 加层 / 软装。滚轮横向滚街"


## 一块的悬停全文：楼名 / 材质 / 占格；落成的楼带层数上限、所驻组织与停摆整句，工地带进度。
func _block_tip(entry: Dictionary) -> String:
	var api: Node = panel.api
	var btype := String(entry.get("type", ""))
	var def: Dictionary = CityModel.DB.get_building(btype)
	var idx := int(entry.get("idx", -1))
	var lines: PackedStringArray = ["%s｜%s｜占 %d 格" % [Overview.display_name(api, btype, idx),
			CityModel.material_name(def), int(def.get("width", 8))]]
	if String(entry.get("kind", "")) == "pending":
		var order: Dictionary = entry.get("order", {})
		lines.append("施工中 %d%%——%d 道工序" % [int(100.0 * float(order.get("done", 0.0))
				/ maxf(1.0, float(order.get("vol", 1.0)))), (order.get("phases", []) as Array).size()])
		var eta_text := CityModel.order_eta_text(api, order)
		if eta_text.is_empty():
			lines.append("排队中：同时只推进队首一单，前面的单完工才开工")
		elif eta_text.begins_with("停"):
			lines.append("%s——补上缺的工种 / 料才继续" % eta_text)
		else:
			lines.append("预计：" + eta_text + "（按当前在岗人力与料况空推的近似值）")
		return "\n".join(lines)
	var inst: Dictionary = api.state.building(btype, idx)
	lines.append("%d 层 / 上限 %d 层（材质定层）" % [maxi(1, int(inst.get("storeys", 1))), CityModel.floor_cap(def)])
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	if org.is_empty():
		lines.append("空置：无组织进驻")
	else:
		lines.append("驻 %s（在编 %d）" % [String(org.get("name", "")), api.state.members_of(org)])
		var why := Overview.stall_of(api, inst)
		if not why.is_empty():
			lines.append("停摆：" + why)
	return "\n".join(lines)


func _draw() -> void:
	var api: Node = panel.api
	var layout := CityModel.strip_layout(api)
	var cells: Array = layout["cells"]
	var sat: Array = layout["satellite"]
	var fh := Block.floor_h(api, cells, sat)
	var view := {"phase": _boil.phase, "sel_type": selected_type, "sel_idx": selected_idx}
	var hits: Array = []
	var anchors: Array = []
	var hall_c := 0.0
	var slot := Block.BLOCK_W + Block.GAP
	# 落到哪一端，哪端多出一块的空位给虚影（左翼端在厅左侧的最外，右翼端在右翼尾）
	var x := Block.PAD_X + (slot if armed_side == "左" else 0.0)
	for entry_v in cells:
		var entry: Dictionary = entry_v
		var drawn: Dictionary = Block.draw(self, api, x, entry, hits.size() == _hover_block, fh, view)
		if String(entry.get("kind", "")) == "hall":
			hall_c = x + Block.BLOCK_W * 0.5
		if not drawn.is_empty():
			drawn["entry"] = entry
			hits.append(drawn)
		x += slot
	var wing_end := x - Block.GAP
	var end := wing_end + (slot if armed_side == "右" else 0.0)
	# 卫星区：虚线框一段，接在右翼（与右翼落位空位）之后
	if not sat.is_empty():
		var sx := end + Block.SAT_GAP
		Draw.dashed_rect(self, Rect2(Vector2(sx - 10.0, Block.TOP_PAD), Vector2(float(sat.size()) * slot - Block.GAP
				+ 20.0 + Block.ANCHOR_W, Block.GROUND_Y - Block.TOP_PAD + Block.INFO_H + 2.0)),
				Color(StickTokens.TEXT, 0.22), 4.0, 4.0)
		for e_v in sat:
			var drawn2: Dictionary = Block.draw(self, api, sx, e_v, false, fh, view)
			if not drawn2.is_empty():
				drawn2["entry"] = e_v
				hits.append(drawn2)
			sx += slot
		anchors.append({"side": "矿卫", "label": "卫星区", "c": Vector2(sx + Block.ANCHOR_R, Block.GROUND_Y
				- Block.FLOOR_H * 0.5)})
		_draw_anchor(Vector2(anchors[0]["c"]), "矿卫")
		end = sx + Block.ANCHOR_W
	Block.draw_street(self, end + Block.PAD_X, _boil.phase)
	if not sat.is_empty():
		_draw_sat_label(float(end), float(sat.size()) * slot)
	if not placing_type.is_empty():
		var gx := wing_end + Block.GAP
		if armed_side == "左":
			gx = Block.PAD_X
		elif armed_side == "矿卫" and not anchors.is_empty():
			gx = float((anchors[0] as Dictionary)["c"].x) + Block.ANCHOR_R + Block.GAP
		Block.draw_ghost(self, placing_type, gx, CityModel.anchor_valid(placing_type, armed_side), fh)
	custom_minimum_size = Vector2(end + Block.PAD_X, Block.STRIP_H)
	_geo = {"cells": cells, "hits": hits, "anchors": anchors, "hall_c": hall_c, "wing_end": wing_end, "floor_h": fh}


## 卫星区的区名：写在街道带上、垫一块底（虚线框内从屋顶起就是楼，没有题的位置）。
func _draw_sat_label(end: float, width: float) -> void:
	var label := "矿井卫星区"
	var lx := end - Block.ANCHOR_W - width + Block.GAP - 10.0
	var ly := Block.GROUND_Y + Block.INFO_H + 3.0
	draw_rect(Rect2(Vector2(lx, ly), Vector2(Draw.text_w(label, Draw.FS_AUX) + 6.0, 16.0)),
			Color(StickTokens.WINDOW_BG, 0.8))
	Draw.text(self, Vector2(lx + 3.0, ly), label, Draw.FS_AUX, StickTokens.TEXT_DIM, 16.0)


func _draw_anchor(c: Vector2, side: String) -> void:
	var hot := side == _hover_anchor
	var armed := side == armed_side
	var color := StickTokens.ACCENT if armed else (StickTokens.TEXT if hot else StickTokens.TEXT_DIM)
	var pts := PackedVector2Array()
	for i in 14:
		var a := TAU * float(i) / 14.0
		var rr := Block.ANCHOR_R + SketchDraw.wobble(i * 3, _boil.phase + 19) * 0.6
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, Color(color, 0.22 if hot or armed else 0.12))
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, color, 1.4, true)
	Draw.glyph_plus(self, c, 4.0, color if hot or armed else Color(StickTokens.TEXT, 0.7))
