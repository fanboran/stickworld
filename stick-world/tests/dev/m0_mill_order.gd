extends RefCounted
## 试块只持有本班次的在制品和两座料架。逐件按经济配置换料，交架后才算成品。

enum Step { TAKE, SAW, PLANE, STORE, LEAVE }
const CAPACITY := 3
const DURATION := [0.48, 2.4, 2.0, 0.58]
const ACTION := ["取料", "锯解", "刨光", "入架", "收工"]
var step := Step.TAKE
var log_capacity := CAPACITY
var supply_batch := CAPACITY
var stock := {"log": CAPACITY, "plank": 0}
var cargo := ""
var progress := 0.0
var delivered := 0
var received := CAPACITY
var collected := 0
var shipped := 0
var _recipes := {}


func configure() -> bool:
	var defs = JSON.parse_string(FileAccess.get_file_as_string("res://config/economy/orgs.json"))
	if not defs is Dictionary:
		return false
	for recipe in defs.get("sawmill_shop", {}).get("steps", []):
		if recipe.name in ["锯解", "刨光"]:
			_recipes[recipe.name] = recipe
	# 两道工序均为一件进、一件出，配方变更时明确暴露试块不再适配。
	return _matches("锯解", "锯架", "log", "timber") and _matches("刨光", "刨台", "timber", "plank")


func _matches(label: String, equipment: String, source: String, result: String) -> bool:
	var recipe: Dictionary = _recipes.get(label, {})
	return recipe.get("equip") == equipment and recipe.in_city.size() == 1 and (
			recipe.in_city.get(source, 0) == 1 and recipe.out_city.size() == 1 and
			recipe.out_city.get(result, 0) == 1)


func blocked() -> String:
	if step == Step.TAKE and stock.log == 0:
		return "缺料"
	if step in [Step.TAKE, Step.STORE] and stock.plank >= CAPACITY:
		return "满架"
	return ""


func supply() -> void:
	receive_logs(supply_batch)


func receive_logs(count: int) -> int:
	var accepted := clampi(count, 0, log_capacity - stock.log)
	received += accepted
	stock.log += accepted
	return accepted


func collect() -> void:
	collected += stock.plank
	stock.plank = 0


func ship(count: int) -> bool:
	if count <= 0 or stock.plank < count:
		return false
	shipped += count
	stock.plank -= count
	return true


func tick(delta: float, at_station: bool) -> void:
	if not at_station or step == Step.LEAVE or not blocked().is_empty():
		return
	progress = minf(1, progress + delta / DURATION[step])
	if progress < 1:
		return
	match step:
		Step.TAKE:
			stock.log -= 1
			cargo = "log"
		Step.SAW, Step.PLANE:
			var recipe: Dictionary = _recipes[ACTION[step]]
			assert(recipe.in_city.has(cargo))
			cargo = recipe.out_city.keys()[0]
		Step.STORE:
			assert(cargo == "plank")
			stock.plank += 1
			delivered += 1
			cargo = ""
	step = (step + 1) as Step
	progress = 0.0


func balanced() -> bool:
	return stock.log + stock.plank + int(cargo != "") + collected + shipped == received and (
			delivered == stock.plank + collected + shipped) and stock.log >= 0 and stock.log <= log_capacity and stock.plank >= 0 and stock.plank <= CAPACITY


static func check() -> bool:
	var order := new()
	if not order.configure():
		return false
	for batch in CAPACITY:
		for expected in ["log", "timber", "plank", ""]:
			order.tick(10, false)
			if order.progress != 0 or order.delivered != batch:
				return false
			order.tick(0.1, true)
			var saved := order.progress
			order.tick(10, false)
			if saved <= 0 or order.progress != saved:
				return false
			order.tick(10, true)
			if order.cargo != expected or not order.balanced():
				return false
		order.step = Step.TAKE
	order.tick(10, true)
	if order.blocked() != "缺料" or order.delivered != CAPACITY or order.progress != 0:
		return false
	order.supply()
	order.tick(10, true)
	if order.blocked() != "满架" or order.stock.log != CAPACITY or order.cargo != "":
		return false
	order.collect()
	for i in 4:
		order.tick(10, true)
	return order.balanced() and order.delivered == CAPACITY + 1 and order.stock.plank == 1
