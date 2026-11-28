extends RefCounted
## 街景条的楼块画法（纯绘制、无状态）：几何常量 + 已落成的楼 / 在途的工地 / 落位虚影 / 街道。
##
## 几何常量是街景条（settlement_city_strip.gd）、两端扩建位（settlement_city_anchor.gd）与
## 合规单测的共同出处。调用方管布局与输入，这里只管「一座楼怎么画」；画完把命中区与匾位文字
## 交回去（合规单测 ⑨ 按它量块宽与名行）。
## 排字：块上的字放得进块面才画（相邻两块的字会叠）：座次 → 层数依次让位，名一定画；
## 放不进的整句在悬停里。不裁字、不出省略号。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 每栋楼的块宽：楼名（正文字号，最长四字 56）+ 座次（辅助字号 41）+ 层数放得进匾位，
## 鼠标也点得中。合规单测守着下限 110（tests/unit/test_settlement_ui_tokens.gd ⑨）。
const BLOCK_W := 116.0
## 块间距
const GAP := 8.0
## 内容左右内衬
const PAD_X := 16.0
## 楼顶留边（屋顶之上给加层虚影与高楼的余量）
const TOP_PAD := 4.0
## 屋顶高（屋 / 架的人字顶）
const ROOF_H := 14.0
## 每层高：正文字号行高 16 的匾位上下各留 3
const FLOOR_H := 22.0
## 满尺寸容得下的层数行（含加层虚影一行）：现有材质上限 3 层；再多的楼整条按比例压层高，
## 条高不随楼长高
const FLOOR_ROWS := 3
## 块底信息行高：辅助字号行高 13 上下各留 3.5
const INFO_H := 20.0
## 街道高
const STREET_H := 22.0
## 条高 = 楼顶留边 + 屋顶 + 三行楼层 + 块底信息行 + 街道 + 底留边
const STRIP_H := TOP_PAD + ROOF_H + FLOOR_H * FLOOR_ROWS + INFO_H + STREET_H + 6.0
## 主城与卫星区的间隔
const SAT_GAP := 40.0
## 卫星区端扩建位的半径 / 占位宽
const ANCHOR_R := 8.0
const ANCHOR_W := 40.0
## 地面线（楼底）：楼顶留边 + 屋顶 + 三行楼层
const GROUND_Y := TOP_PAD + ROOF_H + FLOOR_H * FLOOR_ROWS
## 块面左右内衬（描边与留边）：块上文字的可用宽 = BLOCK_W − 2 × BLOCK_PAD
const BLOCK_PAD := 3.0
## 匾位文字离块面左右边的留白
const FACE_PAD := 6.0
## 块底信息行里材质与状态之间至少留的空
const INFO_GAP := 6.0


## 层高：楼最多那座的层数行（含加层虚影）不超过 FLOOR_ROWS 行取满尺寸，再多按比例压。
static func floor_h(api, cells: Array, sat: Array) -> float:
	var rows := 1
	for entry in cells:
		rows = maxi(rows, _rows_of(api, entry as Dictionary))
	for entry2 in sat:
		rows = maxi(rows, _rows_of(api, entry2 as Dictionary))
	return FLOOR_H if rows <= FLOOR_ROWS else FLOOR_H * float(FLOOR_ROWS) / float(rows)


static func _rows_of(api, entry: Dictionary) -> int:
	if String(entry.get("kind", "")) == "pending":
		return 1
	var btype := String(entry.get("type", ""))
	var idx := int(entry.get("idx", 0))
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return 1
	return maxi(1, int(inst.get("storeys", 1))) + (0 if CityModel.floor_order_on(api, btype, idx).is_empty() else 1)


