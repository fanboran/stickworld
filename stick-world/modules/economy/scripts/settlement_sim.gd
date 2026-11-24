class_name SettlementSim
extends RefCounted
## 聚落经济推进编排：reset/load_demo/advance/玩家操作入口。
##
## 规则分在 scripts/sim/*.gd；本类只按 sim.js 固定顺序串起来，保持单帧职责清晰。
## 纯逻辑，不触场景树/autoload；表现层经 api.gd / settlement_bridge.gd 消费。

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimGearQualityScript := preload("res://modules/economy/scripts/sim/sim_gear_quality.gd")
const ROOT_ORG_ID := "o001"
const HALL_SLOTS: Array[String] = ["市长", "军事", "行政", "生产", "运输", "教育", "情报"]
const START_STOCKS := {
	"log": 30.0, "iron_ore": 0.0, "crops": 30.0, "thatch": 10.0,
	"timber": 20.0, "charcoal": 0.0, "plank": 10.0, "beam": 0.0,
	"shingle": 0.0, "door": 0.0, "window": 0.0, "iron_ingot": 0.0,
	"nail": 0.0, "iron_plate": 0.0, "rope": 0.0, "iron_sword": 0.0,
	"potion": 0.0, "handcart": 0.0, "coin": 40.0,
}


# ─────────────────────────── 开局 ────────────────────────────

## 聚落最小形态：根组织「聚落」+ 市政厅/仓库各一座，10 人（你+动员官+村民×8）。
static func reset(state, seed_value: int = 0, origin: String = "tribal") -> void:
	state.hours = 0.0
	state.origin = origin
	state.seq = {"person": 0, "org": 0, "building": 0, "order": 0}
	state.people = []
	state.orgs = {}
	state.order = []
	state.stocks = START_STOCKS.duplicate(true)
	if origin == "drifter":
		state.stocks = {"log": 10.0, "iron_ore": 0.0, "crops": 10.0, "thatch": 5.0,
			"timber": 5.0, "charcoal": 0.0, "plank": 5.0, "beam": 0.0, "shingle": 0.0,
			"door": 0.0, "window": 0.0, "iron_ingot": 0.0, "nail": 0.0, "iron_plate": 0.0,
			"rope": 0.0, "iron_sword": 0.0, "potion": 0.0, "handcart": 0.0,
			"coin": 20.0}
	elif origin == "townsman":
		state.stocks = {"log": 15.0, "iron_ore": 0.0, "crops": 15.0, "thatch": 5.0,
			"timber": 8.0, "charcoal": 0.0, "plank": 8.0, "beam": 0.0, "shingle": 0.0,
			"door": 0.0, "window": 0.0, "iron_ingot": 2.0, "nail": 0.0, "iron_plate": 0.0,
			"rope": 0.0, "iron_sword": 0.0, "potion": 0.0, "handcart": 0.0,
			"coin": 30.0}
	state.buffers = {}
	state.wip = {}
	state.gear_quality = {}
	state.buildings = {}
	state.city_left = []
	state.city_right = []
	state.city_satellite = []
	state.build_orders = []
	state.org_tasks = []
	state.wear = {"cart": 0.0, "sword": 0.0}
	state.research_prog = 0.0
	state.renown = 0
	state.renown_tier = 0
	state.hire_candidate = {}
	state.hire_cooldown = 0.0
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

	# 建筑类型全量建空表；只有部落首领开局带预置建筑
	var all_buildings: Array = _as_array(DB.all_buildings())
	for def in all_buildings:
		state.buildings[String(def.get("id", ""))] = []
		if origin == "tribal" and bool(def.get("prebuilt", false)):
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
	if origin == "tribal":
		var officer := SimOrgs.add_person_raw(state, "动员官",
				{"attr": {"str": 6, "int": 4, "agi": 5, "cft": 4, "cmd": 6}, "skills": []})
		SimOrgs.put_person(state, ROOT_ORG_ID, "军事", String(officer.get("id", "")))
		for i in 8:
			var p := SimOrgs.add_person_raw(state, "村民")
			p["skills"] = SimOrgs.ARTS.duplicate()
	elif origin == "drifter":
		# 无地流浪者：你 + 3 个帮手；没有市政厅/仓库/常备军起点
		for i in 3:
			SimOrgs.add_person_raw(state, "帮手")
	else:
		# 城邦平民：你 + 5 名手艺人（技能集中，资源略多）；尚无自己的聚落
		for i in 5:
			var p := SimOrgs.add_person_raw(state, "市民")
			p["skills"] = ["木工", "锻造"] if i < 2 else (["识字"] if i == 2 else [])
	state.feed.append({"t": 0.0,
		"text": "聚落开局：根组织「聚落」+市政厅/仓库各一座。选空槽派人或构筑组织，从零搭起一切",
		"level": "good"})
	_refresh_snapshot(state)


