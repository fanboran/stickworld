extends SceneTree
## 经济数值标定探针（dev 工装，不进 CI）：完整样板跑 720h，按 24h 采样关键
## 货物存量/净速率/建筑与组织规模，并汇总停摆类 feed，供 E6 调表。
## 运行：godot --headless --path stick-world --script res://tests/dev/economy_balance_probe.gd

const StateScript := preload("res://modules/economy/scripts/settlement_state.gd")
const Sim := preload("res://modules/economy/scripts/settlement_sim.gd")
const Demo := preload("res://modules/economy/scripts/settlement_demo.gd")
const SimProduction := preload("res://modules/economy/scripts/sim/sim_production.gd")
const DB := preload("res://modules/economy/scripts/economy_db.gd")

## 观察的货物（采集/中间材/燃料/成品/载具/军备）
const WATCH := [
	"log", "timber", "plank", "beam", "charcoal", "iron_ore", "iron_ingot",
	"iron_plate", "nail", "iron_sword", "iron_spear", "wood_bow", "wood_shield",
	"handcart", "potion",
]
const SAMPLE_HOURS := [0, 24, 96, 240, 480, 720]


func _init() -> void:
	var errors := DB.validate()
	print("validate errors=", errors.size())
	var s = StateScript.new()
	Demo.load_demo(s)
	print("demo people=%d orgs=%d buildings=%d beds=%d" % [
		s.people.size(), s.order.size(), _total_buildings(s), s.housing_cap()])
	_print_stocks(s, 0)
	var last := 0
	for target: int in SAMPLE_HOURS:
		if target <= last:
			continue
		for i in range(last, target):
			Sim.advance(s, 1.0)
		last = target
		print("\n--- %dh ---" % target)
		_print_stocks(s, target)
		_print_buildings(s)
		_print_stalls(s)
	_diag_sawmill(s)
	_init_print_feed(s)
	quit(0)


func _print_stocks(s, hour: int) -> void:
	var parts: Array[String] = []
	for g: String in WATCH:
		parts.append("%s=%.1f" % [g, float(s.stock(g))])
	print("stock ", " ".join(parts))
	var rates: Dictionary = s.rates
	var rp: Array[String] = []
	for g: String in WATCH:
		var r: float = float(rates.get(g, 0.0))
		if absf(r) >= 0.01:
			rp.append("%s=%+.2f" % [g, r])
	if not rp.is_empty():
		print("rate  ", " ".join(rp))
	print("pop=%d idle=%d wip=%d orders=%d" % [
		s.population(), s.idle_people().size(), s.wip.size(), s.build_orders.size()])


func _print_buildings(s) -> void:
	var parts: Array[String] = []
	for t: String in ["house", "sawmill", "smithy", "smelter", "charcoal_kiln", "woodshop",
			"farm", "quarry", "warehouse", "town_hall", "barracks"]:
		var n: int = s.count_buildings(t)
		if n > 0:
			parts.append("%s×%d" % [t, n])
	print("bldg  ", " ".join(parts))


func _print_stalls(s) -> void:
	var stalls: Dictionary = {}
	for f: Dictionary in s.feed:
		var text := str(f.get("text", ""))
		if text.contains("缺") or text.contains("停") or text.contains("等料") \
				or text.contains("无") or text.contains("满"):
			var key := text
			if key.length() > 42:
				key = key.substr(0, 42)
			stalls[key] = int(stalls.get(key, 0)) + 1
	var rows: Array = stalls.keys()
	rows.sort()
	for k: String in rows:
		print("stall %dx %s" % [int(stalls[k]), k])


func _init_print_feed(s) -> void:
	print("\n--- feed tail ---")
	var n: int = mini(30, s.feed.size())
	for i in range(s.feed.size() - n, s.feed.size()):
		print("  ", str(s.feed[i].get("text", "")))


func _total_buildings(s) -> int:
	var n := 0
	for t: String in s.buildings:
		n += (s.buildings[t] as Array).size()
	return n


func _diag_sawmill(s) -> void:
	var o: Dictionary = s.first_org_of_template("sawmill_shop")
	print("
--- sawmill diag ---")
	print("building=", o.get("building_id", ""), " settings=", o.get("settings", {}), " members=", s.members_of(o))
	print("stock log=", s.stock("log"), " timber=", s.stock("timber"), " cat_room_mat=", s.category_room("mat"))
	for st in o.get("steps", []):
		var nm := String(st.get("name", ""))
		var slot: Dictionary = o.get("slots", {}).get(nm, {})
		print(" step ", nm, " persons=", (slot.get("persons", []) as Array).size(),
			" equip=", s.org_equip(o, String(st.get("equip", ""))),
			" runnable=", SimProduction._step_runnable(s, o, st))