## 画一座楼（已落成，或 kind = pending 的在途工地）。
## view = {phase: 沸腾相位, sel_type, sel_idx}。返回 {rect: 命中区, texts: 匾位 [[文字, 字号], …]}；
## 楼已不存在时返回空字典。
static func draw(c: CanvasItem, api, x: float, entry: Dictionary, hot: bool, fh: float, view: Dictionary) -> Dictionary:
	var btype := String(entry.get("type", ""))
	var def: Dictionary = CityModel.DB.get_building(btype)
	if String(entry.get("kind", "")) == "pending":
		return _draw_pending(c, api, x, entry, def, fh, int(view.get("phase", 0)))
	var idx := int(entry.get("idx", 0))
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return {}
	var texts: Array = []
	var storeys := maxi(1, int(inst.get("storeys", 1)))
	var mc := CityModel.material_color(def)
	var is_hall := String(entry.get("kind", "")) == "hall"
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	var why := Overview.stall_of(api, inst)
	var stalled := not why.is_empty()
	# 库存达标歇线是决策不是故障（settlement_city_model.step_state_color 同口径）：不标红，只淡字说明
	var rest := Overview.is_rest(why)
	var is_sel := idx == int(view.get("sel_idx", -1)) and btype == String(view.get("sel_type", ""))
	var left := x + BLOCK_PAD
	var right := x + BLOCK_W - BLOCK_PAD
	var iw := right - left
	# ── 楼层：逐层材质色带（市政厅略亮）+ 开间线 + 外壳描边 ──
	var top := GROUND_Y - float(storeys) * fh
	var bays := maxi(1, int(def.get("width", 8)))
	var bay_w := (iw - 4.0) / float(bays)
	for f in storeys:
		var fy := GROUND_Y - float(f + 1) * fh
		c.draw_rect(Rect2(Vector2(left, fy), Vector2(iw, fh - 1.0)), Color(mc, 0.34 if is_hall else 0.26))
		for b in range(1, bays):
			var bx := left + 2.0 + float(b) * bay_w
			c.draw_line(Vector2(bx, fy + 3.0), Vector2(bx, fy + fh - 4.0), Color(mc, 0.28), 1.0)
	var outline := Color(StickTokens.ACCENT, 0.95) if is_sel else (StickTokens.BORDER_STRONG if hot else (
			StickTokens.DANGER if stalled and not rest else Color(mc, 0.9)))
	SketchDraw.draw_panel(c, Rect2(Vector2(left, top), Vector2(iw, float(storeys) * fh)),
			int(view.get("phase", 0)) + int(x), Color.TRANSPARENT, outline, 2.0 if is_sel else 1.3, 2.0)
	for f2 in range(1, storeys):
		c.draw_line(Vector2(left + 1.0, GROUND_Y - float(f2) * fh), Vector2(right - 1.0, GROUND_Y - float(f2) * fh),
				Color(mc, 0.8), 1.2)
	# ── 匾位（顶层）：楼名（停摆红字；市政厅伪粗）+ 座次 + 层数 ──
	var tx := left + FACE_PAD
	var tr := right - FACE_PAD
	var name := String(def.get("name_zh", btype))
	var name_color := StickTokens.DANGER if stalled and not rest else StickTokens.TEXT
	if is_hall:
		Draw.text_b(c, Vector2(tx, top), name, Draw.FS_BODY, name_color, fh)
	else:
		Draw.text(c, Vector2(tx, top), name, Draw.FS_BODY, name_color, fh)
	texts.append([name, Draw.FS_BODY])
	var nx := tx + Draw.text_w(name, Draw.FS_BODY) + 4.0
	if api.state.buildings_of_type(btype).size() > 1:
		var ordinal := "第%d座" % (idx + 1)
		var storey_text := "%d层" % storeys
		if Draw.fits(ordinal, tr - nx - Draw.text_w(storey_text, Draw.FS_AUX) - 4.0, Draw.FS_AUX):
			Draw.text(c, Vector2(nx, top), ordinal, Draw.FS_AUX, StickTokens.TEXT_DIM, fh)
			texts.append([ordinal, Draw.FS_AUX])
			nx += Draw.text_w(ordinal, Draw.FS_AUX) + 4.0
		if Draw.fits(storey_text, tr - nx, Draw.FS_AUX):
			Draw.text_r(c, tr, top, storey_text, Draw.FS_AUX, StickTokens.TEXT_DIM, fh)
			texts.append([storey_text, Draw.FS_AUX])
	_draw_roof(c, def, x, left, right, top, outline, mc)
	# ── 加层在办：屋顶之上虚影层 + 进度 ──
	var pct := 0
	var order := CityModel.floor_order_on(api, btype, idx)
	if not order.is_empty():
		var fr := Rect2(Vector2(left + 2.0, top - ROOF_H - fh + 2.0), Vector2(iw - 4.0, fh - 4.0))
		c.draw_rect(fr, Color(StickTokens.ACCENT, 0.1))
		Draw.dashed_rect(c, fr, Color(StickTokens.ACCENT, 0.8), 4.0, 3.0)
		pct = _pct(order)
		SketchDraw.draw_progress(c, Rect2(fr.position + Vector2(2.0, fr.size.y - 5.0), Vector2(fr.size.x - 4.0, 3.0)),
				float(pct) / 100.0, int(view.get("phase", 0)), StickTokens.ACCENT, StickTokens.GROOVE_BG)
	# ── 块底信息行：材质（内容色）+ 状态（停摆红 / 歇线淡 / 加层琥珀）；同排放不下时材质让位 ──
	var iy := GROUND_Y + 2.0
	var mat := CityModel.material_name(def)
	var tag := ""
	var tag_color := StickTokens.TEXT_DIM
	if stalled:
		tag = Overview.stall_tag(why)
		tag_color = StickTokens.TEXT_DIM if rest else StickTokens.DANGER
	elif pct > 0:
		tag = "加层 %d%%" % pct
		tag_color = StickTokens.ACCENT
	if tag.is_empty() or Draw.text_w(mat, Draw.FS_AUX) + INFO_GAP + Draw.text_w(tag, Draw.FS_AUX) <= iw:
		Draw.text(c, Vector2(left, iy), mat, Draw.FS_AUX, mc, INFO_H)
	if not tag.is_empty() and Draw.fits(tag, iw, Draw.FS_AUX):
		Draw.text_r(c, right, iy, tag, Draw.FS_AUX, tag_color, INFO_H)
	return {"rect": Rect2(Vector2(x, TOP_PAD), Vector2(BLOCK_W, GROUND_Y - TOP_PAD + INFO_H)), "texts": texts}


