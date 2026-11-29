extends RefCounted
## 聚落面板·空态注脚（没有内容的块，块内第一行只出「状态词 + 去向钮」，整句进悬停）。
##
## 为什么集中成一张表：五个页签的空块各有各的空因（没产地 / 工序没转 / 队没成编制 / 线没人 /
## 楼没建 / 组织没起 / 各线全空），文案是数据不是布局——页面只问「这一块现在空吗」，
## 状态词与整句都从这张表取，改口径只改一处。
## 口径：
##   - 一行两件：状态词（`STATE_WORDS`，辅助字号 + 淡字）＋去向钮（「去」+ 页名 / 槽名，左侧带
##     目标页签的图标）——界面说清「这儿为什么空」，原整句只进悬停；
##   - 整句（是什么 / 为什么空 / 下一步去哪）挂在钮的悬停；落点为空（不出钮）时挂状态词；
##   - 只点钮才跳（切到那页 / 选中那个槽，O6b 的直达做法），整行不再可点；
##     目标页还没解锁时 `_link` 退到组织页对应槽，落点为空则不出钮；
##   - 只在块空时出现，有内容立刻隐藏——有内容的块与原来逐像素一致（不预留空位、不加留白）。
## 纯读 economy api + 页签门控；不改任何状态。

const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")

## 注脚 id：页面按块取文案与去处，也是节点名的后缀（Empty_buffers / Empty_wip …）
const BUFFERS := "buffers"   # 运输页·产地场地堆（共 0）
const WIP := "wip"           # 运输页·厂内半成品（只有栏头）
const TEAM := "team"         # 运输页·运输队（队还没成编制）
const GATHER := "gather"     # 生产页·采集三线（一条都没人在编）
const FACTORY := "factory"   # 生产页·厂房线卡（一张卡都没有）
const LINES := "lines"       # 情报页·人口与各线（十六线全是「-」）

## 采集线组织模板：有其一＝聚落有产地，场地堆空只是还没产出
const GATHER_TEMPLATES: Array[String] = ["lumber_team", "mining_team", "farming_team"]
## 根组织 id（页签门控与兜底去处都认它）
const ROOT_ORG_ID := "o001"
## 状态词：空块第一行只出这个词，空因与去哪全进悬停（与去向表一一对应，六 id 各一词）
const STATE_WORDS := {
	BUFFERS: "空",
	WIP: "无工序在转",
	TEAM: "未成编",
	GATHER: "无人在编",
	FACTORY: "未建",
	LINES: "各线无组织",
}


## 整句（是什么 / 为什么现在空 / 下一步去哪）：只进悬停，不上常驻行。空块之外调用没有意义，返回空串。
static func text(api, id: String) -> String:
	match id:
		BUFFERS:
			if not _tab_open(api, "build"):
				if _slot_org(api, "建造").is_empty():
					# 建造页要工程队才开：先补生产局 / 工程队，才有地方建产地
					return "建造页还没开——先去组织页「生产」槽筹建生产局与工程队"
				return "建造页还没开——组织页「生产 → 建造」槽筹建工程队（工程队入驻才开）"
			return "场地堆还空着——去「建造」页再建一座伐木小屋 / 矿洞 / 耕地" if _has_gather(api) \
					else "还没有林间产地——去「建造」页伐木小屋那行点「建」"
		WIP:
			if not _tab_open(api, "prod"):
				return "工序在转才有——生产页还没开：先去组织页「生产」槽筹建生产局"
			return "工序在转才有——去「生产」页把产线开起来（缺什么行里写着）"
		TEAM:
			return "运输队还没成编制——去组织页「运输」槽点「筹建 运输队」（3 时）"
		GATHER:
			if _slot_org(api, "采集").is_empty():
				return "三条采集线都还没有在编——去组织页「生产」槽筹建生产局（采集在它下面）"
			return "三条采集线都还没有在编——去组织页「生产 → 采集」点空槽派人"
		FACTORY:
			if _slot_org(api, "制造").is_empty():
				return "还没有厂房——先去组织页「生产」槽筹建生产局，制造线在它下面"
			if not _tab_open(api, "build"):
				return "还没有厂房——先筹建工程队才建得起来：组织页「生产 → 建造」槽点「筹建 工程队」"
			return "还没有厂房——去「建造」页建一座锯木坊，再回组织页「制造」槽筹建同名组织"
		LINES:
			return "各线都还没有组织——去组织页从「生产」槽起筹建；- ＝该线还没人"
	return ""


