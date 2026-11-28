extends RefCounted
## 聚落面板·视图模型（纯读 economy api，零副作用）：结构签名 / 组织分列 / 槽位芯片 /
## 构筑候选示因 / 文案拼装。规则口径以 scripts/sim/* 为准，本文件只把状态翻译成
## 面板可直接画的行与标签；需要拦拒的判据与 sim 同序（校验双轨会漂移）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimOrgsScript := preload("res://modules/economy/scripts/sim/sim_orgs.gd")

## 岗位三分类（必须/半必须/增益）：类属是「画在画面里的颜色」——走内容色母题
## （槽位行首那根细条），不占语义色位（红＝缺、琥珀＝选中、绿＝在编另有其义）
const POS_LABEL := {"must": "必须", "semi": "半必须", "gain": "增益"}
const POS_COLOR := {"must": &"blood_earth", "semi": &"sand", "gain": &"sky_blue"}
## 一天的小时数：世界时钟的 game_time 是 0~24 的小时环（core/autoload/world_state.gd）
const DAY_HOURS := 24.0


static func pos_color(pos: String) -> Color:
	return StickTokens.content_color(POS_COLOR.get(pos, &"sky_blue"))


static func _join(values: Array) -> String:
	var out := PackedStringArray()
	for v in values:
		out.append(String(v))
	return ",".join(out)


# ───────────────────────── 结构签名 ─────────────────────────

## 结构指纹：组织/槽位人员/机构入驻/筹建单/施工单环节态/建筑座/人口归属/选中态
## 等结构性事实拼成一串。变了才重建页面节点；进度/库存/速率等数值不进指纹
## （走活绑定回填），所以读条连续、悬停不中断、滚动不跳。
static func structure_key(api, extra: String = "") -> String:
	var k := PackedStringArray()
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		if o.is_empty():
			continue
		k.append("O%s|%s|%s|%d" % [String(o.get("id", "")), String(o.get("name", "")),
				String(o.get("building_id", "")), int(o.get("train_lv", 0))])
		for fn in (o.get("slots", {}) as Dictionary):
			var slot: Dictionary = o.slots[fn]
			k.append("%s=%s>%s" % [String(fn), _join(slot.get("persons", [])),
					String(slot.get("institution", ""))])
	for task in api.state.org_tasks:
		k.append("T%s.%s.%s.%s" % [String(task.get("container_id", "")), String(task.get("slot", "")),
				String(task.get("template", "")), String(task.get("holder_id", ""))])
	for order in api.get_build_orders():
		var flags := ""
		for ph in (order.get("phases", []) as Array):
			var done := float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0))
			flags += "%s%s%s%s%s;" % [String(ph.get("id", "")), "p" if bool(ph.get("paid", false)) else "-",
					"w" if bool(ph.get("waiting", false)) else "-",
					"n" if bool(ph.get("nostaff", false)) else "-", "d" if done else "-"]
		k.append("B%s|%s|%s|%s|%d|%s" % [String(order.get("id", "")), String(order.get("kind", "")),
				String(order.get("type", "")), String(order.get("item", "")),
				int(order.get("idx", -1)), flags])
	for p in api.get_people():
		k.append("P%s|%s|%s" % [String(p.get("id", "")), String(p.get("org_id", "")),
				String(p.get("slot", ""))])
	k.append("C|%s|%s|%s" % [_wing(api.state.city_left), _wing(api.state.city_right),
			_wing(api.state.city_satellite)])
	k.append("I|%s" % str(api.get_intake()))
	k.append("S|%s" % extra)
	return "|".join(k)


static func _wing(entries: Array) -> String:
	var out := PackedStringArray()
	for e in entries:
		out.append(String(e.get("instance_id", "")))
	return ",".join(out)


# ───────────────────────── 组织分列 ─────────────────────────

## 入驻关系 {org_id: {org: 宿主 id, fn: 宿主槽名}}。
static func hosts(api) -> Dictionary:
	var out := {}
	for oid_v in api.get_order():
		var o: Dictionary = api.get_org(String(oid_v))
		for fn in (o.get("slots", {}) as Dictionary):
			var inst := String(o.slots[fn].get("institution", ""))
			if not inst.is_empty() and not api.get_org(inst).is_empty():
				out[inst] = {"org": String(o.get("id", "")), "fn": String(fn)}
	return out


