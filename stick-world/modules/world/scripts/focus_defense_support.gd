class_name FocusDefenseSupport extends RefCounted
## FOCUS 守城战·投影与战后清理子域（RefCounted 持宿主回引，同 _BlobLayer 先例）。
##
## 从 FocusDefenseService 拆出的场景/经济侧副作用：把「谁上场」与「打完谁留谁走」
## 从状态机主文件挪走，主文件只保留请求校验 → 布阵开战 → 结算广播的编排。
##   - collect_player_units：当前图我方 faction 0 非村民活单位（含玩家本人）；
##   - project_levy：经济常备军投影（soldier=true 且本图无活实体者补刷，
##     存活回绑 entity_id、阵亡从经济人口移除——战损真实发生）；
##   - cleanup_after_battle：我方 faction 复原 0、攻/守投影实体释放（账面已结算）。

const PlanScript := preload("res://modules/world/scripts/focus_defense_plan.gd")
const ItemsApi := preload("res://modules/items/api.gd")

## 宿主回引（FocusDefenseService；无类型注解——私有注入方法走动态派发，
## 静态 Node 类型会因方法不在基类而编译期报错）
var _host = null


func _init(host) -> void:
	_host = host


## 当前图我方可战单位：faction 0 ∧ 非村民 ∧ 未阵亡（含玩家本人）
func collect_player_units(map: Node2D) -> Array:
	if map == null or not map.has_method("get_entities"):
		return []
	var out: Array = []
	for e in map.get_entities():
		if not is_instance_valid(e) or int(e.get("faction_id")) != 0:
			continue
		if bool(e.get("is_villager")):
			continue
		if e.has_method("is_dead") and e.is_dead():
			continue
		out.append(e)
	return out


## 经济常备军投影（仅出生聚落——经济内核属母城）：返回 {units, people}。
func project_levy(settlement_id: String, map: Node2D, origin: Vector2) -> Dictionary:
	var out := {"units": [], "people": []}
	if settlement_id != _host._home_settlement_id():
		return out
	var economy: Node = _host._resolve_economy()
	if economy == null or not economy.has_method("is_initialized") \
			or not economy.is_initialized() or not economy.has_method("get_people"):
		return out
	var scene: PackedScene = _host._spawner_scene()
	if scene == null:
		return out
	var idx: int = 0
	for p in economy.get_people():
		if not bool(p.get("soldier", false)):
			continue
		var pid := str(p.get("id", ""))
		if pid.is_empty():
			continue
		if _entity_in_map(p, map) != null:
			continue
		var weapon := str(p.get("weapon", "iron_sword"))
		var profile := "stm_sword_001"
		if weapon == "iron_spear":
			profile = "stm_spear_001"
		elif weapon == "wood_bow":
			profile = "stm_bow_001"
		var pos := origin + Vector2(float(idx % 6) * 36.0 - 90.0, 0.0)
		var u: Node2D = map.spawn_entity(scene, pos, profile)
		idx += 1
		if u == null:
			continue
		u.set("is_villager", false)
		u.set("faction_id", 0)
		u.set_meta("economy_soldier", true)
		u.set_meta("economy_person_id", pid)
		# 经济出库实例化：武器品质戳进个体 loadout（死亡掉落/存档保真）
		var item_id: StringName = ItemsApi.item_id_for_goods(weapon)
		if item_id != &"" and u.has_method("set_loadout"):
			u.set_loadout({"main_hand": String(item_id),
					"main_hand_qual": int(p.get("weapon_qual", ItemQuality.NORMAL))})
		var mount: Variant = u.get("weapon_mount")
		if mount != null and is_instance_valid(mount) and "weapon_type" in mount:
			mount.set("weapon_type", PlanScript.weapon_type_for(weapon))
		if economy.has_method("bind_entity"):
			economy.bind_entity(pid, str(u.get_instance_id()))
		out["units"].append(u)
		out["people"].append(pid)
	return out


## 战后清理：我方单位（含玩家/随行/征募）faction 复原 0；攻方/守军投影释放。
func cleanup_after_battle(act: Dictionary) -> void:
	for u in act.get("player_units", []):
		_set_faction_if_alive(u, 0)
	for u in act.get("spawned_levy", []):
		_set_faction_if_alive(u, 0)
	free_units(act.get("spawned_attackers", []))
	free_units(act.get("spawned_defenders", []))
	_sync_levy_people(act)


## 经济征募投影对账：存活者回绑实体 id；阵亡者从经济人口移除
func _sync_levy_people(act: Dictionary) -> void:
	var economy: Node = _host._resolve_economy()
	if economy == null or not economy.has_method("get_person"):
		return
	var units: Array = act.get("spawned_levy", [])
	var people: Array = act.get("levy_people", [])
	for i in mini(units.size(), people.size()):
		var u: Variant = units[i]
		var pid := str(people[i])
		if is_instance_valid(u) and not (u.has_method("is_dead") and u.is_dead()):
			if economy.has_method("bind_entity"):
				economy.bind_entity(pid, str((u as Node).get_instance_id()))
		elif economy.has_method("remove_person") and not pid.is_empty():
			economy.remove_person(pid)


## 经济人口已有的活实体（且在当前图内）；无/已失效/不在本图 = null
func _entity_in_map(p: Dictionary, map: Node2D) -> Node:
	var eid := str(p.get("entity_id", ""))
	if eid.is_empty():
		return null
	var inst: Object = instance_from_id(int(eid))
	if inst == null or not is_instance_valid(inst):
		return null
	var n := inst as Node
	if n == null:
		return null
	if n.has_method("is_dead") and n.is_dead():
		return null
	if map != null and n.is_inside_tree() and not map.is_ancestor_of(n):
		return null
	return n


func _set_faction_if_alive(u: Variant, faction: int) -> void:
	if u != null and is_instance_valid(u) and not (u.has_method("is_dead") and u.is_dead()):
		if (u as Node).has_method("set_faction"):
			(u as Node).set_faction(faction)


func free_units(units: Array) -> void:
	for u in units:
		if u != null and is_instance_valid(u):
			(u as Node).queue_free()
