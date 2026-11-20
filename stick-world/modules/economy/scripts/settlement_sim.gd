class_name SettlementSim
extends RefCounted
## 聚落经济推进编排：reset/load_demo/advance/玩家操作入口。
##
## 规则分在 scripts/sim/*.gd；本类只按 sim.js 固定顺序串起来，保持单帧职责清晰。
## 纯逻辑，不触场景树/autoload；表现层经 api.gd / settlement_bridge.gd 消费。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const ROOT_ORG_ID := "o001"
const HALL_SLOTS: Array[String] = ["市长", "军事", "行政", "生产", "运输", "教育", "情报"]
const START_STOCKS := {
	"log": 30.0, "iron_ore": 0.0, "crops": 30.0, "thatch": 10.0,
	"timber": 20.0, "charcoal": 0.0, "plank": 10.0, "beam": 0.0,
	"shingle": 0.0, "door": 0.0, "window": 0.0, "iron_ingot": 0.0,
	"nail": 0.0, "iron_plate": 0.0, "rope": 0.0, "iron_sword": 0.0,
	"potion": 0.0, "handcart": 0.0,
}


# ─────────────────────────── 开局 ────────────────────────────

## 聚落最小形态：根组织「聚落」+ 市政厅/仓库各一座，10 人（你+动员官+村民×8）。
static func reset(state, seed_value: int = 0) -> void:
	state.hours = 0.0
	state.seq = {"person": 0, "org": 0, "building": 0, "order": 0}
	state.people = []
	state.orgs = {}
	state.order = []
	state.stocks = START_STOCKS.duplicate(true)
	state.buffers = {}
	state.wip = {}
	state.buildings = {}
	state.city_left = []
	state.city_right = []
	state.city_satellite = []
	state.build_orders = []
	state.org_tasks = []
	state.wear = {"cart": 0.0, "sword": 0.0}
	state.intake = {"log": false, "iron_ore": false, "crops": false}
	state.knobs = {
		"gather": 0.8, "dept_gather": 0.4, "haul": 1.2, "craft": 0.6,
		"uninfo": 0.5, "buffer": 40.0, "capacity": 600.0,
	}
	state.seed = seed_value if seed_value != 0 else randi() % 1000000
	state.auto_cooldown = 0.0
	state.pop_cooldown = 0.0
	state.feed = []
	state.snapshot = {}
	state.rates = {}
	state.mobilized = false

	# 建筑类型全量建空表；预置建筑各一座
	var all_buildings: Array = _as_array(DB.all_buildings())
	for def in all_buildings:
		state.buildings[String(def.get("id", ""))] = []
		if bool(def.get("prebuilt", false)):
			_add_building_instance(state, String(def.get("id", "")))
	# 随机初始布局：开局仓库随机落左/右翼（每局不同；seed 留档可复现）
	var rng := RandomNumberGenerator.new()
	rng.seed = state.seed
	var warehouse: Dictionary = state.building("warehouse", 0)
	if not warehouse.is_empty():
		var entry := {"type": "warehouse", "instance_id": String(warehouse.get("id", ""))}
		(state.city_left if rng.randf() < 0.5 else state.city_right).append(entry)
	for key in ["树林|log", "矿洞|iron_ore", "耕地|crops", "耕地|thatch"]:
		state.buffers[key] = 0.0

	_create_root(state)
	var you := SimOrgs.add_person_raw(state, "你",
			{"attr": {"str": 5, "int": 6, "agi": 5, "cft": 5, "cmd": 7}, "skills": ["识字"]})
	SimOrgs.put_person(state, ROOT_ORG_ID, "市长", String(you.get("id", "")))
	var officer := SimOrgs.add_person_raw(state, "动员官",
			{"attr": {"str": 6, "int": 4, "agi": 5, "cft": 4, "cmd": 6}, "skills": []})
	SimOrgs.put_person(state, ROOT_ORG_ID, "军事", String(officer.get("id", "")))
	for i in 8:
		var p := SimOrgs.add_person_raw(state, "村民")
		p["skills"] = SimOrgs.ARTS.duplicate()
	state.feed.append({"t": 0.0,
		"text": "聚落开局：根组织「聚落」+市政厅/仓库各一座。选空槽派人或构筑组织，从零搭起一切",
		"level": "good"})
	_refresh_snapshot(state)


