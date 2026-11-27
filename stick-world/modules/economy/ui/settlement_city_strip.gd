extends Control
## 城市街带（单控件自绘）：街道 + 两翼建筑块 + 市政厅 + 卫星区 + 扩建位 + 落位预览。
##
## 一横排＝地面层（裁决44）：块宽＝占格数，块面叠层示层数；加层入口在建筑详情。
## 城市一排（03 §八）：市政厅居中，向两翼扩建；卫星区单独一段（只有仓库能建过去）。
## 落位三件套（网格吸附 / 占地预览 / 道路连接）：扩建菜单开着时，待建块的占地虚影
## 吸附到街带格线、贴在扩建位上，门前画出门→街道的连接线；鼠标在街带上移动，
## 虚影在各可落位的扩建位之间按格吸附跳转，点街带即按当前吸附位开工。
## 块面只画外壳（层数/材质）——内部结构归剖视图，受设计岗门控，不在这里漏。
## 块上的名行（建筑名 / 层数）取辅助档：块宽＝占格数，放得进块面才画，字不溢出块面
## （相邻两块的字会叠）；放不进的整句在悬停里。

signal block_clicked(btype: String, idx: int)
signal anchor_clicked(side: String)
signal placed(side: String)
signal placement_cancelled

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const STRIP_H := 180.0
## 建筑名行高：辅助字号（行高 13）上下各留 4.5。街带块面是图形（块宽＝占格数），块上的字
## 取辅助档——块名在悬停里有整句（名 / 材质 / 占格 / 层数 / 驻谁）。
const LABEL_H := 22.0
const FLOOR_H := 18.0     # 每层高（两排内构格的底纹）
const ROOF_H := 12.0
const STREET_H := 18.0
const END_PAD := 40.0     # 两端扩建位留白
const SAT_GAP := 34.0     # 主城与卫星区的间隔
const CELL_MAX := 12.5
const CELL_MIN := 4.5
const ANCHOR_R := 9.0

var panel: Control = null
var selected_type := ""
var selected_idx := -1
## 落位预览：placing_type 非空＝扩建菜单开着的待建型；home_side＝点开扩建位的锚点
var placing_type := ""
var home_side := "右"

var _hover_block := -1              # cells 下标（-1 = 无）
var _hover_anchor := ""
var _ghost_side := ""
var _geo: Dictionary = {}           # 最近一帧的几何（命中区/格宽/起点）
var _boil := SketchBoil.new()       # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control) -> void:
	panel = p
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, STRIP_H)
	_ghost_side = home_side


func _ready() -> void:
	_boil.reset()
	panel.bind(queue_redraw)


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


## 进入/退出落位预览（扩建菜单开合时由建造页调）。
func set_placing(btype: String, side: String = "") -> void:
	placing_type = btype
	if not side.is_empty():
		home_side = side
	_ghost_side = home_side
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_track(event.position)
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT and not placing_type.is_empty():
			placement_cancelled.emit()
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if not placing_type.is_empty():
				if not _hover_anchor.is_empty():
					_ghost_side = _hover_anchor
				if not _ghost_side.is_empty():
					placed.emit(_ghost_side)
			elif not _hover_anchor.is_empty():
				anchor_clicked.emit(_hover_anchor)
			elif _hover_block >= 0:
				var cells: Array = _geo.get("cells", [])
				var entry: Dictionary = cells[_hover_block]
				if String(entry.get("kind", "")) != "pending" and int(entry.get("idx", -1)) >= 0:
					block_clicked.emit(String(entry.get("type", "")), int(entry.get("idx", -1)))
			accept_event()


func _track(pos: Vector2) -> void:
	_hover_anchor = ""
	for a in (_geo.get("anchors", []) as Array):
		if (Vector2(a["c"]) - pos).length() <= ANCHOR_R + 5.0:
			_hover_anchor = String(a["side"])
	_hover_block = -1
	for i in (_geo.get("hits", []) as Array).size():
		if (( _geo["hits"][i] as Dictionary).get("rect", Rect2()) as Rect2).has_point(pos):
			_hover_block = i
	if placing_type.is_empty():
		return
	# 吸附：指到扩建位就落它，否则按横向距离取最近的可落位锚点
	if not _hover_anchor.is_empty() and CityModel.anchor_valid(placing_type, _hover_anchor):
		_ghost_side = _hover_anchor
		return
	var best := ""
	var best_d := INF
	for a2 in (_geo.get("anchors", []) as Array):
		if not CityModel.anchor_valid(placing_type, String(a2["side"])):
			continue
		var d: float = absf(float(a2["c"].x) - pos.x)
		if d < best_d:
			best_d = d
			best = String(a2["side"])
	if not best.is_empty():
		_ghost_side = best


