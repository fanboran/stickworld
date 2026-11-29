extends RefCounted
## 顶部操作区：聚落时钟 / 人口 / 待业 / 库存小字行 / 下一步提示 / 操作位。
##
## 操作位随组织出现（常备军成立→征募与复员；没有市政厅→建立聚落）：新操作位一律
## 插在操作组最左并淡入——既有操作位不挪窝，操作区长大不闪跳。
## 面板上下文（时 / 人口 / 床位 / 待业）用正文档；库存压成辅助字号小字一行
## （settlement_stock_line.gd）——HUD 资源条已常显存量，这里不重复摆芯片。
## 数值走活绑定（宿主 bind），节点不重建。
## 行高：由最高的子件定——操作位按钮 TypeFace.BTN_H（30）；提示文字换行时行跟着长。

const Model := preload("res://modules/economy/ui/settlement_model.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const StockLine := preload("res://modules/economy/ui/settlement_stock_line.gd")

const TIPS := {
	"动员": "动员兵役：战时集结，全体产率减半；常备军切常备兵役后不减产",
	"征募士兵": "消耗库中一件武器（铁矛/木弓/铁剑），一名待业者应征——再用编制面板编队出征",
	"复员士兵": "全部士兵回待业池（武器已损耗，不返还）",
	"建立聚落": "补市政厅与仓库、自举本金到位（从队伍变成有根之城）",
}


static func build(panel, parent: VBoxContainer) -> void:
	var api: Node = panel.api
	var row := StickKit.row(parent, 12)
	row.name = "Facts"
	var root: Dictionary = api.get_org("o001")
	TypeFace.label(row, String(root.get("name", "聚落")), TypeFace.Kind.CARD, Color.TRANSPARENT, "RootName")
	var clock := TypeFace.label(row, "时 0.0", TypeFace.Kind.BODY, Color.TRANSPARENT, "Value")
	var pop := TypeFace.label(row, "", TypeFace.Kind.BODY, Color.TRANSPARENT, "Value")
	var idle := Chip.new("", StickTokens.TEXT_DIM,
			"待业者：没入编的人。点组织页的空槽＝自动挑最合适的一位任命")
	idle.name = "IdleChip"
	row.add_child(idle)
	# 下一步提示：占掉事实与操作位之间的余位，放不下就换行（行跟着长），不截字
	var hint := TypeFace.note(row, "", Color.TRANSPARENT, "Hint")
	hint.tooltip_text = "按当前组织树给出的最小下一步（不替代阶段目标）"
	var ops := HBoxContainer.new()
	ops.name = "Ops"
	ops.add_theme_constant_override("separation", 6)
	row.add_child(ops)
	_build_ops(panel, ops)
	panel.bind(func() -> void:
		var idle_n := Model.idle_count(api)
		clock.text = "时 %.1f" % api.get_hours()
		pop.text = "人口 %d / 床位 %d" % [api.get_population(), api.get_housing_cap()]
		idle.text = "待业 %d" % idle_n
		var next := next_hint(api)
		var shown := "下一步：" + next if not next.is_empty() else ""
		if hint.text != shown:
			hint.text = shown
	)
	parent.add_child(StockLine.new(panel))


## 操作位：每个操作位一个 id；首见（开窗后新出现）淡入，已见过的不动。
## 条目 = [id, 文案, 按钮档位, 回调, 提示键]
static func _build_ops(panel, ops: HBoxContainer) -> void:
	var api: Node = panel.api
	var has_hall: bool = not api.state.building("town_hall", 0).is_empty()
	var soldiers := 0
	for p in api.get_people():
		if bool(p.get("soldier", false)):
			soldiers += 1
	var entries: Array = []
	if not has_hall:
		# 建立聚落＝开局唯一主行动点（全屏唯一的琥珀按钮）
		entries.append(["found", "建立聚落", StickKit.ButtonKind.ACCENT,
				func() -> void: api.found_settlement(), "建立聚落"])
	if not api.state.first_org_of_template("standing_army").is_empty():
		entries.append(["soldiers", "征募士兵", StickKit.ButtonKind.NORMAL,
				func() -> void: api.recruit_soldier(), "征募士兵"])
	if soldiers > 0:
		entries.append(["demob", "复员士兵", StickKit.ButtonKind.NORMAL,
				func() -> void: api.demobilize_soldiers(), "复员士兵"])
	if has_hall:
		entries.append(["mobilize", "", StickKit.ButtonKind.NORMAL,
				func() -> void: api.set_mobilized(not bool(api.state.mobilized)), "动员"])
	if OS.is_debug_build() and OS.get_environment("STICK_SETTLEMENT_DEMO") not in ["", "0"]:
		entries.append(["demo", "样板", StickKit.ButtonKind.NORMAL, func() -> void:
			StickKit.confirm(panel, "载入完全体样板", "将替换当前聚落为满编样板，确定？",
					func() -> void: api.load_demo()), "载入完全体样板"])
	# 逆序插到操作组最左：越晚出现的越靠左，既有操作位不挪窝
	for i in range(entries.size() - 1, -1, -1):
		var e: Array = entries[i]
		var op_id := String(e[0])
		var kind: StickKit.ButtonKind = e[2]
		var callback: Callable = e[3]
		var btn := TypeFace.button(ops, String(e[1]), callback, kind)
		btn.name = "Op_" + op_id
		btn.tooltip_text = String(TIPS.get(String(e[4]), String(e[1])))
		if op_id == "mobilize":
			panel.bind(func() -> void:
				var want := "复员动员" if bool(api.state.mobilized) else "动员"
				if btn.text != want:
					btn.text = want)
		if panel.header_ops_seen.has(op_id):
			continue
		var first: bool = panel.header_ops_seen.is_empty()   # 开窗首批直接落位，不播过渡
		panel.header_ops_seen[op_id] = true
		if not first:
			btn.modulate.a = 0.0
			var tw := btn.create_tween()
			tw.tween_property(btn, "modulate:a", 1.0, StickTokens.T_PANEL * 2.0)


## 开局引导：按当前组织树给出最小下一步（防玩家无头苍蝇；不替代阶段目标链）。
static func next_hint(api) -> String:
	if api.state.building("town_hall", 0).is_empty():
		return "先点「建立聚落」——拿到市政厅/仓库与自举本金，再搭生产线"
	if api.state.first_org_of_template("production_bureau").is_empty():
		return "组织页点「生产」空槽任命，再筹建生产局（采集/建造/制造三线）"
	if api.state.first_org_of_template("lumber_team").is_empty():
		return "生产局→采集→筹建采集中心→伐木槽任命→筹建伐木队（原木来源）"
	if api.state.first_org_of_template("sawmill_shop").is_empty():
		return "生产局→制造→筹建制造中心→锯木槽任命→筹建锯木坊（木材/木板）"
	var saw: Dictionary = api.state.first_org_of_template("sawmill_shop")
	if String(saw.get("building_id", "")).is_empty():
		return "建造页建一座锯木坊，落成后自动接纳锯木坊组织"
	if not api.state.org_equip(saw, "锯架"):
		return "建造页点锯木坊装「锯架」，再给锯解槽任命"
	return ""
