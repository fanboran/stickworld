extends Control
## 组织卡头（单控件自绘）：名称 / 入驻槽与所驻建筑 / 在编数 / 解散位；停摆原因另起一行。
##
## 点卡头＝选中该组织（右栏切到它的控制面板）。停摆原因不挤在名称那一行——卡窄时
## 挤出来只剩「缺…」一个碎字，等于没说；停摆时卡头多一行红字「‖ 缺原料——工序停摆」，
## 整句可见。解散两步确认（首点布防 2.5s，再点执行——误点毁树无确认是审计教训）：
## 解散位平时不占位，鼠标进卡头才显形，红字 14（危险操作比同级操作大一号）。

signal head_pressed(org_id: String)

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")

## 首行高（名称 / 入驻槽 / 在编数 / 解散位）
const H := 36.0
## 附加行高（停摆原因一行）
const LINE_H := 22.0
const PAD_X := 8.0
const TAG_H := 24.0
## 「解散」位 / 「确认解散」位（布防中）宽
const DISBAND_W := 54.0
const DISBAND_W_ARMED := 90.0

var panel: Control = null
var org: Dictionary = {}
var selected := false
var is_root := false

var _hover := false
var _disband_rect := Rect2()
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control, o: Dictionary) -> void:
	panel = p
	org = o
	is_root = String(o.get("id", "")) == "o001"
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()
	panel.bind(_sync_size)
	resized.connect(_sync_size)
	_sync_size()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var org_id := String(org.get("id", ""))
		if not is_root and _disband_rect.has_point(event.position):
			if Model.two_step(panel, "disband|" + org_id, queue_redraw):
				panel.api.disband_org(org_id)
				panel.selection["org"] = ""
				panel.request_refresh()
		else:
			head_pressed.emit(org_id)
		queue_redraw()
		accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	var org_id := String(org.get("id", ""))
	if not is_root and _disband_rect.has_point(at_position):
		return "解散：人员回待业，入驻它的槽位清空（点两次确认）"
	return String(_building_info().get("tip", ""))


## 附加行（名称行之下，逐行）：[{text, color}]——停摆原因整句一行。
func _lines() -> Array:
	var out: Array = []
	var stall := String(panel.api.get_stall_info(String(org.get("id", ""))))
	if not stall.is_empty():
		out.append({"text": stall, "color": StickTokens.DANGER})
	return out


## 行高随附加行数走（停摆起停都重判；不变不动，免得容器反复排版）
func _sync_size() -> void:
	var h := H + LINE_H * float(_lines().size())
	if not is_equal_approx(custom_minimum_size.y, h):
		custom_minimum_size.y = h
	queue_redraw()


## 所驻建筑：{short: 卡头短文案, tip: 悬停明细（座号 + 已装设备）, missing: 缺对应建筑}
func _building_info() -> Dictionary:
	var api: Node = panel.api
	var tpl: Dictionary = Model.DB.get_org(String(org.get("template", "")))
	var need := String(tpl.get("bldg", ""))
	var need_name := String(Model.DB.get_building(need).get("name_zh", need)) if not need.is_empty() else ""
	var bid := String(org.get("building_id", ""))
	if bid.is_empty():
		return {"short": "", "tip": "未驻建筑" + ("——缺%s，进阶职能受限" % need_name if not need_name.is_empty() else ""),
			"missing": not need_name.is_empty()}
	var inst: Dictionary = api.state.building_by_id(bid)
	var btype := String(inst.get("type", ""))
	var def: Dictionary = Model.DB.get_building(btype)
	var no := 0
	var list: Array = api.state.buildings_of_type(btype)
	for i in list.size():
		if String(list[i].get("id", "")) == bid:
			no = i + 1
	var equip := PackedStringArray()
	for entry in (def.get("interior", []) as Array):
		if (inst.get("interior", {}) as Dictionary).has(String(entry.get("item", ""))):
			equip.append(String(entry.get("item", "")))
	return {"short": "驻%s第%d座" % [String(def.get("name_zh", btype)), no],
			"tip": "驻%s第%d座%s" % [String(def.get("name_zh", btype)), no,
					"：" + "/".join(equip) if not equip.is_empty() else "（无设备）"],
			"missing": false}