## 组织分列：列＝嵌套深度；列内按「父卡槽序」排列（连线起点序＝落点序，兄弟不交叉）。
## 返回 [[org, ...], ...]，下标即列号（0 = 根）。
static func org_columns(api) -> Array:
	var host := hosts(api)
	var depth := {}
	for oid_v in api.get_order():
		var id := String(oid_v)
		var d := 0
		var cursor := id
		while host.has(cursor) and d < 8:
			cursor = String(host[cursor]["org"])
			d += 1
		if d == 0 and id != "o001":
			d = 1   # 未入驻的非根组织与一级子节点同列
		depth[id] = d
	var by_depth := {}
	var max_depth := 0
	for oid_v in api.get_order():
		var id := String(oid_v)
		if api.get_org(id).is_empty():
			continue
		var d := int(depth[id])
		max_depth = maxi(max_depth, d)
		if not by_depth.has(d):
			by_depth[d] = []
		(by_depth[d] as Array).append(id)
	var cols: Array = []
	var prev: Array = []
	for d in max_depth + 1:
		var ids: Array = (by_depth.get(d, []) as Array).duplicate()
		if d > 0 and not prev.is_empty():
			ids.sort_custom(func(a: String, b: String) -> bool:
				return _order_key(api, host, prev, a) < _order_key(api, host, prev, b))
		prev = ids
		var col: Array = []
		for id in ids:
			col.append(api.get_org(id))
		cols.append(col)
	return cols


static func _order_key(api, host: Dictionary, prev: Array, id: String) -> int:
	if not host.has(id):
		return 1000000000
	var h: Dictionary = host[id]
	var parent_slots: Array = (api.get_org(String(h["org"])).get("slots", {}) as Dictionary).keys()
	return prev.find(String(h["org"])) * 1000 + parent_slots.find(String(h["fn"]))


# ───────────────────────── 人员 / 槽位文案 ─────────────────────────

static func person_line(p: Dictionary) -> String:
	if p.is_empty():
		return "?"
	var a: Dictionary = p.get("attrs", {})
	var skills: Array = p.get("skills", [])
	return "%s 力%d 智%d 敏%d 巧%d 组%d%s" % [String(p.get("name", "村民")), int(a.get("str", 5)),
			int(a.get("int", 5)), int(a.get("agi", 5)), int(a.get("cft", 5)), int(a.get("cmd", 5)),
			"｜会" + "/".join(skills) if not skills.is_empty() else ""]


## 同名在编聚合：[{label, tip}]——同质化槽一颗「村民×3」芯片，悬停见个体档。
static func person_chips(api, pids: Array) -> Array:
	var groups := {}
	for pid_v in pids:
		var p: Dictionary = api.get_person(String(pid_v))
		var name := "?" if p.is_empty() else String(p.get("name", "村民"))
		if not groups.has(name):
			groups[name] = {"count": 0, "tips": PackedStringArray()}
		groups[name]["count"] = int(groups[name]["count"]) + 1
		# 取出再写回：对字典里的打包数组做转换后 append 落在副本上（单测抓过——提示只剩空串）
		var tips: PackedStringArray = groups[name]["tips"]
		tips.append(person_line(p))
		groups[name]["tips"] = tips
	var out: Array = []
	for name in groups:
		var g: Dictionary = groups[name]
		var count := int(g["count"])
		out.append({"label": "%s×%d" % [name, count] if count > 1 else String(name),
				"tip": "\n".join(g["tips"])})
	return out


static func idle_count(api) -> int:
	return api.state.idle_people().size()


## 两步确认布防时长（毫秒）：撤下作废筹建 / 解散组织等毁损操作，首点布防、再点执行
const ARM_MS := 2500


## 两步确认：首次调用布防并返回 false，布防期内再调返回 true 并撤防。
## 布防登记在 panel.armed（{key: 到期毫秒}）；过期后调 on_expire（按钮还原文案）。
static func two_step(panel, key: String, on_expire: Callable = Callable()) -> bool:
	var now := Time.get_ticks_msec()
	if int(panel.armed.get(key, 0)) > now:
		panel.armed.erase(key)
		return true
	panel.armed[key] = now + ARM_MS
	var tree: SceneTree = panel.get_tree() if panel.is_inside_tree() else null
	if tree != null and on_expire.is_valid():
		tree.create_timer(ARM_MS / 1000.0).timeout.connect(func() -> void:
			if int(panel.armed.get(key, 0)) <= Time.get_ticks_msec():
				on_expire.call())
	return false


