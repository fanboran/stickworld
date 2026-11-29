extends Control
## 组织卡头（单控件自绘）：名称 / 入驻槽与所驻建筑 / 在编数 / 解散位；警示另起行。
##
## 点卡头＝选中该组织（右栏切到它的控制面板）。行里放不下的字不画（全文在悬停），不用
## 省略号裁字：首行按「名称 → 入驻槽 → 所驻建筑 → 在编数」的次序排，窄列先舍所驻建筑。
## 「缺建筑」是警示，首行放不下就另起一行红字；停摆时同样另起一行红字「‖ 缺原料——工序
## 停摆」，整句可见，不挤在名称那一行剩一个碎字。
## 几何只有一个出处（_layout / _lines）：行高与画出来的字同算一份，算出来的高度一定装得下
## 要画的行。解散两步确认（首点布防 2.5s，再点执行——误点毁树无确认是审计教训）：
## 解散位平时不占位，鼠标进卡头才显形，红字走危险按钮档（比同级操作大一号）。

signal head_pressed(org_id: String)

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")

## 首行高 = ROW_H（36）：卡头是一条清单行的题，取行高下限；卡片标题档（FONT_HUD，行高 18）居中。
const H := StickTokens.ROW_H
## 警示行高：辅助字号红字整句（行高 13）上下各留 5.5
const LINE_H := 24.0
const PAD_X := 8.0
## 解散位芯片高：危险按钮字号（FONT_HUD，行高 18）上下各留 3
const TAG_H := 24.0
## 「解散」位 / 「确认解散」位（布防中）宽：两字 32 / 四字 64 + 左右内衬
const DISBAND_W := 52.0
const DISBAND_W_ARMED := 84.0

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
				# 解散是一次性毁树动作：卡本身随之消失，反馈落在行内提示与「被腾空的那个入驻槽」上
				var org_name := String(org.get("name", ""))
				var members: int = panel.api.state.members_of(org)
				var host: Dictionary = Model.hosts(panel.api).get(org_id, {})
				panel.api.disband_org(org_id)
				panel.selection["org"] = ""
				panel.notify("已解散「%s」：%d 人回待业，入驻槽清空" % [org_name, members], "ok")
				panel.request_refresh()
				if not host.is_empty():
					Focus.flash_slot(panel, String(host["org"]), String(host["fn"]))
		else:
			head_pressed.emit(org_id)
		queue_redraw()
		accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	var org_id := String(org.get("id", ""))
	if not is_root and _disband_rect.has_point(at_position):
		return "解散：人员回待业，入驻它的槽位清空（点两次确认）"
	var tip := String(_building_info().get("tip", ""))
	var stall := String(panel.api.get_stall_info(org_id))
	return tip + ("\n" + stall if not stall.is_empty() else "")


## 警示行（名称行之下，逐行）：[{text, color, glyph}]——停摆原因、「缺建筑」整句各占一行。
func _lines(width: float) -> Array:
	var out: Array = []
	var stall := String(panel.api.get_stall_info(String(org.get("id", ""))))
	if not stall.is_empty():
		out.append({"text": stall, "color": StickTokens.DANGER, "glyph": "pause"})
	var info := _building_info()
	if bool(info.get("missing", false)) and String(_layout(width)["building"]).is_empty():
		out.append({"text": "缺%s——进阶职能受限" % String(info["name"]), "color": StickTokens.DANGER, "glyph": "warn"})
	return out


## 行高随警示行数走（停摆起停、列宽变都重判；不变不动，免得容器反复排版）
func _sync_size() -> void:
	var h := H + LINE_H * float(_lines(size.x).size())
	if not is_equal_approx(custom_minimum_size.y, h):
		custom_minimum_size.y = h
	queue_redraw()


