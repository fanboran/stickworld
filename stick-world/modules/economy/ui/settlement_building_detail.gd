extends RefCounted
## 建筑详情：剖视图（设计岗门控）+ 软装设施槽 + 加层（六环节）+ 产线配置。
##
## 点街景条上的楼块或左栏表的一行进入。剖视图见 settlement_cutaway.gd；软装逐座配置（03 §十：设备装了
## 就分走均摊工时——按需装/拆，拆卸返料）；加层＝对既有座的施工单六环节
## 「拆旧顶→接柱立架→架楼板→上层墙→楼梯→盖新顶」（裁决38），层数上限由材质定。
## 产线配置与生产页同一张厂卡（settlement_line_rows.gd）——同一份数据两处摆。
## 题下有一行状态（有话才出）：停摆写整句原因（红；歇线是决策，淡字）、在产的写运转几道——
## 玩家点开一栋红框的楼，第一眼就该看到它为什么停。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Cutaway := preload("res://modules/economy/ui/settlement_cutaway.gd")
const LineRows := preload("res://modules/economy/ui/settlement_line_rows.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Table := preload("res://modules/economy/ui/settlement_city_table.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")

## 软装行：HBoxContainer 骨架 + 成功闪光底。装 / 拆成交后被改的整行琥珀一闪再淡出，
## 与槽位行 / 右栏清单行的 flash 同观感（同为 1 → 0.35s 停留 → 0.9s 淡出），
## 只画底色不动布局——详情页正滚着看，行高跳一下会丢视线。
class SoftRow extends HBoxContainer:
	var flash: float = 0.0:
		set(value):
			flash = value
			queue_redraw()

	func focus_flash() -> void:
		flash = 1.0
		var tw := create_tween()
		tw.tween_interval(0.35)
		tw.tween_property(self, "flash", 0.0, 0.9)

	func _draw() -> void:
		if flash > 0.001:
			draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.30 * flash))
			draw_rect(Rect2(Vector2.ZERO, size), Color(StickTokens.ACCENT, 0.85 * flash), false, 1.5)

## 右栏宽：加层题行（「加层」+ 料单 249 + 入口钮 82）与六环节行（最长一句 324，正文档）都要
## 单行放下——右栏自带滚动条，去掉滚动条内宽 398 仍够。
const SIDE_W := 410.0
## 软装行状态芯片最小宽：最长的「安装中 100%」（正文字号）+ 左右内衬——各行状态列对齐
const STATUS_W := 96.0
## 软装行名称列最小宽：设备 / 陈设名最长四个字（正文字号 56）
const NAME_W := 60.0
## 软装行两步确认文案（拆卸是毁损动作：点两次确认，后果写在悬停）
const DISMANTLE_CONFIRM := "再点确认拆卸"