## 在途的新座（工地）：一层高的虚线框，楼名写在框里 + 施工百分比（琥珀），框底一道进度；
## 块底材质 +「新座」。预计时长（队列条同源，sim 空推出来的）接在百分比后面，放不下就落到
## 块底信息行（「新座」让位）——块窄，两处都放不下时只留百分比，整句在悬停里。
static func _draw_pending(c: CanvasItem, api, x: float, entry: Dictionary, def: Dictionary, fh: float,
		phase: int) -> Dictionary:
	var texts: Array = []
	var left := x + BLOCK_PAD
	var right := x + BLOCK_W - BLOCK_PAD
	var iw := right - left
	var order: Dictionary = entry.get("order", {})
	var ratio := float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))
	var name := String(def.get("name_zh", String(entry.get("type", ""))))
	var pct := "施工 %d%%" % int(ratio * 100.0)
	var eta_text := CityModel.order_eta_text(api, order)
	var name_w := Draw.text_w(name, Draw.FS_BODY)
	var room := right - FACE_PAD - (left + FACE_PAD) - name_w - 4.0
	var label := pct
	var eta_beside := not eta_text.is_empty() and eta_text.begins_with("约") \
			and Draw.fits("%s·%s" % [pct, eta_text], room, Draw.FS_AUX)
	if eta_beside:
		label = "%s·%s" % [pct, eta_text]
	Draw.text(c, Vector2(left + FACE_PAD, GROUND_Y - fh), name, Draw.FS_BODY, StickTokens.TEXT, fh)
	texts.append([name, Draw.FS_BODY])
	if Draw.fits(label, room, Draw.FS_AUX):
		Draw.text_r(c, right - FACE_PAD, GROUND_Y - fh, label, Draw.FS_AUX, StickTokens.ACCENT, fh)
		texts.append([label, Draw.FS_AUX])
	c.draw_rect(Rect2(Vector2(left, GROUND_Y - fh), Vector2(iw, fh)), Color(StickTokens.ACCENT, 0.08))
	Draw.dashed_rect(c, Rect2(Vector2(left, GROUND_Y - fh), Vector2(iw, fh)), Color(StickTokens.ACCENT, 0.7), 4.0, 3.0)
	SketchDraw.draw_progress(c, Rect2(Vector2(left + 2.0, GROUND_Y - 5.0), Vector2(iw - 4.0, 3.0)), ratio, phase,
			StickTokens.ACCENT, StickTokens.GROOVE_BG)
	# 块底信息行：材质 + 「新座」；百分比后面没放下的预计落到这里（「新座」让位给时长）
	var mat := CityModel.material_name(def)
	var tag := "新座"
	if not eta_beside and eta_text.begins_with("约"):
		tag = eta_text
	var tag_color := StickTokens.ACCENT if tag == eta_text else StickTokens.TEXT_DIM
	if Draw.text_w(mat, Draw.FS_AUX) + INFO_GAP + Draw.text_w(tag, Draw.FS_AUX) <= iw:
		Draw.text(c, Vector2(left, GROUND_Y + 2.0), mat, Draw.FS_AUX, CityModel.material_color(def), INFO_H)
	if Draw.fits(tag, iw, Draw.FS_AUX):
		Draw.text_r(c, right, GROUND_Y + 2.0, tag, Draw.FS_AUX, tag_color, INFO_H)
	return {"rect": Rect2(Vector2(x, TOP_PAD), Vector2(BLOCK_W, GROUND_Y - TOP_PAD + INFO_H)), "texts": texts}


