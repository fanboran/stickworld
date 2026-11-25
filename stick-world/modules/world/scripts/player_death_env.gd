class_name PlayerDeathEnv extends RefCounted
## 玩家死亡服务·环境解析子域（RefCounted 持宿主回引）。
##
## 把「当前图/聚落/玩家实体/接管接口/经济/背包/战略图」这些跨模块查找从
## PlayerDeathService 主文件挪走：主文件只保留死亡状态机与惩罚落地，本文件
## 负责生产路径反查与测试注入的解析（注入字段全部读宿主同名属性）。

const ScriptCity := preload("res://core/entities/city_state.gd")
const PLAYER_FACTION_ID := "player"
const HOME_MAP_ID := "hd2d_street"

var _host = null  ## PlayerDeathService（无类型注解：私有注入字段走动态派发）


func _init(host) -> void:
	_host = host


func current_map() -> Node2D:
	if _host._root == null or not _host._root.has_method("get_current_map"):
		return null
	return _host._root.get_current_map()


func current_map_id() -> String:
	var loader := self.loader()
	if loader != null and loader.has_method("get_current_map_id"):
		return str(loader.get_current_map_id())
	return ""


func spawn_position(map: Node2D) -> Vector2:
	if map.has_method("get_spawn_point"):
		return map.get_spawn_point()
	var ml: float = float(map.get("map_left")) if "map_left" in map else 0.0
	var gy: float = float(map.get("ground_y")) if "ground_y" in map else 810.0
	var gb: float = float(map.get("ground_bottom")) if "ground_bottom" in map else 1080.0
	return Vector2(ml + 112.5, (gy + gb) * 0.5)


## 当前图所在聚落（复用 FocusDefenseService 的 map→settlement 解析；未装配时
## 出生主街回出生聚落、其余空）
func settlement_for_map(map_id: String) -> String:
	var fd: Node = _host._root.get_node_or_null("FocusDefenseService") if _host._root != null else null
	if fd != null and fd.has_method("resolve_settlement_for_map"):
		return str(fd.resolve_settlement_for_map(map_id))
	if map_id == HOME_MAP_ID:
		return home_settlement_id()
	return ""


func home_settlement_id() -> String:
	var cities: Dictionary = _cities()
	for sid in cities:
		var c: Variant = cities[sid]
		if c != null and int(c.sim_tier) == ScriptCity.SimTier.FOCUS \
				and str(c.owner_state_id) == PLAYER_FACTION_ID:
			return str(sid)
	var api := map_api()
	if api != null and api.has_method("get_data"):
		var data: Variant = api.get_data()
		if data != null and "spawn_settlement_id" in data:
			return str(data.spawn_settlement_id)
	return ""


func _cities() -> Dictionary:
	if _host.cities_provider.is_valid():
		var got: Variant = _host.cities_provider.call()
		return got if got is Dictionary else {}
	return WorldState.cities


func is_friendly_settlement(sid: String) -> bool:
	if sid.is_empty():
		return false
	var c: Variant = _cities().get(sid)
	return c != null and str(c.owner_state_id) == PLAYER_FACTION_ID


func find_avatar(map: Node2D) -> Node2D:
	if map == null or not map.has_method("get_entities"):
		return null
	for e in map.get_entities():
		if e is Node2D and is_instance_valid(e) and e.get_meta("player_avatar", false):
			if not (e.has_method("is_dead") and e.is_dead()):
				return e
	return null


func player() -> Node2D:
	if _host.player_query.is_valid():
		return _host.player_query.call() as Node2D
	if _host._root != null and _host._root.has_method("get_player_entity"):
		return _host._root.get_player_entity()
	return null


func controlling(entity: Variant) -> bool:
	var u := uci()
	if u != null and u.has_method("get_user_controlled_entity"):
		return u.get_user_controlled_entity() == entity
	return is_instance_valid(entity) and (entity as Node).has_method("is_user_controlled") \
			and (entity as Node).is_user_controlled()


func uci() -> Node:
	if _host.uci_provider.is_valid():
		var got: Variant = _host.uci_provider.call()
		return got as Node if got is Node else null
	if _host._root != null and _host._root.has_method("get_user_control_interface"):
		return _host._root.get_user_control_interface()
	return null


func loader() -> Node:
	if _host.scene_loader != null:
		return _host.scene_loader
	if _host._root == null:
		return null
	return _host._root.get("scene_loader")


func economy() -> Node:
	if _host.economy_provider.is_valid():
		var got: Variant = _host.economy_provider.call()
		return got as Node if got is Node else null
	if _host._root == null or not _host._root.is_inside_tree():
		return null
	return _host._root.get_tree().get_first_node_in_group("economy_api")


func inventory_service() -> Node:
	if _host.inventory_provider.is_valid():
		var got: Variant = _host.inventory_provider.call()
		return got as Node if got is Node else null
	return InventoryAPI.get_service()


func map_api() -> Node:
	if _host._root == null:
		return null
	var sm: Variant = _host._root.get("_strategic_map")
	if sm == null:
		return null
	var content: Node = (sm as Node).get_node_or_null("Content")
	return content.get_node_or_null("Api") if content != null else null


func display_name(settlement_id: String) -> String:
	if settlement_id.is_empty():
		return "出生地"
	var api := map_api()
	if api != null and api.has_method("get_settlement_ref"):
		var sref: Variant = api.get_settlement_ref(settlement_id)
		if sref != null and not str(sref.name).is_empty():
			return str(sref.name)
	return settlement_id


func drop_host(entity: Variant) -> Node:
	if entity is Node and is_instance_valid(entity):
		var p := (entity as Node).get_parent()
		if p != null:
			return p
	return current_map()


## 新真身注入交互依赖（构造/编队/组织/资源；与 GameRoot spawn 路径同口径）
func inject_avatar_deps(avatar: Node) -> void:
	if _host._root == null:
		return
	var cm: Variant = _host._root.get("_construction_api")
	var fs: Variant = _host._root.get("_formation_system")
	var org: Variant = _host._root.get("_organization_api")
	var res: Variant = _host._root.get("_resources_api")
	if cm != null and avatar.has_method("set_construction_manager"):
		avatar.set_construction_manager(cm)
	if fs != null and avatar.has_method("set_formation_system"):
		avatar.set_formation_system(fs)
	if org != null and avatar.has_method("set_organization_api"):
		avatar.set_organization_api(org)
	if res != null and avatar.has_method("set_resources_api"):
		avatar.set_resources_api(res)
