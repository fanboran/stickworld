extends RefCounted
## 聚落管理·建筑页：城市一排（按座）、软装设备安装、加层、扩建菜单、施工队列。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Construction := preload("res://modules/economy/scripts/sim/sim_construction.gd")


func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.label(parent, "城市一排：市政厅居中，向两翼扩建；每座独立软装/设备", StickKit.LabelKind.HINT)
	_build_city_row(api, parent)
	_build_build_menu(api, parent)
	_build_queue(api, parent)


func _build_city_row(api: Node, parent: VBoxContainer) -> void:
	var layout: Dictionary = api.get_city_layout()
	var entries: Array = []
	for e in layout.get("left", []):
		entries.append(e)
	entries.append({"type": "town_hall", "instance_id": ""})
	for e in layout.get("right", []):
		entries.append(e)
	for e in layout.get("satellite", []):
		entries.append(e)
	StickKit.label(parent, "城区（左翼 ← 市政厅 → 右翼 / 卫星区）", StickKit.LabelKind.SECTION)
	for entry_v in entries:
		var entry: Dictionary = entry_v
		_build_instance_card(api, parent, String(entry.get("type", "")), String(entry.get("instance_id", "")))


func _build_instance_card(api: Node, parent: VBoxContainer, btype: String, inst_id: String) -> void:
	if btype.is_empty():
		return
	var def: Dictionary = DB.get_building(btype)
	var buildings: Dictionary = api.get_buildings()
	var list: Array = buildings.get(btype, [])
	var idx := -1
	for i in list.size():
		if String(list[i].get("id", "")) == inst_id:
			idx = i
			break
	if idx < 0 and inst_id.is_empty() and not list.is_empty():
		idx = 0  # 合成条目（市政厅居中占位）
	if idx < 0:
		return
	var inst: Dictionary = list[idx]
	var card := StickKit.panel(parent)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	card.add_child(box)
	var head := StickKit.row(box, 8)
	StickKit.label(head, "%s（第 %d 座）" % [String(def.get("name_zh", btype)), idx + 1], StickKit.LabelKind.BODY)
	StickKit.label(head, "%d 层" % int(inst.get("storeys", 1)), StickKit.LabelKind.HINT)
	var org_id := String(inst.get("org_id", ""))
	if not org_id.is_empty():
		var org: Dictionary = api.get_org(org_id)
		StickKit.label(head, "驻 " + String(org.get("name", org_id)), StickKit.LabelKind.HINT)
	else:
		StickKit.label(head, "空置", StickKit.LabelKind.HINT)
	var interior: Dictionary = inst.get("interior", {})
	var equipment: Array = def.get("interior", [])
	if not equipment.is_empty():
		var eq_row := StickKit.row(box, 6)
		for it_v in equipment:
			var it: Dictionary = it_v
			var item := String(it.get("item", ""))
			if interior.has(item):
				StickKit.label(eq_row, "✓" + item, StickKit.LabelKind.HINT)
			else:
				var cost := _cost_str(it.get("cost", {}))
				StickKit.auto_button(eq_row, "装 %s（%s）" % [item, cost],
						func() -> void: api.install_equipment(btype, idx, item),
						StickKit.ButtonKind.NORMAL, 24.0)
	var actions := StickKit.row(box, 6)
	if int(inst.get("storeys", 1)) < int(def.get("floors", 3)):
		StickKit.auto_button(actions, "加层", func() -> void: api.queue_floor(btype, idx),
				StickKit.ButtonKind.NORMAL, 24.0)


func _build_build_menu(api: Node, parent: VBoxContainer) -> void:
	StickKit.separator(parent)
	StickKit.label(parent, "扩建（新座；资源不足会拒绝并呈报）", StickKit.LabelKind.SECTION)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	parent.add_child(grid)
	for def_v in api.get_build_candidates():
		var def: Dictionary = def_v
		var btype := String(def.get("id", ""))
		var bill := Construction.plan_total(Construction.plan_of(api.state, "shell", btype))
		var label := "%s（%s）" % [String(def.get("name_zh", btype)), _cost_str(bill.get("cost", {}))]
		var btn := StickKit.auto_button(grid, label,
				func() -> void: api.queue_shell(btype, "右"), StickKit.ButtonKind.NORMAL, 26.0)
		btn.tooltip_text = "工作量 %d；料不齐的环节会等料停摆" % int(bill.get("vol", 0.0))


func _build_queue(api: Node, parent: VBoxContainer) -> void:
	var orders: Array = api.get_build_orders()
	if orders.is_empty():
		return
	StickKit.separator(parent)
	StickKit.label(parent, "施工/安装队列（只推进队首；撤单返还未开工环节的料）", StickKit.LabelKind.SECTION)
	for o_v in orders:
		var o: Dictionary = o_v
		var row := StickKit.row(parent, 6)
		var def: Dictionary = DB.get_building(String(o.get("type", "")))
		var kind := String(o.get("kind", "shell"))
		var label := String(def.get("name_zh", o.get("type", "")))
		if kind == "floor":
			label += "·加层"
		elif kind == "interior":
			label += "·" + String(o.get("item", ""))
		var vol := maxf(1.0, float(o.get("vol", 1.0)))
		StickKit.label(row, "%s  %d%%" % [label, int(100.0 * float(o.get("done", 0.0)) / vol)], StickKit.LabelKind.BODY)
		StickKit.auto_button(row, "撤单", func() -> void: api.cancel_build(String(o.get("id", ""))),
				StickKit.ButtonKind.NORMAL, 24.0)


func _cost_str(cost: Dictionary) -> String:
	if cost.is_empty():
		return "无"
	var parts: Array = []
	for gid in cost:
		parts.append("%d%s" % [int(cost[gid]), String(DB.goods_name(String(gid)))])
	return " ".join(parts)
