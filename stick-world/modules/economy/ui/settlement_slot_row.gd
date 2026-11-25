extends Control
## 槽位行（单控件整行自绘）：岗位标签 / 人数 / 在编芯片 / 筹建读条 / 职能提示 / 操作位。
##
## 交互（裁决48 点空槽＝自动放人）：
##   - 空槽：点行即放人（待业里选最合适的，规则在 SimOrgs.put_best）；
##   - 有人：点行展开操作条（派人 / 撤岗 / 筹建）；
##   - 机构芯片：点＝跳到那张卡。
## 先放人后构筑（裁决47）：空槽不出现筹建入口，行尾提示「先放人 → 可构筑 …」，
## 候选按钮的禁用态与拒因在操作条里（settlement_view_org.gd）。
## 行内元素多且逐拍变值——一个控件画整行，节点少、不重建。

signal row_pressed(org_id: String, slot_name: String)
signal action_pressed(org_id: String, slot_name: String)
signal org_jump(org_id: String)

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

const H := 28.0
const PAD_X := 6.0
const CHIP_H := 18.0
const CHIP_GAP := 4.0
const ACTION_W := 44.0
## 筹建读条区预留宽（芯片 + 进度条 + 百分比）
const TASK_W := 150.0

var panel: Control = null
var org: Dictionary = {}
var slot_name := ""
var selected := false
## 工序槽行（产线配置用）：对应 org.steps 下标；-1 = 普通职能槽行
var step_index := -1

var _hover := false
## 命中区 [{rect, kind, tip}]：kind = chip / org / task / action
var _zones: Array = []
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control, o: Dictionary, fn: String, step: int = -1) -> void:
	panel = p
	org = o
	slot_name = fn
	step_index = step
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, H)


func _ready() -> void:
	_boil.reset()
	panel.bind(queue_redraw)


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


## 点行（工装/测试与鼠标同路）：空槽放人，有人展开操作。
func activate() -> void:
	row_pressed.emit(String(org.get("id", "")), slot_name)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var zone := _zone_at(event.position)
		match String(zone.get("kind", "")):
			"action":
				action_pressed.emit(String(org.get("id", "")), slot_name)
			"org":
				org_jump.emit(String(zone.get("tip_id", "")))
			_:
				activate()
		accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	var zone := _zone_at(at_position)
	if not String(zone.get("tip", "")).is_empty():
		return String(zone["tip"])
	var def: Dictionary = Model.slot_def(org, slot_name)
	var lines: PackedStringArray = []
	if not String(def.get("role", "")).is_empty():
		lines.append(String(def["role"]))
	if bool(def.get("lead", false)):
		lines.append("主管岗：在此岗的人兼任主管，自己也干活")
	if bool(def.get("homog", false)):
		lines.append("坑位上限 %d" % Model.slot_cap(panel.api, org, slot_name))
	var locked := Model.req_locked(panel.api, org, slot_name)
	if not locked.is_empty():
		lines.append("%s（组织无建筑仍可基础运转）" % locked)
	return "\n".join(lines)


func _zone_at(pos: Vector2) -> Dictionary:
	for i in range(_zones.size() - 1, -1, -1):
		if (_zones[i]["rect"] as Rect2).has_point(pos):
			return _zones[i]
	return {}


func _zone(r: Rect2, kind: String, tip: String = "", tip_id: String = "") -> void:
	_zones.append({"rect": r, "kind": kind, "tip": tip, "tip_id": tip_id})


## 画一枚芯片并登记命中区；返回芯片宽度。
func _put_chip(pos: Vector2, label: String, color: Color, kind: String, tip: String = "",
		tip_id: String = "", fill_a: float = 0.14, lead: float = 0.0) -> float:
	var w := Draw.text_w(label, StickTokens.FONT_HINT) + 12.0 + lead
	var r := Rect2(pos, Vector2(w, CHIP_H))
	Draw.chip(self, r, _boil.phase + int(pos.x), color, fill_a, 0.42)
	Draw.text(self, Vector2(pos.x + 6.0 + lead, pos.y), label, StickTokens.FONT_HINT,
			Color(StickTokens.TEXT).lerp(color, 0.3), CHIP_H)
	_zone(r, kind, tip, tip_id)
	return w


