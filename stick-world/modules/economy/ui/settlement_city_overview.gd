extends RefCounted
## 建造页总览的视图模型（纯读 economy api，零副作用）：楼的展示名 / 街序楼表 / 停摆的楼 /
## 现有建筑表行 / 下一步清单行。
##
## 建造的拦拒判据不在这里另写——一律调 CityModel.blocked（→ SimConstruction.build_blocked），
## 本文件只把状态翻译成面板可直接画的行与文案（长句按列宽取最长放得下的一句，全文给悬停）。
## 停摆原因同理取 api.get_stall_info（→ SimProduction.stall_info）。

const CityModel := preload("res://modules/economy/ui/settlement_city_model.gd")
const Draw := preload("res://modules/economy/ui/settlement_draw.gd")

## 街景条滚动位置的存取键（记在面板 meta 上：跨页面重建保留，又不进结构指纹）
const SCROLL_META := "city_strip_scroll"


## 让下一次页面重建后街景条滚到某一端（开工后看到新工地、点开扩建位后看到预览）。
## 滚动区自己会把值钳进量程。
static func reveal_end(panel, side: String) -> void:
	panel.set_meta(SCROLL_META, 0 if side == "左" else 999999)


## 让下一次页面重建后街景条滚到某座楼居中（左栏表点了视野外的楼）。
## block_x = 该楼块中心的内容横坐标；viewport_w = 滚动区宽。
static func reveal_block(panel, block_x: float, viewport_w: float) -> void:
	panel.set_meta(SCROLL_META, int(block_x - viewport_w * 0.5))


## 停摆短标：停摆原因句（SimProduction.stall_info）在街景条块底与停摆行只放得下几个字——
## 取分句号之前的一段，过长的换更短的说法；整句在悬停与左栏表里。
const STALL_TAGS := {"主产物库存达标·歇线": "满仓歇", "卫星堆满·停采": "堆满"}


static func stall_tag(why: String) -> String:
	if why.is_empty():
		return ""
	var head := Draw.gist(why)
	return String(STALL_TAGS.get(head, head))


## 楼的展示名：同型多座带座次（「民居 第3座」），单座只写名。
static func display_name(api, btype: String, idx: int) -> String:
	var name := String(CityModel.DB.get_building(btype).get("name_zh", btype))
	if idx >= 0 and api.state.buildings_of_type(btype).size() > 1:
		return "%s 第%d座" % [name, idx + 1]
	return name


## 街序里的全部已落成的楼 [{type, idx}]：左翼外→内、市政厅、右翼内→外、卫星区。
## 与街景条同一份布局（CityModel.strip_layout）——左栏表的行序即街景条的块序。
static func buildings(api) -> Array:
	var layout: Dictionary = CityModel.strip_layout(api)
	var out: Array = []
	for entry in ((layout["cells"] as Array) + (layout["satellite"] as Array)):
		var e: Dictionary = entry
		if String(e.get("kind", "")) != "pending" and int(e.get("idx", -1)) >= 0:
			out.append({"type": String(e.get("type", "")), "idx": int(e.get("idx", -1))})
	return out


## 某座的停摆原因（空 = 没停）：所驻组织报了原因才算——楼本身不产不停，是楼里的组织停了。
static func stall_of(api, inst: Dictionary) -> String:
	var oid := String(inst.get("org_id", ""))
	return String(api.get_stall_info(oid)) if not oid.is_empty() else ""


## 「停摆」其实是歇线（主产物库存达标）：是决策不是故障，街景条与停摆行不标红、只淡字说明。
static func is_rest(why: String) -> bool:
	return why.begins_with("主产物库存达标")


## 停摆的楼 [{type, idx, name, why}]，按街序。
static func stalled_buildings(api) -> Array:
	var out: Array = []
	for b in buildings(api):
		var inst: Dictionary = api.state.building(String(b["type"]), int(b["idx"]))
		var why := stall_of(api, inst)
		if not why.is_empty():
			b["name"] = display_name(api, String(b["type"]), int(b["idx"]))
			b["why"] = why
			out.append(b)
	return out


# ───────────────────────── 现有建筑表 ─────────────────────────

