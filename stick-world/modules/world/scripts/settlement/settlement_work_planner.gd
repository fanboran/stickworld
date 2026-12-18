class_name SettlementWorkPlanner
extends RefCounted
## 聚落经济在编工人 → 场景岗位的分派规划（纯静态，零场景树依赖）。
##
## 定位：E7 生产可见性的「算哪个人去哪个工作点」一层。输入是 economy 的
## 权威状态（people/orgs/buildings）与场景侧建筑快照，输出是
## person_id → 岗位分派。**只做视觉投影，不推进产量**——经济 tick 始终是
## 唯一产量真相源，场景工人只是把已有数值变成看得见的劳作（不双算）。
##
## 三态分派：
##   - `work`：上班时段（7~19，同 town_life 节律口径）→ 工人走到所属经济
##     建筑的工作点，循环播工作动画；
##   - `rest`：夜间 → 走回家屋锚点待机（最小可用版归巢，入屋留 B 类室内）；
##   - 无分派：经济建筑没有对应场景实体（离屏/未物化）→ 走数值推进，
##     场景侧不放人也不加产量。
##
## 经济建筑按持久 instance_id 对位。无编号旧场景才按家族和横坐标择位。
## 场景实体 ID 只供本次运行中的命令去重，不能作为跨图或存档标识。
##
## 测试：tests/unit/test_settlement_work_planner.gd（纯字典输入输出）。

## 上班时段（游戏小时）：与 town_life/ProfessionRegistry.WORK_HOUR_START/END
## 同口径；单测钉两端点与 town_life 常量一致，防两套节律漂移。
const WORK_HOUR_START: float = 7.0
const WORK_HOUR_END: float = 19.0

## 经济建筑 type → 场景家族。未收录 = 该经济建筑没有场景物化面（数值推进）。
const ECON_TYPE_FAMILY := {
	"smithy": "smithy",
	"sawmill": "sawmill",
	"alchemy": "alchemy",
	"warehouse": "warehouse",
	"house": "house",
	"town_hall": "hall",
	"barracks": "barracks",
	"academy": "academy",
	"smelter": "smelter",
	"woodshop": "woodshop",
	"charcoal_kiln": "charcoal_kiln",
}

## 管线 def → 场景家族（CityGen plan 条目优先按它判；未收录再落运行时 def 规则）。
const PIPELINE_FAMILY := {
	"smithy1": "smithy", "smithy2": "smithy", "smithy3": "smithy", "smithy4": "smithy",
	"barn": "sawmill",
	"alchemy": "alchemy",
	"warehouse": "warehouse",
	"house": "house", "townhouse": "house", "rowhouse": "house",
	"cottage": "house", "plaster_house": "house",
	# 行政阶梯按级别升序书写：主街按经济清单选行政卡时反查本表取族序
	# （city_gen_cards.runtime_families），层数据此从低到高挑「层数相当」的一级
	"council_hall": "hall", "town_hall": "hall", "guildhall": "hall",
	"governor_palace": "hall", "imperial_palace": "hall",
	"barracks": "barracks",
	"academy": "academy",
	"smelter": "smelter",
	"woodshop": "woodshop",
	"charcoal_kiln": "charcoal_kiln",
}

## 仓储语义的通用棚屋卡（storage 分区里的 shelter/hayloft 走仓库岗位；
## living 分区里的同卡是住屋——分区优先于卡名，见 classify_scene_building）。
const STORAGE_CARDS: Array[String] = ["shelter", "hayloft", "warehouse", "inn_post"]

## 组织模板 → 工作动作（动画名由 BehavioralWork 解释：build 循环 / harvest
## 挥击 / haul 载货往返）。未收录 = build（通用手上活）。
const TEMPLATE_ANIM := {
	"smithy_shop": "build",
	"smelter_shop": "build",
	"sawmill_shop": "build",
	"woodcraft_shop": "build",
	"alchemy_shop": "build",
	"charcoal_team": "build",
	"lumber_team": "harvest",
	"mining_team": "harvest",
	"farming_team": "harvest",
	"transport_team": "haul",
	"warehouse_office": "haul",
}

## 工作点拥挤时的错位步长（px）：同一工作点多工人分行分列，避免完全重叠。
const LANE_DX: float = 12.0
const LANE_DY: float = 10.0


## 是否上班时段。time_initialized=false（game_time<=0，无节律数据）视为全天
## 工作——与 town_life.is_work_time 的零扰动口径一致。
static func is_work_hour(hour: float, time_initialized: bool) -> bool:
	if not time_initialized:
		return true
	var h := fposmod(hour, 24.0)
	return h >= WORK_HOUR_START and h < WORK_HOUR_END


