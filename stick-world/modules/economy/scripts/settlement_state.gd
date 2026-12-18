class_name SettlementState
extends RefCounted
## 聚落经济状态容器（焦点城实体模拟）。
##
## 定位见 docs/技术/架构/数据与契约/聚落经济内核.md：建筑按座、组织按模板、
## 人员带五属性/技能、物资分库存/产地堆/厂内 WIP、施工按环节单、物流按拉动制。
##
## 本类只持数据与纯查询/序列化；推进规则在 scripts/sim/*.gd，编排在
## settlement_sim.gd。字段全部可 JSON 往返（存档契约），改字段须同步
## tests/unit/test_settlement_sim.gd 的往返用例。

## 游戏小时（advance 累计，暂停不推进）
var hours: float = 0.0
## 自增 id 序列（确定性；存档）
var seq: Dictionary = {"person": 0, "org": 0, "building": 0, "order": 0}
## 人口 [{id, name, attrs{str,int,agi,cft,cmd}, skills[], org_id, slot, idle_time, entity_id}]
var people: Array = []
## 组织 {org_id: {id, template, name, building_id, settings{}, slots{fn:{def,persons[],institution}}, steps[], train_prog, train_lv, train_target}}
var orgs: Dictionary = {}
## 组织显示/遍历序（固定序保证确定性）
var order: Array = []
## 库存 {goods_id: float}
var stocks: Dictionary = {}
## 装备品质台账 {goods_id: {"1"|"2"|"3": float}}——产线质量分档，出库实例化时戳记；
## 与 stocks 同货物口径但独立记账（浮点件数，见 sim/sim_gear_quality.gd）
var gear_quality: Dictionary = {}
## 产地场地堆 {"terrain|goods_id": float}
var buffers: Dictionary = {}
## 搬运人 ID → 当前一趟。装货后独立于仓库与产地，读档仍由同一个人继续。
var haul_jobs: Dictionary = {}
## 厂内半成品 {org_id: {wip_id: float}}
var wip: Dictionary = {}
## 建筑实例 {building_id: {id, type, cell, storeys, interior{item:true}, org_id, operational}}
var buildings: Dictionary = {}
## 城市一排座序 [{building_id}]（左翼/右翼/矿井卫星区）
var city_left: Array = []
var city_right: Array = []
var city_satellite: Array = []
## 建造单 [{id, kind, type, item, idx, side, storeys, phases[], done}]
var build_orders: Array = []
## 筹建任务 [{id, container_id, template, name, progress, holder_id}]
var org_tasks: Array = []
## 磨损 {cart: float, sword: float}
var wear: Dictionary = {"cart": 0.0, "sword": 0.0}
## 科研进度（0~SimResearch.PROGRESS_PER_SKILL；新技能长在实验员身上）
var research_prog: float = 0.0
## 人望（个体层名望）：做事/占领累积，越过阈值引发"慕名来投"候选
var renown: int = 0
## 已触发的人望阈值档数（防同一阈值反复投奔）
var renown_tier: int = 0
## 当前求见候选 {name, attrs, skills, cost, renown}；空 = 无人
var hire_candidate: Dictionary = {}
## 候选刷新冷却（游戏小时）
var hire_cooldown: float = 0.0
## 仓库收货政策 {goods_id: bool}（三类基础原料独立，默认全关）
var intake: Dictionary = {"log": false, "iron_ore": false, "crops": false}
## 调参 {gather, dept_gather, haul, craft, uninfo, buffer, capacity}
var knobs: Dictionary = {
	"gather": 0.8, "dept_gather": 0.4, "haul": 1.2, "craft": 0.6,
	"uninfo": 0.5, "buffer": 40.0, "capacity": 600.0,
}
## 本局种子（布局/出生属性/技能确定性）
var seed: int = 0
## 出身（tribal 部落首领 / drifter 该溜子 / townsman 城邦平民）
var origin: String = "tribal"
## 动员状态（战时集结；常备兵役不减产，动员兵役产率减半）
var mobilized: bool = false
## 自动化节拍
var auto_cooldown: float = 0.0
var pop_cooldown: float = 0.0
## 呈报环形缓冲 [{t, text, level}]
var feed: Array = []
## 总览快照（按情报链更新）
var snapshot: Dictionary = {}
## 本拍净流量（每游戏小时；UI 用）
var rates: Dictionary = {}
## 上个模拟步实际加工的组织 → 已做工序与入库品毛产率。
## 界面瞬时读数，无模拟副作用，不进入序列化或回放哈希。
var factory_activity: Dictionary = {}
## 本次进档的最近实收回执，最多四笔，沿用瞬时读数生命周期。
var recent_receipts: Array = []

