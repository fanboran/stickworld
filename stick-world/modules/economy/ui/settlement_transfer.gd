extends RefCounted
## 从已占岗位调入一人。角色、原岗与货物状态在确认时再读一次，禁止过期预览代签。
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Face := preload("res://modules/economy/ui/settlement_type.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")


static func preview(api, pid: String, destination: String, post: String) -> Dictionary:
	var p: Dictionary = api.get_person(pid)
	var target: Dictionary = api.get_org(destination)
	var slot: Dictionary = target.get("slots", {}).get(post, {})
	if p.is_empty() or p.get("soldier", false) or slot.is_empty():
		return {}
	if not String(slot.get("institution", "")).is_empty() or not Model.req_locked(api, target, post).is_empty():
		return {}
	if slot.def.get("homog", false) and slot.persons.size() >= Model.slot_cap(api, target, post):
		return {}
	var origin := String(p.get("org_id", ""))
	var old := String(p.get("slot", ""))
	if origin.is_empty() or (origin == destination and old == post) or old == "市长":
		return {}
	var org: Dictionary = api.get_org(origin)
	var source: Dictionary = org.get("slots", {}).get(old, {})
	if not source.get("persons", []).has(pid) or not Model.task_on(api, origin, old).is_empty():
		return {}
	var job: Dictionary = api.state.haul_jobs.get(pid, {})
	return {"id": pid, "origin": origin, "old": old, "destination": destination, "post": post,
			"last": source.persons.size() == 1, "goods": job.get("goods", ""),
			"source": job.get("source", ""), "amount": float(job.get("amount", 0))}


static func confirm(api, shown: Dictionary) -> bool:
	if shown.is_empty() or preview(api, shown.id, shown.destination, shown.post) != shown:
		return false
	return api.put_person(shown.destination, shown.post, shown.id)


static func build(panel, bar: VBoxContainer, org_id: String, post: String) -> void:
	var api: Node = panel.api
	var pick := Face.option(bar, 0.0)
	pick.name = "TransferPick"
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.add_item("从其他岗位调入")
	for p in api.get_people():
		var move := preview(api, p.id, org_id, post)
		if move.is_empty():
			continue
		var org: Dictionary = api.get_org(move.origin)
		pick.add_item("%s · %s / %s" % [p.name, org.name, move.old])
		pick.set_item_metadata(pick.item_count - 1, p.id)
	if pick.item_count <= 1:
		pick.hide()
		return
	var details := Face.note(bar, "", StickTokens.DANGER, "TransferCost")
	var submit := Face.button(bar, "确认改派", func() -> void:
		var shown: Dictionary = details.get_meta("shown", {})
		if confirm(api, shown):
			panel.notify("%s → %s" % [api.get_person(shown.id).name, post], "ok")
			Focus.flash_slot(panel, org_id, post)
		else:
			panel.notify("岗位或运单已变")
		pick.select(0)
		details.remove_meta("shown")
		details.hide()
		bar.get_node("TransferSubmit").hide()
		panel.request_refresh())
	submit.name = "TransferSubmit"
	details.hide()
	submit.hide()
	pick.item_selected.connect(func(index: int) -> void:
		var move := {}
		if index > 0:
			move = preview(api, String(pick.get_item_metadata(index)), org_id, post)
		submit.visible = not move.is_empty()
		details.visible = submit.visible
		details.set_meta("shown", move)
		if not move.is_empty():
			var cost := "%s%s" % [move.old, "将空岗" if move.last else " −1"]
			if move.amount > 0:
				cost += " · 退回%s × %s" % [Model.DB.goods_name(move.goods), String.num(move.amount, 2)]
			elif not move.goods.is_empty():
				cost += " · 取消取货"
			details.text = cost)