## 管线 def/分区/运行时 def → 场景家族（"" = 无岗位语义，不进配对）。
static func classify_scene_building(def_id: String, pipeline_def: String, zone: String) -> String:
	if not pipeline_def.is_empty():
		# 仓储/住屋共用棚屋卡：分区优先于卡名（storage 的 shelter = 仓棚，
		# living 的 shelter = 住棚）
		if pipeline_def in STORAGE_CARDS:
			if zone == "storage":
				return "warehouse"
			if pipeline_def != "warehouse":
				return "house"
		if PIPELINE_FAMILY.has(pipeline_def):
			return String(PIPELINE_FAMILY[pipeline_def])
	if zone == "storage":
		return "warehouse"
	match def_id:
		"smithy_lv1", "smithy_lv2", "smithy_lv3", "smithy_lv4":
			return "smithy"
		"warehouse", "stone_warehouse":
			return "warehouse"
		"barracks":
			return "barracks"
		"grand_hall":
			return "hall"
		"placeholder", "timber_cottage", "manor":
			return "house"
		"academy":
			return "academy"
	return ""


## 组织模板/槽位 → 工作动作名（见 TEMPLATE_ANIM）。
static func anim_for(template: String, _slot: String) -> String:
	return String(TEMPLATE_ANIM.get(template, "build"))


## 场景建筑无 Marker2D 时的工作点横向位置（世界 px 列表）。
## 口径：落在建筑占地内、左右各内缩 1 格；数量随占地宽度（2~4 个），保证
## 任何物化建筑都有可用工作点（3.6 的运行时兜底，见建筑与聚落 §4.3.5）。
static func fallback_work_point_xs(origin_x: float, width_cells: int) -> Array:
	var out: Array = []
	var w: int = maxi(1, width_cells)
	var count: int = clampi(w / 4, 2, 4)
	var inset: int = 1 if w >= 4 else 0
	var lo: float = origin_x + float(inset) * 24.0
	var hi: float = origin_x + float(w - inset) * 24.0
	if hi <= lo:
		lo = origin_x + float(w) * 24.0 * 0.3
		hi = origin_x + float(w) * 24.0 * 0.7
	for i in count:
		var t: float = float(i + 1) / float(count + 1)
		out.append(lerpf(lo, hi, t))
	return out


## 主入口：生成 person_id → 分派字典。
##
## people: economy people 数组（含 id/org_id/slot/soldier/entity_id）
## orgs/order/buildings_by_type: economy 状态原样（orgs 字典 / 顺序表 / 按型建筑表）
## scene_buildings: [{scene_id, instance_id, family, x, work_points:[Vector2]}]（driver 侧快照）
## home_points: [Vector2] 归家锚点（住屋门前/街市落脚点）
## is_work: 是否上班时段
## 返回 {person_id: {phase, work_point, home_point, building_x, anim, ...}}。
## **不修改任何入参**（纯投影；产量归 economy tick）。
static func plan(people: Array, orgs: Dictionary, order: Array,
		buildings_by_type: Dictionary, scene_buildings: Array,
		home_points: Array, is_work: bool, haul_jobs: Dictionary = {}) -> Dictionary:
	var person_by_id: Dictionary = {}
	var person_index: Dictionary = {}
	for i in people.size():
		var p: Dictionary = people[i] if people[i] is Dictionary else {}
		var pid := String(p.get("id", ""))
		if pid.is_empty():
			continue
		person_by_id[pid] = p
		person_index[pid] = i
	var econ_refs := _econ_building_refs(buildings_by_type)
	var family_scenes := _family_scene_lists(scene_buildings)
	var homes: Array = _valid_homes(home_points)
	var exits := _street_exits(scene_buildings)
	var out: Dictionary = {}
	for oid_v: Variant in order:
		var oid := String(oid_v)
		var org: Dictionary = orgs.get(oid, {}) as Dictionary
		if org.is_empty():
			continue
		var members: Array = _slot_members(org, person_by_id)
		if members.is_empty():
			continue
		var bid := String(org.get("building_id", ""))
		var ref: Dictionary = econ_refs.get(bid, {})
		var family := String(ECON_TYPE_FAMILY.get(String(ref.get("type", "")), ""))
		var scene: Dictionary = _pick_scene(family_scenes, family, int(ref.get("index", 0)), bid)
		for k in members.size():
			var m: Dictionary = members[k]
			var pid := String(m.get("person_id", ""))
			var p: Dictionary = person_by_id.get(pid, {})
			if p.is_empty():
				continue
			var home: Vector2 = homes[int(person_index.get(pid, 0)) % homes.size()] \
					if not homes.is_empty() else Vector2.ZERO
			var assignment: Dictionary = {
				"person_id": pid,
				"building_id": bid,
				"org_id": oid,
				"slot": String(m.get("slot", "")),
				"phase": "work" if is_work else "rest",
				"anim": anim_for(String(org.get("template", "")), String(m.get("slot", ""))),
				"work_point": Vector2.ZERO,
				"home_point": home,
				"building_x": float(scene.get("x", 0.0)),
				"lane_y": float(scene.get("lane_y", 0.0)),
				"scene_id": String(scene.get("scene_id", "")),
			}
			var trip: Dictionary = haul_jobs.get(pid, {})
			if not trip.is_empty() and trip.org_id == oid:
				var depot := _pick_scene(family_scenes, "warehouse", 0, trip.destination)
				if not depot.is_empty() and not depot.work_points.is_empty():
					_route_haul(assignment, depot, trip, exits, k)
					out[pid] = assignment
				continue
			if assignment.anim == "haul":
				assignment["haul_phase"] = "idle"
			if is_work:
				var points: Array = scene.get("work_points", [])
				if scene.is_empty() or points.is_empty():
					continue  # 无场景实体/无工作点：数值推进，不派可视化
				var n: int = points.size()
				var base: Vector2 = points[k % n]
				var lane: int = k / n
				if lane > 0:
					# 第 2 圈起左右交替错位（+1格/-1格/+2格…），首圈原样站
					# 工作点；再多则按行下沉（深度错位可见）
					var step: int = (lane + 1) / 2
					var side: float = 1.0 if lane % 2 == 1 else -1.0
					base += Vector2(side * float(step) * LANE_DX,
							float((lane - 1) / 4) * LANE_DY)
				assignment["work_point"] = base
			out[pid] = assignment
	return out


