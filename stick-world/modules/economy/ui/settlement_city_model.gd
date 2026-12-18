extends RefCounted
## 建造页视图模型（纯读 economy api，零副作用）：材质定层 / 城市街带布局 / 落位锚点 /
## 施工环节态 / 工序态 / 剖视内构布局。拦拒判据一律调 SimConstruction.build_blocked
## （按钮禁用态与开工校验同一真相源），本文件只补它不覆盖的展示态。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const Construction := preload("res://modules/economy/scripts/sim/sim_construction.gd")
const Production := preload("res://modules/economy/scripts/sim/sim_production.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")

## 材质定层（裁决38）：层数上限由材质决定。color = 内容色母题（StickTokens）
const MATERIALS := {
	"thatch": {"name": "茅草棚", "floors": 1, "color": &"sand"},
	"wood": {"name": "木板房", "floors": 3, "color": &"wood"},
	"stone": {"name": "石头房", "floors": 4, "color": &"stone"},
	"brick": {"name": "砖瓦房", "floors": 5, "color": &"brick"},
}
const FORM_LABEL := {"棚": "棚", "屋": "屋", "架": "架"}
## 建筑门禁的展示名（build_blocked 回的是解锁 id）
const UNLOCK_NAMES := {
	"tech_smithing": "锻造", "tech_medicine": "医药", "tech_education": "教育", "tech_military_1": "军制",
}
## 环节态 → 文案与色（施工队列条 / 加层步进条 / 街带施工块共用）。
## 色 = 语义色口径（settlement_type.gd）：完成绿 / 等料·缺工种红 / 施工中浅灰白 / 待前置·排队淡
const PHASE_STATE := {
	"done": {"label": "完成", "color": "ok"},
	"wait": {"label": "待前置", "color": "dim"},
	"material": {"label": "等料", "color": "bad"},
	"crew": {"label": "缺工种", "color": "bad"},
	"run": {"label": "施工中", "color": "ink"},
	"queue": {"label": "排队", "color": "dim"},
}
## 工序态 → 文案（产出 / 停摆原因）
const STEP_STATE := {
	"running": "运转中", "no_building": "未驻建筑", "no_equip": "缺设备", "no_worker": "槽位空置",
	"no_art": "缺手艺", "target": "库存达标·歇线", "wip_full": "厂内堆满·停机", "no_input": "缺原料",
}


static func state_color(kind: String) -> Color:
	match kind:
		"ok":
			return StickTokens.SUCCESS
		"bad":
			return StickTokens.DANGER
		"hot":
			return StickTokens.ACCENT
		"ink":
			return StickTokens.TEXT
		_:
			return StickTokens.TEXT_DIM


# ───────────────────────── 材质定层 ─────────────────────────

static func material_of(def: Dictionary) -> String:
	var m := String(def.get("material", ""))
	if not m.is_empty():
		return m
	return "thatch" if String(def.get("form", "")) == "棚" else "wood"


static func material_name(def: Dictionary) -> String:
	return String(MATERIALS[material_of(def)]["name"])


static func material_color(def: Dictionary) -> Color:
	return StickTokens.content_color(MATERIALS[material_of(def)]["color"])


## 层数上限：取材质表（与 def.floors 由数据表一致性单测钉死，防两处漂移）。
static func floor_cap(def: Dictionary) -> int:
	return int(MATERIALS[material_of(def)]["floors"])


## 壳体文案：宽度 × 形制 × 材质 × 层数上限（建筑外观与建材正交设计 §一：壳体＝材质 ×
## 宽度 × 层数）。四项都读经济 def 的 width / form / material / floors——材质定外观与
## 层数、建造消耗归材质表，功能归模块；建材链接上后壳体卡按同一组字段对号。
static func shell_text(def: Dictionary) -> String:
	return "占%d格·%s·%s·上限%d层" % [int(def.get("width", 8)),
			String(FORM_LABEL.get(String(def.get("form", "")), "")), material_name(def), floor_cap(def)]


## 壳体卡标识（卡库命名 `shell_<material>_f<floors>_w<width>`，建筑线烘卡；这里只拼名字
## 供对照，不取素材——街带摆卡归 HD-2D）。
static func shell_id(def: Dictionary) -> String:
	return "shell_%s_f%d_w%d" % [material_of(def), floor_cap(def), int(def.get("width", 8))]