static func _create_root(state) -> void:
	state.seq["org"] = 1
	var root := {
		"id": ROOT_ORG_ID, "template": "settlement_root", "name": "聚落",
		"building_id": "", "settings": {}, "slots": {}, "steps": [],
		"train_prog": 0.0, "train_lv": 0, "train_target": "",
	}
	var roles := {
		"市长": "统辖聚落（你）", "军事": "掌军，在编即可动员", "行政": "管理人事与组织",
		"生产": "辖采集/建造/制造三线", "运输": "启用物流系统",
		"教育": "主办教育与研究", "情报": "生成一站式信息总览",
	}
	for key in HALL_SLOTS:
		root.slots[key] = {
			"def": {"fn": key, "n": 1, "pos": "must" if key == "市长" else "gain",
				"lead": key == "市长", "role": String(roles.get(key, ""))},
			"persons": [], "institution": "",
		}
	state.orgs[ROOT_ORG_ID] = root
	state.order.append(ROOT_ORG_ID)
	# 根组织驻市政厅（预置建筑在 reset 前半段已建）
	var hall: Dictionary = state.building("town_hall", 0)
	if not hall.is_empty():
		root["building_id"] = String(hall.get("id", ""))
		hall["org_id"] = ROOT_ORG_ID


static func _add_building_instance(state, building_type: String, interior: Dictionary = {}) -> Dictionary:
	state.seq["building"] = int(state.seq.get("building", 0)) + 1
	var inst := {
		"id": "b%03d" % int(state.seq["building"]),
		"type": building_type, "storeys": 1,
		"interior": interior.duplicate(true), "org_id": "", "operational": true,
	}
	var list: Array = state.buildings.get(building_type, [])
	list.append(inst)
	state.buildings[building_type] = list
	return inst


# ─────────────────────────── 完全体样板 ────────────────────────────