## 槽定义（{fn, n, pos, lead, role, terrain, step, req, homog}）
static func slot_def(org: Dictionary, slot_name: String) -> Dictionary:
	return ((org.get("slots", {}) as Dictionary).get(slot_name, {}) as Dictionary).get("def", {}) as Dictionary


## 设备明面前提未达（如训练场·木人桩）：看本组织所驻那座，不蹭全城。
## 返回拒因文案；空 = 可用。只 req.b 无设备项时，驻了对应建筑即通过。
static func req_locked(api, org: Dictionary, slot_name: String) -> String:
	var req: Dictionary = slot_def(org, slot_name).get("req", {})
	if req.is_empty():
		return ""
	var item := String(req.get("item", ""))
	var ok: bool = api.state.org_equip(org, item) if not item.is_empty() \
			else not String(org.get("building_id", "")).is_empty()
	return "" if ok else "需%s%s" % [String(req.get("b", "")), "·" + item if not item.is_empty() else ""]


## 该槽在办的筹建任务（字典引用，读条进度现读；空 = 无）
static func task_on(api, org_id: String, slot_name: String) -> Dictionary:
	for task in api.state.org_tasks:
		if String(task.get("container_id", "")) == org_id and String(task.get("slot", "")) == slot_name:
			return task
	return {}


## 筹建还剩多少游戏小时：读条每拍按 dt 推进（SimOrgs.tick_org_tasks），进度与需要量都是小时，
## 所以剩余直接相减（视图模型直算，不走 api——这是读条的显示换算，不是模拟规则）。
static func task_remaining(task: Dictionary) -> float:
	return maxf(0.0, float(task.get("need", 0.0)) - float(task.get("progress", 0.0)))


## 时长文案（施工预计与筹建剩余共用）：向上取整——读条按 0.25 时步进，向下取整会让
## 玩家等到超时；超过两天（48 时）改写成天，免得「约 63 时」这种读不出量级的数。
static func hours_label(hours: float) -> String:
	if hours > DAY_HOURS * 2.0:
		return "%d 天" % ceili(hours / DAY_HOURS)
	return "%d 时" % maxi(1, ceili(hours))


# ───────────────────────── 构筑候选 ─────────────────────────

## 候选的拒因（空 = 可筹建）。与 SimOrgs.start_org_task / create_org_at 同序：
## 先任命后构筑（设计档「先放人后构筑」）→ 明面前提 → 实物资费 → 重复在办。
static func candidate_blocked(api, org: Dictionary, slot_name: String, tpl: Dictionary) -> String:
	var slot: Dictionary = (org.get("slots", {}) as Dictionary).get(slot_name, {})
	if slot.is_empty():
		return "槽不存在"
	if not String(slot.get("institution", "")).is_empty():
		return "此槽已入驻机构"
	if (slot.get("persons", []) as Array).is_empty():
		return "先任命：在编首位者筹建后转任新组织主管"
	var cost: Dictionary = tpl.get("cost", {})
	var prereq := String(cost.get("prereq_skill", ""))
	if not prereq.is_empty() and not _faction_knows(api, prereq):
		return "明面前提未满足：在编有人会「%s」" % prereq
	var goods: Dictionary = cost.get("goods", {})
	if not goods.is_empty() and not api.can_pay(goods):
		return "资源不足：%s" % cost_text(goods)
	if not task_on(api, String(org.get("id", "")), slot_name).is_empty():
		return "此槽已有筹建在办"
	return ""


## 候选的警示（不拦）：此类组织必须进驻对应建筑，现无空座——建成后自动进驻。
static func candidate_warning(api, tpl: Dictionary) -> String:
	var bldg := String(tpl.get("bldg", ""))
	if bldg.is_empty():
		return ""
	for inst in api.state.buildings_of_type(bldg):
		if String(inst.get("org_id", "")).is_empty():
			return ""
	return "无空置%s——可先筹建，建筑落成后自动进驻" % String(DB.get_building(bldg).get("name_zh", bldg))


