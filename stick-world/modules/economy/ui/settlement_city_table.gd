extends RefCounted
## 建造页左栏「现有建筑」表：每行 = 楼名 ｜ 为什么有 ｜ 现状 ｜ 可扩建。
##
## 回答「现在有什么」：行序 = 街序（与街景条同一份布局，CityModel.strip_layout），点一行 = 打开
## 那座楼的详情（街景条跟着滚到它）。文案取自 Overview.existing_row（纯读 economy api）：
## 为什么有 = 哪个组织的设施 / 村民居住 / 聚落公产 / 空置；现状 = 在编、运转几道工序、出什么、
## 停摆原因（红字）、床位 / 库容；可扩建 = 还能加层 / 还有几样软装可装（入口在详情里）。
## 行里放不下的退中句短句，整句在悬停。
## 楼多时排两栏（先左栏后右栏，各栏内部仍是街序），再多纵向滚动；行高取清单行下限 ROW_H。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Row := preload("res://modules/economy/ui/settlement_city_row.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")

## 左栏卡宽：两栏里各留出「楼名 84 + 为什么有 76 + 现状约 155 + 可扩建 60」的一行，
## 余宽给右栏「下一步能建」
const CARD_W := 842.0
## 两栏之间的间隔
const COL_GAP := 16.0
## 楼名列最小宽：「民居 第3座」（正文字号 77）
const NAME_W := 84.0
## 为什么有列最小宽：「锻造坊的设施」「空置·待进驻」（辅助字号 68）
const WHY_W := 76.0
## 可扩建列最小宽：「加层·软装」（辅助字号 57）
const MORE_W := 60.0


static func build(panel, body: Control, strip: Control, street: ScrollContainer) -> void:
	var api: Node = panel.api
	var card := SketchPanel.new()
	card.name = "ExistingCard"
	card.tone = SketchPanel.Tone.LIGHT
	card.compact = true
	card.custom_minimum_size.x = CARD_W
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(card)
	var box := VBoxContainer.new()
	box.name = "ExistingBox"
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	var head := TypeFace.row(box, "Head_Existing")
	TypeFace.label(head, "现有建筑", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var count := Chip.new("", StickTokens.TEXT)
	count.name = "Count"
	head.add_child(count)
	var mats := TypeFace.label(head, "层数上限看材质", TypeFace.Kind.AUX, Color.TRANSPARENT, "Materials")
	mats.tooltip_text = "材质定层：茅草棚 1 层 / 木板房 3 层 / 石头房 4 层 / 砖瓦房 5 层。形制——棚（开敞无墙）/ 屋（圆木围合）/ 架（梁柱换料）"
	TypeFace.mid(mats)
	var note := TypeFace.label(head, "点一行＝看内部结构 / 加层 / 软装", TypeFace.Kind.AUX, Color.TRANSPARENT, "Note")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TypeFace.mid(note)
	# 内容区：装不下时纵向滚动（横向禁滚）
	var scroller := ScrollContainer.new()
	scroller.name = "ExistingScroll"
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroller)
	var cols := HBoxContainer.new()
	cols.name = "ExistingCols"
	cols.add_theme_constant_override("separation", COL_GAP)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroller.add_child(cols)
	var list: Array = Overview.buildings(api)
	var per := int(ceil(float(list.size()) / 2.0))
	for c in 2:
		var col := VBoxContainer.new()
		col.name = "ExistingCol%d" % c
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)   # 行高已含上下留白，行间不再加间距
		cols.add_child(col)
		for i in range(c * per, mini(list.size(), (c + 1) * per)):
			col.add_child(_row(panel, strip, street, list[i]))
	panel.bind(func() -> void:
		var n: int = Overview.buildings(api).size()
		count.text = "%d 座" % n
		count.tooltip_text = "左翼 %d · 市政厅 · 右翼 %d · 卫星区 %d" % [(api.state.city_left as Array).size(),
				(api.state.city_right as Array).size(), (api.state.city_satellite as Array).size()])


## 一行：楼名（停摆红字）｜ 为什么有 ｜ 现状（语义色）｜ 可扩建。现状逐拍回填（停摆随库存变，节点不重建）。
static func _row(panel, strip: Control, street: ScrollContainer, b: Dictionary) -> Control:
	var api: Node = panel.api
	var btype := String(b["type"])
	var idx := int(b["idx"])
	var data: Dictionary = Overview.existing_row(api, btype, idx)
	var row := Row.new()
	row.name = "Bld_%s_%d" % [btype, idx]
	var name_l := TypeFace.cell(TypeFace.label(row, String(data.get("name", btype)), TypeFace.Kind.BODY,
			data.get("name_tone", Color.TRANSPARENT), "Name"), NAME_W)
	TypeFace.cell(TypeFace.label(row, String(data.get("why", "")), TypeFace.Kind.AUX, StickTokens.TEXT_DIM, "Why"), WHY_W)
	var status := TypeFace.label(row, "", TypeFace.Kind.AUX, Color.TRANSPARENT, "Status")
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TypeFace.mid(status)
	status.modulate = data.get("tone", StickTokens.TEXT_DIM)
	Row.fit_text(status, data.get("status", []))
	# 可扩建：还能加层 / 还有软装可装——入口在详情里，这里只报「有得扩」
	var more := TypeFace.cell(TypeFace.label(row, "", TypeFace.Kind.AUX, StickTokens.TEXT, "More"), MORE_W)
	more.tooltip_text = "还能扩建：点这一行进详情加层 / 装软装"
	Row.fit_text(more, data.get("more", [""]))
	row.tooltip_text = String(data.get("tip", ""))
	row.row_pressed.connect(func() -> void: open_building(panel, strip, street, btype, idx))
	panel.bind(func() -> void:
		var now: Dictionary = Overview.existing_row(api, btype, idx)
		if now.is_empty():
			return
		name_l.modulate = now["name_tone"]
		status.modulate = now["tone"]
		Row.fit_text(status, now["status"])
		Row.fit_text(more, now["more"])
		row.tooltip_text = String(now["tip"]))
	return row


## 收起建筑详情（「收起」钮 / ESC）：回到总览，加层明细一并收起
static func close_building(panel) -> void:
	panel.selection = {"org": "", "slot": "", "building_type": "", "building_idx": -1}
	panel.ui_state["floor_open"] = false
	panel.request_refresh()


## 点一行＝选中那座楼（下半区换成它的详情）；楼不在街景条的视野里就把街滚到它。
static func open_building(panel, strip: Control, street: ScrollContainer, btype: String, idx: int) -> void:
	panel.selection = {"org": "", "slot": "", "building_type": btype, "building_idx": idx}
	panel.ui_state["city_menu"] = ""
	panel.ui_state["placing_type"] = ""
	panel.ui_state["floor_open"] = false
	var r: Rect2 = strip.block_rect(btype, idx)
	if street != null and r.size.x > 0.0 and (r.position.x < street.scroll_horizontal
			or r.end.x > street.scroll_horizontal + street.size.x):
		Overview.reveal_block(panel, r.get_center().x, street.size.x)
	panel.request_refresh()