# ───────────────────────── 城市街带布局 ─────────────────────────

static func _entry(api, e: Dictionary, kind: String) -> Dictionary:
	var btype := String(e.get("type", ""))
	var list: Array = api.state.buildings_of_type(btype)
	var idx := -1
	for i in list.size():
		if String(list[i].get("id", "")) == String(e.get("instance_id", "")):
			idx = i
	return {"kind": kind, "type": btype, "idx": idx, "w": int(DB.get_building(btype).get("width", 8))}


## 街带格序（左→右）：左翼（外→内）+ 市政厅 + 右翼（内→外）；在途施工块排在所属翼的最外端。
## 翼内存序＝离厅向外（先排的靠厅）；卫星区单列。返回 {cells, satellite}，
## 条目 {kind: hall/block/pending, type, idx, w, order}。
static func strip_layout(api) -> Dictionary:
	var cells: Array = []
	var left_pending: Array = []
	var right_pending: Array = []
	for order in api.get_build_orders():
		if String(order.get("kind", "")) != "shell":
			continue
		var btype := String(order.get("type", ""))
		var entry := {"kind": "pending", "type": btype, "idx": -1, "order": order,
				"w": int(DB.get_building(btype).get("width", 8))}
		match String(order.get("side", "右")):
			"左":
				left_pending.append(entry)
			"矿卫":
				pass
			_:
				right_pending.append(entry)
	for i in range(left_pending.size() - 1, -1, -1):
		cells.append(left_pending[i])
	for i in range((api.state.city_left as Array).size() - 1, -1, -1):
		cells.append(_entry(api, api.state.city_left[i], "block"))
	cells.append({"kind": "hall", "type": "town_hall", "idx": 0,
			"w": int(DB.get_building("town_hall").get("width", 16))})
	for e in api.state.city_right:
		cells.append(_entry(api, e, "block"))
	for e in right_pending:
		cells.append(e)
	var satellite: Array = []
	for e in api.state.city_satellite:
		satellite.append(_entry(api, e, "block"))
	for order in api.get_build_orders():
		if String(order.get("kind", "")) == "shell" and String(order.get("side", "右")) == "矿卫":
			satellite.append({"kind": "pending", "type": String(order.get("type", "")), "idx": -1,
					"order": order, "w": int(DB.get_building(String(order.get("type", ""))).get("width", 8))})
	return {"cells": cells, "satellite": satellite}


## 落位锚点：左翼端 / 右翼端 / 卫星区端。side 与 queue_shell 的 side 同名。
static func anchors() -> Array:
	return [{"side": "左", "label": "左翼端"}, {"side": "右", "label": "右翼端"}, {"side": "矿卫", "label": "卫星区"}]


## 某型建筑能否落到某锚点：卫星区只收仓库（矿场堆容 +80 的分布式仓）。
static func anchor_valid(btype: String, side: String) -> bool:
	return side != "矿卫" or btype == "warehouse"


# ───────────────────────── 施工 ─────────────────────────

static func _phase_done(phases: Array, phase_id: String) -> bool:
	for ph in phases:
		if String(ph.get("id", "")) == phase_id:
			return float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0))
	return true


## 环节态：done / wait（等前置）/ material（等料）/ crew（缺工种）/ run / queue。
## 队首之外的单子整单排队（只推进队首）；无任何工种时 sim 不标旗，这里按在编直算。
static func phase_state(api, order: Dictionary, phases: Array, ph: Dictionary) -> String:
	if float(ph.get("done", 0.0)) >= float(ph.get("vol", 0.0)):
		return "done"
	for dep in (ph.get("deps", []) as Array):
		if not _phase_done(phases, String(dep)):
			return "wait"
	var orders: Array = api.get_build_orders()
	if orders.is_empty() or orders[0] != order:
		return "queue"
	if not bool(ph.get("paid", false)) and not api.can_pay(ph.get("cost", {})):
		return "material"
	var crews := Orgs.collect_crews(api.state)
	if (crews.get(String(ph.get("trade", "小工")), []) as Array).is_empty():
		return "crew"
	return "run"


