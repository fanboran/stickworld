extends RefCounted
## 原木堆是灰盒场景的有限外部货源。按料架空位装车，卸货时再核一次空位。
const Job := preload("res://tests/dev/m0_cart_job.gd")
const Mill := preload("res://tests/dev/m0_mill_order.gd")
const LOAD := 2
const INITIAL := 4
var depot := INITIAL
var cargo := 0
var delivered := 0
var loaded := false


func needed(job: Job, mill: Mill) -> bool:
	return job.carts == 1 and depot > 0 and mill.stock.log == 0


func load_logs(job: Job, mill: Mill) -> void:
	if job.assigned == 0 or loaded:
		return
	cargo = mini(mini(LOAD, depot), Mill.CAPACITY - mill.stock.log)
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
			cargo >= 0 and cargo <= LOAD and (cargo == 0 or job.assigned == 1))


static func check() -> bool:
	var job := Job.new()
	var mill := Mill.new()
	var run := new()
	if job.dispatch() or run.needed(job, mill):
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
	if run.needed(job, mill) or not job.dispatch() or job.dispatch():
		return false
	job.collect_cart()
	if job.picked_up != 1:
		return false
	for free in [0, 1, 3]:
		mill.stock.log = Mill.CAPACITY - free
		mill.received = mill.stock.log + mill.shipped
		run.load_logs(job, mill)
		run.load_logs(job, mill)
		if run.cargo != mini(free, LOAD) or not run.balanced(job, mill):
			return false
		if free == 3:
			mill.supply()
		run.unload(mill)
		run.unload(mill)
		if mill.stock.log != Mill.CAPACITY or not run.balanced(job, mill):
			return false
		run.restock()
	job.park()
	return run.delivered == 1 and run.depot == INITIAL - 1 and run.balanced(job, mill)