## 产地在街区外。街区内的一段用楼排两端作交接点，不把路口当资源节点。
static func _street_exits(scenes: Array) -> Vector2:
	var span := Vector2(INF, -INF)
	for scene in scenes:
		var x := float(scene.get("x", 0.0))
		span.x = minf(span.x, x)
		span.y = maxf(span.y, x)
	return span


static func _route_haul(a: Dictionary, depot: Dictionary, trip: Dictionary, exits: Vector2, lane: int) -> void:
	var point: Vector2 = depot.work_points[lane % depot.work_points.size()]
	var front := float(depot.get("lane_y", point.y))
	if trip.phase == "pickup":
		var east: bool = String(trip.source).begins_with("矿洞|")
		var cross := exits.y if east else exits.x
		# 仓库恰在边缘时走向另一端，避免两段旅程压在一个点上。
		if absf(cross - point.x) < 48.0:
			cross = exits.x if east else exits.y
		point = Vector2(cross, front if front > 0 else point.y)
	a.merge({"phase": "work", "anim": "haul", "haul_phase": trip.phase,
		"source": trip.source, "goods": trip.goods, "amount": trip.amount, "cart": trip.cart,
		"building_id": trip.destination, "scene_id": depot.scene_id,
		"work_point": point, "building_x": depot.x, "lane_y": front}, true)


# ─────────────────────────── 内部 ────────────────────────────

## 经济建筑 id → {type, index}（同型列表内的座序，用于择场景同家族的第 N 座）。
static func _econ_building_refs(buildings_by_type: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for type_v: Variant in buildings_by_type:
		var list: Array = buildings_by_type[type_v] as Array
		for i in list.size():
			var inst: Dictionary = list[i] if list[i] is Dictionary else {}
			var bid := String(inst.get("id", ""))
			if not bid.is_empty():
				out[bid] = {"type": String(type_v), "index": i}
	return out


## 场景建筑按家族分组（组内按 x 升序，与经济同型座序一一对位）。
static func _family_scene_lists(scene_buildings: Array) -> Dictionary:
	var out: Dictionary = {}
	for b_v: Variant in scene_buildings:
		var b: Dictionary = b_v if b_v is Dictionary else {}
		var family := String(b.get("family", ""))
		if family.is_empty():
			continue
		if not out.has(family):
			out[family] = []
		(out[family] as Array).append(b)
	for family: Variant in out:
		(out[family] as Array).sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			return float(a.get("x", 0.0)) < float(c.get("x", 0.0)))
	return out


## 归家锚点清洗：只收有效 Vector2，空表返回 [Vector2.ZERO]（调用侧判零跳过）。
static func _valid_homes(home_points: Array) -> Array:
	var out: Array = []
	for p_v: Variant in home_points:
		if p_v is Vector2:
			out.append(p_v)
	return out


## 组织全部槽位在编人员（跳过士兵/空槽）→ [{person_id, slot}]。
static func _slot_members(org: Dictionary, person_by_id: Dictionary) -> Array:
	var out: Array = []
	var slots: Dictionary = org.get("slots", {}) as Dictionary
	for fn_v: Variant in slots:
		var slot: Dictionary = slots[fn_v] as Dictionary
		for pid_v: Variant in slot.get("persons", []):
			var pid := String(pid_v)
			var p: Dictionary = person_by_id.get(pid, {})
			if p.is_empty() or bool(p.get("soldier", false)):
				continue
			out.append({"person_id": pid, "slot": String(fn_v)})
	return out


## 有编号的家族内，缺失或重复的目标暂缓投影，等重建完成再分派。
static func _pick_scene(family_scenes: Dictionary, family: String, index: int, bid: String) -> Dictionary:
	if family.is_empty() or not family_scenes.has(family):
		return {}
	var list: Array = family_scenes[family]
	if list.is_empty():
		return {}
	var identified := false
	var found := {}
	for scene in list:
		var id := String(scene.get("instance_id", ""))
		if id.is_empty():
			continue
		identified = true
		if id == bid:
			if not found.is_empty():
				return {}
			found = scene
	if identified:
		return found
	var i: int = posmod(index, list.size())
	return list[i] as Dictionary