## 施工单的时间预期文案（建造页三处共用）："" = 排队中（-2）/ 查不到这一单；
## "约 N 时"；"停：<环节名><等料 / 缺工种>"。数值与判定都在 sim（SimConstruction.estimate_hours），
## 这里只把 -1 / -2 翻成人话。
static func order_eta_text(api, order: Dictionary) -> String:
	var eta: float = api.build_eta(String(order.get("id", "")))
	if eta == Construction.ETA_QUEUED:
		return ""
	if eta == Construction.ETA_BLOCKED:
		return "停：" + push_reason(api, order)
	return "约 " + Model.hours_label(eta)


## 这一单卡在哪一道：第一条等料 / 缺工种的环节（「铺顶等料」）；都查不出来（超估算上限）
## 时给「推不动」——悬停里的完整原因归停摆行与环节态，这里只要一个说得清的短因。
static func push_reason(api, order: Dictionary) -> String:
	var phases: Array = order.get("phases", [])
	for ph in phases:
		var code := phase_state(api, order, phases, ph)
		if code == "material" or code == "crew":
			return String(ph.get("name", "")) + String(PHASE_STATE[code]["label"])
	return "推不动"


## 该座的加层在办单（空 = 无）。
static func floor_order_on(api, btype: String, idx: int) -> Dictionary:
	for order in api.get_build_orders():
		if String(order.get("kind", "")) == "floor" and String(order.get("type", "")) == btype \
				and int(order.get("idx", -1)) == idx:
			return order
	return {}


## 该座的在途安装单 {item: order}。
static func interior_orders_on(api, btype: String, idx: int) -> Dictionary:
	var out := {}
	for order in api.get_build_orders():
		if String(order.get("kind", "")) == "interior" and String(order.get("type", "")) == btype \
				and int(order.get("idx", -1)) == idx:
			out[String(order.get("item", ""))] = order
	return out


## 开工拒因（空 = 可开工）：转调 SimConstruction.build_blocked，解锁 id 译成展示名。
static func blocked(api, kind: String, btype: String, item: String, idx: int) -> String:
	var why := Construction.build_blocked(api.state, kind, btype, item, idx)
	if why.begins_with("未解锁："):
		var id := why.trim_prefix("未解锁：")
		return "未解锁：%s" % String(UNLOCK_NAMES.get(id, id))
	return why


## 室内格：已用 / 容量（每层＝占格宽 × 2；在途安装单也占格）
static func interior_used(api, btype: String, idx: int) -> int:
	return Construction.interior_used(api.state, btype, idx)


static func interior_cap(api, btype: String, idx: int) -> int:
	var inst: Dictionary = api.state.building(btype, idx)
	return Construction.interior_cap(btype, int(inst.get("storeys", 1)))


static func plan_of(api, kind: String, btype: String, item: String = "") -> Array:
	return Construction.plan_of(api.state, kind, btype, item)


static func plan_total(phases: Array) -> Dictionary:
	return Construction.plan_total(phases)


# ───────────────────────── 工序 ─────────────────────────

## 工序态：running / no_building / no_equip / no_worker / no_art / target / wip_full / no_input。
## 与 SimProduction.stall_info 的判序同构（有在编、驻建筑、设备、手艺、堆位、原料），
## 细到单道工序——哪道停、停在什么上。
static func step_state(api, org: Dictionary, st: Dictionary) -> String:
	var state = api.state
	var step_name := String(st.get("name", ""))
	if String(org.get("building_id", "")).is_empty():
		return "no_building"
	if not state.org_equip(org, String(st.get("equip", ""))):
		return "no_equip"
	if (Orgs.slot_persons(org, step_name)).is_empty():
		return "no_worker"
	var art := String(st.get("art", ""))
	if not art.is_empty() and not Orgs.members_have(state, org, art):
		return "no_art"
	if Production.step_target_hit(state, org, st):
		return "target"
	var wip: Dictionary = api.get_wip().get(String(org.get("id", "")), {})
	var wip_out := String(st.get("wip", ""))
	if not wip_out.is_empty() and float(wip.get(wip_out, 0.0)) >= 20.0:
		return "wip_full"
	# 流水线上每拍都产出又用完的中间料，期末库存为零，仍属实际在产。
	var activity: Dictionary = state.factory_activity.get(org.get("id", ""), {})
	if activity.get("steps", {}).has(step_name) and Production.stall_info(state, org).is_empty():
		return "running"
	var in_city: Dictionary = st.get("in_city", {})
	if not in_city.is_empty():
		for goods_id in in_city:
			if float(api.get_stocks().get(String(goods_id), 0.0)) < 0.001:
				return "no_input"
		return "running"
	var wip_in := String(st.get("wip_in", ""))
	if not wip_in.is_empty():
		var alt: Dictionary = st.get("alt_city", {})
		var alt_ok := not alt.is_empty()
		for goods_id2 in alt:
			if float(api.get_stocks().get(String(goods_id2), 0.0)) < 0.001:
				alt_ok = false
		if float(wip.get(wip_in, 0.0)) <= 0.001 and not alt_ok:
			return "no_input"
	return "running"


