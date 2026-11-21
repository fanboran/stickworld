extends RefCounted
## 聚落管理·组织页：组织树卡片 / 槽位人员 / 派人 / 筹建读条 / 解散。
## 只读 api 状态 + 转发玩家操作；规则在 economy/scripts/sim/sim_orgs.gd。

const POS_LABEL := {"must": "必须", "semi": "半必须", "gain": "增益"}
const DB := preload("res://modules/economy/scripts/economy_db.gd")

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
const FACTORY_TEMPLATES := ["sawmill_shop", "smithy_shop", "alchemy_shop", "woodcraft_shop", "smelter_shop"]


func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.label(parent, "组织（根组织 = 聚落；空槽点「派人」补员；有人在编后可「筹建」子组织）",
			StickKit.LabelKind.HINT)
	var next_hint := _next_hint(api)
	if not next_hint.is_empty():
		StickKit.label(parent, "下一步：" + next_hint, StickKit.LabelKind.BODY)
	for oid_v in api.get_order():
		var oid := String(oid_v)
		var org: Dictionary = api.get_org(oid)
		if org.is_empty():
			continue
		_build_org_card(panel, parent, oid, org)
	if not api.get_build_orders().is_empty():
		StickKit.separator(parent)
		StickKit.label(parent, "施工/安装队列", StickKit.LabelKind.SECTION)


func _build_org_card(panel, parent: VBoxContainer, oid: String, org: Dictionary) -> void:
	var api: Node = panel.api
	var card := StickKit.panel(parent)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	card.add_child(box)
	var head := StickKit.row(box, 8)
	StickKit.label(head, String(org.get("name", "")), StickKit.LabelKind.SECTION)
	var bldg_name := _building_name(api, String(org.get("building_id", "")))
	if not bldg_name.is_empty():
		StickKit.label(head, "驻 " + bldg_name, StickKit.LabelKind.HINT)
	var stall := String(api.get_stall_info(oid))
	if not stall.is_empty():
		StickKit.label(head, "⏸ " + stall, StickKit.LabelKind.HINT)
	if oid != "o001":
		StickKit.auto_button(head, "解散", func() -> void: api.disband_org(oid), StickKit.ButtonKind.NORMAL, 26.0)
	_build_settings(api, box, oid, org)
	var slots: Dictionary = org.get("slots", {})
	for fn_v in slots:
		var fn := String(fn_v)
		var slot: Dictionary = slots[fn]
		var def: Dictionary = slot.get("def", {})
		var row := StickKit.row(box, 6)
		var pos := String(POS_LABEL.get(String(def.get("pos", "gain")), ""))
		var lead := "★" if bool(def.get("lead", false)) else ""
		var label_text := "%s%s「%s」" % [lead, pos, fn]
		StickKit.label(row, label_text, StickKit.LabelKind.BODY).custom_minimum_size = Vector2(150, 0)
		var persons: Array = slot.get("persons", [])
		var inst_id := String(slot.get("institution", ""))
		if not inst_id.is_empty():
			var child: Dictionary = api.get_org(inst_id)
			StickKit.label(row, "机构：" + String(child.get("name", inst_id)), StickKit.LabelKind.HINT)
			continue
		if persons.is_empty():
			StickKit.label(row, "空槽", StickKit.LabelKind.HINT)
			StickKit.auto_button(row, "派人", func() -> void: api.put_best(oid, fn), StickKit.ButtonKind.NORMAL, 24.0)
			continue
		var names: Array = []
		for pid in persons:
			var p: Dictionary = api.get_person(String(pid))
			names.append(String(p.get("name", "?")))
		StickKit.label(row, "、".join(names), StickKit.LabelKind.HINT)
		StickKit.auto_button(row, "撤岗", func() -> void: api.pull_persons(oid, fn), StickKit.ButtonKind.NORMAL, 24.0)
		# 筹建候选：槽名匹配 host 的模板（组织树即构筑树）
		for tpl in api.get_slot_candidates(fn):
			var tpl_id := String(tpl.get("id", ""))
			var tpl_name := String(tpl.get("name_zh", tpl_id))
			StickKit.auto_button(row, "筹建 " + tpl_name,
					func() -> void: api.start_org_task(oid, fn, tpl_id),
					StickKit.ButtonKind.NORMAL, 24.0)


## 组织指令设置：按已有 settings 键渲染循环按钮（训练营的受训组织单独取 org 列表）。
func _build_settings(api: Node, parent: VBoxContainer, oid: String, org: Dictionary) -> void:
	var settings: Dictionary = org.get("settings", {})
	var row: HBoxContainer = null
	for key in settings:
		if String(key) == "库存目标" and not FACTORY_TEMPLATES.has(String(org.get("template", ""))):
			continue
		if row == null:
			row = StickKit.row(parent, 6)
		var choices: Array = SETTING_CHOICES.get(String(key), [])
		if choices.is_empty():
			continue
		var current := String(settings[key])
		var next := _next_choice(choices, current)
		StickKit.auto_button(row, "%s：%s" % [key, current],
				func() -> void: api.set_setting(oid, String(key), next),
				StickKit.ButtonKind.NORMAL, 24.0)
	# 训练营：受训组织选择（空串 = 未选）
	if String(org.get("template", "")) == "training_camp":
		if row == null:
			row = StickKit.row(parent, 6)
		var selected := String(settings.get("受训组织", ""))
		var label := "受训组织：未选"
		if not selected.is_empty():
			var target: Dictionary = api.get_org(selected)
			label = "受训组织：%s" % String(target.get("name", selected))
		StickKit.auto_button(row, label, func() -> void:
			var ids: Array = []
			for oid2 in api.get_order():
				if String(oid2) != oid:
					ids.append(String(oid2))
			if ids.is_empty():
				return
			var idx := ids.find(selected)
			var next_id := String(ids[(idx + 1) % ids.size()]) if idx >= 0 else String(ids[0])
			api.set_setting(oid, "受训组织", next_id)
		, StickKit.ButtonKind.NORMAL, 24.0)


func _next_choice(choices: Array, current: String) -> String:
	var idx := choices.find(current)
	if idx < 0:
		return String(choices[0])
	return String(choices[(idx + 1) % choices.size()])


## 开局引导：按当前组织树给出最小下一步（不替代 O1 目标链，只防玩家无头苍蝇）。
func _next_hint(api: Node) -> String:
	if api.state.building("town_hall", 0).is_empty():
		return "先点上方「建立聚落」——拿到市政厅/仓库与自举本金，再搭生产线"
	if api.state.first_org_of_template("production_bureau").is_empty():
		return "根组织「生产」槽派人，再筹建生产局（采集/建造/制造三线）"
	if api.state.first_org_of_template("lumber_team").is_empty():
		return "生产局→采集→采集中心→伐木槽派人→筹建伐木队（原木来源）"
	if api.state.first_org_of_template("sawmill_shop").is_empty():
		return "生产局→制造→制造中心→锯木槽派人→筹建锯木坊（木材/木板）"
	var saw: Dictionary = api.state.first_org_of_template("sawmill_shop")
	if String(saw.get("building_id", "")).is_empty():
		return "建筑页建一座锯木坊，落成后自动接纳锯木坊组织"
	if not api.state.org_equip(saw, "锯架"):
		return "建筑页给锯木坊装「锯架」，再给锯解槽派人"
	return ""


func _building_name(api: Node, building_id: String) -> String:
	if building_id.is_empty():
		return ""
	for type in api.get_buildings():
		for inst in api.get_buildings()[type]:
			if String(inst.get("id", "")) == building_id:
				return String(DB.get_building(String(type)).get("name_zh", type))
	return ""