## 屋顶：棚＝平顶 + 前后柱；屋 / 架（与市政厅）＝人字顶。
static func _draw_roof(c: CanvasItem, def: Dictionary, x: float, left: float, right: float, top: float,
		outline: Color, mc: Color) -> void:
	if String(def.get("form", "")) == "棚":
		c.draw_line(Vector2(left + 2.0, top - 5.0), Vector2(right - 2.0, top - 5.0), Color(mc, 0.9), 1.6)
		c.draw_line(Vector2(left + 3.0, top - 5.0), Vector2(left + 3.0, top), Color(mc, 0.9), 1.4)
		c.draw_line(Vector2(right - 3.0, top - 5.0), Vector2(right - 3.0, top), Color(mc, 0.9), 1.4)
		return
	var roof := PackedVector2Array([Vector2(left - 1.0, top), Vector2(x + BLOCK_W * 0.5, top - ROOF_H),
			Vector2(right + 1.0, top)])
	c.draw_colored_polygon(roof, Color(mc, 0.42))
	roof.append(roof[0])
	c.draw_polyline(roof, outline, 1.3, true)


## 施工单的百分比（0~100）
static func _pct(order: Dictionary) -> int:
	return int(100.0 * float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0))))


## 落位虚影：放在目标端的空位里（一层高的虚框 + 楼名 + 人字顶线 + 门→街道的连接线）。
## 不合法的落位（卫星区只收仓库）画红并加禁止圈。
static func draw_ghost(c: CanvasItem, placing_type: String, x: float, ok: bool, fh: float) -> void:
	var def: Dictionary = CityModel.DB.get_building(placing_type)
	var color := StickTokens.ACCENT if ok else StickTokens.DANGER
	var left := x + BLOCK_PAD
	var right := x + BLOCK_W - BLOCK_PAD
	var iw := right - left
	var site := Rect2(Vector2(left, GROUND_Y - fh), Vector2(iw, fh))
	c.draw_rect(site, Color(color, 0.08))
	Draw.dashed_rect(c, site, Color(color, 0.8), 4.0, 3.0)
	Draw.text(c, Vector2(left + FACE_PAD, site.position.y), String(def.get("name_zh", placing_type)), Draw.FS_BODY,
			color, fh)
	if String(def.get("form", "")) != "棚":
		c.draw_polyline(PackedVector2Array([Vector2(left, site.position.y),
				Vector2(x + BLOCK_W * 0.5, site.position.y - ROOF_H), Vector2(right, site.position.y)]), color, 1.5, true)
	# 道路连接：门（块底中点）→ 街道中线
	var door := Vector2(x + BLOCK_W * 0.5, GROUND_Y)
	var join := Vector2(door.x, GROUND_Y + INFO_H + STREET_H * 0.5)
	c.draw_rect(Rect2(door + Vector2(-3.0, -6.0), Vector2(6.0, 6.0)), Color(color, 0.95))
	c.draw_line(door, join, color, 2.0)
	c.draw_circle(join, 2.4, color)
	# 块底信息行：材质 + 占格
	Draw.text(c, Vector2(left, GROUND_Y + 2.0), CityModel.material_name(def), Draw.FS_AUX, color, INFO_H)
	Draw.text_r(c, right, GROUND_Y + 2.0, "占%d格" % int(def.get("width", 8)), Draw.FS_AUX, Color(color, 0.8), INFO_H)
	if not ok:
		Draw.glyph_ban(c, Vector2(x + BLOCK_W * 0.5, site.get_center().y), 9.0, color)


## 街道：上下两条手绘线 + 中线虚线，铺满整条内容；路名垫一块底。
static func draw_street(c: CanvasItem, width: float, phase: int) -> void:
	var r := Rect2(Vector2(0.0, GROUND_Y + INFO_H), Vector2(width, STREET_H))
	c.draw_rect(r, Color(1.0, 1.0, 1.0, 0.035))
	SketchDraw.draw_wavy_line(c, r.position, Vector2(r.end.x, r.position.y), phase, Color(StickTokens.TEXT, 0.34), 1.3)
	SketchDraw.draw_wavy_line(c, Vector2(r.position.x, r.end.y), r.end, phase + 7, Color(StickTokens.TEXT, 0.34), 1.3)
	var mid := r.get_center().y
	var t := r.position.x
	while t < r.end.x:
		c.draw_line(Vector2(t, mid), Vector2(minf(t + 7.0, r.end.x), mid), Color(StickTokens.TEXT, 0.16), 1.0)
		t += 15.0
	c.draw_rect(Rect2(Vector2(3.0, r.position.y + 3.0), Vector2(Draw.text_w("街道", Draw.FS_AUX) + 6.0, 16.0)),
			Color(StickTokens.WINDOW_BG, 0.8))
	Draw.text(c, Vector2(6.0, r.position.y + 3.0), "街道", Draw.FS_AUX, StickTokens.TEXT_FAINT, 16.0)
