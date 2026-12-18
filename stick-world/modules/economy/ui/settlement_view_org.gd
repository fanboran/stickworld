extends RefCounted
## 聚落面板·组织页：组织分列卡片（槽位板）+ 右栏（选中组织的控制面板 / 待业名册）。
##
## 分列照模拟台 OrgCols：列＝嵌套深度，列无标题，列内按父卡槽序排列，不做连线；
## 卡内一行一槽（settlement_slot_row.gd）。构筑＝父组织卡内该槽的操作条下达筹建
## 任务（裁决48）：先任命后构筑（裁决47，设计档称「先放人后构筑」），首位在编者筹建成
## 编制后转任新组织主管。
## 右栏（settlement_org_side.gd）：未选组织＝待业名册，选中后＝该组织的控制面板。
## 操作条在卡片列宽内流式排布：下拉独占一行，撤下 / 筹建按钮窄了就换行——选中槽不撑宽
## 所在列（相邻列不跳位）。

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Transfer := preload("res://modules/economy/ui/settlement_transfer.gd")
const Row := preload("res://modules/economy/ui/settlement_slot_row.gd")
const Head := preload("res://modules/economy/ui/settlement_org_head.gd")
const Side := preload("res://modules/economy/ui/settlement_org_side.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")

## 列宽上限：再宽卡片就散（一行一槽的板子不需要更宽）
const COL_MAX := 320.0
## 列宽下限：首行「▌★四字岗位名 3/4 …… [调配]」按新字号要 188（内衬 8 + 类属位 12 + ★ 16 +
## 名 56 + 计数 24 + 三处间隙 30 + 操作位 48），取 216 给状态文案留一个短句的余位；
## 列数多到放不下就横向滚动（OrgScroll），不缩字。
const COL_MIN := 216.0
## 列间：竖线两侧各 8 的 separation
const COL_SEP := 8
## 列间占位（列宽自适应公式用）= 两侧 separation + 竖线最小宽 2
const COL_GAP := COL_SEP * 2.0 + 2.0
## 操作条按钮内衬宽（SketchButton：PAD_X + 2，左右各一）
const BTN_PAD_W := (StickTokens.PAD_X + 2) * 2.0


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var body := HBoxContainer.new()
	body.name = "OrgBody"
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
	cols.name = "Cols"
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", COL_SEP)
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
		col.name = "Col%d" % ci
		col.add_theme_constant_override("separation", 12)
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
	var org_id := String(org.get("id", ""))
	var sel_org := String(panel.selection["org"]) == org_id
	var card := SketchPanel.new()
	card.name = "Card_" + org_id
	card.compact = true
	card.tone = SketchPanel.Tone.LIGHT
	if sel_org:
		card.outline_override = StickTokens.ACCENT
	col.add_child(card)
	var box := VBoxContainer.new()
	box.name = "CardBox"
	box.add_theme_constant_override("separation", 4)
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


## 点槽位行：空槽＝自动任命；有人＝展开/收起操作条；机构＝跳到那张卡。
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
	if (slot.get("persons", []) as Array).is_empty() and Model.idle_count(api) > 0:
		if api.put_best(org_id, slot_name):
			panel.notify("已任命「%s」到「%s」" % [_appointee(api, org_id, slot_name), slot_name], "ok")
		panel.select_org(org_id, slot_name)
		Focus.flash_slot(panel, org_id, slot_name)
		return
	if String(panel.selection["org"]) == org_id and String(panel.selection["slot"]) == slot_name:
		panel.select_org(org_id, "")
	else:
		panel.select_org(org_id, slot_name)