const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimResearchScript := preload("res://modules/economy/scripts/sim/sim_research.gd")
const SnapshotScript := preload("res://modules/economy/scripts/sim/settlement_snapshot.gd")

## 解锁查询注入（API 装配时绑定 WorldState.has_unlock；单测/裸环境未注入 = 全放行）
var unlock_checker: Callable = Callable()


# ─────────────────────────── 查询 ────────────────────────────

## 科研院产出一门技能的累计进度目标（UI 百分比/进度条分母；与 SimResearch 同源）
func research_target() -> float:
	return SimResearchScript.PROGRESS_PER_SKILL


func person(person_id: String) -> Dictionary:
	for p in people:
		if String(p.get("id", "")) == person_id:
			return p
	return {}


func idle_people() -> Array:
	var out: Array = []
	for p in people:
		if String(p.get("org_id", "")).is_empty() and not bool(p.get("soldier", false)):
			out.append(p)
	return out


func org(org_id: String) -> Dictionary:
	return orgs.get(org_id, {})


func orgs_of_template(template: String) -> Array:
	var out: Array = []
	for oid in order:
		var o: Dictionary = orgs.get(oid, {})
		if String(o.get("template", "")) == template:
			out.append(o)
	return out


func first_org_of_template(template: String) -> Dictionary:
	var list := orgs_of_template(template)
	return list[0] if not list.is_empty() else {}


func building(building_type: String, index: int) -> Dictionary:
	var list: Array = buildings.get(building_type, [])
	if index < 0 or index >= list.size():
		return {}
	return list[index]


func buildings_of_type(building_type: String) -> Array:
	return buildings.get(building_type, [])


## 建筑实例总数（同型多座）。
func count_buildings(building_type: String) -> int:
	return (buildings.get(building_type, []) as Array).size()


## 住房容量：每座民居基准 4 位 + 床铺 4 位/层（03 §十；sim 口径）。
func housing_cap() -> int:
	var cap := 0
	for inst in buildings_of_type("house"):
		var storeys := int(inst.get("storeys", 1))
		var per_floor := 4
		if (inst.get("interior", {}) as Dictionary).has("床铺"):
			per_floor = 8
		cap += per_floor * storeys
	return cap


## 仓库分类容量：某类容量 = 收该类的仓库座数 × 单座容量（600）。
func category_cap(category: String) -> float:
	var count := 0
	for inst in buildings_of_type("warehouse"):
		var accepted: Array = inst.get("accepts", [])
		if accepted.is_empty() or accepted.has(category):
			count += 1
	return float(count) * float(knobs.get("capacity", 600.0))


## 某类库存总量。
func category_total(category: String) -> float:
	var total := 0.0
	for goods_id in stocks:
		if String(DB.category_of(goods_id)) == category:
			total += float(stocks[goods_id])
	return total


func category_room(category: String) -> float:
	return maxf(0.0, category_cap(category) - category_total(category))


func stock(goods_id: String) -> float:
	return float(stocks.get(goods_id, 0.0))


func add_stock(goods_id: String, amount: float) -> void:
	stocks[goods_id] = maxf(0.0, stock(goods_id) + amount)


func can_pay(cost: Dictionary) -> bool:
	for goods_id in cost:
		if stock(String(goods_id)) + 0.001 < float(cost[goods_id]):
			return false
	return true


