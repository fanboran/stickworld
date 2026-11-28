extends RefCounted
## 建造页右栏「下一步能建」清单：新楼 + 现有楼的加层、软装，一行一个选项。
##
## 回答「下一步建什么」：行 = 楼名 ｜ 做什么（新座 / 加层 / 装 某设备）｜ 已满足（绿）/ 缺什么（红）/
## 未解锁（淡）｜「建」。现在办得动的行给按钮，接现有筹建流程（queue_shell / queue_floor /
## install_equipment）；办不动的行保留可见（玩家要知道路线），只把名称与按钮位压暗——
## 原因文字保持全亮（缺的料写在行里，整句与料单 / 工序链 / 各工种工作量在悬停）。
## 办不动的行点得过去：缺料 → 运输页看库存与缺口；未解锁 → 组织页选中能筹建它的入口。
## 行的算法在 settlement_next_rows.gd（纯读），开工前按当前状态再校一次（行是上一拍算的）。
## 行序稳定不随状态重排；状态逐拍回填、节点不重建（悬停不中断、行不跳位）。
## 开工成功后被点的那一行短促高亮一下，行内提示写做成的事。
## 点了扩建位（panel.ui_state.city_menu）时新楼落到那一翼，悬停一行＝街景条出占地预览。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Overview := preload("res://modules/economy/ui/settlement_city_overview.gd")
const NextRows := preload("res://modules/economy/ui/settlement_next_rows.gd")
const Row := preload("res://modules/economy/ui/settlement_city_row.gd")
const Chip := preload("res://modules/economy/ui/settlement_chip.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")

## 楼名列最小宽：「伐木小屋」（正文字号 60）
const NAME_W := 64.0
## 做什么列最小宽：「装 额外椅子」（辅助字号 68）
const KIND_W := 72.0
## 按钮宽：「加层」两字 + 内衬
const GO_W := 60.0
## 两栏之间的间隔
const COL_GAP := 16.0
## 按钮文案（按动作）：新楼＝建，加层＝加层，软装＝装
const GO_TEXT := {"shell": "建", "floor": "加层", "interior": "装"}
## 卡底一行读法（置灰 / 字色是什么意思）
const LEGEND := "绿字＝现在就能开工 · 红字＝缺料，缺哪几样写在行里 · 淡字＝未解锁 / 落点不收 · 悬停看整句"


## armed = 点开的扩建位（空 = 没点开，新楼落默认端）。卡吃掉左栏让出的宽，与左栏等高。
static func build(panel, body: Control, strip: Control, armed: String) -> void:
	var api: Node = panel.api
	var side := armed if not armed.is_empty() else NextRows.DEFAULT_SIDE
	var card := SketchPanel.new()
	card.name = "NextCard"
	card.tone = SketchPanel.Tone.LIGHT
	card.compact = true
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(card)
	var box := VBoxContainer.new()
	box.name = "NextBox"
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	# 栏头：题 + 三格计数（能开工 / 缺料 / 未解锁）+ 落点
	var head := TypeFace.row(box, "Head_Next")
	TypeFace.label(head, "下一步能建", TypeFace.Kind.CARD, Color.TRANSPARENT, "Title")
	var ready := Chip.new("", StickTokens.SUCCESS)
	ready.name = "Ready"
	ready.tooltip_text = "现在就点得动的行：料齐、已解锁、落点收"
	TypeFace.mid(ready)
	head.add_child(ready)
	var lack := Chip.new("", StickTokens.DANGER)
	lack.name = "Lack"
	lack.tooltip_text = "缺料的行：缺哪几样写在行里，整句悬停看"
	TypeFace.mid(lack)
	head.add_child(lack)
	var locked := Chip.new("", StickTokens.TEXT)
	locked.name = "Locked"
	locked.tooltip_text = "未解锁的行：随聚落的阶段目标发放"
	TypeFace.mid(locked)
	head.add_child(locked)
	var note := TypeFace.label(head, "点「建」＝落到%s" % NextRows.side_label(side), TypeFace.Kind.AUX,
			Color.TRANSPARENT, "Note")
	TypeFace.mid(note)
	# 内容区：装不下时纵向滚动（横向禁滚）；两栏先左后右，各栏内部仍是清单序
	var scroller := ScrollContainer.new()
	scroller.name = "NextScroll"
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroller)
	var cols := HBoxContainer.new()
	cols.name = "NextCols"
	cols.add_theme_constant_override("separation", COL_GAP)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroller.add_child(cols)
	TypeFace.label(box, LEGEND, TypeFace.Kind.AUX, StickTokens.TEXT_DIM, "Legend")
	var list: Array = NextRows.rows(api, side)
	var per := int(ceil(float(list.size()) / 2.0))
	var built: Dictionary = {}
	for c in 2:
		var col := VBoxContainer.new()
		col.name = "NextCol%d" % c
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 0)   # 行高已含上下留白，行间不再加间距
		cols.add_child(col)
		for i in range(c * per, mini(list.size(), (c + 1) * per)):
			var item: Control = _row(panel, strip, side, armed, list[i])
			built[String((list[i] as Dictionary)["key"])] = item
			col.add_child(item)
	_tally(ready, lack, locked, NextRows.tally(list))
	# 逐拍回填：库存 / 解锁 / 在办单变了只换行里的字与按钮，不重建
	panel.bind(func() -> void:
		var now: Array = NextRows.rows(api, side)
		if now.size() != list.size():
			return   # 行集变了（装齐 / 到顶 / 新楼落成）＝结构指纹同时变了，页面自己会重建
		for i in now.size():
			var key := String((now[i] as Dictionary)["key"])
			if key != String((list[i] as Dictionary)["key"]):
				return
			_fill(built[key], now[i])
		_tally(ready, lack, locked, NextRows.tally(now)))