## 一座楼的现状（纯读）：{storeys, cap, why(停摆原因), rest(歇线), members, running, steps, outs(产出名)}。
## 产出 = 正在运转的工序的出物（最多三样）；停摆原因取所驻组织的。
static func building_state(api, inst: Dictionary) -> Dictionary:
	var btype := String(inst.get("type", ""))
	var def: Dictionary = CityModel.DB.get_building(btype)
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	var steps: Array = org.get("steps", []) as Array
	var running := 0
	var outs: Array = []
	for st in steps:
		if CityModel.step_state(api, org, st as Dictionary) == "running":
			running += 1
			for goods_id in (st.get("out_city", {}) as Dictionary):
				if outs.size() < 3 and not outs.has(String(goods_id)):
					outs.append(String(goods_id))
	return {
		"def": def, "org": org, "steps": steps, "running": running, "outs": outs,
		"storeys": maxi(1, int(inst.get("storeys", 1))), "cap": CityModel.floor_cap(def),
		"members": api.state.members_of(org) if not org.is_empty() else 0,
		"why": stall_of(api, inst),
	}


## 这座楼为什么有（表里的一格）：某个组织的设施 / 村民居住 / 聚落的公共建筑（市政厅 / 仓库，没有组织进驻）/ 空置待进驻。
## 「谁建的」经济状态里没有记录（建筑实例只有类型 / 层数 / 软装 / 所驻组织），这里不编：仓库既可能开局自带、
## 也可能是工程队缺容时自动再建的（SimPopulation._advance_engineer），分不出，只写归属。
static func why_of(api, inst: Dictionary) -> String:
	var def: Dictionary = CityModel.DB.get_building(String(inst.get("type", "")))
	if String(inst.get("type", "")) == "town_hall":
		return "聚落中枢"
	if not String(inst.get("org_id", "")).is_empty():
		return "%s的设施" % String(api.get_org(String(inst.get("org_id", ""))).get("name", ""))
	if bool(def.get("prebuilt", false)):
		return "聚落公产"
	if String(inst.get("type", "")) == "house":
		return "村民居住"
	return "空置·待进驻"


## 某座仓库是不是矿井卫星区的那座（卫星仓给矿场堆容 +80）
static func is_satellite(api, inst: Dictionary) -> bool:
	for e in (api.state.city_satellite as Array):
		if String((e as Dictionary).get("instance_id", "")) == String(inst.get("id", "")):
			return true
	return false


## 现有建筑表的一行（纯读）：{name, why, status: [整句, 中句, 短句], tone, more: [可扩建的几句], name_tone, tip}。
## 现状按楼的种类取：有工序的组织 → 在编 / 运转几道 / 出什么（停摆写整句原因）；
## 民居 → 床位；仓库 → 库容（卫星仓写它的用处）；市政厅 → 在编与槽数。
## 放不进就退中句、短句；还能怎么扩另起一格（more_of）。
static func existing_row(api, btype: String, idx: int) -> Dictionary:
	var inst: Dictionary = api.state.building(btype, idx)
	if inst.is_empty():
		return {}
	var s := building_state(api, inst)
	var def: Dictionary = s["def"]
	var storeys := int(s["storeys"])
	var members := int(s["members"])
	var steps: Array = s["steps"]
	var why := String(s["why"])
	var rest := is_rest(why)
	var stalled := not why.is_empty() and not rest
	var full := ""
	var mid := ""
	var short := ""
	var tone := StickTokens.TEXT
	var detail := ""
	if not steps.is_empty():
		var out_text := ""
		for g in (s["outs"] as Array):
			out_text += ("" if out_text.is_empty() else "/") + CityModel.DB.goods_name(String(g))
		if not why.is_empty():
			full = "在编 %d · 停摆：%s" % [members, why]
			mid = "在编 %d · %s" % [members, stall_tag(why)]
			short = stall_tag(why) if rest else "停摆"
			tone = StickTokens.TEXT_DIM if rest else StickTokens.DANGER
		elif int(s["running"]) > 0:
			var all_running: bool = int(s["running"]) == steps.size()
			# 出物只列进城库存的（半成品不出厂）；在跑的工序只出半成品时不写「出」
			var made := "" if out_text.is_empty() else " · 出 %s" % out_text
			full = "在编 %d · 运转 %d/%d 道%s" % [members, int(s["running"]), steps.size(), made]
			mid = "在编 %d · 运转 %d/%d 道" % [members, int(s["running"]), steps.size()]
			short = "在编 %d" % members
			tone = StickTokens.SUCCESS if all_running else StickTokens.TEXT
		else:
			full = "在编 %d · %d 道工序都没开" % [members, steps.size()]
			mid = "在编 %d · 工序没开" % members
			short = "在编 %d" % members
		var parts := PackedStringArray()
		for st in steps:
			parts.append("%s %s" % [String((st as Dictionary).get("name", "")),
					String(CityModel.STEP_STATE[CityModel.step_state(api, s["org"], st as Dictionary)])])
		detail = "、".join(parts)
	elif not (s["org"] as Dictionary).is_empty():
		var slots := ((s["org"] as Dictionary).get("slots", {}) as Dictionary).size()
		full = "在编 %d · %d 槽" % [members, slots] if btype == "town_hall" else "在编 %d" % members
		short = "在编 %d" % members
		tone = StickTokens.TEXT if members > 0 else StickTokens.DANGER
	elif btype == "house":
		var beds := (8 if (inst.get("interior", {}) as Dictionary).has("床铺") else 4) * storeys
		full = "床位 %d · %d/%d 层" % [beds, storeys, int(s["cap"])]
		short = "床位 %d" % beds
	elif btype == "warehouse":
		full = "卫星仓 · 矿堆容 +80" if is_satellite(api, inst) else "库容 %d/类" % int(float(api.state.knobs.get("capacity", 600.0)))
		short = "卫星仓" if is_satellite(api, inst) else "仓库"
	else:
		full = "空置"
		short = "空置"
		tone = StickTokens.TEXT_DIM
	if mid.is_empty():
		mid = short
	return {
		"name": display_name(api, btype, idx), "why": why_of(api, inst),
		"status": [full, mid, short], "tone": tone, "more": more_of(api, btype, idx, s, inst),
		"name_tone": StickTokens.DANGER if stalled else StickTokens.TEXT,
		"tip": existing_tip(api, btype, idx, s, why, detail),
	}