## 候选模板的一句话简介：工序链（原木→木材→…）或岗位构成（伐木队长/伐木×4/…）。
static func candidate_desc(tpl: Dictionary) -> String:
	var steps: Array = tpl.get("steps", [])
	if not steps.is_empty():
		var parts := PackedStringArray()
		for st in steps:
			parts.append(step_recipe(st))
		return "→".join(parts)
	var parts2 := PackedStringArray()
	for s in (tpl.get("slots", []) as Array):
		parts2.append(String(s.get("fn", "")) + ("×%d" % int(s.get("n", 1)) if bool(s.get("homog", false)) else ""))
	return "/".join(parts2)


static func _faction_knows(api, art: String) -> bool:
	for p in api.get_people():
		if not String(p.get("org_id", "")).is_empty() and (p.get("skills", []) as Array).has(art):
			return true
	return false


static func cost_text(cost: Dictionary) -> String:
	if cost.is_empty():
		return "无"
	var parts := PackedStringArray()
	for goods_id in cost:
		parts.append("%d%s" % [int(float(cost[goods_id])), DB.goods_name(String(goods_id))])
	return " ".join(parts)


## 厂内半成品的中文名（01 §2.6：铁水/毛坯/淬火件一类中间物不出厂，物品表不登）。
## 键 = 工序表的 wip / wip_in 标识——配方文案与剖视图读这里，内部标识不进画面。
const WIP_NAMES := {
	"molten_iron": "铁水", "billet": "毛坯", "quenched_blade": "淬火件",
	"refined_herb": "净药材", "cart_parts": "车料",
}


static func wip_name(wip_id: String) -> String:
	if WIP_NAMES.has(wip_id):
		return String(WIP_NAMES[wip_id])
	var named := DB.goods_name(wip_id)
	return named if not named.is_empty() else wip_id


## 工序配方文案：投入→产出（半成品为厂内物品，取中文名）。与 sim.js stepDesc 同口径。
static func step_recipe(st: Dictionary) -> String:
	var left := ""
	var in_city: Dictionary = st.get("in_city", {})
	if not in_city.is_empty():
		left = _goods_short(in_city)
	else:
		left = wip_name(String(st.get("wip_in", "")))
		var alt: Dictionary = st.get("alt_city", {})
		if not alt.is_empty():
			left += "/" + _goods_short(alt)
	var right := ""
	var out_city: Dictionary = st.get("out_city", {})
	if not out_city.is_empty():
		right = _goods_short(out_city)
	else:
		right = wip_name(String(st.get("wip", "")))
	return "%s→%s" % [left, right]


## 料单缺口文案（空 = 付得起）：只列缺的那几项——「缺 3铁矿 2木瓦」比整张料单一眼看得清。
static func shortage_text(api, cost: Dictionary) -> String:
	var stocks: Dictionary = api.get_stocks()
	var parts := PackedStringArray()
	for goods_id in cost:
		var lack := float(cost[goods_id]) - float(stocks.get(String(goods_id), 0.0))
		if lack > 0.001:
			parts.append("%d%s" % [int(ceilf(lack)), DB.goods_name(String(goods_id))])
	return "" if parts.is_empty() else "缺 " + " ".join(parts)


## 组织指令现值：设置缺键取 sim 的默认档（SimOrgs.DEFAULT_SETTINGS，按模板 id 或模板
## 中文名查——那张表两种键都出现过），再缺取首选项——画面不出现「装卸规则：」这种空值。
static func setting_of(org: Dictionary, key: String, choices: Array = []) -> String:
	var value := String((org.get("settings", {}) as Dictionary).get(key, ""))
	if not value.is_empty():
		return value
	var template := String(org.get("template", ""))
	var defaults: Dictionary = SimOrgsScript.DEFAULT_SETTINGS.get(template,
			SimOrgsScript.DEFAULT_SETTINGS.get(String(DB.get_org(template).get("name_zh", "")), {}))
	var fallback := String(defaults.get(key, ""))
	if not fallback.is_empty():
		return fallback
	return String(choices[0]) if not choices.is_empty() else ""


static func _goods_short(cost: Dictionary) -> String:
	var parts := PackedStringArray()
	for goods_id in cost:
		var n := float(cost[goods_id])
		parts.append(("%d" % int(n) if is_equal_approx(n, floorf(n)) else "%.1f" % n) + DB.goods_name(String(goods_id)))
	return "+".join(parts)


static func slot_cap(api, org: Dictionary, slot_name: String) -> int:
	return SimOrgsScript.slot_cap(api.state, org, slot_name)
