extends SceneTree
## 经济内核冒烟（dev 工装，不进 CI）：开局/锯木/施工/物流/样板推进。
## 运行：godot --headless --path stick-world --script res://tests/dev/economy_smoke.gd

const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Demo := preload("res://modules/economy/scripts/settlement_demo.gd")
const Orgs := preload("res://modules/economy/scripts/sim/sim_orgs.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")


func _init() -> void:
	print("== EconomyDB validate ==")
	var errors := DB.validate()
	print("validate errors=", errors.size())
	for e in errors:
		print("  ", e)

	print("== reset ==")
	var s = StateScript.new()
	Sim.reset(s, 12345)
	print("people=", s.people.size(), " orgs=", s.orgs.size(), " buildings=", s.buildings.size(),
		" log=", s.stock("log"), " warehouse=", s.count_buildings("warehouse"))
	Sim.advance(s, 1.0)
	print("after 1h hours=", s.hours, " log=", s.stock("log"))

	print("== sawmill minimal ==")
	var s2 = StateScript.new()
	Sim.reset(s2, 777)
	# 造一座锯木坊（带锯架）并派一人锯解
	var inst := {"id": "b900", "type": "sawmill", "storeys": 1,
		"interior": {"锯架": true}, "org_id": "", "operational": true}
	s2.buildings["sawmill"] = [inst]
	var wsaw := Orgs.add_org_raw(s2, "sawmill_shop", "锯木坊")
	print("sawmill org=", wsaw.get("id", ""), " bldg=", wsaw.get("building_id", ""),
		" slots=", wsaw.get("slots", {}).keys())
	var idle: Array = s2.idle_people()
	Orgs.put_person(s2, String(wsaw.get("id", "")), "锯解", String(idle[0].get("id", "")))
	var before := s2.stock("timber")
	for i in 10:
		Sim.advance(s2, 1.0)
	print("timber ", before, " -> ", s2.stock("timber"), " log=", s2.stock("log"))

	print("== construction minimal ==")
	var s3 = StateScript.new()
	Sim.reset(s3, 999)
	var crew := Orgs.add_org_raw(s3, "construction_crew", "工程队")
	var pool: Array = s3.idle_people()
	Orgs.put_person(s3, String(crew.get("id", "")), "木作", String(pool[0].get("id", "")))
	Orgs.put_person(s3, String(crew.get("id", "")), "泥瓦", String(pool[1].get("id", "")))
	Orgs.put_person(s3, String(crew.get("id", "")), "小工", String(pool[2].get("id", "")))
	Orgs.put_person(s3, String(crew.get("id", "")), "小工", String(pool[3].get("id", "")))
	var ok := Sim.queue_shell(s3, "house", "右")
	print("queue house=", ok, " orders=", s3.build_orders.size(), " costlog=", s3.stock("log"))
	for i in 200:
		Sim.advance(s3, 1.0)
	print("houses=", s3.count_buildings("house"), " orders=", s3.build_orders.size(),
		" log=", s3.stock("log"), " plank=", s3.stock("plank"))

	print("== logistics minimal ==")
	var s4 = StateScript.new()
	Sim.reset(s4, 4242)
	s4.intake["log"] = true
	var lum := Orgs.add_org_raw(s4, "lumber_team", "伐木队")
	var p4: Array = s4.idle_people()
	Orgs.put_person(s4, String(lum.get("id", "")), "伐木", String(p4[0].get("id", "")))
	var haul := Orgs.add_org_raw(s4, "transport_team", "运输队")
	var p4b: Array = s4.idle_people()
	Orgs.put_person(s4, String(haul.get("id", "")), "库管", String(p4b[0].get("id", "")))
	Orgs.put_person(s4, String(haul.get("id", "")), "搬运", String(p4b[1].get("id", "")))
	for i in 20:
		Sim.advance(s4, 1.0)
	print("buffer=", s4.buffers.get("树林|log", 0.0), " stocklog=", s4.stock("log"))

	print("== demo soak 100h ==")
	var s5 = StateScript.new()
	Demo.load_demo(s5)
	print("demo people=", s5.people.size(), " orgs=", s5.order.size(),
		" houses=", s5.count_buildings("house"), " beds=", s5.housing_cap())
	var saw: Dictionary = s5.first_org_of_template("sawmill_shop")
	print("demo sawmill bldg=", saw.get("building_id", ""), " members=", s5.members_of(saw),
		" equip=", s5.org_equip(saw, "锯架"), " slots=", saw.get("slots", {}).keys())
	for fn in saw.get("slots", {}):
		print("  slot ", fn, " persons=", saw.slots[fn].get("persons", []).size())
	var smith: Dictionary = s5.first_org_of_template("smithy_shop")
	print("demo smithy bldg=", smith.get("building_id", ""), " members=", s5.members_of(smith),
		" equip熔炉=", s5.org_equip(smith, "熔炉"), " slots=", smith.get("slots", {}).keys())
	var haul2: Dictionary = s5.first_org_of_template("transport_team")
	print("demo haul members=", s5.members_of(haul2), " keeper=", haul2.slots.get("库管", {}).get("persons", []).size(),
		" haulers=", haul2.slots.get("搬运", {}).get("persons", []).size(),
		" keeper_inst=", haul2.slots.get("库管", {}).get("institution", ""))
	var store_org: Dictionary = s5.org(String(haul2.slots.get("库管", {}).get("institution", "")))
	print("store org=", store_org.get("name", ""), " members=", s5.members_of(store_org),
		" slots=", store_org.get("slots", {}).keys())
	print("idle=", s5.idle_people().size(), " feed tail:")
	for i in range(maxi(0, s5.feed.size()-15), s5.feed.size()):
		print("  ", s5.feed[i].get("text", ""))
	for i in 600:
		Sim.advance(s5, 1.0)
	print("after 600h timber=", s5.stock("timber"), " iron_sword=", s5.stock("iron_sword"),
		" charcoal=", s5.stock("charcoal"), " cart=", s5.stock("handcart"),
		" pop=", s5.population(), " feed=", s5.feed.size())
	print("== done ==")
	quit(0)