func _get_tooltip(at_position: Vector2) -> String:
	for a in (_geo.get("anchors", []) as Array):
		if (Vector2(a["c"]) - at_position).length() <= ANCHOR_R + 5.0:
			return "扩建位·%s：点开扩建菜单（新座排到这一端）" % String(a["label"])
	if _hover_block >= 0 and _hover_block < (_geo.get("cells", []) as Array).size():
		return _block_tip((_geo["cells"] as Array)[_hover_block])
	if not placing_type.is_empty():
		return "点街带按当前吸附位开工；右键/ESC 取消"
	return "城市一排：市政厅居中，向两翼扩建。点建筑块看内部结构与软装"


func _block_tip(entry: Dictionary) -> String:
	var api: Node = panel.api
	var btype := String(entry.get("type", ""))
	var def: Dictionary = CityModel.DB.get_building(btype)
	var lines: PackedStringArray = ["%s｜%s｜占 %d 格" % [String(def.get("name_zh", btype)),
			CityModel.material_name(def), int(entry.get("w", 0))]]
	if String(entry.get("kind", "")) == "pending":
		var order: Dictionary = entry.get("order", {})
		var vol := maxf(1.0, float(order.get("vol", 1.0)))
		lines.append("施工中 %d%%——%d 道工序" % [int(100.0 * float(order.get("done", 0.0)) / vol),
				(order.get("phases", []) as Array).size()])
		return "\n".join(lines)
	var inst: Dictionary = api.state.building(btype, int(entry.get("idx", 0)))
	lines.append("%d 层 / 上限 %d 层（材质定层）" % [int(inst.get("storeys", 1)), CityModel.floor_cap(def)])
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	lines.append("驻 " + String(org.get("name", "")) if not org.is_empty() else "空置")
	return "\n".join(lines)


func _draw() -> void:
	var api: Node = panel.api
	var layout := CityModel.strip_layout(api)
	var cells: Array = layout["cells"]
	var sat: Array = layout["satellite"]
	var total := 0
	var sat_cells := 0
	for c in cells:
		total += int(c["w"])
	for c2 in sat:
		sat_cells += int(c2["w"])
	var sat_extra := SAT_GAP + END_PAD * 0.5 if sat_cells > 0 else 0.0
	var cell := clampf((size.x - END_PAD * 2.0 - sat_extra) / maxf(1.0, float(total + sat_cells)), CELL_MIN, CELL_MAX)
	custom_minimum_size.x = END_PAD * 2.0 + sat_extra + float(total) * CELL_MIN
	var city_w := float(total) * cell
	var x0 := maxf(END_PAD, (size.x - city_w - float(sat_cells) * cell - sat_extra) * 0.5)
	var gy := size.y - STREET_H - 6.0
	var hits: Array = []
	var anchors: Array = []
	_street(x0 - END_PAD * 0.45, city_w + float(sat_cells) * cell + sat_extra + END_PAD * 0.9, gy)
	# 两翼 + 厅
	var x := x0
	for i in cells.size():
		var entry: Dictionary = cells[i]
		hits.append({"rect": _draw_block(x, gy, cell, entry, i == _hover_block), "entry": entry})
		x += int(entry["w"]) * cell
	anchors.append({"side": "左", "label": "左翼端", "c": Vector2(x0 - END_PAD * 0.5, gy - FLOOR_H * 0.5)})
	anchors.append({"side": "右", "label": "右翼端", "c": Vector2(x + END_PAD * 0.5, gy - FLOOR_H * 0.5)})
	# 卫星区
	var sx := x + END_PAD * 0.5 + SAT_GAP
	if sat_cells > 0:
		Draw.dashed_rect(self, Rect2(Vector2(sx - 10.0, gy - FLOOR_H * 3.0 - ROOF_H - LABEL_H),
				Vector2(float(sat_cells) * cell + 30.0, FLOOR_H * 3.0 + ROOF_H + LABEL_H + 2.0)),
				Color(StickTokens.TEXT, 0.22), 4.0, 4.0)
		Draw.text(self, Vector2(sx - 6.0, gy - FLOOR_H * 3.0 - ROOF_H - LABEL_H - 18.0), "矿井卫星区",
				Draw.FS_AUX, StickTokens.TEXT_DIM, 16.0)
	for e in sat:
		hits.append({"rect": _draw_block(sx, gy, cell, e, false), "entry": e})
		sx += int(e["w"]) * cell
	var sat_end := sx
	if sat_cells > 0:
		anchors.append({"side": "矿卫", "label": "卫星区", "c": Vector2(sx + END_PAD * 0.5, gy - FLOOR_H * 0.5)})
	for a in anchors:
		_draw_anchor(Vector2(a["c"]), String(a["side"]))
	_geo = {"cells": cells, "hits": hits, "anchors": anchors, "x0": x0, "cell": cell, "gy": gy, "city_w": city_w,
			"sat_x": x + END_PAD * 0.5 + SAT_GAP, "sat_end": sat_end}
	if not placing_type.is_empty():
		_draw_ghost()