## 一行：楼名 ｜ 做什么 ｜ 状态（语义色，按列宽取最长放得下的一句）｜ 按钮（办不动时收起，状态格吃掉它的宽）。
## 整行可点：办得动＝开工，办不动＝原因留在行内提示、并把人带到能解决它的页面（commit 分诊）。
## 悬停全文随行（按钮的提示也落到它）。
static func _row(panel, strip: Control, side: String, armed: String, data: Dictionary) -> Control:
	var row := Row.new()
	row.name = "Next_%s" % String(data["key"])
	TypeFace.cell(TypeFace.label(row, String(data["name"]), TypeFace.Kind.BODY, Color.TRANSPARENT, "Name"), NAME_W)
	TypeFace.cell(TypeFace.label(row, String(data["kind"]), TypeFace.Kind.AUX, StickTokens.TEXT_DIM, "Kind"), KIND_W)
	var status := TypeFace.label(row, "", TypeFace.Kind.AUX, Color.TRANSPARENT, "Status")
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TypeFace.mid(status)
	var go := TypeFace.button(row, String(GO_TEXT.get(String(data["act"]), "建")),
			func() -> void: commit(panel, data, side), StickKit.ButtonKind.NORMAL)
	go.name = "Go"
	go.custom_minimum_size = Vector2(GO_W, TypeFace.BTN_H)
	TypeFace.mid(go)
	_fill(row, data)
	row.row_pressed.connect(func() -> void: commit(panel, data, side))
	# 点开了扩建位：悬停新楼的一行＝街景条在那一端出占地虚影（预览型只记在街景条上，不进页面状态——
	# 悬停不该触发重建）
	if not armed.is_empty() and String(data["act"]) == "shell":
		var btype := String(data["type"])
		row.mouse_entered.connect(func() -> void: strip.set_placing(btype, armed))
		row.mouse_exited.connect(func() -> void: strip.set_placing(""))
	return row


static func _fill(row: Control, data: Dictionary) -> void:
	var status := row.get_node("Status") as Label
	status.modulate = data["tone"]
	Row.fit_text(status, data["status"])
	var go := row.get_node("Go") as Button
	go.visible = bool(data["can"])
	(row as Row).set_dimmed(not bool(data["can"]))
	row.tooltip_text = String(data["tip"])