static func _create_root(state) -> void:
	state.seq["org"] = 1
	var root := {
		"id": ROOT_ORG_ID, "template": "settlement_root",
		"name": "聚落" if state.origin == "tribal" else "队伍",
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
	# ⑥″ 科研：新技能先长在实验员身上（研究线）
	SimResearch.advance(state, dt, mult)
	# ⑥‴ 追随者：门口候选（雇佣）/慕名来投（人望）
	SimFollowers.advance(state, dt)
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

## 建立聚落（该溜子/城邦平民起步）：补市政厅+仓库与自举本金，根组织更名聚落。
## 只动经济状态；tile 归属/成政权节点由 world 层在后续批次接（M5）。
static func found_settlement(state) -> bool:
	if not state.building("town_hall", 0).is_empty():
		return false
	var hall := _add_building_instance(state, "town_hall")
	var warehouse := _add_building_instance(state, "warehouse")
	var root: Dictionary = state.org(ROOT_ORG_ID)
	if not root.is_empty():
		root["name"] = "聚落"
		root["building_id"] = String(hall.get("id", ""))
	hall["org_id"] = ROOT_ORG_ID
	state.city_right.append({"type": "warehouse", "instance_id": String(warehouse.get("id", ""))})
	for key in START_STOCKS:
		state.add_stock(String(key), float(START_STOCKS[key]))
	state.feed.append({"t": state.hours,
		"text": "建立聚落：市政厅与仓库落成，自举本金到位（从队伍变成有根之城）", "level": "good"})
	return true


## 征募一名士兵：消耗铁剑 ×1；选一名有场景实体的待业者标记为 soldier。
## 实体装备/阵营由 world 的 MilitaryService 消费 soldier_ready 信号处理。
static func recruit_soldier(state) -> Dictionary:
	var army: Dictionary = state.first_org_of_template("standing_army")
	if army.is_empty():
		return {"ok": false, "reason": "尚未组建常备军"}
	if (army.get("slots", {}).get("军事", {}).get("persons", []) as Array).is_empty():
		return {"ok": false, "reason": "常备军军事岗无人在编"}
	var weapon := ""
	for candidate in ["iron_spear", "wood_bow", "iron_sword"]:
		if state.stock(String(candidate)) >= 1.0:
			weapon = String(candidate)
			break
	if weapon.is_empty():
		return {"ok": false, "reason": "库中无可用武器（铁矛/木弓/铁剑）"}
	for p in state.people:
		if bool(p.get("soldier", false)) or not String(p.get("org_id", "")).is_empty():
			continue
		if String(p.get("entity_id", "")).is_empty():
			continue
		p["soldier"] = true
		p["weapon"] = weapon
		# 出库瞬间实例化：品质按产线质量台账戳到该个体（同库不同 qual 并存）
		p["weapon_qual"] = SimGearQualityScript.take_one(state, weapon)
		p["idle_time"] = 0.0
		state.add_stock(weapon, -1.0)
		state.feed.append({"t": state.hours,
			"text": "%s 应征入伍（%s-1）；用编制面板编入队伍后出征" % [
				String(p.get("name", "村民")), String(weapon)], "level": "good"})
		return {"ok": true, "person_id": String(p.get("id", ""))}
	return {"ok": false, "reason": "没有可应征的待业者（需已有场景实体）"}


## 复员全部士兵：回待业池；武器已消耗不返还（装备损耗口径，非库存回收）。
static func demobilize_soldiers(state) -> Array:
	var ids: Array = []
	for p in state.people:
		if not bool(p.get("soldier", false)):
			continue
		p["soldier"] = false
		p["weapon"] = ""
		ids.append(String(p.get("id", "")))
	if not ids.is_empty():
		state.feed.append({"t": state.hours, "text": "%d 名士兵复员回待业池（武器已消耗）" % ids.size(), "level": "info"})
	return ids


## 士兵阵亡（MilitaryService 战后对账）：从聚落人口移除。
static func remove_person(state, person_id: String) -> void:
	var p: Dictionary = state.person(person_id)
	if p.is_empty():
		return
	SimOrgs.remove_person(state, person_id)
	state.feed.append({"t": state.hours,
		"text": "士兵阵亡：%s 不再归来" % String(p.get("name", "村民")), "level": "bad"})


## 占领反哺（C6 先行）：归附人口 + 战利品入焦点城。人口带随机技能/属性，
## 是「知识随人走」的最小载体；具体人才池/独特 NPC 归后续剧情批。
static func apply_conquest_rewards(state, pop_gain: int = 2) -> void:
	for i in maxi(0, pop_gain):
		SimOrgs.add_immigrant(state, "归附者")
	state.add_stock("iron_sword", 2.0)
	state.add_stock("iron_ingot", 4.0)
	state.add_stock("potion", 1.0)
	state.add_stock("coin", 20.0)
	state.feed.append({"t": state.hours,
		"text": "占领反哺：%d 名归附者入城，铁剑2/铁锭4/药水1/铜币20入库" % maxi(0, pop_gain),
		"level": "good"})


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


# ─────────────────────────── 追随者（雇佣/人望） ────────────────────────────

static func hire_candidate(state) -> Dictionary:
	return SimFollowers.hire(state)


static func dismiss_candidate(state) -> void:
	SimFollowers.dismiss(state)


static func add_renown(state, amount: int) -> void:
	SimFollowers.add_renown(state, amount)
