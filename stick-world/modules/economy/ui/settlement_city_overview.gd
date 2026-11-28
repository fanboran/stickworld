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