## 街道：上下两条手绘线 + 中线虚线；每座建筑门前沿一条短线接到街上（道路连接）。
func _street(left: float, width: float, gy: float) -> void:
	var r := Rect2(Vector2(left, gy), Vector2(width, STREET_H))
	draw_rect(r, Color(1.0, 1.0, 1.0, 0.035))
	SketchDraw.draw_wavy_line(self, r.position, Vector2(r.end.x, r.position.y), _boil.phase,
			Color(StickTokens.TEXT, 0.34), 1.3)
	SketchDraw.draw_wavy_line(self, Vector2(r.position.x, r.end.y), r.end, _boil.phase + 7,
			Color(StickTokens.TEXT, 0.34), 1.3)
	var mid := gy + STREET_H * 0.5
	var t := r.position.x
	while t < r.end.x:
		draw_line(Vector2(t, mid), Vector2(minf(t + 7.0, r.end.x), mid), Color(StickTokens.TEXT, 0.16), 1.0)
		t += 15.0
	Draw.text(self, Vector2(r.position.x + 4.0, gy), "街道", Draw.FS_AUX, StickTokens.TEXT_FAINT, STREET_H)


## 画一座建筑块，返回命中区（含名行与屋顶）。
func _draw_block(x: float, gy: float, cell: float, entry: Dictionary, hot: bool) -> Rect2:
	var api: Node = panel.api
	var btype := String(entry.get("type", ""))
	var def: Dictionary = CityModel.DB.get_building(btype)
	var w := float(int(entry.get("w", 8))) * cell
	var mc := CityModel.material_color(def)
	var is_sel := btype == selected_type and int(entry.get("idx", -1)) == selected_idx
	var tip_top := gy - LABEL_H
	if String(entry.get("kind", "")) == "pending":
		var pr := Rect2(Vector2(x + 1.0, gy - FLOOR_H), Vector2(w - 2.0, FLOOR_H))
		draw_rect(pr, Color(StickTokens.ACCENT, 0.08))
		Draw.dashed_rect(self, pr, Color(StickTokens.ACCENT, 0.7), 4.0, 3.0)
		var order: Dictionary = entry.get("order", {})
		var ratio := float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))
		SketchDraw.draw_progress(self, Rect2(Vector2(x + 3.0, gy - 7.0), Vector2(w - 6.0, 5.0)), ratio,
				_boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
		Draw.text_c(self, x + w * 0.5, gy - FLOOR_H - LABEL_H, "施工 %d%%" % int(ratio * 100.0),
				Draw.FS_AUX, StickTokens.ACCENT, LABEL_H)
		return Rect2(Vector2(x, gy - FLOOR_H - LABEL_H), Vector2(w, FLOOR_H + LABEL_H + 4.0))
	var inst: Dictionary = api.state.building(btype, int(entry.get("idx", 0)))
	if inst.is_empty():
		return Rect2()
	var storeys := maxi(1, int(inst.get("storeys", 1)))
	var top := gy - float(storeys) * FLOOR_H
	# 逐层：底色 + 内构格底纹（占格数 × 两排）
	for f in storeys:
		var fy := gy - float(f + 1) * FLOOR_H
		draw_rect(Rect2(Vector2(x + 1.0, fy), Vector2(w - 2.0, FLOOR_H - 1.0)),
				Color(mc, 0.22 if String(entry.get("kind", "")) != "hall" else 0.3))
		for cx in int(entry.get("w", 8)):
			for row in 2:
				draw_rect(Rect2(Vector2(x + 2.0 + float(cx) * cell, fy + 2.0 + float(row) * 8.0),
						Vector2(cell - 2.0, 6.0)), Color(mc, 0.5), false, 1.0)
	var outline := Color(StickTokens.ACCENT, 0.95) if is_sel else (StickTokens.BORDER_STRONG if hot else Color(mc, 0.85))
	SketchDraw.draw_panel(self, Rect2(Vector2(x + 1.0, top), Vector2(w - 2.0, float(storeys) * FLOOR_H)),
			_boil.phase + int(x), Color.TRANSPARENT, outline, 2.0 if is_sel else 1.3, 2.0)
	# 层间线
	for f2 in range(1, storeys):
		draw_line(Vector2(x + 2.0, gy - float(f2) * FLOOR_H), Vector2(x + w - 2.0, gy - float(f2) * FLOOR_H),
				Color(mc, 0.7), 1.2)
	# 屋顶：棚＝平顶虚线 + 前后柱；屋/架＝人字顶
	var form := String(def.get("form", ""))
	if form == "棚":
		draw_line(Vector2(x + 3.0, top - 4.0), Vector2(x + w - 3.0, top - 4.0), Color(mc, 0.9), 1.6)
		draw_line(Vector2(x + 4.0, top - 4.0), Vector2(x + 4.0, top), Color(mc, 0.9), 1.4)
		draw_line(Vector2(x + w - 4.0, top - 4.0), Vector2(x + w - 4.0, top), Color(mc, 0.9), 1.4)
		tip_top = top - 6.0
	else:
		var peak := Vector2(x + w * 0.5, top - ROOF_H)
		var roof := PackedVector2Array([Vector2(x - 1.0, top), peak, Vector2(x + w + 1.0, top)])
		draw_colored_polygon(roof, Color(mc, 0.42))
		roof.append(roof[0])
		draw_polyline(roof, outline, 1.3, true)
		tip_top = top - ROOF_H
	# 加层在办：顶层之上虚影层
	var fo := CityModel.floor_order_on(api, btype, int(entry.get("idx", 0)))
	if not fo.is_empty():
		var fr := Rect2(Vector2(x + 3.0, top - ROOF_H - FLOOR_H + 2.0), Vector2(w - 6.0, FLOOR_H - 4.0))
		draw_rect(fr, Color(StickTokens.ACCENT, 0.1))
		Draw.dashed_rect(self, fr, Color(StickTokens.ACCENT, 0.8), 4.0, 3.0)
		var r2 := float(fo.get("done", 0.0)) / maxf(1.0, float(fo.get("vol", 1.0)))
		SketchDraw.draw_progress(self, Rect2(fr.position + Vector2(2.0, fr.size.y - 6.0), Vector2(fr.size.x - 4.0, 4.0)),
				r2, _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
		tip_top = fr.position.y
	# 名行：建筑名 + 层数。块宽＝占格数，不因字撑宽——「名 + 层数」放得进块面才整体画，放不进
	# 退成只画名，名也放不进就不画（悬停见全句）。不许字溢出块面：相邻两块的字会叠在一起。
	var label := String(def.get("name_zh", btype))
	var sub := "%d层" % storeys if storeys > 1 else ""
	var lw := Draw.text_w(label, Draw.FS_AUX)
	var sw := Draw.text_w(sub, Draw.FS_AUX) if not sub.is_empty() else 0.0
	var room := w - 2.0
	# 「名 + 层数」整体放得进块面才带层数；名自己放不进就整个不画
	var both := lw + 3.0 + sw <= room
	var total := lw + (3.0 + sw if both else 0.0)
	var lx := x + 1.0 + (room - total) * 0.5
	if lw <= room:
		Draw.text(self, Vector2(lx, tip_top - LABEL_H), label, Draw.FS_AUX,
				StickTokens.TEXT if is_sel else Color(mc, 0.95), LABEL_H)
		if both:
			Draw.text(self, Vector2(lx + lw + 3.0, tip_top - LABEL_H), sub, Draw.FS_AUX, StickTokens.TEXT_DIM, LABEL_H)
	# 门前接到街道
	draw_line(Vector2(x + w * 0.5, gy), Vector2(x + w * 0.5, gy + 4.0), Color(mc, 0.9), 2.0)
	return Rect2(Vector2(x, tip_top - LABEL_H), Vector2(w, gy - tip_top + LABEL_H))


func _draw_anchor(c: Vector2, side: String) -> void:
	var hot := side == _hover_anchor
	var placing := not placing_type.is_empty()
	var ok := not placing or CityModel.anchor_valid(placing_type, side)
	var ghost := placing and side == _ghost_side
	var color := StickTokens.TEXT_DIM
	if placing:
		color = StickTokens.ACCENT if ok else Color(StickTokens.DANGER, 0.6)
	elif hot:
		color = StickTokens.TEXT
	if ghost:
		color = StickTokens.ACCENT
	var pts := PackedVector2Array()
	for i in 14:
		var a := TAU * float(i) / 14.0
		var rr := ANCHOR_R + SketchDraw.wobble(i * 3, _boil.phase + 19) * 0.6
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, Color(color, 0.9 if ghost else (0.22 if hot else 0.12)))
	var loop := pts.duplicate()
	loop.append(pts[0])
	draw_polyline(loop, color, 1.4, true)
	if ok:
		Draw.glyph_plus(self, c, 4.0, Color(color, 1.0) if ghost or hot or placing else Color(StickTokens.TEXT, 0.7))
	else:
		Draw.glyph_ban(self, c, 4.5, StickTokens.DANGER)


## 落位预览：占地虚影吸附在锚点格线上 + 门→街道连接线 + 占格/形制标注。
func _draw_ghost() -> void:
	var def: Dictionary = CityModel.DB.get_building(placing_type)
	var cell := float(_geo["cell"])
	var gy := float(_geo["gy"])
	var w := float(int(def.get("width", 8))) * cell
	var x := 0.0
	match _ghost_side:
		"左":
			x = float(_geo["x0"]) - w
		"矿卫":
			x = float(_geo["sat_end"])
		_:
			x = float(_geo["x0"]) + float(_geo["city_w"])
	var ok := CityModel.anchor_valid(placing_type, _ghost_side)
	var color := StickTokens.ACCENT if ok else StickTokens.DANGER
	var footprint := Rect2(Vector2(x + 1.0, gy - FLOOR_H - ROOF_H), Vector2(w - 2.0, FLOOR_H + ROOF_H))
	draw_rect(Rect2(Vector2(x + 1.0, gy - FLOOR_H), Vector2(w - 2.0, FLOOR_H)), Color(color, 0.16))
	# 占地格网：按街带格线吸附
	for cx in int(def.get("width", 8)):
		draw_rect(Rect2(Vector2(x + 2.0 + float(cx) * cell, gy - FLOOR_H + 2.0), Vector2(cell - 2.0, FLOOR_H - 4.0)),
				Color(color, 0.9), false, 1.0)
	Draw.dashed_rect(self, footprint, Color(color, 0.9), 5.0, 3.0, 1.5)
	var form := String(def.get("form", ""))
	if form != "棚":
		var roof := PackedVector2Array([Vector2(x, gy - FLOOR_H), Vector2(x + w * 0.5, gy - FLOOR_H - ROOF_H),
				Vector2(x + w, gy - FLOOR_H)])
		draw_polyline(roof, color, 1.5, true)
	# 道路连接：门（块底中点）→ 街道中线
	var door := Vector2(x + w * 0.5, gy)
	var join := Vector2(door.x, gy + STREET_H * 0.5)
	draw_rect(Rect2(door + Vector2(-3.0, -6.0), Vector2(6.0, 6.0)), Color(color, 0.95))
	draw_line(door, join, color, 2.0)
	draw_circle(join, 2.4, color)
	var tip := "落位预览：%s 占 %d 格 · %s · %s" % [String(def.get("name_zh", placing_type)),
			int(def.get("width", 8)), form, CityModel.material_name(def)]
	Draw.text_c(self, clampf(x + w * 0.5, 150.0, size.x - 150.0), 4.0, tip, Draw.FS_AUX, color, LABEL_H)
	if not ok:
		Draw.glyph_ban(self, Vector2(x + w * 0.5, gy - FLOOR_H * 0.5), 9.0, color)
