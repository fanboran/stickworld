extends Control
## 槽位行（单控件整行自绘，一到两行）：
##
##   首行  ▌★岗位名 1/2 ······················ 状态文案 [任命 / 调配 / 收起]
##   次行  状态文案 · 人员名 / 入驻机构 / 设备·半成品 / 筹建读条 · 职能要点
##
## 显示什么、显示在哪一行由 settlement_row_state.gd 判（纯读，单测直测）：状态文案整句
## 放得进首行余位就上首行，放不下挪次行行首——窄列不出「先…」这种截断碎字。
## 排字纪律：行里放不下的说明文字（职能 / 配方）不画，全文在悬停；芯片放不下就不出，
## 不用省略号裁字（放不下 → 减密度，不截字）。
## 本文件只管画与交互。交互（裁决48）：空槽点行＝自动任命（SimOrgs.put_best；设计档称
## 「放人」）；有人点行＝展开操作条（点名任命 / 撤下 / 筹建）；机构芯片点＝跳卡。
## 先任命后构筑（裁决47）：空槽不出筹建入口，候选按钮的禁用态与拒因在操作条里
## （settlement_view_org.gd）。
## 配色（settlement_type.gd）：岗位名 / 人名 / 操作位浅灰白；类属＝行首内容色细条；
## ★ 主管岗琥珀；状态红＝缺、绿＝在编运转；筹建读条琥珀。
## 行内元素多且逐拍变值——一个控件画整行，节点少、不重建。

signal row_pressed(org_id: String, slot_name: String)
signal action_pressed(org_id: String, slot_name: String)
signal org_jump(org_id: String)

const RowState := preload("res://modules/economy/ui/settlement_row_state.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")

## 首行高 / 次行高 / 左右内边距 / 芯片高（与 RowState 同一组常量，取值理由见那边）
const H1 := RowState.H1
const H2 := RowState.H2
const PAD_X := RowState.PAD_X
const CHIP_H := RowState.CHIP_H
## 芯片左右内衬 / 芯片间距
const CHIP_PAD := 8.0
const CHIP_GAP := 5.0
## 说明要点与前一枚芯片的额外间隔（5 + 7 = 12：读作另一段文字，不读成芯片的一部分）
const GIST_GAP := 7.0
## 筹建读条宽（芯片与百分比之外的那一段）
const BAR_W := 40.0
## 行内状态图形半径（随字号档提一档）
const GLYPH_R := 4.0

var panel: Control = null
var org: Dictionary = {}
var slot_name := ""
var selected := false
## 定位高亮强度（1 = 刚被剖视图点中，随时间淡出；只影响行底色，不动布局）
var flash: float = 0.0:
	set(value):
		flash = value
		queue_redraw()
## 工序槽行（产线配置用）：对应 org.steps 下标；-1 = 普通职能槽行
var step_index := -1

var _hover := false
## 命中区 [{rect, kind, tip, tip_id}]：kind = chip / org / task / action
var _zones: Array = []
var _boil := SketchBoil.new()   # boiling 相位（种子+节拍公共件，_draw 读 _boil.phase）


func _init(p: Control, o: Dictionary, fn: String, step: int = -1) -> void:
	panel = p
	org = o
	slot_name = fn
	step_index = step
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, H1)


func _ready() -> void:
	_boil.reset()
	panel.bind(_sync_size)
	resized.connect(_sync_size)
	_sync_size()


func _process(delta: float) -> void:
	if is_visible_in_tree() and _boil.tick(delta):
		queue_redraw()


## 行高随次行有无走（列宽变、状态文案变都重判；不变不动，免得容器反复排版）
func _sync_size() -> void:
	var h := H1 + (H2 if RowState.needs_second(panel.api, org, slot_name, step_index, size.x) else 0.0)
	if not is_equal_approx(custom_minimum_size.y, h):
		custom_minimum_size.y = h
	queue_redraw()


## 点行（工装/测试与鼠标同路）：空槽任命，有人展开操作。
func activate() -> void:
	row_pressed.emit(String(org.get("id", "")), slot_name)