## 完全体展示样板（参数面板/dev 工装载入）：满编 55 村民、六厂/采集/施工/
## 运输/军事/科研/情报/人事全树，三线收货全开，仓库近满自动扩建可见。
static func load_demo(state) -> void:
	reset(state)
	state.intake = {"log": true, "iron_ore": true, "crops": true}
	state.people = []
	state.seq["person"] = 0
	# 建筑（按座；软装设备随实例）
	_add_demo_building(state, "lumber_camp", ["办公桌椅", "工具架", "额外椅子"])
	_add_demo_building(state, "sawmill", ["锯架", "刨台"])
	_add_demo_building(state, "smithy", ["熔炉", "铁砧", "水槽", "磨石", "风箱"])
	_add_demo_building(state, "smelter", ["冶炼炉"])
	_add_demo_building(state, "charcoal_kiln", ["窑膛", "守窑棚", "炭棚"])
	for i in 7:
		_add_demo_building(state, "house", ["床铺"])
	_add_demo_building(state, "training_ground", ["木人桩", "靶场"])
	_add_demo_building(state, "barracks", [])
	_add_demo_building(state, "office", ["档案柜"])
	_add_demo_building(state, "academy", ["书架", "实验台"])
	_add_demo_building(state, "alchemy", ["切药刀", "药炉"])
	_add_demo_building(state, "woodshop", ["木工台", "组装架"])

	var you := SimOrgs.add_person_raw(state, "你")
	var officer := SimOrgs.add_person_raw(state, "动员官")
	for i in 55:
		SimOrgs.add_person_raw(state, "村民")
	var root: Dictionary = state.org(ROOT_ORG_ID)
	root["name"] = "市政厅"
	root["slots"]["市长"]["persons"] = []
	root["slots"]["军事"]["persons"] = []
	root.slots["市长"]["persons"] = [String(you.get("id", ""))]
	you["org_id"] = ROOT_ORG_ID
	you["slot"] = "市长"
	var officer_id := String(officer.get("id", ""))
	var pool: Array = state.idle_people().map(func(p): return String(p.get("id", "")))
	# 游标用单元素数组持有：GDScript lambda 按值捕获标量，直接改外层 int 不生效
	# （曾致每次 take 都从 0 取，同一批人反复顶岗、其余人闲置离乡——demo 人口 57→5）
	var cursor_ref: Array = [0]
	var take := func(n: int) -> Array:
		var start: int = int(cursor_ref[0])
		var ids: Array = pool.slice(start, start + n)
		cursor_ref[0] = start + n
		return ids
	var place := func(container: Dictionary, slot_name: String, child: Dictionary) -> void:
		if container.get("slots", {}).has(slot_name):
			container.slots[slot_name]["institution"] = String(child.get("id", ""))
	var staff := func(org_data: Dictionary, slot_name: String, n: int, ids: Array) -> void:
		for i in mini(n, ids.size()):
			SimOrgs.put_person(state, String(org_data.get("id", "")), slot_name, String(ids[i]))

	var dept := SimOrgs.add_org_raw(state, "production_bureau")
	place.call(root, "生产", dept)
	var gather := SimOrgs.add_org_raw(state, "gathering_center")
	place.call(dept, "采集", gather)
	var works := SimOrgs.add_org_raw(state, "manufacturing_center")
	place.call(dept, "制造", works)
	var eng := SimOrgs.add_org_raw(state, "construction_crew")
	place.call(dept, "建造", eng)
	var lumber := SimOrgs.add_org_raw(state, "lumber_team")
	place.call(gather, "伐木", lumber)
	var mining := SimOrgs.add_org_raw(state, "mining_team")
	place.call(gather, "采矿", mining)
	var farm := SimOrgs.add_org_raw(state, "farming_team")
	place.call(gather, "农垦", farm)
	var sawmill := SimOrgs.add_org_raw(state, "sawmill_shop")
	place.call(works, "锯木", sawmill)
	var forge_hq := SimOrgs.add_org_raw(state, "smithy_guild")
	place.call(works, "锻造", forge_hq)
	var forge := SimOrgs.add_org_raw(state, "smithy_shop")
	place.call(forge_hq, "锻造坊", forge)
	var pharmacy := SimOrgs.add_org_raw(state, "alchemy_shop")
	place.call(works, "制药", pharmacy)
	var smelter := SimOrgs.add_org_raw(state, "smelter_shop")
	place.call(works, "冶炼", smelter)
	var cartshop := SimOrgs.add_org_raw(state, "woodcraft_shop")
	place.call(works, "木器", cartshop)
	var charcoal := SimOrgs.add_org_raw(state, "charcoal_team")
	place.call(works, "烧炭", charcoal)
	var haul := SimOrgs.add_org_raw(state, "transport_team")
	place.call(root, "运输", haul)
	var store := SimOrgs.add_org_raw(state, "warehouse_office")
	place.call(haul, "库管", store)
	var army := SimOrgs.add_org_raw(state, "standing_army")
	place.call(root, "军事", army)
	# 动员官入常备军军事岗（主管）
	if not officer_id.is_empty():
		SimOrgs.put_person(state, String(army.get("id", "")), "军事", officer_id)
	var camp := SimOrgs.add_org_raw(state, "training_camp")
	place.call(army, "训练", camp)
	var sci := SimOrgs.add_org_raw(state, "research_academy")
	place.call(root, "教育", sci)
	var intel := SimOrgs.add_org_raw(state, "intel_bureau")
	place.call(root, "情报", intel)
	var hr := SimOrgs.add_org_raw(state, "hr_bureau")
	place.call(root, "行政", hr)

	staff.call(lumber, "伐木队长", 1, take.call(1))
	staff.call(lumber, "伐木", 3, take.call(3))
	staff.call(mining, "挖矿队长", 1, take.call(1))
	staff.call(mining, "挖矿", 2, take.call(2))
	staff.call(farm, "耕作队长", 1, take.call(1))
	staff.call(farm, "耕作", 2, take.call(2))
	staff.call(haul, "调度", 1, take.call(1))
	staff.call(store, "收发", 1, take.call(1))
	staff.call(haul, "搬运", 3, take.call(3))
	staff.call(eng, "大匠", 1, take.call(1))
	staff.call(eng, "监工", 1, take.call(1))
	var woody := SimOrgs.add_org_raw(state, "wood_crew")
	place.call(eng, "木作", woody)
	var mason := SimOrgs.add_org_raw(state, "masonry_crew")
	place.call(eng, "泥瓦", mason)
	staff.call(woody, "班组长", 1, take.call(1))
	staff.call(woody, "木匠", 2, take.call(2))
	staff.call(woody, "小工", 1, take.call(1))
	staff.call(mason, "班组长", 1, take.call(1))
	staff.call(mason, "瓦匠", 2, take.call(2))
	staff.call(mason, "小工", 1, take.call(1))
	staff.call(eng, "小工", 1, take.call(1))
	staff.call(forge, "风箱", 1, take.call(1))
	staff.call(forge, "熔炼", 1, take.call(1))
	staff.call(forge, "锻打", 1, take.call(1))
	staff.call(forge, "淬火", 1, take.call(1))
	staff.call(forge, "开刃", 1, take.call(1))
	staff.call(sawmill, "锯解", 3, take.call(3))
	staff.call(pharmacy, "炮制", 1, take.call(1))
	staff.call(pharmacy, "熬制", 1, take.call(1))
	staff.call(cartshop, "备料", 1, take.call(1))
	staff.call(smelter, "掌炉", 1, take.call(1))
	staff.call(smelter, "冶炼", 1, take.call(1))
	staff.call(smelter, "上料", 1, take.call(1))
	staff.call(smelter, "鼓风", 1, take.call(1))
	staff.call(smelter, "出铁", 1, take.call(1))
	staff.call(charcoal, "窑头", 1, take.call(1))
	staff.call(charcoal, "烧炭", 2, take.call(2))
	staff.call(hr, "人事", 1, take.call(1))
	staff.call(camp, "训练管理", 1, take.call(1))
	staff.call(camp, "教官", 1, take.call(1))
	staff.call(intel, "汇总", 1, take.call(1))
	staff.call(intel, "采编", 2, take.call(2))
	staff.call(sci, "课题管理", 1, take.call(1))
	staff.call(sci, "实验", 2, take.call(2))
	staff.call(sci, "文献记录", 1, take.call(1))

	haul["settings"]["载具"] = "手推车"
	eng["settings"]["自动扩建"] = "开"
	state.add_stock("handcart", 2.0)
	state.add_stock("charcoal", 20.0)
	# 矿井卫星区一座卫星仓（矿堆容 +80、集中短驳）
	var sat := _add_building_instance(state, "warehouse")
	state.city_satellite.append({"type": "warehouse", "instance_id": String(sat.get("id", ""))})
	# 点名补艺：随机出生不保证末道手艺岗有人会
	for pair in [["sawmill_shop", "木工"], ["smithy_shop", "锻造"], ["alchemy_shop", "制药"],
			["woodcraft_shop", "木工"], ["smelter_shop", "冶炼"], ["research_academy", "识字"]]:
		var o: Dictionary = state.first_org_of_template(String(pair[0]))
		if not o.is_empty() and not SimOrgs.members_have(state, o, String(pair[1])):
			var ids := SimProduction.all_member_ids(o)
			if not ids.is_empty():
				var p: Dictionary = state.person(String(ids[0]))
				(p["skills"] as Array).append(String(pair[1]))
	state.feed.append({"t": state.hours, "text": "已载入完全体样板（聚落→市政厅，全建筑满编运转）", "level": "good"})
	_refresh_snapshot(state)