## 装一枚注脚：一行两件——状态词（辅助字号淡字，名 State）+ 去向钮（名 Go，默认藏着）；
## 默认整行藏着，调用处按「这块现在空吗」调 sync 翻开。
## node_name 固定 Empty_<id>——工装按它找注脚、按 State / Go 读两件（点击链自检点 Go）。
static func attach(parent: Control, panel, id: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "Empty_" + id
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.visible = false
	parent.add_child(row)
	var state := TypeFace.label(row, "", TypeFace.Kind.AUX, StickTokens.TEXT_DIM, "State")
	state.mouse_filter = Control.MOUSE_FILTER_STOP   # 没钮时悬停要能落在状态词上
	var go := TypeFace.button(row, "", func() -> void: jump(panel, id))
	go.name = "Go"
	go.visible = false
	return row


## 逐拍回填：空则出状态词 + 去向钮；有内容则收起（不占位）。
static func sync(note: Control, api, id: String, empty: bool) -> void:
	if note == null or not is_instance_valid(note):
		return
	note.visible = empty
	if not empty:
		return
	_fill(note, String(STATE_WORDS.get(id, "")), text(api, id), _link(api, id))


## 回填一行：状态词 + 去向钮。line = 原整句（只进悬停）；dest 为空＝不出钮，整句改挂状态词。
static func _fill(note: Control, state_word: String, line: String, dest: Dictionary) -> void:
	var state := note.get_node_or_null("State") as Label
	if state != null:
		if state.text != state_word:
			state.text = state_word
		state.tooltip_text = line
	var go := note.get_node_or_null("Go") as Button
	if go == null:
		return
	var linked := not dest.is_empty()
	go.visible = linked
	if not linked:
		go.tooltip_text = ""
		return
	var btn_text := _dest_button_text(dest)
	if go.text != btn_text:
		go.text = btn_text
	# 图标随去处页签走（母题名与加载方式照页签钮）：只在换页时重取，逐拍 sync 不重贴
	var icon := StringName(String(Gate.tab_def(String(dest["tab"])).get("icon", "")))
	if go.get_meta("dest_icon", &"") != icon:
		go.set_meta("dest_icon", icon)
		var tex: Texture2D = StickIcons.tex(icon)
		if tex != null:
			(go as SketchButton).set_list_icon(tex)
	go.tooltip_text = line


## 钮文字 = 「去」+ 去处名：去处是页＝页名（Gate.TABS 的 label）；去处是某组织的槽＝槽名。
static func _dest_button_text(dest: Dictionary) -> String:
	if dest.has("org"):
		return "去%s" % String(dest.get("slot", ""))
	return "去%s" % String(Gate.tab_def(String(dest["tab"])).get("label", dest["tab"]))


## 点注脚：切到那页 / 选中那个槽（O6b 的直达，与「下一步能建」的拒因分诊同一手感）。
static func jump(panel, id: String) -> void:
	var dest := _link(panel.api, id)
	if dest.is_empty():
		return
	if dest.has("org"):
		Focus.goto_org_slot(panel, String(dest["org"]), String(dest.get("slot", "")))
	else:
		panel.set_tab(String(dest["tab"]))


# ───────────────────────── 判据与去处 ─────────────────────────

## 聚落已有采集队（不论在不在编）＝产地已经存在；场地堆为 0 只是还没产出（文案换说法，不编「没有产地」）
static func _has_gather(api) -> bool:
	for oid in api.get_order():
		if GATHER_TEMPLATES.has(String(api.get_org(String(oid)).get("template", ""))):
			return true
	return false


## 去处：{tab} 切页 / {tab, org, slot} 切页并选中（空 = 不给链接）。
static func _link(api, id: String) -> Dictionary:
	match id:
		BUFFERS:
			if _tab_open(api, "build"):
				return {"tab": "build"}
			return _slot_link(api, "生产")
		WIP:
			return {"tab": "prod"} if _tab_open(api, "prod") else _slot_link(api, "生产")
		TEAM:
			return _slot_link(api, "运输")
		GATHER:
			return _slot_link(api, "采集")
		FACTORY:
			if _slot_org(api, "制造").is_empty():
				return _slot_link(api, "生产")
			return {"tab": "build"} if _tab_open(api, "build") else _slot_link(api, "建造")
		LINES:
			return _slot_link(api, "生产")
	return {}


## 有该槽的组织 → {tab: org, org, slot}；查不到退根组织「生产」槽（筹建生产局＝补上这些槽的路）。
static func _slot_link(api, slot_name: String) -> Dictionary:
	var org_id := _slot_org(api, slot_name)
	if org_id.is_empty():
		return {"tab": "org", "org": ROOT_ORG_ID, "slot": "生产"}
	return {"tab": "org", "org": org_id, "slot": slot_name}


## 按组织序找第一个带该槽的组织 id（空 = 全树没有这个槽）。
static func _slot_org(api, slot_name: String) -> String:
	for oid in api.get_order():
		var org: Dictionary = api.get_org(String(oid))
		if (org.get("slots", {}) as Dictionary).has(slot_name):
			return String(oid)
	return ""


static func _tab_open(api, tab_id: String) -> bool:
	return bool(Gate.tab_state(api, tab_id).get("unlocked", false))