func _draw() -> void:
	_zones.clear()
	var api: Node = panel.api
	var slot: Dictionary = (org.get("slots", {}) as Dictionary).get(slot_name, {})
	if slot.is_empty():
		return
	var def: Dictionary = slot.get("def", {})
	var persons: Array = slot.get("persons", [])
	var inst := String(slot.get("institution", ""))
	var task := Model.task_on(api, String(org.get("id", "")), slot_name)
	var locked := Model.req_locked(api, org, slot_name)
	var alpha := 0.45 if not locked.is_empty() else 1.0
	var org_id := String(org.get("id", ""))
	# 行底：选中琥珀 / 悬停白
	if selected:
		draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.14))
	elif _hover:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.06))
	var x := PAD_X + 2.0
	var y := (H - CHIP_H) * 0.5
	var limit := size.x - ACTION_W - 10.0
	# ① 岗位标签（类属由标签色表达：必须/半必须/增益；★ = 主管岗）
	var pos_c: Color = Model.pos_color(String(def.get("pos", "gain")))
	var lead := bool(def.get("lead", false))
	var star_w := 12.0 if lead else 0.0
	var tag_w := star_w + Draw.text_w(slot_name, StickTokens.FONT_HINT) + 12.0
	Draw.chip(self, Rect2(Vector2(x, y), Vector2(tag_w, CHIP_H)), _boil.phase, pos_c, 0.2 * alpha, 0.0)
	var tx := x + 6.0
	if lead:
		Draw.glyph_star(self, Vector2(x + 10.0, H * 0.5), 5.0, Color(pos_c, alpha), _boil.phase)
		tx += star_w
	Draw.text(self, Vector2(tx, y), slot_name, StickTokens.FONT_HINT,
			Color(StickTokens.TEXT.lerp(pos_c, 0.4), alpha), CHIP_H)
	x += tag_w + 6.0
	# ② 人数：同质化坑位「在编/上限」；工序槽一设备多班「N人」
	var count := ""
	if bool(def.get("homog", false)):
		count = "%d/%d" % [persons.size(), Model.slot_cap(api, org, slot_name)]
	elif def.has("step") and not persons.is_empty():
		count = "%d人" % persons.size()
	if not count.is_empty():
		Draw.text(self, Vector2(x, y), count, StickTokens.FONT_TINY, Color(StickTokens.TEXT_DIM, alpha), CHIP_H)
		x += Draw.text_w(count, StickTokens.FONT_TINY) + 8.0
	# 工序行：设备在位与否 + 本道产出的厂内半成品堆位
	var step := {}
	if step_index >= 0 and step_index < (org.get("steps", []) as Array).size():
		step = (org.get("steps", []) as Array)[step_index]
		var equip := String(step.get("equip", ""))
		var has_equip: bool = api.state.org_equip(org, equip)
		x += _put_chip(Vector2(x, y), equip, StickTokens.SUCCESS if has_equip else StickTokens.DANGER, "chip",
				"设备已装在本组织所驻那座" if has_equip else "缺设备：这道工序没开工的机器——去软装里装「%s」" % equip) + CHIP_GAP
		if has_equip:
			Draw.glyph_check(self, Vector2(x - CHIP_GAP - 7.0, H * 0.5), 3.2, StickTokens.SUCCESS)
		else:
			Draw.glyph_cross(self, Vector2(x - CHIP_GAP - 7.0, H * 0.5), 3.0, StickTokens.DANGER)
		var wip_id := String(step.get("wip", ""))
		if not wip_id.is_empty():
			var wip: Dictionary = api.get_wip().get(String(org.get("id", "")), {})
			var amount := float(wip.get(wip_id, 0.0))
			if amount > 0.01:
				x += _put_chip(Vector2(x, y), "%s %.1f" % [Model.DB.goods_name(wip_id), amount], StickTokens.ACCENT,
						"chip", "厂内半成品（不出厂）：堆到 20 本道满料停机——下道堵料或设备断链") + CHIP_GAP
		# 配方：投入→产出（半成品为厂内物品）
		var recipe := Model.step_recipe(step)
		Draw.text(self, Vector2(x, y), Draw.fit(recipe, maxf(0.0, limit - x - 150.0), StickTokens.FONT_TINY),
				StickTokens.FONT_TINY, Color(StickTokens.TEXT_FAINT, alpha), CHIP_H)
		x += Draw.text_w(recipe, StickTokens.FONT_TINY) + 8.0
	# ③ 芯片区（左起顺排）：机构 / 人员聚合 / 空槽——谁在编优先于提示文案占位；
	#    有筹建读条时给读条让位；放不下的并成「+n」
	var candidates: Array = api.get_slot_candidates(slot_name)
	var has_task := not task.is_empty()
	var chip_limit := limit - (TASK_W if has_task else 0.0)
	var chips_tip := "点行展开：派人 / 撤岗 / 筹建"
	if not inst.is_empty():
		var child: Dictionary = api.get_org(inst)
		var cname := String(child.get("name", inst))
		x += _put_chip(Vector2(x, y), cname, StickTokens.INFO, "org",
				"入驻机构：点芯片跳到「%s」那张卡" % cname, inst) + CHIP_GAP
		if not Gate.slot_staffed(api, org, slot_name) and not child.is_empty():
			x += _put_chip(Vector2(x, y), "空编", StickTokens.DANGER, "chip",
					"机构无人在编，不算在岗——放人＝放机构，同一效果（空机构不履职）") + CHIP_GAP
	elif persons.is_empty():
		var has_idle := Model.idle_count(api) > 0
		var plus_c := Color(StickTokens.ACCENT if has_idle else StickTokens.DANGER, alpha)
		x += _put_chip(Vector2(x, y), "空槽", StickTokens.TEXT if has_idle else StickTokens.DANGER,
				"chip", "空槽：点行即放人——从待业里挑最合适的（会本组织手艺优先，对应属性次之）" if has_idle
				else "空槽：待业池空了，无人可派——先从别的槽撤人，或等移民来投", "", 0.06, 10.0) + CHIP_GAP
		Draw.glyph_plus(self, Vector2(x - CHIP_GAP - Draw.text_w("空槽", StickTokens.FONT_HINT) - 13.0, H * 0.5),
				3.0, plus_c)
	else:
		var chips: Array = Model.person_chips(api, persons)
		var more := 0
		for i in chips.size():
			var c: Dictionary = chips[i]
			var w2 := Draw.text_w(String(c["label"]), StickTokens.FONT_HINT) + 12.0
			if x + w2 > chip_limit:
				more = chips.size() - i
				break
			x += _put_chip(Vector2(x, y), String(c["label"]), StickTokens.TEXT, "chip",
					String(c["tip"])) + CHIP_GAP
		if more > 0 and x < chip_limit:
			x += _put_chip(Vector2(x, y), "+%d" % more, StickTokens.TEXT, "chip", "还有 %d 人（点行点名）" % more) + CHIP_GAP
	# ④ 筹建读条（裁决48）：槽内经办人读条 3 时成编制；撤走经办人＝作废
	if has_task:
		var tname := String(Model.DB.get_org(String(task.get("template", ""))).get("name_zh", ""))
		x += _put_chip(Vector2(x, y), "筹建 %s" % tname, StickTokens.ACCENT, "task",
				"筹建读条：经办人读条 3 时成编制，完成转任新组织主管
撤走经办人＝任务作废") + 5.0
		var bar := Rect2(Vector2(x, H * 0.5 - 3.0), Vector2(40.0, 6.0))
		var ratio := float(task.get("progress", 0.0)) / maxf(0.001, float(task.get("need", 3.0)))
		SketchDraw.draw_progress(self, bar, ratio, _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
		Draw.text(self, Vector2(bar.end.x + 4.0, y), "%d%%" % int(ratio * 100.0), StickTokens.FONT_TINY,
				StickTokens.ACCENT, CHIP_H)
	# ⑤ 职能提示（操作位左侧右对齐）：拒因 > 先放人后构筑 > 工序配方 / 产线 / 职能
	var hint := ""
	var hint_c := Color(StickTokens.TEXT_DIM, alpha)
	if not step.is_empty():
		var code := CityModel.step_state(api, org, step)
		hint = String(CityModel.STEP_STATE.get(code, code))
		hint_c = Color(CityModel.step_state_color(code), alpha)
	elif not locked.is_empty():
		hint = locked
		hint_c = Color(StickTokens.DANGER, alpha)
	elif not candidates.is_empty() and persons.is_empty() and inst.is_empty():
		var names := PackedStringArray()
		for tpl in candidates:
			names.append(String(tpl.get("name_zh", "")))
		hint = "先放人 → 可构筑 %s" % "/".join(names)
		hint_c = Color(StickTokens.ACCENT, 0.85 * alpha)
	elif not String(def.get("terrain", "")).is_empty():
		hint = "%s线" % String(def["terrain"])
	elif def.has("step") and int(def["step"]) < (org.get("steps", []) as Array).size():
		hint = Model.step_recipe((org.get("steps", []) as Array)[int(def["step"])])
	elif not String(def.get("role", "")).is_empty():
		hint = String(def["role"])
	var room := limit - x - 8.0
	if not hint.is_empty() and room >= Draw.text_w("......", StickTokens.FONT_TINY):   # 太窄不出碎字
		hint = Draw.fit(hint, room, StickTokens.FONT_TINY)
		Draw.text_r(self, limit, y, hint, StickTokens.FONT_TINY, hint_c, CHIP_H)
	# ⑥ 操作位
	if not locked.is_empty():
		return
	if not inst.is_empty():
		return   # 机构行：芯片即跳转（省出位给职能提示）
	var action_r := Rect2(Vector2(size.x - ACTION_W - 2.0, y), Vector2(ACTION_W, CHIP_H))
	if persons.is_empty():
		var why := "" if Model.idle_count(api) > 0 else "
待业池空了，无人可派"
		_action(action_r, "放人", StickTokens.ACCENT, "放最合适的待业者入岗" + why)
	else:
		_action(action_r, "收起" if selected else "操作", StickTokens.TEXT, chips_tip)


func _action(r: Rect2, label: String, color: Color, tip: String) -> void:
	var hot := _hover and r.has_point(get_local_mouse_position())
	Draw.chip(self, r, _boil.phase + 5, color, 0.24 if hot else 0.12, 0.6)
	Draw.text_c(self, r.get_center().x, r.position.y, label, StickTokens.FONT_HINT,
			Color(StickTokens.TEXT).lerp(color, 0.35), r.size.y)
	_zone(r, "action", tip)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
