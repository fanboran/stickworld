extends RefCounted
## 聚落管理·仓库页：分类库存/净流量/容量、基础原料收货政策、产地堆、厂内半成品。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const CATS := [["basic", "基础原料"], ["mat", "材料"], ["prod", "制品"], ["wip", "厂内半成品"]]
const TERRAIN_LABEL := {"树林": "树林", "矿洞": "矿洞", "耕地": "耕地"}


func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	StickKit.label(parent, "仓库：分类容量独立；产出先堆产地，收货政策开着才回运（拉动制）",
			StickKit.LabelKind.HINT)
	_build_intake(api, parent)
	for cat_v in CATS:
		var cat := String(cat_v[0])
		_build_category(api, parent, cat, String(cat_v[1]))
	_build_buffers(api, parent)
	_build_wip(api, parent)


func _build_intake(api: Node, parent: VBoxContainer) -> void:
	StickKit.label(parent, "仓库收货政策（三类基础原料独立；默认全关）", StickKit.LabelKind.SECTION)
	var row := StickKit.row(parent, 8)
	for gid in ["log", "iron_ore", "crops"]:
		var opened := bool(api.get_intake().get(gid, false))
		var btn := StickKit.auto_button(row, "%s：%s" % [String(DB.goods_name(gid)), "收货" if opened else "不收"],
				func() -> void: api.set_intake(gid, not opened),
				StickKit.ButtonKind.ACCENT if opened else StickKit.ButtonKind.NORMAL, 26.0)
		btn.tooltip_text = "收货开＝搬运工把产地堆拉回仓库；关＝继续堆产地"


func _build_category(api: Node, parent: VBoxContainer, cat: String, label: String) -> void:
	var stock_total := float(api.get_category_total(cat))
	var cap := float(api.get_category_cap(cat))
	StickKit.label(parent, "%s  %d / %d" % [label, int(stock_total), int(cap)], StickKit.LabelKind.SECTION)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 2)
	parent.add_child(grid)
	for def_v in DB.all_goods():
		var def: Dictionary = def_v
		if String(def.get("category", "")) != cat:
			continue
		var gid := String(def.get("id", ""))
		var amount := float(api.get_stocks().get(gid, 0.0))
		var rate := float(api.get_rates().get(gid, 0.0))
		StickKit.label(grid, String(def.get("name_zh", gid)), StickKit.LabelKind.BODY)
		StickKit.label(grid, "%d" % int(amount), StickKit.LabelKind.BODY)
		StickKit.label(grid, "%+.1f/时" % rate, StickKit.LabelKind.HINT)


func _build_buffers(api: Node, parent: VBoxContainer) -> void:
	var buffers: Dictionary = api.get_buffers()
	var shown := false
	for key in buffers:
		if float(buffers[key]) <= 0.001:
			continue
		if not shown:
			StickKit.separator(parent)
			StickKit.label(parent, "产地场地堆（等搬运；树林/耕地无上限，矿洞受堆容）", StickKit.LabelKind.SECTION)
			shown = true
		var parts := String(key).split("|")
		var terrain := String(TERRAIN_LABEL.get(parts[0], parts[0]))
		var gid := String(parts[1]) if parts.size() > 1 else ""
		StickKit.label(parent, "%s·%s  %d" % [terrain, String(DB.goods_name(gid)), int(buffers[key])],
				StickKit.LabelKind.BODY)


func _build_wip(api: Node, parent: VBoxContainer) -> void:
	var wip: Dictionary = api.get_wip()
	var shown := false
	for oid in wip:
		for item in wip[oid]:
			var amount := float(wip[oid][item])
			if amount <= 0.001:
				continue
			if not shown:
				StickKit.separator(parent)
				StickKit.label(parent, "厂内半成品（不可出厂；堆到 20 本道满料停机）", StickKit.LabelKind.SECTION)
				shown = true
			var org: Dictionary = api.get_org(String(oid))
			StickKit.label(parent, "%s·%s  %d" % [String(org.get("name", oid)),
					String(DB.goods_name(String(item))), int(amount)], StickKit.LabelKind.BODY)