static func _add_demo_building(state, building_type: String, interior_items: Array) -> Dictionary:
	var interior: Dictionary = {}
	for item in interior_items:
		interior[String(item)] = true
	var inst := _add_building_instance(state, building_type, interior)
	state.city_right.append({"type": building_type, "instance_id": String(inst.get("id", ""))})
	return inst


# ─────────────────────────── 推进 ────────────────────────────

static func advance(state, dt: float) -> void:
	if dt <= 0.0:
		return
	state.hours += dt
	var flow: Dictionary = {}
	for def in _as_array(DB.all_goods()):
		flow[String(def.get("id", ""))] = 0.0
	var mult := 1.0
	if bool(state.mobilized):
		var army: Dictionary = state.first_org_of_template("standing_army")
		mult = 1.0 if not army.is_empty() and String(army.get("settings", {}).get("兵役制度", "")) == "常备兵役" else 0.5

	# ① 信息通报与移调
	var notices := SimProduction.build_notifications(state)
	# ② 采集 + ②′ 兜底
	SimProduction.advance_gather(state, dt, mult, flow, notices["notified"], notices["away_from"])
	SimProduction.advance_dept_gather(state, dt, mult, flow)
	# ③ 搬运
	SimLogistics.advance_haul(state, dt, mult, flow, notices["notified"])
	# ④ 工厂
	SimProduction.advance_factories(state, dt, mult, flow)
	# ⑤ 施工
	SimConstruction.advance_construction(state, dt, mult)
	# 筹建读条
	SimOrgs.tick_org_tasks(state, dt)
	# ⑥′ 自动化 + 人口 + 磨损 + 升格
	SimPopulation.advance_automation(state, dt, mult)
	# ⑥ 训练
	SimPopulation.advance_training(state, dt, mult)
	# 快照：按情报链更新周期刷新
	var interval := intel_interval(state)
	if state.snapshot.is_empty() or (interval != INF and state.hours - float(state.snapshot.get("at", 0.0)) >= interval):
		_refresh_snapshot(state)
	# 每时净流量
	for goods_id in flow:
		flow[goods_id] = float(flow[goods_id]) / dt
	state.rates = flow