## 这座楼还能怎么扩（表里的「可扩建」一格，自长到短的几句；都没有＝空串）：没到层数上限＝可加层，
## 软装没装齐（不算在装的）＝可装几样。两样都有时放不进就退「加层·软装」。
static func more_of(api, btype: String, idx: int, s: Dictionary, inst: Dictionary) -> Array:
	var floor_ok := int(s["storeys"]) < int(s["cap"])
	var left := 0
	var pending: Dictionary = CityModel.interior_orders_on(api, btype, idx)
	for entry in ((s["def"] as Dictionary).get("interior", []) as Array):
		var item := String((entry as Dictionary).get("item", ""))
		if not (inst.get("interior", {}) as Dictionary).has(item) and not pending.has(item):
			left += 1
	if floor_ok and left > 0:
		return ["可加层·软装 %d 样" % left, "加层·软装 %d" % left, "加层·软装"]
	if floor_ok:
		return ["可加层"]
	if left > 0:
		return ["软装 %d 样" % left, "软装可装"]
	return [""]


## 现有建筑表一行的悬停全文：楼的名 / 材质 / 层数 / 占格，定义里的说明，为什么有，所驻组织与逐道工序。
static func existing_tip(api, btype: String, idx: int, s: Dictionary, why: String, detail: String) -> String:
	var def: Dictionary = s["def"]
	var lines: PackedStringArray = ["%s｜%s｜%d/%d 层｜占 %d 格" % [display_name(api, btype, idx),
			CityModel.material_name(def), int(s["storeys"]), int(s["cap"]), int(def.get("width", 8))],
			String(def.get("desc", ""))]
	var org: Dictionary = s["org"]
	if not org.is_empty():
		lines.append("为什么有：%s的设施（在编 %d）" % [String(org.get("name", "")), int(s["members"])])
		if not detail.is_empty():
			lines.append(detail)
		if not why.is_empty():
			lines.append("停摆：" + why)
	elif bool(def.get("prebuilt", false)):
		lines.append("为什么有：聚落的公共建筑，没有组织进驻" + ("；仓库缺容时工程队会自动再建一座"
				if btype == "warehouse" else ""))
	elif btype == "house":
		lines.append("为什么有：村民的居住位——有空位，移民来投")
	else:
		lines.append("空置：建成后还没有组织进驻")
	lines.append("点这一行看内部结构 / 加层 / 软装")
	return "\n".join(lines)
