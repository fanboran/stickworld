extends Control
## 剖视图（单控件自绘）：逐层内构格 + 软装设备块 + 工位人点。
##
## 信息有主人（裁决43）：工程队·大匠在编才可见——掌墨师即设计师（裁决52），墨线即图纸。
## 未在编时本控件画锁卡，说明缺谁并给去处，不白送内部结构。
## 布局取 03 §4.3 默认自动布局（逐层从左到右贪心，settlement_city_model.cutaway_layout）：
## 工序岗的人 ● 站在他的设备格上，非工序岗 ○ 散在底层空格。
## 排字：标题 / 层名 / 设备名 / 图例全取辅助档（这是图，字是注记）；设备名放不进设备块就不画
## （悬停见名与效果），不裁字。
## 设备块按所辖工序态上色（红边＝停摆、压暗＝歇线，态与色取视图模型）；已建之上的层画成虚影
## （虚线空层 / 加层施工态）。点设备块＝跳右栏产线配置的工序行，点虚影层＝跳右栏加层段。

signal unlock_requested

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const Ghosts := preload("res://modules/economy/ui/settlement_cutaway_ghosts.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")

## 内构格高（一层两排）：辅助字号设备名（行高 13）在两格高的设备块里居中，上下各留 1.5
const CELL_H := 16.0
const FLOOR_GAP := 9.0
## 层名列宽：最长的层名「加层施工 100%」（六字 + 三位数 + 百分号）要单行放下——
## 未建层的「N 层 · 未建」也在这列，挤进内构格区会把格线读成字的一部分
const LABEL_W := 92.0
const PAD := 8.0
## 标题行高：辅助字号一行（22）+ 下方留白 10
const HEAD_H := 32.0
## 锁卡高：上下内衬各 24 + 正文题一行（24）+ 辅助三行（各 20）
const LOCK_H := 152.0
## 锁卡正文题行高 / 辅助行高
const LOCK_TITLE_H := 24.0
const LOCK_LINE_H := 20.0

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


## 行数随层数/加层在办变（最小高度跟着走，容器不靠 draw 里改尺寸）。
## 行数取「已建层数」与「层数上限」的较大者——已建之上每层一行虚影，楼还能长几层图上直接可见。
func _sync_size() -> void:
	var api: Node = panel.api
	_rows = maxi(1, Ghosts.rows(api, btype, idx).size())
	var h := HEAD_H + LOCK_H if not Gate.has_designer(api) else HEAD_H + float(_rows) * (CELL_H * 2.0 + FLOOR_GAP) + 6.0
	if not is_equal_approx(custom_minimum_size.y, h):
		custom_minimum_size.y = h
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed):
		return
	if not Gate.has_designer(panel.api):
		unlock_requested.emit()
		accept_event()
		return
	var zone := _zone_at(event.position)
	match String(zone.get("kind", "")):
		"device":
			if not String(zone.get("step", "")).is_empty():
				panel.focus_step(String(zone.get("org", "")), String(zone["step"]))
		"ghost":
			Focus.focus_floor(panel)
	accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	var zone := _zone_at(at_position)
	if not zone.is_empty():
		return String(zone["tip"])
	return "内部结构预览：逐层内构格——设备占格、谁站在哪台设备前。加层或另装设备都在右侧"


## 命中区查询（绘制时登记、点击时命中同一份；工装量块坐标也走这里，不另算几何）
func _zone_at(pos: Vector2) -> Dictionary:
	for i in range(_zones.size() - 1, -1, -1):
		if ((_zones[i]["rect"] as Rect2)).has_point(pos):
			return _zones[i]
	return {}