static func build(panel, area: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return
	var body := HBoxContainer.new()
	body.name = "DetailBody"
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	area.add_child(body)
	var left := VBoxContainer.new()
	left.name = "DetailMain"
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
	scroll.name = "DetailScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	var box := VBoxContainer.new()
	box.name = "DetailBox"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	_title(panel, box, btype, idx)
	_floor(panel, box, btype, idx)
	_soft(panel, box, btype, idx)
	_line(panel, box, btype, idx)


## 剖视图锁卡的去处：有工程队＝组织页选中它并展开「大匠」槽（空槽点一下即自动任命）；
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
	var no := idx + 1
	var head := StickKit.row(box, 8)
	head.name = "TitleRow"
	TypeFace.label(head, "%s 第 %d 座" % [String(def.get("name_zh", btype)), no], TypeFace.Kind.CARD,
			Color.TRANSPARENT, "Title")
	var mat := Chip.new(CityModel.material_name(def), CityModel.material_color(def))
	mat.name = "Mat"
	mat.tooltip_text = "材质定层：茅草棚 1 / 木板房 3 / 石头房 4 / 砖瓦房 5——本座上限 %d 层" % CityModel.floor_cap(def)
	head.add_child(mat)
	var storeys := Chip.new("", StickTokens.TEXT)
	storeys.name = "Storeys"
	head.add_child(storeys)
	panel.bind(func() -> void:
		var inst: Dictionary = api.state.building(btype, idx)
		storeys.text = "%d / %d 层" % [int(inst.get("storeys", 1)), CityModel.floor_cap(def)])
	# 题下状态行：有话才出（停摆 / 歇线 / 运转几道），居住 / 仓库 / 空座不出
	var state := TypeFace.note(box, "", Color.TRANSPARENT, "StateLine")
	panel.bind(func() -> void: _sync_state(api, btype, idx, state))
	TypeFace.button(head, "收起", func() -> void: Table.close_building(panel),
			StickKit.ButtonKind.NORMAL).name = "Close"


## 题下状态行（逐拍回填）：所驻组织报了停摆原因＝红字写整句（歇线＝库存到了目标线，是决策不是故障，淡字）；
## 有工序在产＝写运转几道（全开绿 / 开了一部分白 / 都没开红）；没有工序的楼（居住 / 仓库 / 市政厅）不出行。
static func _sync_state(api, btype: String, idx: int, line: Label) -> void:
	var inst: Dictionary = api.state.building(btype, idx)
	var why := Overview.stall_of(api, inst)
	if not why.is_empty():
		var rest := Overview.is_rest(why)
		line.text = ("歇线：%s（库存到了目标线，是决策不是故障）" if rest else "停摆：%s") % why
		line.modulate = StickTokens.TEXT_DIM if rest else StickTokens.DANGER
		line.visible = true
		return
	var s: Dictionary = Overview.building_state(api, inst)
	var steps: Array = s["steps"]
	if steps.is_empty():
		line.visible = false
		return
	var running := int(s["running"])
	line.visible = true
	if running == steps.size():
		line.text = "运转中：%d 道工序全开" % steps.size()
		line.modulate = StickTokens.SUCCESS
	elif running > 0:
		line.text = "运转 %d/%d 道，其余没开——逐道看下面的产线配置" % [running, steps.size()]
		line.modulate = StickTokens.TEXT
	else:
		line.text = "%d 道工序都没开——逐道看下面的产线配置" % steps.size()
		line.modulate = StickTokens.DANGER


## 加层：入口钮 + 六环节步进条（展开或在办时显示）。
static func _floor(panel, box: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	StickKit.separator(box)
	var head := StickKit.row(box, 6)
	head.name = "FloorHead"   # 剖视图点未建层滚到这一段（settlement_focus）
	TypeFace.label(head, "加层", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var phases: Array = CityModel.plan_of(api, "floor", btype)
	var total := CityModel.plan_total(phases)
	var bill := TypeFace.label(head, "六环节 · 料 %s · 工作量 %d" % [Model.cost_text(total["cost"]), int(float(total["vol"]))],
			TypeFace.Kind.AUX, Color.TRANSPARENT, "Bill")
	bill.tooltip_text = "拆顶期房屋无顶；时长＝工作量÷作队出力（涌现值）"
	bill.size_flags_horizontal = Control.SIZE_EXPAND_FILL   # 入口钮靠右
	var order := CityModel.floor_order_on(api, btype, idx)
	var blocked := CityModel.blocked(api, "floor", btype, "", idx)
	var open: bool = bool(panel.ui_state.get("floor_open", false)) or not order.is_empty()
	if order.is_empty():
		var btn := TypeFace.button(head, "六环节 ▾" if open else "加层 ▸", func() -> void:
			panel.ui_state["floor_open"] = not bool(panel.ui_state.get("floor_open", false))
			panel.request_refresh(), StickKit.ButtonKind.ACCENT if blocked.is_empty() else StickKit.ButtonKind.NORMAL)
		btn.name = "FloorOpen"
		btn.disabled = not blocked.is_empty()
		btn.tooltip_text = blocked if not blocked.is_empty() else "展开六环节明细后开工"
	if not open:
		return
	for i in phases.size():
		var ph: Dictionary = phases[i]
		# 六环节清单行：只读的清单行取行高下限 ROW_H（与组织页槽位行同口径），字在行内垂直居中
		var label := TypeFace.label(box, "", TypeFace.Kind.BODY, Color.TRANSPARENT, "Phase_" + String(ph.get("name", "")))
		label.custom_minimum_size.y = StickTokens.ROW_H
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		panel.bind(func() -> void:
			var code := CityModel.phase_state(api, order, phases, ph) if not order.is_empty() else "queue"
			label.text = "%s  %s · %s · 工作量 %d · 料 %s" % [String(CityModel.PHASE_STATE[code]["label"]),
					String(ph.get("name", "")), String(ph.get("trade", "")), int(float(ph.get("vol", 0.0))),
					Model.cost_text(ph.get("cost", {}))]
			label.modulate = CityModel.state_color(String(CityModel.PHASE_STATE[code]["color"]))
			label.tooltip_text = "前置：%s" % ("、".join(ph.get("deps", [])) if not (ph.get("deps", []) as Array).is_empty() else "无"))
	var actions := StickKit.row(box, 6)
	actions.name = "FloorActions"
	if order.is_empty():
		var go := TypeFace.button(actions, "开工（逐环节扣料）", func() -> void:
			panel.api.queue_floor(btype, idx)
			panel.request_refresh(), StickKit.ButtonKind.ACCENT)
		go.name = "FloorGo"
		go.disabled = not blocked.is_empty()
		go.tooltip_text = blocked
	else:
		var pct := Chip.new("", StickTokens.ACCENT)
		pct.name = "FloorPct"
		actions.add_child(pct)
		panel.bind(func() -> void:
			pct.text = "加层 %d%%" % int(100.0 * float(order.get("done", 0.0)) / maxf(1.0, float(order.get("vol", 1.0)))))
		var cancel := TypeFace.button(actions, "撤单", func() -> void:
			panel.api.cancel_build(String(order.get("id", "")))
			panel.ui_state["floor_open"] = false
			panel.request_refresh(), StickKit.ButtonKind.NORMAL)
		cancel.name = "FloorCancel"
		cancel.tooltip_text = "未开工环节全额返料；已开工的料已砌进结构不返"


## 软装设施槽：逐座装/拆（状态：已装 / 安装中 / 未装）。
static func _soft(panel, box: VBoxContainer, btype: String, idx: int) -> void:
	var api: Node = panel.api
	var def: Dictionary = CityModel.DB.get_building(btype)
	StickKit.separator(box)
	var head := StickKit.row(box, 6)
	TypeFace.label(head, "软装 · 设备与陈设", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var cells := Chip.new("", StickTokens.TEXT)
	cells.name = "Cells"
	head.add_child(cells)
	panel.bind(func() -> void:
		cells.text = "室内格 %d/%d" % [CityModel.interior_used(api, btype, idx), CityModel.interior_cap(api, btype, idx)])
	# 这一型没有软装项（市政厅 / 仓库 / 兵营）：不给「装了分走工时」的通用说明——
	# 那会让人以为下面还有可装的东西；直接说这一型不设设备，室内格由户型定
	var entries: Array = def.get("interior", []) as Array
	if entries.is_empty():
		TypeFace.note(box, "这一型不设软装设备——室内格由户型定，没有可装可拆的东西", Color.TRANSPARENT, "Note")
		return
	TypeFace.note(box, "设备装了就分走在编工人的工时——按需装/拆；拆卸全额返料，拆掉的设备对应工序停摆",
			Color.TRANSPARENT, "Note")
	var where := Overview.display_name(api, btype, idx)
	for entry in entries:
		var item := String((entry as Dictionary).get("item", ""))
		var row := SoftRow.new()
		row.add_theme_constant_override("separation", 6)
		row.name = "Soft_" + item
		box.add_child(row)
		var status := Chip.new("", StickTokens.TEXT)
		status.name = "Status"
		status.min_w = STATUS_W
		row.add_child(status)
		var name_l := TypeFace.label(row, item, TypeFace.Kind.BODY, Color.TRANSPARENT, "Name")
		name_l.custom_minimum_size = Vector2(NAME_W, 0)
		var meta := TypeFace.label(row, "占%d格 · %s" % [int((entry as Dictionary).get("w", 1)),
				Model.cost_text((entry as Dictionary).get("cost", {}))], TypeFace.Kind.AUX, Color.TRANSPARENT, "Meta")
		meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.tooltip_text = String((entry as Dictionary).get("unlock", (entry as Dictionary).get("effect", "")))
		var btn := TypeFace.button(row, "", Callable(), StickKit.ButtonKind.NORMAL)
		btn.name = "Act"
		# 按钮宽按它最长的那句文案定：两步确认换字时按钮不跳宽，名称列 / 料单列不跟着挪
		btn.custom_minimum_size.x = Draw.text_w(DISMANTLE_CONFIRM, TypeFace.BTN_FS) + (StickTokens.PAD_X + 2.0) * 2.0
		panel.bind(func() -> void: _sync_soft(api, btype, idx, item, status, btn))
		btn.pressed.connect(func() -> void:
			var result := ""
			if bool(btn.get_meta("installed", false)):
				if Model.two_step(panel, "dismantle|%s|%d|%s" % [btype, idx, item], func() -> void:
						if is_instance_valid(btn):
							btn.text = "拆卸"):
					api.dismantle(btype, idx, item)
					result = "已拆下 %s·%s：全额返料，对应工序停摆" % [where, item]
				else:
					btn.text = DISMANTLE_CONFIRM
			elif not String(btn.get_meta("order_id", "")).is_empty():
				api.cancel_build(String(btn.get_meta("order_id", "")))
			else:
				if api.install_equipment(btype, idx, item):
					result = "开工 %s·装 %s：%d 道工序逐环节扣料" % [where, item,
							CityModel.plan_of(api, "interior", btype, item).size()]
			if not result.is_empty():
				panel.notify(result, "ok")
			panel.request_refresh()
			if not result.is_empty():
				Focus.flash_soft(panel, item))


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
	var def: Dictionary = CityModel.DB.get_building(btype)
	var inst: Dictionary = api.state.building(btype, idx)
	StickKit.separator(box)
	TypeFace.label(box, "产线配置", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	if org.is_empty() or (org.get("steps", []) as Array).is_empty():
		var need := ""
		for tpl_v in CityModel.DB.all_orgs():
			if String((tpl_v as Dictionary).get("bldg", "")) == btype and not ((tpl_v as Dictionary).get("steps", []) as Array).is_empty():
				need = String((tpl_v as Dictionary).get("name_zh", ""))
		# 「软装照上面配」只在这一型真有软装项时补——市政厅 / 仓库 / 兵营上面没有可配的东西
		var soft_hint := "，软装照上面配" if not (def.get("interior", []) as Array).is_empty() else ""
		TypeFace.note(box, "本座暂无产线：%s" % ("同类组织落成或筹建后自动进驻，再逐道工序派人" % need if not need.is_empty()
				else "这一型不设工序（居住/办公/屯驻）%s" % soft_hint), Color.TRANSPARENT, "Note")
		return
	var card := SketchPanel.new()
	card.compact = true
	card.tone = SketchPanel.Tone.LIGHT
	box.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 2)
	card.add_child(inner)
	LineRows.build(panel, inner, org)