## 工序态配色：运转绿（在编在产）；各种「缺」红（缺人 / 缺建筑 / 缺设备 / 缺手艺 / 缺原料 /
## 堆满停机）；达标歇线淡（是决策不是故障）。
static func step_state_color(code: String) -> Color:
	match code:
		"running":
			return StickTokens.SUCCESS
		"target":
			return StickTokens.TEXT_DIM
		_:
			return StickTokens.DANGER


# ───────────────────────── 剖视内构布局 ─────────────────────────

## 剖视布局（03 §4.3 默认自动布局：逐层从左到右贪心）。
## 每层格数＝占格宽 × 2；软装按目录序占 w 格，本层放不下→上层。在途安装单也占格（虚影）。
## 返回 [{floor, item, w, x0, pending}]；x0 = 层内起始格。
static func cutaway_layout(api, btype: String, idx: int) -> Array:
	var def: Dictionary = DB.get_building(btype)
	var inst: Dictionary = api.state.building(btype, idx)
	var out: Array = []
	if inst.is_empty():
		return out
	var per_floor := int(def.get("width", 4)) * 2
	var floors := maxi(1, int(inst.get("storeys", 1)))
	var pending := interior_orders_on(api, btype, idx)
	var floor := 0
	for entry in (def.get("interior", []) as Array):
		var item := String(entry.get("item", ""))
		var installed: bool = (inst.get("interior", {}) as Dictionary).has(item)
		if not installed and not pending.has(item):
			continue
		var w := int(entry.get("w", 1))
		var used := 0
		for e in out:
			if int(e["floor"]) == floor:
				used += int(e["w"])
		if used + w > per_floor and floor < floors - 1:
			floor += 1
			used = 0
		out.append({"floor": floor, "item": item, "w": w, "x0": used, "pending": not installed})
	return out


## 工位人点：工序岗的人站到他的设备格上（实心），非工序岗散在底层空格（空心）。
## 返回 [{floor, cx, filled, name}]；cx = 层内格横坐标（小数，可落在多格设备的中点）。
static func work_dots(api, btype: String, idx: int, layout: Array) -> Array:
	var inst: Dictionary = api.state.building(btype, idx)
	var out: Array = []
	if inst.is_empty():
		return out
	var def: Dictionary = DB.get_building(btype)
	var org: Dictionary = api.get_org(String(inst.get("org_id", "")))
	if org.is_empty():
		return out
	var per_floor := int(def.get("width", 4)) * 2
	var busy := {}
	for e in layout:
		for c in range(int(e["x0"]), int(e["x0"]) + int(e["w"])):
			busy["%d|%d" % [int(e["floor"]), c]] = true
	var free_cursor := 0
	for fn in (org.get("slots", {}) as Dictionary):
		var slot_name := String(fn)
		var step_index := int(Model.slot_def(org, slot_name).get("step", -1))
		var anchor := -1
		var floor := 0
		if step_index >= 0 and step_index < (org.get("steps", []) as Array).size():
			var equip := String((org.get("steps", []) as Array)[step_index].get("equip", ""))
			for e in layout:
				if String(e["item"]) == equip:
					anchor = int(e["x0"]) + int(e["w"]) * 0.5
					floor = int(e["floor"])
		for pid in Orgs.slot_persons(org, slot_name):
			var p: Dictionary = api.get_person(String(pid))
			if anchor >= 0:
				out.append({"floor": floor, "cx": anchor, "filled": true, "name": String(p.get("name", ""))})
				continue
			while free_cursor < per_floor and busy.has("0|%d" % free_cursor):
				free_cursor += 1
			if free_cursor >= per_floor:
				break
			out.append({"floor": 0, "cx": float(free_cursor) + 0.5, "filled": false,
					"name": String(p.get("name", ""))})
			free_cursor += 1
	return out