func pay(cost: Dictionary) -> void:
	for goods_id in cost:
		add_stock(String(goods_id), -float(cost[goods_id]))


## 全城出力倍率（生产 / 施工 / 物流共用）：动员且没转常备兵役＝半力（0.5），平时 1.0。
## 真推进与工期估算都读这里——估算若另算一份，动员期的时间预期会和实际差一倍。
func work_mult() -> float:
	if not mobilized:
		return 1.0
	var army: Dictionary = first_org_of_template("standing_army")
	if army.is_empty():
		return 0.5
	return 1.0 if String((army.get("settings", {}) as Dictionary).get("兵役制度", "")) == "常备兵役" else 0.5


func total_stock() -> float:
	var total := 0.0
	for goods_id in stocks:
		total += float(stocks[goods_id])
	return total


## 聚落人口数（不含死亡/离乡者）。
func population() -> int:
	return people.size()


func members_of(org_data: Dictionary) -> int:
	var n := 0
	var slots: Dictionary = org_data.get("slots", {})
	for fn in slots:
		n += (slots[fn].get("persons", []) as Array).size()
	return n


## 组织所驻建筑是否装了某软装（未驻建筑 = 不通过）。
func org_equip(org_data: Dictionary, item: String) -> bool:
	var building_id := String(org_data.get("building_id", ""))
	if building_id.is_empty():
		return false
	for type in buildings:
		for inst in buildings[type]:
			if String(inst.get("id", "")) == building_id:
				return (inst.get("interior", {}) as Dictionary).has(item)
	return false


func has_unlock(unlock_id: String) -> bool:
	if unlock_id.is_empty():
		return true
	if not unlock_checker.is_valid():
		return true
	return bool(unlock_checker.call(unlock_id))


func building_by_id(building_id: String) -> Dictionary:
	for type in buildings:
		for inst in buildings[type]:
			if String(inst.get("id", "")) == building_id:
				return inst
	return {}


# ─────────────────────────── 序列化 ────────────────────────────

const SAVE_KEYS := [
	"hours", "seq", "people", "orgs", "order", "stocks", "gear_quality", "buffers", "haul_jobs", "wip",
	"buildings", "city_left", "city_right", "city_satellite", "build_orders",
	"org_tasks", "wear", "intake", "knobs", "seed", "auto_cooldown",
	"pop_cooldown", "feed", "snapshot", "rates", "mobilized", "origin",
	"research_prog", "renown", "renown_tier", "hire_candidate", "hire_cooldown",
]


func to_dict() -> Dictionary:
	var data: Dictionary = {"economy_version": 2}
	for key in SAVE_KEYS:
		data[key] = get(key)
	# 运行时对象号在重启后可能属于另一实体。存档只保留经济人的持久 id。
	data.people = people.duplicate(true)
	for person_data in data.people:
		person_data["entity_id"] = ""
	return data


## 确定性模拟快照（模拟权威字段的冻结副本；不含呈报/派生表现字段）。
func sim_snapshot() -> Dictionary:
	return SnapshotScript.capture(self)


## 模拟状态快照哈希（SHA-256 十六进制；同态同哈希，回放/种子对比用）。
func snapshot_hash() -> String:
	return SnapshotScript.hash_state(self)


func from_dict(data: Dictionary) -> void:
	factory_activity = {}
	recent_receipts = []
	# 聚落 JSON 独立于 SQLite 表版本。v1 所有货物均在两端，旧档没有半途货物。
	if int(data.get("economy_version", 1)) < 2:
		data = data.duplicate()
		data["haul_jobs"] = {}
		data["economy_version"] = 2
	for key in SAVE_KEYS:
		if data.has(key):
			set(key, data[key])
	# 兼容曾写入对象号的旧档。绑定等新地图连同实体一起恢复。
	for person_data in people:
		person_data["entity_id"] = ""
	# JSON 数值统一 float；id/计数逐处 int 化由消费端处理（本容器保持原样）
	# 旧档兜底：缺字段保持默认（新开局由 reset 负责）