## 短促高亮（剖视图点设备定位到这一行）：先亮住让视线移过来，再淡出；不占布局、不改选中态。
func focus_flash() -> void:
	flash = 1.0
	var tw := create_tween()
	tw.tween_interval(0.35)
	tw.tween_property(self, "flash", 0.0, 0.9)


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
	var api: Node = panel.api
	var def: Dictionary = Model.slot_def(org, slot_name)
	var lines: PackedStringArray = []
	var state := RowState.state(api, org, slot_name, step_index)
	if not String(state.get("text", "")).is_empty():
		lines.append(String(state["text"]))
	var who := Gate.slot_who(api, org, slot_name)
	if not who.is_empty():
		lines.append("在编：" + who)
	var task := Model.task_on(api, String(org.get("id", "")), slot_name)
	if not task.is_empty():
		lines.append("筹建还剩 %s" % Model.hours_label(Model.task_remaining(task)))
	if not String(def.get("role", "")).is_empty():
		lines.append(String(def["role"]))
	if not Model.req_locked(api, org, slot_name).is_empty():
		lines.append("（组织无建筑仍可基础运转）")
	if bool(def.get("lead", false)):
		lines.append("主管岗：在此岗的人兼任主管，自己也干活")
	if bool(def.get("homog", false)):
		lines.append("坑位上限 %d" % Model.slot_cap(api, org, slot_name))
	lines.append("岗位类属：%s（行首细条）" % String(Model.POS_LABEL.get(String(def.get("pos", "gain")), "增益")))
	return "\n".join(lines)


func _zone_at(pos: Vector2) -> Dictionary:
	for i in range(_zones.size() - 1, -1, -1):
		if (_zones[i]["rect"] as Rect2).has_point(pos):
			return _zones[i]
	return {}


func _zone(r: Rect2, kind: String, tip: String = "", tip_id: String = "") -> void:
	_zones.append({"rect": r, "kind": kind, "tip": tip, "tip_id": tip_id})


## 画一枚正文芯片并登记命中区；返回芯片宽度。放不进 limit（缺省 = 行右内缘）就不画、返回 0。
## 中性色＝细白描边，语义色＝同色垫底。
func _put_chip(pos: Vector2, label: String, color: Color, kind: String, tip: String = "",
		tip_id: String = "", limit: float = -1.0) -> float:
	var w := Draw.text_w(label, Draw.FS_BODY) + CHIP_PAD * 2.0
	var room := size.x - PAD_X if limit < 0.0 else limit
	if pos.x + w > room:
		return 0.0
	var r := Rect2(pos, Vector2(w, CHIP_H))
	var style := TypeFace.chip_style(color)
	Draw.chip(self, r, _boil.phase + int(pos.x), color, style.x, style.y)
	var ink := StickTokens.TEXT if style.x < 0.1 else color
	Draw.text(self, pos + Vector2(CHIP_PAD, 0.0), label, Draw.FS_BODY, ink, CHIP_H)
	_zone(r, kind, tip, tip_id)
	return w