static func intel_interval(state) -> float:
	var root: Dictionary = state.org(ROOT_ORG_ID)
	if root.is_empty():
		return INF
	var slot: Dictionary = root.get("slots", {}).get("情报", {})
	if slot.is_empty():
		return INF
	var org_id := String(slot.get("institution", ""))
	var org_data: Dictionary = state.org(org_id)
	if org_data.is_empty():
		return 24.0 if not (slot.get("persons", []) as Array).is_empty() else INF
	if (org_data.get("slots", {}).get("汇总", {}).get("persons", []) as Array).is_empty():
		return INF
	var editors := (org_data.get("slots", {}).get("采编", {}).get("persons", []) as Array).size()
	return maxf(1.0, 12.0 - 3.0 * float(editors))


static func _refresh_snapshot(state) -> void:
	var lines: Dictionary = {}
	for template in ["lumber_team", "mining_team", "farming_team", "transport_team",
			"warehouse_office", "sawmill_shop", "smithy_shop", "alchemy_shop",
			"woodcraft_shop", "smelter_shop", "standing_army", "research_academy", "intel_bureau"]:
		var total := 0
		for o in state.orgs_of_template(template):
			total += state.members_of(o)
		lines[template] = total
	state.snapshot = {
		"at": state.hours,
		"stocks": state.stocks.duplicate(true),
		"rates": state.rates.duplicate(true),
		"buffers": state.buffers.duplicate(true),
		"queue": state.build_orders.duplicate(true),
		"lines": lines,
		"feed": state.feed.slice(maxi(0, state.feed.size() - 40)),
		"population": {"total": state.population(), "idle": state.idle_people().size()},
	}


# ─────────────────────────── 玩家操作 ────────────────────────────

static func queue_shell(state, building_type: String, side: String = "右") -> bool:
	return SimConstruction.queue_build(state, "shell", building_type, "", -1, side)


static func queue_floor(state, building_type: String, idx: int) -> bool:
	return SimConstruction.queue_build(state, "floor", building_type, "", idx)


static func install_equipment(state, building_type: String, idx: int, item: String) -> bool:
	return SimConstruction.queue_build(state, "interior", building_type, item, idx)


static func cancel_build(state, order_id: String) -> void:
	SimConstruction.cancel_build(state, order_id)


static func dismantle(state, building_type: String, idx: int, item: String) -> void:
	SimConstruction.dismantle(state, building_type, idx, item)


static func start_org_task(state, container_id: String, slot_name: String, template_id: String) -> bool:
	return SimOrgs.start_org_task(state, container_id, slot_name, template_id)


static func put_best(state, org_id: String, slot_name: String) -> bool:
	return SimOrgs.put_best(state, org_id, slot_name)


static func put_person(state, org_id: String, slot_name: String, person_id: String) -> bool:
	return SimOrgs.put_person(state, org_id, slot_name, person_id)


static func pull_persons(state, org_id: String, slot_name: String) -> void:
	SimOrgs.pull_persons(state, org_id, slot_name)


static func disband_org(state, org_id: String) -> void:
	if org_id == ROOT_ORG_ID:
		return
	SimOrgs.del_org(state, org_id)


static func set_setting(state, org_id: String, key: String, value: String) -> void:
	var o: Dictionary = state.org(org_id)
	if not o.is_empty():
		o["settings"][key] = value


static func set_intake(state, goods_id: String, enabled: bool) -> void:
	if state.intake.has(goods_id):
		state.intake[goods_id] = enabled


# ─────────────────────────── 内部 ────────────────────────────

static func _as_array(value) -> Array:
	if value is Array:
		return value
	if value is Dictionary:
		return (value as Dictionary).values()
	return []
