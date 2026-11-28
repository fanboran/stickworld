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
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const Card := preload("res://modules/economy/ui/settlement_build_card.gd")

## 候选卡列数：四列。卡内料单最长的一句（九样料，辅助字号 311）要单行放下，连内衬 331——五列
## （1560 宽的面板里每列约 298）放不下；四列每列约 376，料单与工序链都单行。十四张候选卡
## 排四行，正好填满模式区（437 − 题行 38），不出滚动条。
const COLUMNS := 4


static func build(panel, area: VBoxContainer, side: String, strip: Control) -> void:
	var api: Node = panel.api
	var head := StickKit.row(area, 8)
	head.name = "MenuHead"
	TypeFace.label(head, "扩建 · %s" % _label(side), TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	# 题与提示之间空一格：伪粗的题紧挨着辅助字的提示会读成一句
	var gap := Control.new()
	gap.custom_minimum_size.x = 10.0
	head.add_child(gap)
	var hint := TypeFace.label(head, "悬停卡片＝街带出占地预览 · 点卡片＝落到这端 · 或直接在街带上点选落位（虚影按格吸附）· 右键/ESC 取消",
			TypeFace.Kind.AUX, Color.TRANSPARENT, "Hint")
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TypeFace.button(head, "取消", func() -> void: close(panel), StickKit.ButtonKind.NORMAL).name = "Cancel"
	var grid := GridContainer.new()
	grid.name = "CandidateGrid"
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


## 开工：排到该翼末（逐环节扣料，料不齐的环节等料），随后收起菜单并把街滚到那一端
## （新工地在视野里）。拒因与开工校验同一真相源：建不了就把原因写进行内提示。
static func commit(panel, btype: String, side: String) -> void:
	var api: Node = panel.api
	var name := String(CityModel.DB.get_building(btype).get("name_zh", btype))
	var why := "" if CityModel.anchor_valid(btype, side) else "卫星区只收仓库"
	if why.is_empty():
		why = CityModel.blocked(api, "shell", btype, "", -1)
	if not why.is_empty():
		panel.notify("%s：%s" % [name, why], "bad")
		return
	var ok: bool = api.queue_shell(btype, side)
	Overview.reveal_end(panel, side)
	close(panel)
	if ok:
		panel.notify("开工 %s：落到%s，%d 道工序逐环节扣料" % [name, _label(side),
				(CityModel.plan_of(api, "shell", btype) as Array).size()], "ok")


static func close(panel) -> void:
	panel.ui_state["city_menu"] = ""
	panel.ui_state["placing_type"] = ""
	panel.request_refresh()


static func _label(side: String) -> String:
	for a in CityModel.anchors():
		if String(a["side"]) == side:
			return String(a["label"])
	return side
