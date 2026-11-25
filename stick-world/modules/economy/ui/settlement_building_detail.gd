extends RefCounted
## 建筑详情：剖视图（设计岗门控）+ 软装设施槽 + 加层（六环节）+ 产线配置。
##
## 点街带上的建筑块进入。剖视图见 settlement_cutaway.gd；软装逐座配置（03 §十：设备装了
## 就分走均摊工时——按需装/拆，拆卸返料）；加层＝对既有座的施工单六环节
## 「拆旧顶→接柱立架→架楼板→上层墙→楼梯→盖新顶」（裁决38），层数上限由材质定。
## 产线配置与生产页同一张厂卡（settlement_line_rows.gd）——同一份数据两处摆。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Cutaway := preload("res://modules/economy/ui/settlement_cutaway.gd")
const LineRows := preload("res://modules/economy/ui/settlement_line_rows.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")

const SIDE_W := 410.0


static func build(panel, area: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_child(body)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(left)
	var cut := Cutaway.new(panel, btype, idx)
	cut.name = "Cutaway"
	cut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cut.unlock_requested.connect(_on_unlock.bind(panel))
	left.add_child(cut)
	var right := VBoxContainer.new()
	right.name = "DetailSide"
	right.custom_minimum_size = Vector2(SIDE_W, 0)
	right.add_theme_constant_override("separation", 6)
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	_title(panel, box, btype, idx)
	_floor(panel, box, btype, idx)
	_soft(panel, box, btype, idx)
	_line(panel, box, btype, idx)


## 剖视图锁卡的去处：有工程队＝组织页选中它并展开「大匠」槽（空槽点一下即放人）；
## 没有工程队＝组织页选中根组织，「生产」槽那条线往下筹建。
static func _on_unlock(panel) -> void:
	var crew := Gate.first_crew(panel.api)
	panel.ui_state["city_menu"] = ""
	if not crew.is_empty():
		panel.select_org(crew, Gate.DESIGNER_SLOT)
	else:
		panel.select_org("o001", "生产")
	panel.set_tab("org")


static func _title(panel, box: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	var list: Array = api.state.buildings_of_type(btype)
	var no := idx + 1
	var head := StickKit.row(box, 8)
	StickKit.label(head, "%s 第 %d 座" % [String(def.get("name_zh", btype)), no], StickKit.LabelKind.SECTION)
	var mat := Chip.new(CityModel.material_name(def), CityModel.material_color(def))
	mat.tooltip_text = "材质定层：茅草棚 1 / 木板房 3 / 石头房 4 / 砖瓦房 5——本座上限 %d 层" % CityModel.floor_cap(def)
	head.add_child(mat)
	var storeys := Chip.new("", StickTokens.TEXT)
	head.add_child(storeys)
	panel.bind(func() -> void:
		var inst: Dictionary = api.state.building(btype, idx)
		storeys.text = "%d / %d 层" % [int(inst.get("storeys", 1)), CityModel.floor_cap(def)])
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	StickKit.auto_button(head, "收起", func() -> void:
		panel.selection = {"org": "", "slot": "", "building_type": "", "building_idx": -1}
		panel.ui_state["floor_open"] = false
		panel.request_refresh(), StickKit.ButtonKind.NORMAL, 24.0)


## 加层：入口钮 + 六环节步进条（展开或在办时显示）。
static func _floor(panel, box: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	StickKit.separator(box)
	var head := StickKit.row(box, 6)
	StickKit.label(head, "加层", StickKit.LabelKind.SECTION)
	var phases: Array = CityModel.plan_of(api, "floor", btype)
	var total := CityModel.plan_total(phases)
	StickKit.label(head, "六环节 · 料 %s · 工作量 %d" % [Model.cost_text(total["cost"]), int(float(total["vol"]))],
			StickKit.LabelKind.HINT).tooltip_text = "拆顶期房屋无顶；时长＝工作量÷作队出力（涌现值）"
	var order := CityModel.floor_order_on(api, btype, idx)
	var blocked := CityModel.blocked(api, "floor", btype, "", idx)
	var open: bool = bool(panel.ui_state.get("floor_open", false)) or not order.is_empty()
	if order.is_empty():
		var btn := StickKit.auto_button(head, "六环节 ▾" if open else "加层 ▸", func() -> void:
			panel.ui_state["floor_open"] = not bool(panel.ui_state.get("floor_open", false))
			panel.request_refresh(), StickKit.ButtonKind.ACCENT if blocked.is_empty() else StickKit.ButtonKind.NORMAL, 24.0)
		btn.name = "FloorOpen"
		btn.disabled = not blocked.is_empty()
		btn.tooltip_text = blocked if not blocked.is_empty() else "展开六环节明细后开工"
	if not open:
		return
	for i in phases.size():
		var ph: Dictionary = phases[i]
		var label := Label.new()
		label.add_theme_font_size_override("font_size", StickTokens.FONT_HINT)
		box.add_child(label)
		panel.bind(func() -> void:
			var code := CityModel.phase_state(api, order, phases, ph) if not order.is_empty() else "queue"
			label.text = "%s  %s · %s · 工作量 %d · 料 %s" % [String(CityModel.PHASE_STATE[code]["label"]),
					String(ph.get("name", "")), String(ph.get("trade", "")), int(float(ph.get("vol", 0.0))),
					Model.cost_text(ph.get("cost", {}))]
			label.modulate = CityModel.state_color(String(CityModel.PHASE_STATE[code]["color"]))
			label.tooltip_text = "前置：%s" % ("、".join(ph.get("deps", [])) if not (ph.get("deps", []) as Array).is_empty() else "无"))
	var actions := StickKit.row(box, 6)
	if order.is_empty():
		var go := StickKit.auto_button(actions, "开工（逐环节扣料）", func() -> void:
			panel.api.queue_floor(btype, idx)
			panel.request_refresh(), StickKit.ButtonKind.ACCENT, 26.0)
		go.name = "FloorGo"
		go.disabled = not blocked.is_empty()
		go.tooltip_text = blocked
	else:
		var pct := Chip.new("", StickTokens.ACCENT)
		actions.add_child(pct)
		panel.bind(func() -> void:
			pct.text = "加层 %d%%" % int(100.0 * float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))))
		StickKit.auto_button(actions, "撤单", func() -> void:
			panel.api.cancel_build(String(order.get("id", "")))
			panel.ui_state["floor_open"] = false
			panel.request_refresh(), StickKit.ButtonKind.NORMAL, 24.0).tooltip_text = "未开工环节全额返料；已开工的料已砌进结构不返"


## 软装设施槽：逐座装/拆（状态：已装 / 安装中 / 未装）。
static func _soft(panel, box: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	StickKit.separator(box)
	var head := StickKit.row(box, 6)
	StickKit.label(head, "软装 · 设备与陈设", StickKit.LabelKind.SECTION)
	var cells := Chip.new("", StickTokens.TEXT)
	head.add_child(cells)
	panel.bind(func() -> void:
		cells.text = "室内格 %d/%d" % [CityModel.interior_used(api, btype, idx), CityModel.interior_cap(api, btype, idx)])
	StickKit.label(box, "设备装了就分走在编工人的工时——按需装/拆；拆卸全额返料，拆掉的设备对应工序停摆",
			StickKit.LabelKind.HINT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for entry in (def.get("interior", []) as Array):
		var item := String((entry as Dictionary).get("item", ""))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row.name = "Soft_" + item
		box.add_child(row)
		var status := Chip.new("", StickTokens.TEXT)
		status.custom_minimum_size.x = 78.0
		row.add_child(status)
		var name_l := StickKit.label(row, item, StickKit.LabelKind.BODY)
		name_l.custom_minimum_size = Vector2(84, 0)
		var meta := StickKit.label(row, "占%d格 · %s" % [int((entry as Dictionary).get("w", 1)),
				Model.cost_text((entry as Dictionary).get("cost", {}))], StickKit.LabelKind.HINT)
		meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.tooltip_text = String((entry as Dictionary).get("unlock", (entry as Dictionary).get("effect", "")))
		var btn := StickKit.auto_button(row, "", Callable(), StickKit.ButtonKind.NORMAL, 24.0)
		panel.bind(func() -> void: _sync_soft(api, btype, idx, item, status, btn))
		btn.pressed.connect(func() -> void:
			if bool(btn.get_meta("installed", false)):
				if Model.two_step(panel, "dismantle|%s|%d|%s" % [btype, idx, item], func() -> void:
					if is_instance_valid(btn):
						btn.text = "拆卸"):
					api.dismantle(btype, idx, item)
					panel.request_refresh()
				else:
					btn.text = "再点确认拆（工序停摆）"
			elif not String(btn.get_meta("order_id", "")).is_empty():
				api.cancel_build(String(btn.get_meta("order_id", "")))
			else:
				api.install_equipment(btype, idx, item)
			panel.request_refresh())


## 软装行的活回填：已装 / 安装中 / 未装（可装或拒因），按钮随之换装。
static func _sync_soft(api, btype: String, idx: int, item: String, status: Control, btn: Button) -> void:
	var inst: Dictionary = api.state.building(btype, idx)
	var installed: bool = (inst.get("interior", {}) as Dictionary).has(item)
	var pending: Dictionary = CityModel.interior_orders_on(api, btype, idx).get(item, {})
	var order_id := ""
	if installed:
		status.text = "已装"
		status.tone = StickTokens.SUCCESS
		btn.text = "拆卸"
		btn.disabled = false
		btn.tooltip_text = "拆卸全额返料；拆掉的设备对应工序停摆（点两次确认）"
	elif not pending.is_empty():
		order_id = String(pending.get("id", ""))
		status.text = "安装中 %d%%" % int(100.0 * float(pending.get("done", 0.0)) / maxf(1.0, float(pending.get("vol", 1.0))))
		status.tone = StickTokens.ACCENT
		btn.text = "撤单"
		btn.disabled = false
		btn.tooltip_text = "撤单：安装是单环节，未开工全额返料"
	else:
		var why := CityModel.blocked(api, "interior", btype, item, idx)
		status.text = "未装"
		status.tone = StickTokens.TEXT_DIM
		btn.text = "安装"
		btn.disabled = not why.is_empty()
		btn.tooltip_text = why if not why.is_empty() else "安装单占室内格，装好后台设备可用"
	btn.set_meta("installed", installed)
	btn.set_meta("order_id", order_id)


## 产线配置：所驻组织的工序行（配配方与在编工人）。
static func _line(panel, box: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var inst: Dictionary = api.state.building(btype, idx)
	StickKit.separator(box)
	StickKit.label(box, "产线配置", StickKit.LabelKind.SECTION)
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	if org.is_empty() or (org.get("steps", []) as Array).is_empty():
		var need := ""
		for tpl_v in CityModel.DB.all_orgs():
			if String((tpl_v as Dictionary).get("bldg", "")) == btype and not ((tpl_v as Dictionary).get("steps", []) as Array).is_empty():
				need = String((tpl_v as Dictionary).get("name_zh", ""))
		StickKit.label(box, "本座暂无产线：%s" % ("同类组织落成或筹建后自动进驻，再逐道工序派人" % need if not need.is_empty()
				else "这一型不设工序（居住/办公/屯驻），软装照上面配"), StickKit.LabelKind.HINT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return
	var card := SketchPanel.new()
	card.compact = true
	card.tone = SketchPanel.Tone.LIGHT
	box.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 2)
	card.add_child(inner)
	LineRows.build(panel, inner, org)
