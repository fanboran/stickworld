extends RefCounted
## 两块板是一辆车的配方用量。车料在两个工位间随人走，原料扣除与产出在同一次状态转换中结算。
const Mill := preload("res://tests/dev/m0_mill_order.gd")
enum Phase { HOME, START, WAIT, FETCH, LOAD, CARRY, PREP, MOVE, BUILD, RETURN }
const LABEL := ["休息", "上工", "等料", "取板", "装货", "搬板", "备料", "搬车料", "装配", "归家"]
const BATCH := 2
var phase := Phase.HOME
var boards := 0
var parts := 0
var carts := 0
var picked_up := 0
var assigned := 0
var iron := 1
var iron_in := 1
var timer := 0.0
var trips := 0
var rejected := 0


func configure() -> bool:
	var defs = JSON.parse_string(FileAccess.get_file_as_string("res://config/economy/orgs.json"))
	if not defs is Dictionary:
		return false
	var prep := false
	var assembly := false
	for recipe in defs.get("woodcraft_shop", {}).get("steps", []):
		if recipe.name == "备料":
			prep = recipe.equip == "木工台" and recipe.wip == "cart_parts" and (
					recipe.in_city.size() == 2 and recipe.in_city.get("plank") == BATCH
					and recipe.in_city.get("iron_ingot") == 1)
		if recipe.name == "装配":
			assembly = recipe.equip == "组装架" and recipe.wip_in == "cart_parts" and (
					recipe.out_city.size() == 1 and recipe.out_city.get("handcart") == 1)
	return prep and assembly


func supply_iron() -> void:
	if iron == 0:
		iron = 1
		iron_in += 1


func collect_cart() -> void:
	if carts > 0:
		carts -= 1
		picked_up += 1


func dispatch() -> bool:
	if carts != 1 or assigned != 0:
		return false
	carts -= 1
	assigned += 1
	return true


func park() -> void:
	assert(assigned == 1 and carts == 0)
	assigned -= 1
	carts += 1


func blocked() -> String:
	if phase == Phase.HOME:
		if carts > 0:
			return "待提车"
		if iron == 0:
			return "缺铁"
	return ""


func balanced(mill: Mill) -> bool:
	var converted := parts + carts + picked_up + assigned
	return mill.balanced() and mill.shipped == boards + BATCH * converted and (
			iron_in == iron + converted and iron in [0, 1] and carts in [0, 1] and boards in [0, BATCH] and parts in [0, 1])


func advance(dt: float, present: bool, mill: Mill) -> void:
	if not present:
		return
	timer += dt
	var previous := phase
	match phase:
		Phase.HOME:
			if timer >= 7.0 and blocked().is_empty():
				phase = Phase.START
		Phase.START:
			phase = Phase.WAIT
		Phase.WAIT:
			if mill.stock.plank >= BATCH and iron > 0:
				phase = Phase.FETCH
		Phase.FETCH:
			phase = Phase.LOAD
		Phase.LOAD:
			if timer >= 0.75:
				# 出发时看见的库存可能已由玩家取走，取货当刻才有权扣账。
				if mill.ship(BATCH):
					boards = BATCH
				else:
					rejected += 1
				phase = Phase.CARRY
		Phase.CARRY:
			phase = Phase.PREP if boards == BATCH else Phase.WAIT
		Phase.PREP:
			if timer >= 3.0 and iron > 0 and boards == BATCH:
				iron -= 1
				boards = 0
				parts = 1
				phase = Phase.MOVE
		Phase.MOVE:
			phase = Phase.BUILD
		Phase.BUILD:
			if timer >= 3.5 and parts == 1:
				parts = 0
				carts += 1
				phase = Phase.RETURN
		Phase.RETURN:
			trips += 1
			phase = Phase.HOME
	if previous != phase:
		timer = 0


static func check() -> bool:
	var job := new()
	var mill := Mill.new()
	if not job.configure() or not mill.configure() or mill.ship(0) or mill.ship(-1):
		return false
	for i in 2:
		for j in 4:
			mill.tick(10, true)
		mill.step = Mill.Step.TAKE
	for i in 4:
		job.advance(10, true, mill)
	if job.phase != Phase.LOAD:
		return false
	mill.collect()
	job.advance(10, true, mill)
	job.advance(10, true, mill)
	if job.phase != Phase.WAIT or job.rejected != 1 or job.boards != 0 or not job.balanced(mill):
		return false
	mill.supply()
	for i in 3:
		for j in 4:
			mill.tick(10, true)
		mill.step = Mill.Step.TAKE
	for i in 8:
		var prior := job.phase
		job.advance(10, false, mill)
		if job.phase != prior or job.timer != 0:
			return false
		job.advance(10, true, mill)
		if not job.balanced(mill):
			return false
	return job.carts == 1 and job.trips == 1 and mill.stock.plank == 1 and mill.collected == 2
