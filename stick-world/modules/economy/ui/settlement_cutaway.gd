extends Control
## 剖视图（单控件自绘）：逐层内构格 + 软装设备块 + 工位人点。
##
## 信息有主人（裁决43）：工程队·大匠在编才可见——掌墨师即设计师（裁决52），墨线即图纸。
## 未在编时本控件画锁卡，说明缺谁并给去处，不白送内部结构。
## 布局取 03 §4.3 默认自动布局（逐层从左到右贪心，settlement_city_model.cutaway_layout）：
## 工序岗的人 ● 站在他的设备格上，非工序岗 ○ 散在底层空格。

signal unlock_requested

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const CELL_H := 15.0
const FLOOR_GAP := 9.0
const LABEL_W := 40.0
const PAD := 8.0
const HEAD_H := 40.0
const LOCK_H := 150.0

var panel: Control = null
var btype := ""
var idx := -1

var _zones: Array = []       # [{rect, tip}]
var _rows := 1
var _hovered := false
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control, building_type: String, building_idx: int) -> void:
	panel = p
	btype = building_type
	idx = building_idx
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, HEAD_H + LOCK_H)


func _ready() -> void:
	_boil.reset()
	panel.bind(_sync_size)


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


## 行数随层数/加层在办变（最小高度跟着走，容器不靠 draw 里改尺寸）
func _sync_size() -> void:
	var api: Node = panel.api
	var inst: Dictionary = api.state.building(btype, idx)
	var rows := 1
	if not inst.is_empty():
		rows = maxi(1, int(inst.get("storeys", 1))) + (0 if CityModel.floor_order_on(api, btype, idx).is_empty() else 1)
	_rows = rows
	var h := HEAD_H + LOCK_H if not Gate.has_designer(api) else HEAD_H + float(rows) * (CELL_H * 2.0 + FLOOR_GAP) + 6.0
	if not is_equal_approx(custom_minimum_size.y, h):
		custom_minimum_size.y = h
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if not Gate.has_designer(panel.api):
			unlock_requested.emit()
		accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	for i in range(_zones.size() - 1, -1, -1):
		if ((_zones[i]["rect"] as Rect2)).has_point(at_position):
			return String(_zones[i]["tip"])
	return "内部结构预览：逐层内构格——设备占格、谁站在哪台设备前。加层或另装设备都在右侧"


