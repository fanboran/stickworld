extends Node
## 聚落经济 ↔ 场景实体桥（world 组合根侧；economy 不反向依赖场景树）。
##
## 职责：经济内核的人口是权威；本桥把「没有场景实体的人口」spawn 成
## StickmanEntity 并回写 entity_id，把「经济里已消失的人口」对应实体释放。
## 初始 10 人由 initial_content.spawn_npcs 绑定；本桥主要补移民/离乡的运行时增减。
##
## 只在出生主街图（hd2d_street）做实体同步；跨图旅行时实体随场景释放，
## 回城后桥会为无实体人口重新 spawn（entity_id 陈旧 = 视为未绑定）。
## 玩家「你」绑玩家实体，不由本桥 spawn。

const UnitsApi := preload("res://modules/units/api.gd")
const HOME_MAP_ID := "hd2d_street"

var _root: Node = null
var _economy: Node = null
var _syncing: bool = false
## 本桥见过的实体绑定（entity_id -> true；人口消失时据此释放场景实体）
var _spawned: Dictionary = {}


func setup(root: Node) -> void:
	_root = root
	_economy = root.get_tree().get_first_node_in_group("economy_api")
	if _economy != null and _economy.has_signal("settlement_changed"):
		_economy.settlement_changed.connect(_on_changed)
	# 读档时经济行可能先于地图恢复，此时旧实体仍活着。新地图落地要独立复核。
	if "scene_loader" in root and root.scene_loader != null:
		root.scene_loader.map_loaded.connect(_on_map_loaded)
	_on_changed()


func _on_map_loaded(_map_id: String, _map_type: int) -> void:
	_on_changed()


func _on_changed() -> void:
	# 节流：同一帧多次信号只同步一次
	if _syncing:
		return
	_syncing = true
	call_deferred("_sync")


func _sync() -> void:
	_syncing = false
	if _root == null or _economy == null or not _economy.is_initialized():
		return
	if not _is_home_map():
		return
	var map: Node2D = _root.get_current_map() if _root.has_method("get_current_map") else null
	if map == null:
		return
	var people: Array = _economy.get_people()
	var bound: Dictionary = {}
	# 跨图携带实体先认领：编队快照恢复的士兵带 meta economy_person_id，但经济
	# person.entity_id 仍指旧实例——先按锚回绑，避免本桥再补生一个村民（双实体）。
	var by_pid := _person_entities_on_map(map)
	for i in people.size():
		var p: Dictionary = people[i]
		var pid := String(p.get("id", ""))
		if String(p.get("name", "")) == "你":
			_bind_player(p)
			continue
		var eid := String(p.get("entity_id", ""))
		if _entity_alive(eid, map, pid):
			bound[eid] = pid
			_spawned[eid] = true
			continue
		var carried: Variant = by_pid.get(pid)
		if carried is Node and is_instance_valid(carried):
			var carried_eid := str((carried as Node).get_instance_id())
			_economy.bind_entity(pid, carried_eid)
			bound[carried_eid] = pid
			_spawned[carried_eid] = true
			continue
		var npc := _spawn_person(map, pid, i)
		if npc != null:
			npc.set_meta("economy_person_id", pid)
			var new_eid := str(npc.get_instance_id())
			_economy.bind_entity(pid, new_eid)
			bound[new_eid] = pid
			_spawned[new_eid] = true
	# 经济里已消失的人口：释放其场景实体（仅本桥见过的绑定）
	for eid in _spawned.keys().duplicate():
		if bound.has(String(eid)):
			continue
		var inst: Object = instance_from_id(int(eid))
		if inst != null and is_instance_valid(inst):
			(inst as Node).queue_free()
		_spawned.erase(eid)


## 当前地图上的经济人口实体 {person_id: Node}（meta economy_person_id；跨图快照写入）
func _person_entities_on_map(map: Node2D) -> Dictionary:
	var out: Dictionary = {}
	if map == null or not map.has_method("get_entities"):
		return out
	for e in map.get_entities():
		if e == null or not is_instance_valid(e) or not e.has_meta("economy_person_id"):
			continue
		var pid := String(e.get_meta("economy_person_id"))
		if not pid.is_empty():
			out[pid] = e
	return out


func _is_home_map() -> bool:
	if _root == null:
		return false
	var loader: Node = _root.scene_loader if "scene_loader" in _root else null
	if loader == null or not loader.has_method("get_current_map_id"):
		return true
	return String(loader.get_current_map_id()) == HOME_MAP_ID


func _bind_player(person: Dictionary) -> void:
	if _root == null or not _root.has_method("get_player_entity"):
		return
	var player: Node2D = _root.get_player_entity()
	if player == null:
		return
	if String(person.get("entity_id", "")) != str(player.get_instance_id()):
		_economy.bind_entity(String(person.get("id", "")), str(player.get_instance_id()))


func _spawn_person(map: Node2D, person_id: String, index: int) -> Node2D:
	var points: Array = []
	if map.has_method("get_npc_spawn_points"):
		points = map.get_npc_spawn_points()
	var pos := Vector2(1100.0 + 40.0 * float(index % 8), 420.0)
	if not points.is_empty():
		pos = points[index % points.size()] + Vector2(randf_range(-24.0, 24.0), 0.0)
	var npc: Node2D = map.spawn_entity(UnitsApi.STICKMAN_ENTITY_SCENE, pos)
	if npc == null:
		return null
	npc.set("is_villager", true)
	if npc.has_method("set_user_controlled"):
		npc.set_user_controlled(false)
	if npc.has_method("set_construction_manager") and _root.get_construction_api() != null:
		npc.set_construction_manager(_root.get_construction_api())
	if npc.has_method("set_resources_api") and _root._resources_api != null:
		npc.set_resources_api(_root._resources_api)
	if npc.has_method("set_formation_system") and _root._formation_system != null:
		npc.set_formation_system(_root._formation_system)
	return npc


func _entity_alive(entity_id: String, map: Node2D, pid: String) -> bool:
	if entity_id.is_empty():
		return false
	var inst := instance_from_id(int(entity_id)) as Node
	if inst == null or inst.is_queued_for_deletion() or not map.is_ancestor_of(inst):
		return false
	# 进程内实例号不能跨存档标识人。初始居民由初始内容绑定，首次认领后打标。
	if inst.has_meta("economy_person_id"):
		return String(inst.get_meta("economy_person_id")) == pid
	if not inst.has_method("get_ai_controller") or (_root.has_method("get_player_entity") and inst == _root.get_player_entity()):
		return false
	inst.set_meta("economy_person_id", pid)
	return true

