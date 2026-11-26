extends RefCounted
## 扩建菜单：某扩建位的候选卡阵（名 / 占宽·形制·材质 / 料单 / 工序链 / 拒因）。
##
## 落位三步（裁决44 加层不在其内——加层入口在建筑详情）：
##   ① 点街带两端的扩建位 → 本菜单开，待建型悬停即在街带出占地预览（网格吸附 + 道路连接）；
##   ② 点卡片＝落到这个扩建位（两步开工）；
##   ③ 或直接去街带上点：虚影在各可落位的扩建位间按格吸附，点哪落哪（左右翼任选）。
## 卡片禁用态与开工校验同一真相源（settlement_build_card.gd 头注）。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Card := preload("res://modules/economy/ui/settlement_build_card.gd")

const COLUMNS := 5


static func build(panel, area: VBoxContainer, side: String, strip: Control) -> void:
	var api: Node = panel.api
	var head := StickKit.row(area, 8)
	TypeFace.label(head, "扩建 · %s" % _label(side), TypeFace.Kind.CARD)
	TypeFace.label(head, "悬停卡片＝街带出占地预览 · 点卡片＝落到这端 · 或直接在街带上点选落位（虚影按格吸附）· 右键/ESC 取消",
			TypeFace.Kind.AUX)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	TypeFace.button(head, "取消", func() -> void: close(panel), StickKit.ButtonKind.NORMAL)
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	area.add_child(grid)
	for def_v in api.get_build_candidates():
		var btype := String((def_v as Dictionary).get("id", ""))
		var card := Card.new(panel, btype)
		card.name = "Card_" + btype
		if not CityModel.anchor_valid(btype, side):
			card.blocked = "卫星区只收仓库（矿场堆容 +80 的分布式仓，集中短驳）"
		else:
			card.blocked = CityModel.blocked(api, "shell", btype, "", -1)
		card.hovered.connect(func(t: String) -> void:
			panel.ui_state["placing_type"] = t
			strip.set_placing(t, side))
		card.chosen.connect(func(t: String) -> void: commit(panel, t, side))
		grid.add_child(card)


## 开工：排到该翼末（逐环节扣料，料不齐的环节等料），随后收起菜单。
static func commit(panel, btype: String, side: String) -> void:
	var ok: bool = panel.api.queue_shell(btype, side)
	close(panel)
	if not ok:
		panel.notify("%s：资源不足或未解锁" % String(CityModel.DB.get_building(btype).get("name_zh", btype)), "bad")


static func close(panel) -> void:
	panel.ui_state["city_menu"] = ""
	panel.ui_state["placing_type"] = ""
	panel.request_refresh()


static func _label(side: String) -> String:
	for a in CityModel.anchors():
		if String(a["side"]) == side:
			return String(a["label"])
	return side