func _draw() -> void:
	_zones.clear()
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return
	var storeys := maxi(1, int(inst.get("storeys", 1)))
	# 标题行
	var list: Array = api.state.buildings_of_type(btype)
	var no := 0
	for i in list.size():
		if String(list[i].get("id", "")) == String(inst.get("id", "")):
			no = i + 1
	var title := "内部结构 · %s第%d座 · %s %d/%d层 · 室内格 %d/%d" % [String(def.get("name_zh", btype)), no,
			CityModel.material_name(def), storeys, CityModel.floor_cap(def),
			CityModel.interior_used(api, btype, idx), CityModel.interior_cap(api, btype, idx)]
	Draw.text(self, Vector2(PAD, 0.0), title, StickTokens.FONT_HINT, StickTokens.TEXT, 18.0)
	if not Gate.has_designer(api):
		_draw_lock()
		return
	# 图例
	var lx := size.x - PAD
	var legend: Array = [[false, "非工序岗"], [true, "工序岗（站在设备前）"]]
	for item in legend:
		Draw.text_r(self, lx, 0.0, String(item[1]), StickTokens.FONT_TINY, StickTokens.TEXT_DIM, 18.0)
		lx -= Draw.text_w(String(item[1]), StickTokens.FONT_TINY) + 12.0
		Draw.glyph_dot(self, Vector2(lx, 9.0), 3.4, StickTokens.TEXT, bool(item[0]))
		lx -= 14.0
	Draw.text_r(self, lx, 0.0, "虚框＝安装中", StickTokens.FONT_TINY, StickTokens.TEXT_DIM, 18.0)
	lx -= Draw.text_w("虚框＝安装中", StickTokens.FONT_TINY) + 14.0
	# 楼层：顶层在上
	var layout: Array = CityModel.cutaway_layout(api, btype, idx)
	var dots: Array = CityModel.work_dots(api, btype, idx, layout)
	var per_floor := int(def.get("width", 4)) * 2
	var cell_w := (size.x - LABEL_W - PAD * 2.0) / float(per_floor)
	var floor_order := CityModel.floor_order_on(api, btype, idx)
	var rows := storeys + (0 if floor_order.is_empty() else 1)
	for row in rows:
		var f := rows - 1 - row
		var y := HEAD_H + float(row) * (CELL_H * 2.0 + FLOOR_GAP)
		var pending_floor := f >= storeys
		var label := "加层中" if pending_floor else ("%d层" % (f + 1) if f > 0 else "地面层")
		Draw.text(self, Vector2(PAD, y), label, StickTokens.FONT_TINY,
				StickTokens.ACCENT if pending_floor else StickTokens.TEXT_DIM, CELL_H * 2.0)
		var x0 := LABEL_W + PAD
		var slab := Rect2(Vector2(x0 - 2.0, y), Vector2(cell_w * float(per_floor) + 4.0, CELL_H * 2.0 + 3.0))
		SketchDraw.draw_panel(self, slab, _boil.phase + row * 13, Color(1.0, 1.0, 1.0, 0.035),
				Color(StickTokens.TEXT, 0.22), 1.2, 3.0)
		for c in per_floor:
			draw_rect(Rect2(Vector2(x0 + float(c) * cell_w + 1.0, y + 2.0), Vector2(cell_w - 2.0, CELL_H * 2.0 - 2.0)),
					Color(StickTokens.TEXT, 0.07), false, 1.0)
		# 软装设备块
		for e in layout:
			if int(e["floor"]) != f:
				continue
			var r := Rect2(Vector2(x0 + float(int(e["x0"])) * cell_w + 2.0, y + 3.0),
					Vector2(cell_w * float(int(e["w"])) - 4.0, CELL_H * 2.0 - 6.0))
			var entry := _interior_entry(def, String(e["item"]))
			var is_equip := _is_equip(api, inst, String(e["item"]))
			var tone := StickTokens.content_color(&"wood") if is_equip else StickTokens.content_color(&"clay")
			if bool(e.get("pending", false)):
				draw_rect(r, Color(tone, 0.08))
				Draw.dashed_rect(self, r, Color(StickTokens.ACCENT, 0.8), 4.0, 3.0)
				var order: Dictionary = CityModel.interior_orders_on(api, btype, idx).get(String(e["item"]), {})
				var ratio := float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))
				SketchDraw.draw_progress(self, Rect2(r.position + Vector2(3.0, r.size.y - 7.0), Vector2(r.size.x - 6.0, 4.0)),
						ratio, _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
			else:
				Draw.chip(self, r, _boil.phase + int(r.position.x), tone, 0.3, 0.7)
			Draw.text_c(self, r.get_center().x, r.position.y, Draw.fit(String(e["item"]), r.size.x - 6.0,
					StickTokens.FONT_TINY), StickTokens.FONT_TINY, StickTokens.TEXT, r.size.y - 4.0)
			var tip := "%s｜占 %d 格%s" % [String(e["item"]), int(e["w"]),
					"｜安装中" if bool(e.get("pending", false)) else ""]
			if not String(entry.get("unlock", "")).is_empty():
				tip += "\n" + String(entry["unlock"])
			elif not String(entry.get("effect", "")).is_empty():
				tip += "\n" + String(entry["effect"])
			_zones.append({"rect": r, "tip": tip})
		# 工位人点：工序岗实心点叠在他的设备顶上（多人横排），非工序岗空心点落在底层空格
		var counts := {}
		for d in dots:
			if int(d["floor"]) == f:
				counts[str(d["cx"])] = int(counts.get(str(d["cx"]), 0)) + 1
		var seen := {}
		for d2 in dots:
			if int(d2["floor"]) != f:
				continue
			var key := str(d2["cx"])
			var k := int(seen.get(key, 0))
			seen[key] = k + 1
			var c: Vector2
			if bool(d2["filled"]):
				c = Vector2(x0 + float(d2["cx"]) * cell_w + (float(k) - float(int(counts[key]) - 1) * 0.5) * 9.0, y + 7.0)
			else:
				c = Vector2(x0 + float(d2["cx"]) * cell_w, y + CELL_H + 3.0)
			Draw.glyph_dot(self, c, 3.4, StickTokens.TEXT, bool(d2["filled"]))
			_zones.append({"rect": Rect2(c - Vector2(6.0, 6.0), Vector2(12.0, 12.0)),
					"tip": "%s：%s" % [String(d2["name"]), "工序岗，站在设备前" if bool(d2["filled"]) else "非工序岗"]})
		if not floor_order.is_empty() and pending_floor:
			var ratio2 := float(floor_order.get("done", 0.0)) / maxf(1.0, float(floor_order.get("vol", 1.0)))
			SketchDraw.draw_progress(self, Rect2(Vector2(x0, y + CELL_H * 2.0 + 4.0), Vector2(cell_w * float(per_floor), 5.0)),
					ratio2, _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)


## 锁卡：内部结构预览未解锁——缺设计岗（工程队·大匠），给去处。整卡可点。
func _draw_lock() -> void:
	var api: Node = panel.api
	var r := Rect2(Vector2(PAD, HEAD_H), Vector2(size.x - PAD * 2.0, LOCK_H - 6.0))
	SketchDraw.draw_panel(self, r, _boil.phase, Color(1.0, 1.0, 1.0, 0.03 if not _hovered else 0.06),
			StickTokens.BORDER_STRONG if _hovered else StickTokens.BORDER, 1.3, 6.0)
	var c := r.get_center()
	Draw.glyph_lock(self, Vector2(r.position.x + 34.0, c.y), 13.0, Color(StickTokens.TEXT, 0.75))
	var x := r.position.x + 66.0
	var crew := Gate.first_crew(api)
	Draw.text(self, Vector2(x, c.y - 44.0), "内部结构预览未解锁", StickTokens.FONT_BODY, StickTokens.WARN, 20.0)
	var why := "工程队已筹建，但「大匠」槽空置" if not crew.is_empty() else "尚未筹建工程队"
	Draw.text(self, Vector2(x, c.y - 20.0), "%s——掌墨师即设计师：放线派工验活一身兼，墨线即图纸" % why,
			StickTokens.FONT_HINT, StickTokens.TEXT_DIM, 18.0)
	Draw.text(self, Vector2(x, c.y + 2.0), "在编才看得到各座的内部结构；外壳（层数/材质/占地）不受限",
			StickTokens.FONT_HINT, StickTokens.TEXT_DIM, 18.0)
	Draw.text(self, Vector2(x, c.y + 26.0), "点此去组织页给大匠放人 →" if not crew.is_empty() else "点此去组织页筹建工程队 →",
			StickTokens.FONT_HINT, StickTokens.ACCENT, 18.0)


static func _interior_entry(def: Dictionary, item: String) -> Dictionary:
	for entry in (def.get("interior", []) as Array):
		if String(entry.get("item", "")) == item:
			return entry
	return {}


## 设备（工序机器）还是陈设：所驻组织的工序表里点名的是设备
static func _is_equip(api, inst: Dictionary, item: String) -> bool:
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	for st in (org.get("steps", []) as Array):
		if String(st.get("equip", "")) == item:
			return true
	return false


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hovered = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
