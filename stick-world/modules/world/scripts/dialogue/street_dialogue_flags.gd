extends RefCounted
## 城街对话状态旗标 —— 把经济/世界账面压成一组布尔词，供 JSON 台词按
## requires/forbids 筛选（数据驱动，台词文件不写条件表达式）。
##
## 纯查询：只读 economy_api 公共方法/state 查询与 WorldState.cities，零写入。
## 新增台词条件 = 本文件加一条旗标 + 数据表 flags_doc 记一句，不改服务主流程。

## 仓库低料阈值（资产数值口径：个位数档，不膨胀）
const LOW_IRON_ORE := 6.0
const LOW_TIMBER := 8.0
const LOW_CROPS := 8.0
const LOW_POTION := 2.0
const LOW_IRON_SWORD := 2.0
## 在役士兵"偏少"阈值
const LOW_SOLDIERS := 3
## 人望阈值（与 SimFollowers.RENOWN_THRESHOLDS 同值；两处同为设计口径）
const RENOWN_TIERS: Array[int] = [8, 20, 40]


static func build(economy: Node, world_state: Node, wars: Dictionary = {}) -> Dictionary:
	var flags: Dictionary = {}
	if economy == null or not economy.has_method("is_initialized"):
		return flags
	if not economy.is_initialized():
		return flags
	var st: Variant = economy.get("state")
	if st == null:
		return flags
	var stocks: Dictionary = economy.get_stocks()
	# ── 聚落骨架 ──
	flags["settlement_missing"] = _building_count(st, "town_hall") <= 0
	flags["population_20"] = _population(st) >= 20
	flags["population_30"] = _population(st) >= 30
	flags["mobilized"] = bool(st.get("mobilized"))
	var cand: Variant = st.get("hire_candidate")
	flags["hire_candidate_waiting"] = cand is Dictionary and not (cand as Dictionary).is_empty()
	# ── 锻造坊 ──
	flags["smithy_built"] = _building_count(st, "smithy") > 0
	flags["smithy_missing"] = not bool(flags["smithy_built"])
	flags["smithy_staffed"] = _org_staffed(st, "smithy_shop")
	flags["iron_ore_low"] = float(stocks.get("iron_ore", 0.0)) < LOW_IRON_ORE
	flags["timber_low"] = float(stocks.get("timber", 0.0)) < LOW_TIMBER
	# ── 药剂坊 ──
	flags["alchemy_built"] = _building_count(st, "alchemy") > 0
	flags["alchemy_missing"] = not bool(flags["alchemy_built"])
	flags["alchemy_staffed"] = _org_staffed(st, "alchemy_shop")
	flags["crops_low"] = float(stocks.get("crops", 0.0)) < LOW_CROPS
	flags["potion_low"] = float(stocks.get("potion", 0.0)) < LOW_POTION
	# ── 军事 ──
	flags["barracks_built"] = _building_count(st, "barracks") > 0
	flags["barracks_missing"] = not bool(flags["barracks_built"])
	flags["army_missing"] = not _org_exists(st, "standing_army")
	flags["army_staffed"] = _org_staffed(st, "standing_army")
	var soldiers := _soldier_count(economy)
	flags["soldiers_zero"] = soldiers <= 0
	flags["soldiers_low"] = soldiers < LOW_SOLDIERS
	flags["iron_sword_low"] = float(stocks.get("iron_sword", 0.0)) < LOW_IRON_SWORD
	# ── 人望 ──
	var renown := int(st.get("renown"))
	flags["renown_tier_1"] = renown >= RENOWN_TIERS[0]
	flags["renown_tier_2"] = renown >= RENOWN_TIERS[1]
	flags["renown_tier_3"] = renown >= RENOWN_TIERS[2]
	# ── 世界 ──
	flags["at_war"] = _player_at_war(wars)
	var owned := _owned_city_count(world_state)
	flags["owns_city"] = owned >= 1
	flags["owns_multiple_cities"] = owned >= 2
	return flags


# ─────────────────────────── 内部查询（全部 duck，缺方法给安全默认）───────────────────────────

static func _building_count(st: Variant, building_type: String) -> int:
	if st == null or not st.has_method("count_buildings"):
		return 0
	return int(st.call("count_buildings", building_type))


static func _population(st: Variant) -> int:
	if st == null or not st.has_method("population"):
		return 0
	return int(st.call("population"))


static func _org_exists(st: Variant, template: String) -> bool:
	if st == null or not st.has_method("first_org_of_template"):
		return false
	return not (st.call("first_org_of_template", template) as Dictionary).is_empty()


## 组织是否已派人（任一岗位有人即算；不看具体岗，台词只关心"有没有人"）
static func _org_staffed(st: Variant, template: String) -> bool:
	if not _org_exists(st, template):
		return false
	var org: Dictionary = st.call("first_org_of_template", template)
	for fn: Variant in (org.get("slots", {}) as Dictionary):
		var slot: Dictionary = (org.slots as Dictionary)[fn]
		if not (slot.get("persons", []) as Array).is_empty():
			return true
	return false


static func _soldier_count(economy: Node) -> int:
	if economy == null or not economy.has_method("get_people"):
		return 0
	var n := 0
	for p: Variant in economy.get_people():
		if p is Dictionary and bool((p as Dictionary).get("soldier", false)):
			n += 1
	return n


static func _player_at_war(wars: Dictionary) -> bool:
	var player := "player"
	for key: Variant in wars:
		var war: Variant = wars[key]
		if war is Dictionary:
			var w: Dictionary = war
			if String(w.get("attacker", "")) == player or String(w.get("defender", "")) == player:
				return true
	return false


static func _owned_city_count(world_state: Node) -> int:
	if world_state == null or world_state.get("cities") == null:
		return 0
	var cities: Dictionary = world_state.cities
	var n := 0
	for sid: Variant in cities:
		var city: Variant = cities[sid]
		if city != null and "owner_state_id" in city and str(city.owner_state_id) == "player":
			n += 1
	return n