func _draw() -> void:
	_zones.clear()
	var api: Node = panel.api
	var slot := RowState.slot(org, slot_name)
	if slot.is_empty():
		return
	var def: Dictionary = slot.get("def", {})
	var persons: Array = slot.get("persons", [])
	var inst := String(slot.get("institution", ""))
	var task := Model.task_on(api, String(org.get("id", "")), slot_name)
	var alpha := 0.45 if not Model.req_locked(api, org, slot_name).is_empty() else 1.0
	var first := RowState.first_line(api, org, slot_name, size.x)
	var state := RowState.state(api, org, slot_name, step_index)
	# 行底：选中琥珀 / 悬停白
	if selected:
		draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.12))
	elif _hover:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 1.0, 0.06))
	if flash > 0.001:
		draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.30 * flash))
		draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.85 * flash), false, 1.5)
	# ── 首行：类属细条 → ★ → 岗位名 → 在编数 → 状态文案 ──
	var name_x := float(first["name_x"])
	draw_rect(Rect2(Vector2(PAD_X, 10.0), Vector2(3.0, H1 - 20.0)),
			Color(Model.pos_color(String(def.get("pos", "gain"))), alpha))
	if bool(def.get("lead", false)):
		Draw.glyph_star(self, Vector2(PAD_X + 18.0, H1 * 0.5), 6.0, Color(StickTokens.ACCENT, alpha), _boil.phase)
	Draw.text(self, Vector2(name_x, 0.0), slot_name, Draw.FS_BODY, Color(StickTokens.TEXT, alpha), H1)
	var count := RowState.count_text(api, org, slot_name)
	if not count.is_empty():
		Draw.text(self, Vector2(float(first["x"]) - Draw.text_w(count, Draw.FS_AUX) - RowState.GAP, 0.0), count,
				Draw.FS_AUX, Color(StickTokens.TEXT_DIM, alpha), H1)
	# 状态文案：整句放得下上首行，否则挪次行行首
	if RowState.state_first(state, first):
		Draw.text_r(self, float(first["limit"]), 0.0, String(state["text"]), Draw.FS_AUX,
				Color(state["color"], alpha), H1)
	# ── 次行：状态文案 · 人员 / 机构 / 设备·半成品 / 筹建读条 · 职能要点 ──
	if RowState.needs_second(api, org, slot_name, step_index, size.x):
		var x2 := PAD_X + 12.0
		var limit2 := size.x - PAD_X
		if RowState.state_deferred(state, first) and Draw.fits(String(state["text"]), limit2 - x2, Draw.FS_AUX):
			Draw.text(self, Vector2(x2, H1), String(state["text"]), Draw.FS_AUX, Color(state["color"], alpha), H2)
			x2 += Draw.text_w(String(state["text"]), Draw.FS_AUX) + RowState.GAP
		var has_task := not task.is_empty()
		var chip_limit := limit2
		if has_task:
			chip_limit -= _task_reserve(task) + RowState.GAP   # 读条靠右，人员 / 设备只占到它左侧
		if not inst.is_empty():
			var child: Dictionary = api.get_org(inst)
			var cname := String(child.get("name", inst))
			x2 += _put_chip(Vector2(x2, H1 + (H2 - CHIP_H) * 0.5), cname + " ›", StickTokens.TEXT, "org",
					"入驻机构：点芯片跳到「%s」那张卡排岗" % cname, inst, chip_limit) + CHIP_GAP
		elif not persons.is_empty():
			x2 = _draw_persons(x2, persons, chip_limit)
		var step := RowState.step_of(org, step_index)
		if not step.is_empty():
			x2 = _draw_step(Vector2(x2, H1), step, chip_limit, alpha)
		if has_task:
			_draw_task(Vector2(x2, H1), task, limit2)
			x2 = limit2
		# 说明要点（职能 / 配方）：只留一句话（首个分句），还有位才出；全文在悬停。
		# 与前面的芯片隔开 GIST_GAP——贴着排会读成芯片的一部分
		var role := String(def.get("role", ""))
		if not step.is_empty():
			role = Model.step_recipe(step)
		var gist := Draw.gist(role)
		if Draw.fits(gist, limit2 - x2 - GIST_GAP, Draw.FS_AUX):
			Draw.text(self, Vector2(x2 + GIST_GAP, H1), gist, Draw.FS_AUX, Color(StickTokens.TEXT_FAINT, alpha), H2)
	# ── 操作位（锁槽与机构行不出）：空槽＝任命，有人＝调配（展开操作条），已展开＝收起 ──
	if not bool(first["show_action"]):
		return
	var action_r: Rect2 = first["action"]
	if persons.is_empty():
		var why := "\n待业池空了，无人可派" if Model.idle_count(api) == 0 else ""
		_action(action_r, "任命", "任命最合适的待业者入岗（会本组织手艺优先，对应属性次之）" + why)
	else:
		_action(action_r, "收起" if selected else "调配", "点开这一槽的操作：点名任命 / 撤下 / 筹建")


## 次行的人员芯片（同名聚合）；放不下的并成「+n」。返回推进后的 x。
func _draw_persons(x: float, persons: Array, chip_limit: float) -> float:
	var chips: Array = Model.person_chips(panel.api, persons)
	var more := 0
	var y := H1 + (H2 - CHIP_H) * 0.5
	for i in chips.size():
		var c: Dictionary = chips[i]
		var w2 := _put_chip(Vector2(x, y), String(c["label"]), StickTokens.TEXT, "chip", String(c["tip"]),
				"", chip_limit)
		if w2 <= 0.0:
			more = chips.size() - i
			break
		x += w2 + CHIP_GAP
	if more > 0:
		x += _put_chip(Vector2(x, y), "+%d" % more, StickTokens.TEXT_DIM, "chip",
				"还有 %d 人（点行点名）" % more, "", chip_limit) + CHIP_GAP
	return x


