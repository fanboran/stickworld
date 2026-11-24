extends RefCounted
## 组织页右栏：未选组织＝待业名册；选中组织＝它的控制面板。
##
## 控制面板（01 §5.3 各组织专属的运行操作所在地）：简介 / 所驻建筑与设备 / 指令面板
## （设置循环钮）/ 构筑候选（父组织面板下达筹建任务，拒因挂在按钮禁用态上）。
## 候选的禁用态与 SimOrgs 的校验同序（settlement_model.candidate_blocked）。

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const PersonRow := preload("res://modules/economy/ui/settlement_person_row.gd")

const SIDE_W := 340.0

## 组织指令设置（01 §5.3；sim 的 ORG_PANELS 选项回铸）
const SETTING_CHOICES := {
	"兵役制度": ["动员兵役", "常备兵役"],
	"自动扩建": ["关", "开"],
	"载具": ["人力搬运", "手推车"],
	"装卸规则": ["均匀分运", "大宗优先"],
	"运输计划": ["均匀", "偏重原木", "偏重铁矿", "偏重农作物"],
	"出材偏好": ["优先木材", "优先木板"],
	"锻打原料": ["铁水优先", "铁锭优先"],
	"库存目标": ["不限", "满20", "满40", "满80", "满160"],
	"训练目标": ["属性·str", "属性·int", "属性·agi", "属性·cft", "属性·cmd",
		"技能·木工", "技能·锻造", "技能·制药", "技能·冶炼", "技能·识字"],
}
const SETTING_TIPS := {
	"兵役制度": "动员兵役＝耕战一体，动员时产率减半；常备兵役＝职业兵，动员不减产",
	"自动扩建": "开＝仓库近满且无在办建造单时自动排队再建一座（保底不压主线）",
	"载具": "手推车 1.8/人时、人力 1.2/人时——一队一车按队占编，库中需有车（木器坊出品）",
	"装卸规则": "均匀分运＝各场地按堆量比例；大宗优先＝先清最大堆",
	"运输计划": "被偏重线运力翻倍——调度在岗才生效（排单是调度的活）",
	"出材偏好": "两道工序工时 2:1 分流",
	"锻打原料": "厂内自炼铁水，或直接吃库存铁锭",
	"库存目标": "产物达标记线整坊歇线，降库存自动复工",
	"训练目标": "属性 +1（钳 0~10）或全员习得技能；改目标清进度",
}
const FACTORY_TEMPLATES := ["sawmill_shop", "smithy_shop", "alchemy_shop", "woodcraft_shop", "smelter_shop"]


static func build(panel, parent: Control) -> void:
	var side := VBoxContainer.new()
	side.name = "Side"
	side.custom_minimum_size = Vector2(SIDE_W, 0)
	side.add_theme_constant_override("separation", 8)
	parent.add_child(side)
	var api: Node = panel.api
	var org: Dictionary = api.get_org(String(panel.selection["org"])) \
			if not String(panel.selection["org"]).is_empty() else {}
	if org.is_empty():
		_roster(panel, side)
	else:
		_control(panel, side, org)


