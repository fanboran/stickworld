extends RefCounted
## EconomyAPI 信号差分助手：把「advance/玩家操作后的状态变化」翻译成 api 信号。
##
## API 只持有本助手并转调；信号仍在 api.gd 声明（外部订阅面不变）。
## 差分而非事件冒泡：sim 子域不关心 UI/任务链，状态是唯一真相。

const SimProduction := preload("res://modules/economy/scripts/sim/sim_production.gd")

var _people: Dictionary = {}
var _orgs: Dictionary = {}
var _buildings: Dictionary = {}
var _stalls: Dictionary = {}
# 派工、改收货政策或补库存都不能提前报复工。只在首个实际加工步结清。
var _awaiting_work: Dictionary = {}


func snapshot(api) -> void:
	_people = {}
	for p in api.state.people:
		_people[String(p.get("id", ""))] = true
	_orgs = {}
	for oid in api.state.order:
		var o: Dictionary = api.state.orgs.get(oid, {})
		_orgs[String(oid)] = String(o.get("template", ""))
	_buildings = {}
	for type in api.state.buildings:
		_buildings[String(type)] = (api.state.buildings[type] as Array).size()
	_stalls.clear()
	_awaiting_work.clear()
	_update_work(api, {}, true)


func emit_diffs(api, worked: Dictionary = {}) -> void:
	# 人口进出
	for p in api.state.people:
		var pid := String(p.get("id", ""))
		if not _people.has(pid):
			api.person_joined.emit(pid)
			_people[pid] = true
	for pid in _people.keys():
		if api.state.person(String(pid)).is_empty():
			api.person_left.emit(String(pid))
			_people.erase(pid)
	# 组织新增（筹建/程序构筑）
	for oid in api.state.order:
		var o: Dictionary = api.state.orgs.get(oid, {})
		if not _orgs.has(String(oid)):
			_orgs[String(oid)] = String(o.get("template", ""))
			api.organization_ready.emit(String(oid), String(o.get("template", "")))
	# 建筑落成（按类型计数增加；取该类型最后一座 id）
	for type in api.state.buildings:
		var count: int = (api.state.buildings[type] as Array).size()
		if count > int(_buildings.get(String(type), 0)):
			var inst: Dictionary = (api.state.buildings[type] as Array)[count - 1]
			api.building_completed.emit(String(inst.get("id", "")), String(type))
		_buildings[String(type)] = count
	# 停摆新出现
	_update_work(api, worked, false)


func _update_work(api, worked: Dictionary, silent: bool) -> void:
	var current := {}
	for oid in _awaiting_work.keys():
		if not api.state.orgs.has(oid):
			_awaiting_work.erase(oid)
	for oid in api.state.order:
		var org: Dictionary = api.state.orgs[oid]
		var reason := SimProduction.stall_info(api.state, org)
		if reason.is_empty() and worked.has(oid) and _awaiting_work.erase(oid):
			api.production_resumed.emit(oid)
		if reason.is_empty():
			continue
		current[oid] = reason
		if not silent and reason != _stalls.get(oid, ""):
			api.production_stalled.emit(oid, reason)
		if not org.get("steps", []).is_empty() and not SimProduction.target_hit(api.state, org):
			_awaiting_work[oid] = true
	_stalls = current