## 槽位操作条（选中槽位时展开）：点名任命 / 撤下 / 筹建候选。
static func _build_ops(panel, box: VBoxContainer, org: Dictionary, slot_name: String) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var slot: Dictionary = (org.get("slots", {}) as Dictionary).get(slot_name, {})
	var def: Dictionary = slot.get("def", {})
	var persons: Array = slot.get("persons", [])
	var bar := VBoxContainer.new()
	bar.name = "Ops_%s_%s" % [org_id, slot_name]
	bar.add_theme_constant_override("separation", 6)
	box.add_child(bar)
	if not String(slot.get("institution", "")).is_empty():
		TypeFace.note(bar, "机构入驻即履职：点机构芯片跳到那张卡，在它的卡里排岗")
		return
	var idles: Array = api.state.idle_people()
	var full := bool(def.get("homog", false)) and persons.size() >= Model.slot_cap(api, org, slot_name)
	# 手动任命（点名）：下拉独占一行、撑满列宽——整句「点名任命…（N 待业）」放得进最窄的列
	var pick := TypeFace.option(bar, 0.0)
	pick.name = "Pick"
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.add_item("坑位已满" if full else ("点名任命（%d 待业）" % idles.size() if not idles.is_empty() else "无待业者"))
	for p in idles:
		var skills: Array = p.get("skills", [])
		pick.add_item("%s·会%s" % [String(p.get("name", "村民")), "/".join(skills)] if not skills.is_empty()
				else "%s·无手艺" % String(p.get("name", "村民")))
		pick.set_item_metadata(pick.item_count - 1, String(p.get("id", "")))
	pick.disabled = full or idles.is_empty()
	# 置灰的两因各写各的悬停（为什么灰、等什么）：坑位满了要撤人，没待业者要么撤人要么等移民
	pick.tooltip_text = "坑位已满：先撤下一位再派人" if full else (
			"无待业者，可改派在岗者" if idles.is_empty()
			else "点名任命：从待业者里挑一位进这个槽")
	pick.item_selected.connect(func(index: int) -> void:
		var pid := String(pick.get_item_metadata(index))
		pick.select(0)
		if not pid.is_empty():
			if api.put_person(org_id, slot_name, pid):
				var who := String(api.get_person(pid).get("name", "村民"))
				panel.notify("已任命「%s」到「%s」" % [who, slot_name], "ok")
				Focus.flash_slot(panel, org_id, slot_name)
			panel.request_refresh())
	if not full:
		Transfer.build(panel, bar, org_id, slot_name)
	# 撤下 / 筹建候选：流式排布，列窄就换行
	var flow := HFlowContainer.new()
	flow.name = "Flow"
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	bar.add_child(flow)
	# 撤下：有筹建在办时撤走经办人＝作废，两步确认
	if not persons.is_empty():
		var task := Model.task_on(api, org_id, slot_name)
		var pull := TypeFace.danger_button(flow, "撤下", Callable())
		pull.name = "Pull"
		# 危险钮宽度按它最长的那句文案定：两步确认换字时按钮不跳宽
		pull.custom_minimum_size.x = _btn_w("再点确认作废" if not task.is_empty() else "再点确认撤下")
		pull.tooltip_text = "撤走全部在编者回待业"
		if not task.is_empty():
			pull.text = "撤下·作废筹建"
			pull.tooltip_text = "撤走全部在编者回待业。本槽有筹建在办：经办人离岗＝任务作废"
		pull.pressed.connect(func() -> void:
			var had_task := not task.is_empty()
			var leaving: int = (slot.get("persons", []) as Array).size()
			if Model.two_step(panel, "pull|%s|%s" % [org_id, slot_name],
					func() -> void:
						if is_instance_valid(pull):
							pull.text = "撤下·作废筹建" if not task.is_empty() else "撤下"):
				api.pull_persons(org_id, slot_name)
				panel.selection = {"org": org_id, "slot": "", "building_type": "", "building_idx": -1}
				panel.notify("已撤下「%s」%d 人回待业%s" % [slot_name, leaving,
						"，筹建作废" if had_task else ""], "ok")
				panel.request_refresh()
				Focus.flash_slot(panel, org_id, slot_name)
			else:
				pull.text = "再点确认作废" if not task.is_empty() else "再点确认撤下")
	# 筹建候选：候选按槽名给出＝构筑树的选择题（可不断递归）
	var candidates: Array = api.get_slot_candidates(slot_name)
	if candidates.is_empty() and String(def.get("role", "")).is_empty():
		_hint(bar, "此槽直派人员")
	for tpl in candidates:
		var tpl_id := String(tpl.get("id", ""))
		var blocked := Model.candidate_blocked(api, org, slot_name, tpl)
		var btn := TypeFace.button(flow, "筹建 " + String(tpl.get("name_zh", tpl_id)), func() -> void:
			api.start_org_task(org_id, slot_name, tpl_id)
			panel.request_refresh())
		btn.name = "Build_%s_%s_%s" % [org_id, slot_name, tpl_id]
		btn.disabled = not blocked.is_empty()
		var tip := String(Model.candidate_desc(tpl)) + "\n" + (blocked if not blocked.is_empty()
				else "读条 3 时成编制：在编首位者转任新组织主管，余者回待业")
		var warning := Model.candidate_warning(api, tpl)
		if not warning.is_empty() and blocked.is_empty():
			tip += "\n" + warning
		btn.tooltip_text = tip


## put_best 不返回挑了谁：读回刚写入槽末位的人名，提示才写得成「已任命 张三」。
## 读不到（理论上刚放进去了）退「村民」，不空着。
static func _appointee(api, org_id: String, slot_name: String) -> String:
	var persons: Array = (api.state.org(org_id).get("slots", {}) as Dictionary).get(slot_name, {}).get("persons", [])
	if persons.is_empty():
		return "村民"
	return String(api.get_person(String(persons[persons.size() - 1])).get("name", "村民"))


## 按钮文案的宽度（文字 + 左右内衬）：给定宽时用
static func _btn_w(text: String, size: int = TypeFace.DANGER_FS) -> float:
	return Draw.text_w(text, size) + BTN_PAD_W


## 操作条里的小字提示：不换行（流式容器里换行标签的最小宽是 0，会被压没）
static func _hint(parent: Control, text: String) -> void:
	TypeFace.label(parent, text, TypeFace.Kind.AUX)