## 所驻建筑：{short: 首行短文案, name: 建筑名, tip: 悬停明细（座号 + 已装设备）, missing: 缺对应建筑}
func _building_info() -> Dictionary:
	var api: Node = panel.api
	var tpl: Dictionary = Model.DB.get_org(String(org.get("template", "")))
	var need := String(tpl.get("bldg", ""))
	var need_name := String(Model.DB.get_building(need).get("name_zh", need)) if not need.is_empty() else ""
	var bid := String(org.get("building_id", ""))
	if bid.is_empty():
		return {"short": "缺" + need_name, "name": need_name,
				"tip": "未驻建筑" + ("——缺%s，进阶职能受限" % need_name if not need_name.is_empty() else ""),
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
	return {"short": "驻%s第%d座" % [String(def.get("name_zh", btype)), no], "name": String(def.get("name_zh", btype)),
			"tip": "驻%s第%d座%s" % [String(def.get("name_zh", btype)), no,
					"：" + "/".join(equip) if not equip.is_empty() else "（无设备）"],
			"missing": false}


## 首行几何：{armed, show_disband, right, limit, host, host_color, building, building_color, x}
## right = 在编数的右缘；limit = 在编数左侧再让出一个间隙——入驻槽 / 所驻建筑只能排到它左边；
## host / building 是要画的字（放不下＝空串）；x = 它们之后的位置。
func _layout(width: float) -> Dictionary:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var armed := int(panel.armed.get("disband|" + org_id, 0)) > Time.get_ticks_msec()
	var show_disband := not is_root and (_hover or armed)
	var x := PAD_X + Draw.text_w(String(org.get("name", "")), Draw.FS_CARD, true) + 12.0
	var right := width - PAD_X
	if show_disband:
		right -= (DISBAND_W_ARMED if armed else DISBAND_W) + 6.0
	var limit := right - Draw.text_w("在编 %d" % api.state.members_of(org), Draw.FS_AUX) - 10.0
	# 副标：根节点 / 入驻槽（宽裕写全，窄列缩成「X槽」）/ 未入驻
	var host := ""
	var host_color := StickTokens.TEXT_FAINT
	if is_root:
		host = "根节点"
	elif Model.hosts(api).has(org_id):
		var fn := String(Model.hosts(api)[org_id]["fn"])
		host = "入驻·%s槽" % fn
		host_color = StickTokens.TEXT_DIM
		if not Draw.fits(host, limit - x, Draw.FS_AUX):
			host = "%s槽" % fn
	else:
		host = "未入驻"
	if not Draw.fits(host, limit - x, Draw.FS_AUX):
		host = ""
	x += Draw.text_w(host, Draw.FS_AUX) + 10.0 if not host.is_empty() else 0.0
	# 所驻建筑 / 缺建筑：还有位才出（放不下的「缺建筑」警示由 _lines 挪到下一行）
	var info := _building_info()
	var building := String(info.get("short", ""))
	var building_color := StickTokens.DANGER if bool(info.get("missing", false)) else StickTokens.TEXT_DIM
	if not Draw.fits(building, limit - x, Draw.FS_AUX):
		building = ""
	return {"armed": armed, "show_disband": show_disband, "right": right, "limit": limit, "host": host,
			"host_color": host_color, "building": building, "building_color": building_color, "x": x}


func _draw() -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	if selected:
		draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.16))
	elif _hover:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.06))
	var g := _layout(size.x)
	# ── 首行：名称（伪粗）→ 入驻槽 → 所驻建筑 ··· 在编数 → 解散位 ──
	Draw.text_b(self, Vector2(PAD_X, 0.0), String(org.get("name", "")), Draw.FS_CARD, StickTokens.TEXT, H)
	if not String(g["host"]).is_empty():
		var hx := PAD_X + Draw.text_w(String(org.get("name", "")), Draw.FS_CARD, true) + 12.0
		Draw.text(self, Vector2(hx, 0.0), String(g["host"]), Draw.FS_AUX, g["host_color"], H)
	if not String(g["building"]).is_empty():
		Draw.text(self, Vector2(float(g["x"]), 0.0), String(g["building"]), Draw.FS_AUX, g["building_color"], H)
	Draw.text_r(self, float(g["right"]), 0.0, "在编 %d" % api.state.members_of(org), Draw.FS_AUX,
			StickTokens.TEXT_DIM, H)
	# ── 警示行：整句一行（‖ 红字） ──
	var y := H
	for line in _lines(size.x):
		var color := Color(line["color"])
		var text := String(line["text"])
		if Draw.fits(text, size.x - PAD_X * 2.0 - 18.0, Draw.FS_AUX):
			if String(line["glyph"]) == "pause":
				Draw.glyph_pause(self, Vector2(PAD_X + 6.0, y + LINE_H * 0.5), 4.5, color)
			else:
				Draw.glyph_warn(self, Vector2(PAD_X + 6.0, y + LINE_H * 0.5), 5.0, color)
			Draw.text(self, Vector2(PAD_X + 18.0, y), text, Draw.FS_AUX, color, LINE_H)
		y += LINE_H
	# ── 解散位（根组织不可解散）：悬停或布防中才显形 ──
	_disband_rect = Rect2()
	if is_root:
		return
	var w2 := DISBAND_W_ARMED if bool(g["armed"]) else DISBAND_W
	_disband_rect = Rect2(Vector2(size.x - PAD_X * 0.5 - w2, (H - TAG_H) * 0.5), Vector2(w2, TAG_H))
	if not bool(g["show_disband"]):
		return
	var hot := bool(g["armed"]) or _disband_rect.has_point(get_local_mouse_position())
	Draw.chip(self, _disband_rect, _boil.phase, StickTokens.DANGER, 0.9 if hot else 0.14, 0.0 if hot else 0.7)
	Draw.text_c(self, _disband_rect.get_center().x, _disband_rect.position.y, "确认解散" if bool(g["armed"]) else "解散",
			TypeFace.DANGER_FS, StickTokens.ACCENT_TEXT if hot else StickTokens.DANGER, _disband_rect.size.y)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
