extends RefCounted
## 组织页右栏：未选组织＝待业名册；选中组织＝它的控制面板。
##
## 控制面板（01 §5.3 各组织专属的运行操作所在地）：简介 / 所驻建筑与设备 / 指令面板
## （设置循环钮）/ 构筑候选（父组织面板下达筹建任务）。
## 候选的禁用态与 SimOrgs 的校验同序（settlement_model.candidate_blocked）；拒因写在
## 按钮下方一行（红字，放不下就换行）——不藏在悬停里，空 section 不出题。已入驻机构的槽
## 不出筹建钮（没有可筹建的），给一句去处。
## 栏宽 SIDE_W：按钮「筹建 生产局」（15 号字约 112）与钮旁整句拒因上下两行排——
## 336 的栏减去卡片内衬 32 还剩 304，最长的设置钮「训练目标：属性·cmd」约 150 放得下。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const PersonRow := preload("res://modules/economy/ui/settlement_person_row.gd")

const SIDE_W := 336.0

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


## 右栏 = 一张浅底卡（内容撑高）外套滚动区：名册或控制面板再长也滚得到底。
static func build(panel, parent: Control) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Side"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(SIDE_W, 0)
	parent.add_child(scroll)
	var card := SketchPanel.new()
	card.name = "SideCard"
	card.tone = SketchPanel.Tone.LIGHT
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(card)
	var side := VBoxContainer.new()
	side.name = "SideBox"
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override("separation", 10)
	card.add_child(side)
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
	TypeFace.label(head, "待业名册", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var count := Chip.new("", StickTokens.TEXT)
	head.add_child(count)
	TypeFace.note(side, "点组织页的空槽＝自动挑最合适的任命：会本组织手艺优先，对应属性次之")
	var empty := TypeFace.label(side, "待业池空了——要人先从别的槽撤下，或等移民来投", TypeFace.Kind.AUX,
			StickTokens.DANGER, "Note")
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
	TypeFace.label(head, String(org.get("name", "")), TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	TypeFace.button(head, "收起", func() -> void: panel.select_org(""), StickKit.ButtonKind.NORMAL)
	TypeFace.note(side, Model.candidate_desc(tpl))
	# 所驻建筑与设备（设备解锁看本组织所驻那座，不蹭全城）
	var bid := String(org.get("building_id", ""))
	if bid.is_empty():
		var need := String(tpl.get("bldg", ""))
		if not need.is_empty():
			TypeFace.note(side, "未驻建筑：缺%s——可先运转，建成落成后自动进驻" % String(
					Model.DB.get_building(need).get("name_zh", need)), StickTokens.DANGER)
	else:
		var inst: Dictionary = api.state.building_by_id(bid)
		var def: Dictionary = Model.DB.get_building(String(inst.get("type", "")))
		var equip := PackedStringArray()
		for entry in (def.get("interior", []) as Array):
			equip.append(("已装 " if (inst.get("interior", {}) as Dictionary).has(String(entry.get("item", ""))) else "")
					+ String(entry.get("item", "")))
		TypeFace.note(side, "驻%s：%s" % [String(def.get("name_zh", "")),
				" / ".join(equip) if not equip.is_empty() else "无设备"])
	_build_settings(panel, side, org_id, org)
	# 构筑候选：逐槽列出（先任命后构筑——空槽候选禁用并示因）
	var shown := false
	for fn in (org.get("slots", {}) as Dictionary):
		var slot_name := String(fn)
		var candidates: Array = api.get_slot_candidates(slot_name)
		if candidates.is_empty():
			continue
		if not shown:
			StickKit.separator(side)
			TypeFace.label(side, "构筑", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
			shown = true
		_candidates(panel, side, org, slot_name, candidates)


## 构筑候选：候选按槽名给出（构筑树的选择题）。每个候选两行——钮在上，拒因 / 成编制口径
## （红字 / 淡字）在钮下换行排，全文另有悬停。
static func _candidates(panel, side: VBoxContainer, org: Dictionary, slot_name: String,
		candidates: Array) -> void:
	var api: Node = panel.api
	var org_id := String(org.get("id", ""))
	var row := StickKit.row(side, 6)
	TypeFace.label(row, "「%s」槽" % slot_name, TypeFace.Kind.BODY, Color.TRANSPARENT, "Name")
	var slot: Dictionary = (org.get("slots", {}) as Dictionary).get(slot_name, {})
	if not String(slot.get("institution", "")).is_empty():
		TypeFace.note(row, "已入驻机构——点卡里的机构芯片排岗", StickTokens.TEXT_DIM)
		return
	var who := Gate.slot_who(api, org, slot_name)
	TypeFace.label(row, "空槽" if who.is_empty() else who, TypeFace.Kind.AUX,
			StickTokens.TEXT_FAINT if who.is_empty() else StickTokens.TEXT_DIM)
	for tpl in candidates:
		var tpl_id := String(tpl.get("id", ""))
		var blocked := Model.candidate_blocked(api, org, slot_name, tpl)
		var item := VBoxContainer.new()
		item.add_theme_constant_override("separation", 2)
		side.add_child(item)
		var btn := TypeFace.button(item, "筹建 " + String(tpl.get("name_zh", tpl_id)),
				func() -> void:
					api.start_org_task(org_id, slot_name, tpl_id)
					panel.request_refresh())
		btn.name = "SideBuild_%s_%s_%s" % [org_id, slot_name, tpl_id]
		btn.disabled = not blocked.is_empty()
		var why := TypeFace.note(item, _short_blocked(api, tpl, blocked),
				StickTokens.DANGER if not blocked.is_empty() else StickTokens.TEXT_DIM, "Why")
		var tip := Model.candidate_desc(tpl)
		if not blocked.is_empty():
			tip += "\n" + blocked
		else:
			tip += "\n读条 3 时成编制：在编首位者转任主管，余者回待业"
		var warning := Model.candidate_warning(api, tpl)
		if not warning.is_empty() and blocked.is_empty():
			tip += "\n" + warning
		btn.tooltip_text = tip
		why.tooltip_text = tip


## 钮下的短句：能建＝成编制口径；建不了给短拒因——先任命 / 缺哪几样料 / 其余照原文
## （全文在悬停）。
static func _short_blocked(api, tpl: Dictionary, blocked: String) -> String:
	if blocked.is_empty():
		return "读条 3 时成编制"
	if blocked.begins_with("先任命"):
		return "先任命 · 在编者转任主管"
	if blocked.begins_with("资源不足"):
		var lack: String = Model.shortage_text(api, (tpl.get("cost", {}) as Dictionary).get("goods", {}))
		if not lack.is_empty():
			return lack
	return blocked


## 指令面板：按已有 settings 键渲染循环按钮（点一下换下一档）；训练营受训组织单列。
static func _build_settings(panel, side: VBoxContainer, org_id: String, org: Dictionary) -> void:
	var api: Node = panel.api
	var settings: Dictionary = org.get("settings", {})
	var keys: Array = []
	for key in settings:
		var k := String(key)
		if k == "库存目标" and not FACTORY_TEMPLATES.has(String(org.get("template", ""))):
			continue
		if (SETTING_CHOICES.get(k, []) as Array).is_empty():
			continue
		keys.append(k)
	if String(org.get("template", "")) == "training_camp":
		keys.append("受训组织")
	if keys.is_empty():
		return   # 这类组织没有运行选项：不出空题
	StickKit.separator(side)
	TypeFace.label(side, "指令面板", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	for key in keys:
		var k := String(key)
		if k == "受训组织":
			_trainee_picker(panel, side, org_id, settings)
			continue
		var choices: Array = SETTING_CHOICES.get(k, [])
		var btn := TypeFace.button(side, "", Callable(), StickKit.ButtonKind.NORMAL)
		btn.tooltip_text = String(SETTING_TIPS.get(k, ""))
		btn.pressed.connect(func() -> void:
			var idx := choices.find(String(settings.get(k, "")))
			api.set_setting(org_id, k, String(choices[(idx + 1) % choices.size()]) if idx >= 0 else String(choices[0]))
			panel.request_refresh())
		panel.bind(func() -> void: btn.text = "%s：%s" % [k, Model.setting_of(org, k, choices)])


## 训练营·受训组织：循环切换到下一只组织（整只编制开过来受训）。
static func _trainee_picker(panel, side: VBoxContainer, org_id: String, settings: Dictionary) -> void:
	var api: Node = panel.api
	var btn := TypeFace.button(side, "", Callable(), StickKit.ButtonKind.NORMAL)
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
