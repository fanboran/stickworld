extends RefCounted
## 聚落面板·组织页：组织分列卡片（槽位板）+ 右栏（选中组织的控制面板 / 待业名册）。
##
## 分列照模拟台 OrgCols：列＝嵌套深度，列无标题，列内按父卡槽序排列，不做连线；
## 卡内一行一槽（settlement_slot_row.gd）。构筑＝父组织卡内该槽的操作条下达筹建
## 任务（裁决48）：先放人后构筑，首位在编者筹建成编制后转任新组织主管（裁决47）。
## 右栏（settlement_org_side.gd）：未选组织＝待业名册，选中后＝该组织的控制面板。

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Row := preload("res://modules/economy/ui/settlement_slot_row.gd")
const Head := preload("res://modules/economy/ui/settlement_org_head.gd")
const Side := preload("res://modules/economy/ui/settlement_org_side.gd")

const COL_MAX := 300.0
const COL_MIN := 176.0
## 列间：竖线 8 + 两侧间距各 8
const COL_GAP := 24.0


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL   # 分栏撑满页面区，各栏自管滚动
	parent.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.name = "OrgScroll"
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	body.add_child(scroll)
	var cols := HBoxContainer.new()
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 8)
	scroll.add_child(cols)
	var columns: Array = Model.org_columns(api)
	var col_nodes: Array = []
	for ci in columns.size():
		if ci > 0:
			var sep := SketchSeparator.new()
			sep.direction = SketchSeparator.Dir.VERTICAL
			sep.size_flags_vertical = Control.SIZE_EXPAND_FILL
			cols.add_child(sep)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		cols.add_child(col)
		col_nodes.append(col)
		for org in columns[ci]:
			_build_card(panel, col, org)
	# 列宽随可用宽自适应（首帧布局后才知可用宽，故挂 resized）：窄到下限则横向滚动
	var fit := func() -> void:
		var n := maxf(1.0, float(col_nodes.size()))
		var w := clampf((scroll.size.x - COL_GAP * (n - 1.0) - 4.0) / n, COL_MIN, COL_MAX)
		for col in col_nodes:
			(col as Control).custom_minimum_size.x = w
	fit.call()
	scroll.resized.connect(fit)
	Side.build(panel, body)


static func _build_card(panel, col: VBoxContainer, org: Dictionary) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var sel_org := String(panel.selection["org"]) == org_id
	var card := SketchPanel.new()
	card.compact = true
	card.tone = SketchPanel.Tone.LIGHT
	if sel_org:
		card.outline_override = StickTokens.ACCENT
	col.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)
	var head := Head.new(panel, org)
	head.name = "Head_" + org_id
	head.selected = sel_org and String(panel.selection["slot"]).is_empty()
	head.head_pressed.connect(func(id: String) -> void: panel.select_org(id))
	box.add_child(head)
	for fn in (org.get("slots", {}) as Dictionary):
		var slot_name := String(fn)
		var row := Row.new(panel, org, slot_name)
		row.name = "Slot_%s_%s" % [org_id, slot_name]
		row.selected = sel_org and String(panel.selection["slot"]) == slot_name
		row.row_pressed.connect(_on_row.bind(panel))
		row.action_pressed.connect(_on_row.bind(panel))
		row.org_jump.connect(func(id: String) -> void: panel.select_org(id))
		box.add_child(row)
		if row.selected:
			_build_ops(panel, box, org, slot_name)


## 点槽位行：空槽＝自动放人；有人＝展开/收起操作条；机构＝跳到那张卡。
static func _on_row(org_id: String, slot_name: String, panel) -> void:
	var api: Node = panel.api
	var org: Dictionary = api.get_org(org_id)
	var slot: Dictionary = (org.get("slots", {}) as Dictionary).get(slot_name, {})
	if slot.is_empty():
		return
	var locked := Model.req_locked(api, org, slot_name)
	if not locked.is_empty():
		panel.notify("「%s」槽被禁：%s（组织无建筑仍可基础运转）" % [slot_name, locked], "warn")
		return
	if not String(slot.get("institution", "")).is_empty():
		panel.select_org(org_id, "")
		return
	if (slot.get("persons", []) as Array).is_empty():
		if Model.idle_count(api) == 0:
			panel.notify("无待业者可派——先从别的槽撤人，或等移民来投", "bad")
			return
		api.put_best(org_id, slot_name)
		panel.select_org(org_id, slot_name)
		return
	if String(panel.selection["org"]) == org_id and String(panel.selection["slot"]) == slot_name:
		panel.select_org(org_id, "")
	else:
		panel.select_org(org_id, slot_name)


