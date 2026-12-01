extends RefCounted
## player_location.gd —— 玩家所在聚落/位置接线域（world_map/api.gd 的 F2/C1 子域）。
##
## 职责：
##   - 场景图 map_id → 出生 L1 聚落反查（set_player_map）：命中即记到访
##     （WorldState.visited_settlements）+ 更新快速旅行起点 + 图钉/地块描边；
##   - 开局主街的聚落身份（set_home_map）：主街不是任何 L1 聚落图，身份按
##     出生聚落算——否则从邻城走城门回家后锚聚落停在邻城，城门选项框列错邻居。
##
## 约定：_api = world_map/api.gd 回引（_init 注入，同模块内部访问其 _birth_data/
## _data/_renderer/_player_settlement_id 字段，与 world 侧域组件持宿主回引同姿势）；
## api.gd 保留同名薄壳，对外契约面不变。

var _api: Node = null
## 开局主街 map_id（world 装配注入；空 = 未注入，按普通场景图反查）
var _home_map_id: String = ""


func _init(api: Node) -> void:
	_api = api


func set_home_map(map_id: String) -> void:
	_home_map_id = map_id


func get_home_map() -> String:
	return _home_map_id


## 出生聚落 id（开局主街的聚落身份；城门选项框把它的目的地换成 _home_map_id）
func get_home_settlement_id() -> String:
	if _api == null or _api._birth_data == null:
		return ""
	return _api._birth_data.spawn_settlement_id


## 场景图 map_id → 聚落；未命中返回 false（下钻其他 L1 的视图标记保持）。
func set_player_map(map_id: String) -> bool:
	if _api == null or map_id.is_empty() or _api._renderer == null or _api._birth_data == null:
		return false
	var hit: SettlementRef = null
	for tile in _api._birth_data.tiles:
		var s = tile.settlement
		if s == null:
			continue
		if s.map_id == map_id \
				or (not _home_map_id.is_empty() and map_id == _home_map_id \
						and s.settlement_id == _api._birth_data.spawn_settlement_id):
			hit = s
			break
	if hit == null:
		return false
	# P6：到达即到访 + 移动快速旅行起点
	_api._player_settlement_id = hit.settlement_id
	WorldState.visited_settlements[hit.settlement_id] = true
	if _api._data != null:
		for tile in _api._data.tiles:
			if tile.settlement != null and tile.settlement.settlement_id == hit.settlement_id:
				if _api._renderer.has_method("set_current_tile"):
					_api._renderer.set_current_tile(tile.tile_id)
				if _api._renderer.has_method("set_player_pin"):
					_api._renderer.set_player_pin(tile.settlement.position)
				break
	return true
