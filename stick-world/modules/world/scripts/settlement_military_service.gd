extends Node
## 聚落兵役桥（C6/经济→军队最小闭环）：
##   economy.soldier_ready → 把该人口的场景实体改成士兵（阵营 0 / 非村民 / 铁剑）
##   battle_settled（带 BattleContext 的玩家攻方）→ 按攻方阵亡数从士兵池移除人口
##
## 士兵不占经济岗位；玩家用既有编制面板把士兵编入队伍后出征（C2 launcher
## 收集当前图 faction 0 非村民单位）。战损对账用摘要阵亡数近似，精确个体
## 阵亡回写待战斗实体携带持久 person id 的批次。

const UnitsApi := preload("res://modules/units/api.gd")
const ItemsApi := preload("res://modules/items/api.gd")

var _root: Node = null
var _api: Node = null


func setup(root: Node) -> void:
	_root = root
	_api = root.get_tree().get_first_node_in_group("economy_api")
	var bus := root.get_node_or_null("/root/EventBus")
	if bus == null:
		return
	if _api != null and _api.has_signal("soldier_ready"):
		_api.soldier_ready.connect(_on_soldier_ready)
	if _api != null and _api.has_signal("soldiers_demobilized"):
		_api.soldiers_demobilized.connect(_on_soldiers_demobilized)
	if bus.has_signal("battle_settled"):
		bus.battle_settled.connect(_on_battle_settled)
	if bus.has_signal("map_loaded"):
		bus.map_loaded.connect(func(_mid: String, _mt: int) -> void: call_deferred("_reequip_soldiers"))


func _on_soldier_ready(person_id: String) -> void:
	if _api == null:
		return
	var p: Dictionary = _api.get_person(person_id)
	if p.is_empty():
		return
	var entity: Node = _entity_of(p)
	if entity == null:
		entity = _spawn_at_player()
		if entity == null:
			return
		_api.bind_entity(person_id, str(entity.get_instance_id()))
	_equip(entity, person_id)


func _on_soldiers_demobilized(person_ids: Array) -> void:
	for pid_v in person_ids:
		var p: Dictionary = _api.get_person(String(pid_v)) if _api != null else {}
		if p.is_empty():
			continue
		var entity: Node = _entity_of(p)
		if entity == null:
			continue
		entity.set("is_villager", true)
		entity.remove_meta("economy_soldier")
		var mount: Variant = entity.get("weapon_mount")
		if mount != null and is_instance_valid(mount) and "weapon_type" in mount:
			mount.set("weapon_type", 6)  # NONE


## 地图加载/读档后经济人口实体被重新 spawn：在役士兵重新换装（村民→士兵）。
## 跨图/读档后 person.entity_id 指向旧实例：先按实体 meta economy_person_id
## 反查新实体并回绑，否则经济账与场景实体永久失联（C6 余项）。
func _reequip_soldiers() -> void:
	if _api == null:
		return
	var by_pid := _map_person_entities()
	for p in _api.get_people():
		if not bool(p.get("soldier", false)):
			continue
		var pid := String(p.get("id", ""))
		var entity: Node = _entity_of(p)
		if entity == null:
			entity = by_pid.get(pid)
		if entity == null:
			continue
		if String(p.get("entity_id", "")) != str(entity.get_instance_id()):
			_api.bind_entity(pid, str(entity.get_instance_id()))
		_equip(entity, pid)


## 当前地图上带经济人口锚的实体 {person_id: Node}（快照跨图恢复时写入 meta）
func _map_person_entities() -> Dictionary:
	var out: Dictionary = {}
	var map: Node2D = _root.get_current_map() if _root.has_method("get_current_map") else null
	if map == null or not map.has_method("get_entities"):
		return out
	for e in map.get_entities():
		if e == null or not is_instance_valid(e) or not e.has_meta("economy_person_id"):
			continue
		var pid := String(e.get_meta("economy_person_id"))
		if not pid.is_empty():
			out[pid] = e
	return out


func _on_battle_settled(_battle_id: String, summary: Dictionary) -> void:
	var ctx: Variant = summary.get("context", null)
	if ctx == null or str(ctx.attacker_faction_id) != "player":
		return
	var attacker_cas: int = int((summary.get("casualties", {}) as Dictionary).get(1, 0))
	if attacker_cas <= 0 or _api == null:
		return
	var soldiers: Array = []
	for p in _api.get_people():
		if bool(p.get("soldier", false)):
			soldiers.append(String(p.get("id", "")))
	soldiers.sort()
	for i in mini(attacker_cas, soldiers.size()):
		_api.remove_person(String(soldiers[i]))


func _entity_of(person: Dictionary) -> Node:
	var eid := String(person.get("entity_id", ""))
	if eid.is_empty():
		return null
	var inst: Object = instance_from_id(int(eid))
	return inst as Node if inst != null and is_instance_valid(inst) else null


func _spawn_at_player() -> Node:
	var map: Node2D = _root.get_current_map() if _root.has_method("get_current_map") else null
	var player: Node2D = _root.get_player_entity() if _root.has_method("get_player_entity") else null
	if map == null:
		return null
	var pos: Vector2 = player.global_position + Vector2(40.0, 0.0) if player != null else Vector2.ZERO
	var e: Node2D = map.spawn_entity(UnitsApi.STICKMAN_ENTITY_SCENE, pos, "stm_sword_001")
	return e


func _equip(entity: Node, person_id: String) -> void:
	entity.set("is_villager", false)
	entity.set("faction_id", 0)
	entity.set_meta("economy_soldier", true)
	entity.set_meta("economy_person_id", person_id)
	var p: Dictionary = _api.get_person(person_id)
	var weapon := String(p.get("weapon", "iron_sword")) if not p.is_empty() else "iron_sword"
	var qual := int(p.get("weapon_qual", ItemQuality.NORMAL)) if not p.is_empty() else ItemQuality.NORMAL
	# 仓库装备 → 个体实例（出库瞬间戳品质）：loadout 是死亡掉落/存档的个体真相源
	var item_id: StringName = ItemsApi.item_id_for_goods(weapon)
	if item_id != &"" and entity.has_method("set_loadout"):
		entity.set_loadout({"main_hand": String(item_id),
				"main_hand_qual": ItemQuality.normalize(qual)})
	# 货物 → 武器类型经 ItemDef.weapon_type 翻译（新增武器不必再补分支）；
	# 未知/空货物兜底 0 = 剑（旧口径）
	var wt: int = ItemsApi.weapon_type_for_goods(weapon)
	if wt < 0:
		wt = 0
	var mount: Variant = entity.get("weapon_mount")
	if mount != null and is_instance_valid(mount) and "weapon_type" in mount:
		mount.set("weapon_type", wt)