## 槽位操作条（选中槽位时展开）：派人 / 撤岗 / 筹建候选。
static func _build_ops(panel, box: VBoxContainer, org: Dictionary, slot_name: String) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var slot: Dictionary = (org.get("slots", {}) as Dictionary).get(slot_name, {})
	var def: Dictionary = slot.get("def", {})
	var persons: Array = slot.get("persons", [])
	var bar := HBoxContainer.new()
	bar.name = "Ops_%s_%s" % [org_id, slot_name]
	bar.add_theme_constant_override("separation", 6)
	box.add_child(bar)
	var idles: Array = api.state.idle_people()
	if not String(slot.get("institution", "")).is_empty():
		_hint(bar, "机构入驻即履职：点机构芯片跳到那张卡，在它的卡里排岗")
		return
	var full := bool(def.get("homog", false)) and persons.size() >= Model.slot_cap(api, org, slot_name)
	# 手动派人（点名）
	var pick := SketchOptionButton.new()
	pick.custom_minimum_size = Vector2(150, 24)
	pick.add_item("坑位已满" if full else ("点名派入…（%d 待业）" % idles.size() if not idles.is_empty() else "无待业者"))
	for p in idles:
		var skills: Array = p.get("skills", [])
		pick.add_item("%s·会%s" % [String(p.get("name", "村民")), "/".join(skills)] if not skills.is_empty()
				else "%s·无手艺" % String(p.get("name", "村民")))
		pick.set_item_metadata(pick.item_count - 1, String(p.get("id", "")))
	pick.disabled = full or idles.is_empty()
	pick.item_selected.connect(func(index: int) -> void:
		var pid := String(pick.get_item_metadata(index))
		pick.select(0)
		if not pid.is_empty():
			api.put_person(org_id, slot_name, pid)
			panel.request_refresh())
	bar.add_child(pick)
	# 撤岗：有筹建在办时撤走经办人＝作废，两步确认
	if not persons.is_empty():
		var task := Model.task_on(api, org_id, slot_name)
		var pull := StickKit.auto_button(bar, "撤岗", Callable(), StickKit.ButtonKind.NORMAL, 24.0)
		if not task.is_empty():
			pull.text = "撤岗·作废筹建"
			pull.tooltip_text = "撤走全部在编者回待业。本槽有筹建在办：经办人离岗＝任务作废"
		else:
			pull.tooltip_text = "撤走全部在编者回待业"
		pull.pressed.connect(func() -> void:
			if Model.two_step(panel, "pull|%s|%s" % [org_id, slot_name],
					func() -> void:
						if is_instance_valid(pull):
							pull.text = "撤岗·作废筹建" if not task.is_empty() else "撤岗"):
				api.pull_persons(org_id, slot_name)
				panel.selection = {"org": org_id, "slot": "", "building_type": "", "building_idx": -1}
				panel.request_refresh()
			else:
						pull.text = "再点确认作废" if not task.is_empty() else "再点确认撤岗")
	# 筹建候选：候选按槽名给出＝构筑树的选择题（可不断递归）
	var candidates: Array = api.get_slot_candidates(slot_name)
	if candidates.is_empty():
		if String(def.get("role", "")).is_empty():
			_hint(bar, "此槽直派人员")
	for tpl in candidates:
		var tpl_id := String(tpl.get("id", ""))
		var blocked := Model.candidate_blocked(api, org, slot_name, tpl)
		var btn := StickKit.auto_button(bar, "筹建 " + String(tpl.get("name_zh", tpl_id)), func() -> void:
			api.start_org_task(org_id, slot_name, tpl_id)
			panel.request_refresh(),
				StickKit.ButtonKind.ACCENT if blocked.is_empty() else StickKit.ButtonKind.NORMAL, 24.0)
		btn.name = "Build_%s_%s_%s" % [org_id, slot_name, tpl_id]
		btn.disabled = not blocked.is_empty()
		var tip := String(Model.candidate_desc(tpl)) + "\n" + (blocked if not blocked.is_empty()
				else "读条 3 时成编制：在编首位者转任新组织主管，余者回待业")
		var warning := Model.candidate_warning(api, tpl)
		if not warning.is_empty() and blocked.is_empty():
			tip += "\n" + warning
		btn.tooltip_text = tip


static func _hint(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", StickTokens.FONT_HINT)
	l.modulate = StickTokens.TEXT_DIM
	parent.add_child(l)