## 工装用：按种类取命中区（device 按设备名 / ghost 按层号；不传 key 取第一块）。
## 与 _draw 登记的矩形同源——点击链不用自己复算格宽与行高。
func zone_rect(kind: String, key = null) -> Rect2:
	for zone in _zones:
		if String(zone.get("kind", "")) != kind:
			continue
		if key == null or zone.get("key", null) == key:
			return zone["rect"]
	return Rect2()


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
	Draw.text(self, Vector2(PAD, 0.0), title, Draw.FS_AUX, StickTokens.TEXT, 22.0)
	if not Gate.has_designer(api):
		_draw_lock()
		return
	# 图例（右对齐；窄到压到标题就不画——图例是注记，标题是这句的题）
	var lx := size.x - PAD
	var limit := PAD + Draw.text_w(title, Draw.FS_AUX) + 16.0
	var legend: Array = [[false, "非工序岗"], [true, "工序岗（站在设备前）"]]
	for item in legend:
		var item_text := String(item[1])
		if lx - Draw.text_w(item_text, Draw.FS_AUX) < limit:
			break
		Draw.text_r(self, lx, 0.0, item_text, Draw.FS_AUX, StickTokens.TEXT_DIM, 22.0)
		lx -= Draw.text_w(item_text, Draw.FS_AUX) + 12.0
		Draw.glyph_dot(self, Vector2(lx, 11.0), 3.4, StickTokens.TEXT, bool(item[0]))
		lx -= 14.0
	if lx - Draw.text_w("虚框＝安装中", Draw.FS_AUX) >= limit:
		Draw.text_r(self, lx, 0.0, "虚框＝安装中", Draw.FS_AUX, StickTokens.TEXT_DIM, 22.0)
		lx -= Draw.text_w("虚框＝安装中", Draw.FS_AUX) + 14.0
	if lx - Draw.text_w("红框＝设备停摆 · 虚线层＝未建", Draw.FS_AUX) >= limit:
		Draw.text_r(self, lx, 0.0, "红框＝设备停摆 · 虚线层＝未建", Draw.FS_AUX, StickTokens.TEXT_DIM, 22.0)
		lx -= Draw.text_w("红框＝设备停摆 · 虚线层＝未建", Draw.FS_AUX) + 14.0
	# 楼层：顶层在上（行模型算已建 / 施工 / 未建，与 _sync_size 同源）
	var layout: Array = CityModel.cutaway_layout(api, btype, idx)
	var dots: Array = CityModel.work_dots(api, btype, idx, layout)
	var per_floor := int(def.get("width", 4)) * 2
	var cell_w := (size.x - LABEL_W - PAD * 2.0) / float(per_floor)
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	for row_entry in Ghosts.rows(api, btype, idx):
		var f := int(row_entry["f"])
		var row := int(row_entry["row"])
		var y := HEAD_H + float(row) * (CELL_H * 2.0 + FLOOR_GAP)
		var kind := String(row_entry["kind"])
		var pending_floor := kind == "pending"
		var ghost := kind == "ghost"
		Draw.text(self, Vector2(PAD, y), String(row_entry["label"]), Draw.FS_AUX,
				StickTokens.ACCENT if pending_floor else StickTokens.TEXT_DIM, CELL_H * 2.0)
		var x0 := LABEL_W + PAD
		var grid := Rect2(Vector2(x0 - 2.0, y), Vector2(cell_w * float(per_floor) + 4.0, CELL_H * 2.0 + 3.0))
		if ghost:
			# 未建层：虚线空层，不画实底（读作「这里还没有房间」）；整行可点＝去右栏加层段
			Draw.dashed_rect(self, grid, Color(StickTokens.TEXT, 0.26), 6.0, 4.0, 1.3)
			for c in per_floor:
				draw_rect(Rect2(Vector2(x0 + float(c) * cell_w + 1.0, y + 2.0), Vector2(cell_w - 2.0, CELL_H * 2.0 - 2.0)),
						Color(StickTokens.TEXT, 0.05), false, 1.0)
			_zones.append({"rect": Ghosts.row_rect(row, size.x, HEAD_H, CELL_H, FLOOR_GAP),
					"kind": "ghost", "key": f, "tip": String(row_entry["tip"])})
			continue
		# 已建层 / 加层施工层：底板 + 内构格
		SketchDraw.draw_panel(self, grid, _boil.phase + row * 13, Color(1.0, 1.0, 1.0, 0.035),
				Color(StickTokens.TEXT, 0.22), 1.2, 3.0)
		for c in per_floor:
			draw_rect(Rect2(Vector2(x0 + float(c) * cell_w + 1.0, y + 2.0), Vector2(cell_w - 2.0, CELL_H * 2.0 - 2.0)),
					Color(StickTokens.TEXT, 0.07), false, 1.0)
		if pending_floor:
			# 施工层还没有设备（布局只排已建层）：底部进度条 + 整行可点＝去右栏加层段
			SketchDraw.draw_progress(self, Rect2(Vector2(x0, y + CELL_H * 2.0 + 4.0), Vector2(cell_w * float(per_floor), 5.0)),
					float(row_entry["ratio"]), _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
			_zones.append({"rect": Ghosts.row_rect(row, size.x, HEAD_H, CELL_H, FLOOR_GAP),
					"kind": "ghost", "key": f, "tip": String(row_entry["tip"])})
			continue
		# 软装设备块
		for e in layout:
			if int(e["floor"]) != f:
				continue
			var r := Rect2(Vector2(x0 + float(int(e["x0"])) * cell_w + 2.0, y + 3.0),
					Vector2(cell_w * float(int(e["w"])) - 4.0, CELL_H * 2.0 - 6.0))
			var item_name := String(e["item"])
			var entry := _interior_entry(def, item_name)
			var is_equip := _is_equip(api, inst, item_name)
			# 设备态：停摆描红边、填充压暗；歇线只压暗（决策不是故障）；运转保持本体色。
			# 态与色全取视图模型——剖视图与「产线配置」行永远说同一件事。
			var code := "" if bool(e.get("pending", false)) else Ghosts.device_code(api, org, item_name)
			var tone := StickTokens.content_color(&"wood") if is_equip else StickTokens.content_color(&"clay")
			tone = Ghosts.device_fill(code, tone)
			if bool(e.get("pending", false)):
				draw_rect(r, Color(tone, 0.08))
				Draw.dashed_rect(self, r, Color(StickTokens.ACCENT, 0.8), 4.0, 3.0)
				var order: Dictionary = CityModel.interior_orders_on(api, btype, idx).get(item_name, {})
				var ratio := float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))
				SketchDraw.draw_progress(self, Rect2(r.position + Vector2(3.0, r.size.y - 7.0), Vector2(r.size.x - 6.0, 4.0)),
						ratio, _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
			else:
				Draw.chip(self, r, _boil.phase + int(r.position.x), tone, 0.3, 0.7)
				var border := Ghosts.device_border(code)
				if border.a > 0.0:
					draw_rect(r, Color(border, 0.95), false, 1.5)
			# 设备名放得进设备块才画（两侧各留 3）；放不进的在悬停里（名 / 占格 / 安装中 / 效果 / 状态）
			if Draw.fits(item_name, r.size.x - 6.0, Draw.FS_AUX):
				Draw.text_c(self, r.get_center().x, r.position.y + 2.0, item_name, Draw.FS_AUX,
						StickTokens.TEXT_DIM if code == "target" else StickTokens.TEXT, r.size.y - 4.0)
			var tip := "%s｜占 %d 格%s" % [item_name, int(e["w"]),
					"｜安装中" if bool(e.get("pending", false)) else ""]
			if not String(entry.get("unlock", "")).is_empty():
				tip += "\n" + String(entry["unlock"])
			elif not String(entry.get("effect", "")).is_empty():
				tip += "\n" + String(entry["effect"])
			var note := Ghosts.state_note(code)
			if not note.is_empty():
				tip += "\n" + note
			var st := Ghosts.focus_step_of_equip(api, org, item_name)
			_zones.append({"rect": r, "kind": "device", "key": item_name,
					"org": String(inst.get("org_id", "")), "step": String(st.get("name", "")), "tip": tip})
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
			_zones.append({"rect": Rect2(c - Vector2(6.0, 6.0), Vector2(12.0, 12.0)), "kind": "dot",
					"tip": "%s：%s" % [String(d2["name"]), "工序岗，站在设备前" if bool(d2["filled"]) else "非工序岗"]})


## 锁卡：内部结构预览未解锁——缺设计岗（工程队·大匠），给去处。整卡可点。
func _draw_lock() -> void:
	var api: Node = panel.api
	var r := Rect2(Vector2(PAD, HEAD_H), Vector2(size.x - PAD * 2.0, LOCK_H - 6.0))
	SketchDraw.draw_panel(self, r, _boil.phase, Color(1.0, 1.0, 1.0, 0.03 if not _hovered else 0.06),
			StickTokens.BORDER_STRONG if _hovered else StickTokens.BORDER, 1.3, 6.0)
	var c := r.get_center()
	Draw.glyph_lock(self, Vector2(r.position.x + 34.0, c.y), 13.0, Color(StickTokens.TEXT, 0.75))
	var x := r.position.x + 66.0
	var max_w := r.end.x - x - PAD
	var y := r.position.y + 24.0
	Draw.text(self, Vector2(x, y), "内部结构预览未解锁", Draw.FS_BODY, StickTokens.WARN, LOCK_TITLE_H)
	y += LOCK_TITLE_H
	var crew := Gate.first_crew(api)
	var why := "工程队已筹建，但「大匠」槽空置" if not crew.is_empty() else "尚未筹建工程队"
	_lock_line(Vector2(x, y), "%s——掌墨师即设计师：放线派工验活一身兼，墨线即图纸" % why, max_w, StickTokens.TEXT_DIM)
	y += LOCK_LINE_H
	_lock_line(Vector2(x, y), "在编才看得到各座的内部结构；外壳（层数/材质/占地）不受限", max_w, StickTokens.TEXT_DIM)
	y += LOCK_LINE_H
	_lock_line(Vector2(x, y), "点此去组织页任命大匠 →" if not crew.is_empty() else "点此去组织页筹建工程队 →",
			max_w, StickTokens.ACCENT)


## 锁卡的一行：放得下写整句，放不下写要点（第一个分句号之前），要点也放不下就不画。
func _lock_line(pos: Vector2, text: String, max_w: float, color: Color) -> void:
	var s := text if Draw.fits(text, max_w, Draw.FS_AUX) else Draw.gist(text)
	if Draw.fits(s, max_w, Draw.FS_AUX):
		Draw.text(self, pos, s, Draw.FS_AUX, color, LOCK_LINE_H)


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
