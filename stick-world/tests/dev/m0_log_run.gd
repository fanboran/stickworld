extends RefCounted
## 原木堆是灰盒场景的有限外部货源。按单趟运量与料架空位取货，卸货时再核一次空位。
const Job := preload("res://tests/dev/m0_cart_job.gd")
const Mill := preload("res://tests/dev/m0_mill_order.gd")
const HAND := 10
const LOAD := 50
const INITIAL := 50
var trips := 0
var depot := INITIAL
var cargo := 0
var delivered := 0
var loaded := false


func needed(mill: Mill) -> bool:
	return depot > 0 and mill.stock.log == 0


func use_cart(job: Job, mill: Mill) -> bool:
	var quantity := mini(depot, mill.log_capacity - mill.stock.log)
	return quantity > HAND and job.dispatch()


func load_logs(job: Job, mill: Mill) -> void:
	if loaded:
		return
	var limit := LOAD if job.assigned == 1 else HAND
	cargo = mini(mini(limit, depot), mill.log_capacity - mill.stock.log)
	if cargo > 0:
		trips += 1
	depot -= cargo
	loaded = true


func unload(mill: Mill) -> void:
	var accepted := mill.receive_logs(cargo)
	delivered += accepted
	cargo -= accepted


func restock() -> void:
	depot += cargo
	cargo = 0
	loaded = false


func balanced(job: Job, mill: Mill) -> bool:
	return job.balanced(mill) and depot + cargo + delivered == INITIAL and depot >= 0 and (
			cargo >= 0 and cargo <= LOAD and (cargo <= HAND or job.assigned == 1))


static func check() -> bool:
	var job := Job.new()
	var mill := Mill.new()
	var run := new()
	if job.dispatch() or run.needed(mill):
		return false
	job.carts = 1
	job.iron = 0
	job.collect_cart()
	if job.dispatch():
		return false
	# 第二辆车可派出。模拟满架、剩一个空位和玩家抢先补齐。
	job.carts = 1
	job.iron_in += 1
	mill.shipped = 2 * Job.BATCH
	mill.delivered = mill.shipped
	mill.log_capacity = LOAD
	mill.supply_batch = HAND
	mill.stock.log = LOAD - HAND
	if run.needed(mill) or run.use_cart(job, mill):
		return false
	mill.stock.log -= 1
	if not run.use_cart(job, mill) or job.dispatch():
		return false
	job.collect_cart()
	if job.picked_up != 1:
		return false
	for free in [0, 1, LOAD]:
		mill.stock.log = mill.log_capacity - free
		mill.received = mill.stock.log + mill.shipped
		run.load_logs(job, mill)
		run.load_logs(job, mill)
		if run.cargo != mini(free, INITIAL - run.delivered) or not run.balanced(job, mill):
			return false
		if free == LOAD:
			for i in ceili(float(free) / HAND):
				mill.supply()
		run.unload(mill)
		run.unload(mill)
		if mill.stock.log != mill.log_capacity or not run.balanced(job, mill):
			return false
		run.restock()
	job.park()
	return run.delivered == 1 and run.depot == INITIAL - 1 and run.balanced(job, mill)
