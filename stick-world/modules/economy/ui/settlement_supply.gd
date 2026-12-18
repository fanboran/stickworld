extends RefCounted
## 本地工坊的补料操作。运输单只在相应岗位已解锁时展示，情报快照另走呈报链。
const City := preload("res://modules/economy/ui/settlement_city_model.gd")
const Logistics := preload("res://modules/economy/scripts/sim/sim_logistics.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Face := preload("res://modules/economy/ui/settlement_type.gd")


static func build(panel, box: VBoxContainer, org_id: String) -> void:
	# 同一工坊可同时锯解与刨光，按货物复用独立的图文组，窄卡片整组折行。
	var outputs := HFlowContainer.new()
	outputs.name = "Output_" + org_id
	outputs.add_theme_constant_override("h_separation", 16)
	box.add_child(outputs)
	Face.label(outputs, "产出 / 时", Face.Kind.BODY, StickTokens.SUCCESS)
	var labels := {}
	panel.bind(func() -> void:
		var rates: Dictionary = panel.api.state.factory_activity.get(org_id, {}).get("rates", {})
		outputs.visible = not rates.is_empty()
		for good in labels:
			labels[good].get_parent().visible = rates.has(good)
		for good in rates:
			if not labels.has(good):
				var group := Face.row(outputs, "", 26.0)
				var icon := Face.goods_icon(group, good)
				icon.visible = icon.texture != null
				labels[good] = Face.label(group, "", Face.Kind.BODY, StickTokens.SUCCESS)
			labels[good].text = "%s +%s" % [Logistics.goods_name(good), String.num(rates[good], 2)])
	var row := Face.row(box, "Supply_" + org_id)
	var material := Face.goods_icon(row)
	var label := Face.label(row, "", Face.Kind.BODY, StickTokens.DANGER, "Shortage")
	var button := Face.button(row, "", func() -> void:
		# 只执行玩家刚才看到的动作。信号先到、活绑定尚未刷新时不误派下一岗。
		var shown: Dictionary = row.get_meta("shown", {})
		var current := inspect(panel.api, org_id)
		if not current.is_empty() and shown == current:
			_apply(panel, current)
		else:
			panel.request_refresh())
	button.name = "SupplyAction"
	panel.bind(func() -> void:
		var info := inspect(panel.api, org_id)
		row.visible = not info.is_empty()
		row.set_meta("shown", info)
		Face.set_goods_icon(material, info.get("goods", ""))
		material.visible = material.texture != null
		if info.is_empty():
			return
		label.text = "%s · %s" % [Logistics.goods_name(info.goods), info.status]
		label.modulate = StickTokens.TEXT if info.caption == "追踪" else StickTokens.DANGER
		button.text = info.caption
		button.visible = not button.text.is_empty())


static func _apply(panel, info: Dictionary) -> void:
	match info.action:
		"assign":
			var ok: bool = panel.api.put_best(info.org, info.slot)
			panel.notify(info.slot + "已派" if ok else "派工失败", "ok" if ok else "warn")
		"intake":
			panel.api.set_intake(info.goods, true)
			panel.notify(Logistics.goods_name(info.goods) + " · 收货开", "ok")
		"org":
			panel.select_org(info.org, info.slot)
			return
		"track":
			panel.set_tab("haul")
			return
	panel.request_refresh()


static func inspect(api, org_id: String) -> Dictionary:
	var org: Dictionary = api.get_org(org_id)
	for step in org.get("steps", []):
		if City.step_state(api, org, step) != "no_input":
			continue
		# 只跟进有产地的原料。下游缺半成品不能通过从产地调货解决。
		for good in step.get("in_city", {}):
			if api.state.stock(good) >= 0.001:
				continue
			for key in api.get_buffers():
				if String(key).get_slice("|", 1) == good:
					return _route(api, good, float(api.get_buffers()[key]))
	return {}


static func _route(api, good: String, amount: float) -> Dictionary:
	var team := ""
	var keeper := false
	var carrier := false
	for oid in api.get_order():
		var slots: Dictionary = api.get_org(oid).get("slots", {})
		keeper = keeper or Logistics.keeper_staffed(api.state, slots)
		if slots.has("搬运"):
			if team.is_empty():
				team = oid
			carrier = carrier or not slots["搬运"].get("persons", []).is_empty()
	if team.is_empty():
		return _info(good, "缺运输队", "运输编制", "org", Gate.ROOT_ORG_ID, "运输")
	if not keeper:
		return _staff(api, good, team, "库管")
	if not Gate.tab_state(api, "haul").unlocked:
		return _info(good, "运输未接管", "运输编制", "org", Gate.ROOT_ORG_ID, "运输")
	var moving := 0.0
	var pickup := false
	for job in api.get_haul_jobs().values():
		if job.goods == good:
			moving += float(job.amount)
			pickup = pickup or job.phase == "pickup"
	var cat := String(Model.DB.category_of(good))
	if Logistics._warehouse(api.state, cat).is_empty() or api.state.category_room(cat) <= 0.001:
		return _info(good, "无可用库位", "查库", "track")
	if moving > 0:
		return _info(good, "在途 %s" % String.num(moving, 2), "追踪", "track")
	if not api.get_intake().get(good, true):
		return _info(good, "停收", "开启收货", "intake")
	if pickup:
		return _info(good, "取货中", "追踪", "track")
	if amount <= 0.001:
		var bureau: Dictionary = api.state.first_org_of_template("production_bureau")
		if bureau.is_empty():
			return _info(good, "产地空", "生产编制", "org", Gate.ROOT_ORG_ID, "生产")
		return _info(good, "产地空", "采集编制", "org", bureau.id, "采集")
	if not carrier:
		return _staff(api, good, team, "搬运")
	return _info(good, "待调度", "运输队", "org", team, "搬运")


static func _staff(api, good: String, team: String, slot: String) -> Dictionary:
	var post: Dictionary = api.get_org(team).slots.get(slot, {})
	if post.is_empty() or not String(post.get("institution", "")).is_empty() or Model.idle_count(api) == 0:
		return _info(good, "缺" + slot, "调配", "org", team, slot)
	return _info(good, "缺" + slot, "派" + slot, "assign", team, slot)


static func _info(goods: String, status: String, caption: String, action: String,
		org: String = "", slot: String = "") -> Dictionary:
	return {"goods": goods, "status": status, "caption": caption, "action": action,
			"org": org, "slot": slot}
