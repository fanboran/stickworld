extends RefCounted
## 聚落经济完全体样板（dev/展示用；从 settlement_sim 拆出以守行数棘轮）。
##
## 55 村民 / 73 结构树 / 三线收货全开；用于实机截图与 soak 验证。
## 正片玩家不会自动载入本样板，只有面板「载入完全体样板（dev）」或工装调用。

const SimScript := preload("res://modules/economy/scripts/settlement_sim.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")
const SimOrgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const SimProduction := preload("res://modules/economy/scripts/sim/sim_production.gd")
const ROOT_ORG_ID := "o001"


static func load_demo(state) -> void:
	SimScript.reset(state)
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
	SimScript._refresh_snapshot(state)


static func _add_demo_building(state, building_type: String, interior_items: Array) -> Dictionary:
	var interior: Dictionary = {}
	for item in interior_items:
		interior[String(item)] = true
	var inst := _add_building_instance(state, building_type, interior)
	state.city_right.append({"type": building_type, "instance_id": String(inst.get("id", ""))})
	return inst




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