static func _roster(panel, side: VBoxContainer) -> void:
	var api: Node = panel.api
	var idles: Array = api.state.idle_people()
	var head := StickKit.row(side, 8)
	StickKit.label(head, "待业名册", StickKit.LabelKind.SECTION)
	var count := Chip.new("", StickTokens.TEXT)
	head.add_child(count)
	var hint := StickKit.label(side, "点组织页的空槽＝自动挑最合适的入岗：会本组织手艺优先，对应属性次之",
			StickKit.LabelKind.HINT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var empty := StickKit.label(side, "待业池空了——要人先从别的槽撤，或等移民来投", StickKit.LabelKind.HINT)
	panel.bind(func() -> void:
		count.text = "%d 人" % api.state.idle_people().size()
		empty.visible = api.state.idle_people().size() == 0)
	for p in idles:
		var row := PersonRow.new(panel, p)
		row.name = "Idle_" + String(p.get("id", ""))
		side.add_child(row)


static func _control(panel, side: VBoxContainer, org: Dictionary) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var tpl: Dictionary = Model.DB.get_org(String(org.get("template", "")))
	var head := StickKit.row(side, 8)
	StickKit.label(head, String(org.get("name", "")), StickKit.LabelKind.SECTION)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	StickKit.auto_button(head, "收起", func() -> void: panel.select_org(""), StickKit.ButtonKind.NORMAL, 24.0)
	var desc := StickKit.label(side, Model.candidate_desc(tpl), StickKit.LabelKind.HINT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 所驻建筑与设备（设备解锁看本组织所驻那座，不蹭全城）
	var bid := String(org.get("building_id", ""))
	if bid.is_empty():
		var need := String(tpl.get("bldg", ""))
		if not need.is_empty():
			var miss := StickKit.label(side, "未驻建筑：缺%s——可先运转，建成落成后自动进驻" % String(
					Model.DB.get_building(need).get("name_zh", need)), StickKit.LabelKind.HINT)
			miss.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		var inst: Dictionary = api.state.building_by_id(bid)
		var def: Dictionary = Model.DB.get_building(String(inst.get("type", "")))
		var equip := PackedStringArray()
		for entry in (def.get("interior", []) as Array):
			equip.append(("已装 " if (inst.get("interior", {}) as Dictionary).has(String(entry.get("item", ""))) else "")
					+ String(entry.get("item", "")))
		var bl := StickKit.label(side, "驻%s：%s" % [String(def.get("name_zh", "")),
				" / ".join(equip) if not equip.is_empty() else "无设备"], StickKit.LabelKind.HINT)
		bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_settings(panel, side, org_id, org)
	# 构筑候选：逐槽列出（先放人后构筑——空槽候选禁用并示因）
	var shown := false
	for fn in (org.get("slots", {}) as Dictionary):
		var slot_name := String(fn)
		var candidates: Array = api.get_slot_candidates(slot_name)
		if candidates.is_empty():
			continue
		if not shown:
			StickKit.separator(side)
			StickKit.label(side, "构筑", StickKit.LabelKind.SECTION)
			shown = true
		_candidates(panel, side, org, slot_name, candidates)


## 构筑候选：候选按槽名给出（构筑树的选择题）；拒因挂禁用态（悬停见）。
static func _candidates(panel, side: VBoxContainer, org: Dictionary, slot_name: String,
		candidates: Array) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var row := StickKit.row(side, 6)
	StickKit.label(row, "「%s」槽" % slot_name, StickKit.LabelKind.BODY)
	var chip := Chip.new(Gate.slot_who(api, org, slot_name), StickTokens.TEXT)
	row.add_child(chip)
	for tpl in candidates:
		var tpl_id := String(tpl.get("id", ""))
		var blocked := Model.candidate_blocked(api, org, slot_name, tpl)
		var btn := StickKit.auto_button(side, "筹建 " + String(tpl.get("name_zh", tpl_id)),
				func() -> void:
					api.start_org_task(org_id, slot_name, tpl_id)
					panel.request_refresh(),
				StickKit.ButtonKind.ACCENT if blocked.is_empty() else StickKit.ButtonKind.NORMAL, 26.0)
		btn.name = "SideBuild_%s_%s_%s" % [org_id, slot_name, tpl_id]
		btn.disabled = not blocked.is_empty()
		var tip := Model.candidate_desc(tpl)
		if not blocked.is_empty():
			tip += "\n" + blocked
		else:
			tip += "\n读条 3 时成编制：在编首位者转任主管，余者回待业"
		var warning := Model.candidate_warning(api, tpl)
		if not warning.is_empty() and blocked.is_empty():
			tip += "\n" + warning
		btn.tooltip_text = tip


## 指令面板：按已有 settings 键渲染循环按钮（点一下换下一档）；训练营受训组织单列。
static func _build_settings(panel, side: VBoxContainer, org_id: String, org: Dictionary) -> void:
	var api: Node = panel.api
	StickKit.separator(side)
	StickKit.label(side, "指令面板", StickKit.LabelKind.SECTION)
	var settings: Dictionary = org.get("settings", {})
	for key in settings:
		var k := String(key)
		if k == "库存目标" and not FACTORY_TEMPLATES.has(String(org.get("template", ""))):
			continue
		var choices: Array = SETTING_CHOICES.get(k, [])
		if choices.is_empty():
			continue
		var btn := StickKit.auto_button(side, "", Callable(), StickKit.ButtonKind.NORMAL, 24.0)
		btn.tooltip_text = String(SETTING_TIPS.get(k, ""))
		btn.pressed.connect(func() -> void:
			var idx := choices.find(String(settings.get(k, "")))
			api.set_setting(org_id, k, String(choices[(idx + 1) % choices.size()]) if idx >= 0 else String(choices[0]))
			panel.request_refresh())
		panel.bind(func() -> void: btn.text = "%s：%s" % [k, String(settings.get(k, ""))])
	if String(org.get("template", "")) == "training_camp":
		_trainee_picker(panel, side, org_id, settings)


## 训练营·受训组织：循环切换到下一只组织（整只编制开过来受训）。
static func _trainee_picker(panel, side: VBoxContainer, org_id: String, settings: Dictionary) -> void:
	var api: Node = panel.api
	var btn := StickKit.auto_button(side, "", Callable(), StickKit.ButtonKind.NORMAL, 24.0)
	btn.tooltip_text = "整只编制组织开过来受训（受训层级不高于训练营 +1）；换目标清进度"
	btn.pressed.connect(func() -> void:
		var ids: Array = []
		for oid in api.get_order():
			if String(oid) != org_id:
				ids.append(String(oid))
		if ids.is_empty():
			return
		var idx := ids.find(String(settings.get("受训组织", "")))
		api.set_setting(org_id, "受训组织", String(ids[(idx + 1) % ids.size()]) if idx >= 0 else String(ids[0]))
		panel.request_refresh())
	panel.bind(func() -> void:
		var selected := String(settings.get("受训组织", ""))
		btn.text = "受训组织：" + ("未选" if selected.is_empty()
				else String(api.get_org(selected).get("name", selected))))