## 栏头三格：数目为 0 的退成淡芯片（还在，位置不跳）；「能开工 0」转红——一张清单全办不动是坏消息。
static func _tally(ready: Chip, lack: Chip, locked: Chip, t: Dictionary) -> void:
	ready.text = "能开工 %d" % int(t["can"])
	ready.tone = StickTokens.SUCCESS if int(t["can"]) > 0 else StickTokens.DANGER
	lack.text = "缺料 %d" % int(t["lack"])
	lack.tone = StickTokens.DANGER if int(t["lack"]) > 0 else StickTokens.TEXT_DIM
	locked.text = "未解锁 %d" % int(t["locked"])
	locked.tone = StickTokens.TEXT if int(t["locked"]) > 0 else StickTokens.TEXT_DIM


## 开工（按钮与整行点击同一个入口）：按当前状态再校一次；办不动按拒因分诊——
## 缺料切到运输页（库存与缺口在那里），未解锁切到组织页并选中能筹建它的入口，
## 其余拒因留在行内提示。成功则行内提示写做成的事、被点的那一行短促高亮。
## 新楼排到指定翼的末端，随后关掉扩建位、把街滚到那一端（新工地进视野）；加层 / 软装不动落点，页面留在清单上。
static func commit(panel, data: Dictionary, side: String) -> void:
	var api: Node = panel.api
	var btype := String(data["type"])
	var idx := int(data["idx"])
	var item := String(data["item"])
	var act := String(data["act"])
	var why := ""
	match act:
		"shell":
			why = NextRows.SATELLITE_ONLY if not CityModel.anchor_valid(btype, side) \
					else CityModel.blocked(api, "shell", btype, "", -1)
		"floor":
			why = CityModel.blocked(api, "floor", btype, "", idx)
		_:
			why = CityModel.blocked(api, "interior", btype, item, idx)
	if not why.is_empty():
		_refuse(panel, data, why)
		return
	var ok := false
	var text := ""
	var where := Overview.display_name(api, btype, idx)
	match act:
		"shell":
			ok = api.queue_shell(btype, side)
			text = "开工 %s：落到%s，%d 道工序逐环节扣料" % [String(data["name"]), NextRows.side_label(side),
					CityModel.plan_of(api, "shell", btype).size()]
			Overview.reveal_end(panel, side)
			if not String(panel.ui_state.get("city_menu", "")).is_empty():
				close(panel)
		"floor":
			ok = api.queue_floor(btype, idx)
			text = "开工 %s·加层：六环节逐环节扣料" % where
		_:
			ok = api.install_equipment(btype, idx, item)
			text = "开工 %s·装 %s：%d 道工序逐环节扣料" % [where, item,
					CityModel.plan_of(api, "interior", btype, item).size()]
	panel.request_refresh()
	if ok:
		panel.notify(text, "ok")
		Focus.flash_next(panel, String(data["key"]))


## 办不动的行点下去：把玩家带到能解决它的地方，拒因句原样留在行内提示里。
## 缺料 → 运输页（库存表 + 产地堆 + 缺口都在那一页）；未解锁 → 组织页选中该门禁的入口
## （父组织里能筹建它的 host 槽，槽不存在时退到已建成的对应组织卡）；落点不收等其余拒因不切页。
static func _refuse(panel, data: Dictionary, why: String) -> void:
	var api: Node = panel.api
	var btype := String(data["type"])
	var target := {}
	if why.begins_with("资源不足："):
		panel.set_tab("haul")
	elif why.begins_with("未解锁："):
		target = NextRows.unlock_target(api, btype)
		if not target.is_empty():
			Focus.goto_org_slot(panel, String(target["org"]), String(target["slot"]))
	panel.notify("%s：%s" % [String(data["name"]), why], "bad")


## 扩建位的展示名（左翼端 / 右翼端 / 卫星区）
static func side_label(side: String) -> String:
	return NextRows.side_label(side)


## 收起扩建位（开工后 / 右键 / ESC）：回到没点开的状态
static func close(panel) -> void:
	panel.ui_state["city_menu"] = ""
	panel.ui_state["placing_type"] = ""
	panel.request_refresh()