## 工序行的次行内容：设备在位与否 + 本道产出的厂内半成品。返回推进后的 x。
func _draw_step(pos: Vector2, step: Dictionary, limit: float, alpha: float) -> float:
	var api: Node = panel.api
	var y := pos.y + (H2 - CHIP_H) * 0.5
	var equip := String(step.get("equip", ""))
	var has_equip: bool = api.state.org_equip(org, equip)
	var x := pos.x
	# 对勾 / 叉 + 设备芯片是一个整体：芯片放不下就都不出（悬停仍见设备与配方）
	var chip_label := equip if has_equip else "缺" + equip
	var tip := "设备已装在本组织所驻那座" if has_equip else \
			"缺设备：这道工序没开工的机器——去软装里装「%s」" % equip
	var w := _chip_w(chip_label)
	if x + 13.0 + w > limit:
		return x
	if has_equip:
		Draw.glyph_check(self, Vector2(x + 6.0, y + CHIP_H * 0.5), GLYPH_R, Color(StickTokens.SUCCESS, alpha))
	else:
		Draw.glyph_cross(self, Vector2(x + 6.0, y + CHIP_H * 0.5), GLYPH_R, Color(StickTokens.DANGER, alpha))
	x += _put_chip(Vector2(x + 13.0, y), chip_label, StickTokens.TEXT if has_equip else StickTokens.DANGER,
			"chip", tip, "", limit) + 13.0 + CHIP_GAP
	var wip_id := String(step.get("wip", ""))
	if not wip_id.is_empty():
		var wip: Dictionary = api.get_wip().get(String(org.get("id", "")), {})
		var amount := float(wip.get(wip_id, 0.0))
		if amount > 0.01:
			x += _put_chip(Vector2(x, y), "%s %.1f" % [Model.wip_name(wip_id), amount],
					StickTokens.DANGER if amount >= 18.0 else StickTokens.TEXT, "chip",
					"厂内半成品（不出厂）：堆到 20 本道满料停机——下道堵料或设备断链", "", limit) + CHIP_GAP
	return minf(x, limit)


## 筹建读条整条要占的宽（芯片 + 读条 + 百分比）：次行其它内容只排到它左侧。
func _task_reserve(task: Dictionary) -> float:
	var tname := String(Model.DB.get_org(String(task.get("template", ""))).get("name_zh", ""))
	return _chip_w("筹建 %s" % tname) + 6.0 + BAR_W + 6.0 + Draw.text_w("100%", Draw.FS_AUX)


func _chip_w(label: String) -> float:
	return Draw.text_w(label, Draw.FS_BODY) + CHIP_PAD * 2.0


## 筹建读条（裁决48）：芯片 + 读条 + 百分比，靠次行右端。窄列整条放不下时读条让位，
## 只留芯片与百分比（数字优先）。悬停给剩余时长——读条每拍按游戏时间推进，剩余＝need − progress。
func _draw_task(pos: Vector2, task: Dictionary, limit: float) -> void:
	var y := pos.y + (H2 - CHIP_H) * 0.5
	var tname := String(Model.DB.get_org(String(task.get("template", ""))).get("name_zh", ""))
	var label := "筹建 %s" % tname
	var ratio := float(task.get("progress", 0.0)) / maxf(0.001, float(task.get("need", 3.0)))
	var pct := "%d%%" % int(ratio * 100.0)
	var pct_w := Draw.text_w(pct, Draw.FS_AUX)
	var tip := "筹建读条：经办人读条 %d 时成编制，完成转任新组织主管\n还剩 %s\n撤走经办人＝任务作废" % [
			int(round(float(task.get("need", 3.0)))), Model.hours_label(Model.task_remaining(task))]
	var chip_w := _chip_w(label)
	var bar_w := BAR_W if pos.x + chip_w + 12.0 + BAR_W + pct_w <= limit else 0.0
	var bar := Rect2(Vector2(limit - pct_w - 6.0 - bar_w, pos.y + H2 * 0.5 - 3.0), Vector2(bar_w, 6.0))
	_put_chip(Vector2(maxf(pos.x, bar.position.x - 6.0 - chip_w), y), label, StickTokens.ACCENT, "task", tip,
			"", limit)
	if bar_w > 0.0:
		SketchDraw.draw_progress(self, bar, ratio, _boil.phase, StickTokens.ACCENT, StickTokens.GROOVE_BG)
		_zone(Rect2(Vector2(bar.position.x - 2.0, y), Vector2(bar_w + 4.0, CHIP_H)), "task", tip)
	Draw.text(self, Vector2(bar.end.x + 6.0, pos.y), pct, Draw.FS_AUX, StickTokens.ACCENT, H2)
	_zone(Rect2(Vector2(bar.end.x + 4.0, y), Vector2(pct_w + 4.0, CHIP_H)), "task", tip)


func _action(r: Rect2, label: String, tip: String) -> void:
	var hot := _hover and r.has_point(get_local_mouse_position())
	if hot:
		Draw.chip(self, r, _boil.phase + 5, StickTokens.ACCENT, 0.9, 0.0)
		Draw.text_c(self, r.get_center().x, r.position.y, label, Draw.FS_BODY, StickTokens.ACCENT_TEXT, r.size.y)
	else:
		Draw.chip(self, r, _boil.phase + 5, StickTokens.TEXT, 0.07, 0.32)
		Draw.text_c(self, r.get_center().x, r.position.y, label, Draw.FS_BODY, StickTokens.TEXT, r.size.y)
	_zone(r, "action", tip)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_ENTER or what == NOTIFICATION_MOUSE_EXIT:
		_hover = what == NOTIFICATION_MOUSE_ENTER
		queue_redraw()