func _draw() -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	if selected:
		draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.16))
	elif _hover:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.06))
	var armed := int(panel.armed.get("disband|" + org_id, 0)) > Time.get_ticks_msec()
	var show_disband := not is_root and (_hover or armed)
	# ── 首行：名称（伪粗）→ 入驻槽 / 所驻建筑 ··· 在编数 → 解散位 ──
	var x := PAD_X
	var name := String(org.get("name", ""))
	Draw.text_b(self, Vector2(x, 0.0), name, Draw.FS_CARD, StickTokens.TEXT, H)
	x += Draw.text_w(name, Draw.FS_CARD, true) + 10.0
	var right := size.x - PAD_X
	if show_disband:
		right -= (DISBAND_W_ARMED if armed else DISBAND_W) + 6.0
	var members := "在编 %d" % api.state.members_of(org)
	Draw.text_r(self, right, 0.0, members, Draw.FS_AUX, StickTokens.TEXT_DIM, H)
	right -= Draw.text_w(members, Draw.FS_AUX) + 10.0
	# 副标：根节点 / 入驻槽；后接所驻建筑（放不下让位）
	if is_root:
		if right - x - 8.0 > 24.0:
			Draw.text(self, Vector2(x, 0.0), "根节点", Draw.FS_AUX, StickTokens.TEXT_FAINT, H)
	else:
		var host = Model.hosts(api).get(org_id)
		if host is Dictionary:
			# 入驻槽：宽裕写全，窄列缩成「X槽」
			var full := "入驻·%s槽" % String(host["fn"])
			var short := "%s槽" % String(host["fn"])
			var label := full if x + Draw.text_w(full, Draw.FS_AUX) + 10.0 < right - 60.0 else short
			var w := Draw.text_w(label, Draw.FS_AUX)
			if x + w + 8.0 < right:
				Draw.text(self, Vector2(x, 0.0), label, Draw.FS_AUX, StickTokens.TEXT_DIM, H)
				x += w + 10.0
		else:
			Draw.text(self, Vector2(x, 0.0), "未入驻", Draw.FS_AUX, StickTokens.TEXT_FAINT, H)
			x += Draw.text_w("未入驻", Draw.FS_AUX) + 10.0
	var info := _building_info()
	var sub := String(info.get("short", ""))
	var missing := bool(info.get("missing", false))
	if missing:
		sub = "缺%s" % String(Model.DB.get_building(String(Model.DB.get_org(
				String(org.get("template", ""))).get("bldg", ""))).get("name_zh", ""))
	if not sub.is_empty() and right - x - 8.0 > 24.0:
		Draw.text(self, Vector2(x, 0.0), Draw.fit(sub, right - x - 8.0, Draw.FS_AUX),
				Draw.FS_AUX, StickTokens.DANGER if missing else StickTokens.TEXT_DIM, H)
	# ── 附加行：停摆原因整句（‖ 红字） ──
	var y := H
	for line in _lines():
		Draw.glyph_pause(self, Vector2(PAD_X + 5.0, y + LINE_H * 0.5), 4.2, Color(line["color"]))
		Draw.text(self, Vector2(PAD_X + 16.0, y), Draw.fit(String(line["text"]), size.x - PAD_X * 2.0 - 16.0,
				Draw.FS_AUX), Draw.FS_AUX, Color(line["color"]), LINE_H)
		y += LINE_H
	# ── 解散位（根组织不可解散）：悬停或布防中才显形 ──
	_disband_rect = Rect2()
	if is_root:
		return
	var w2 := DISBAND_W_ARMED if armed else DISBAND_W
	_disband_rect = Rect2(Vector2(size.x - PAD_X * 0.5 - w2, (H - TAG_H) * 0.5), Vector2(w2, TAG_H))
	if not show_disband:
		return
	var hot := armed or _disband_rect.has_point(get_local_mouse_position())
	Draw.chip(self, _disband_rect, _boil.phase, StickTokens.DANGER, 0.9 if hot else 0.14, 0.0 if hot else 0.7)
	Draw.text_c(self, _disband_rect.get_center().x, _disband_rect.position.y, "确认解散" if armed else "解散",
			TypeFace.DANGER_FS, StickTokens.ACCENT_TEXT if hot else StickTokens.DANGER, _disband_rect.size.y)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
