extends RefCounted
## 聚落管理·组织页：组织树卡片 / 槽位人员 / 派人 / 筹建读条 / 解散。
## 只读 api 状态 + 转发玩家操作；规则在 economy/scripts/sim/sim_orgs.gd。

const POS_LABEL := {"must": "必须", "semi": "半必须", "gain": "增益"}


func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.label(parent, "组织（根组织 = 聚落；空槽点「派人」补员；有人在编后可「筹建」子组织）",
			StickKit.LabelKind.HINT)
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


func _building_name(api: Node, building_id: String) -> String:
	if building_id.is_empty():
		return ""
	for type in api.get_buildings():
		for inst in api.get_buildings()[type]:
			if String(inst.get("id", "")) == building_id:
				return String(type)
	return ""
