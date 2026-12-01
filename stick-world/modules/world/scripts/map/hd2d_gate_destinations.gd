extends RefCounted
## hd2d_gate_destinations.gd —— 城门选项框的"目的地数据"子域。
##
## 数据来源两类（只读，不碰 UI/旅行编排）：
##   1. SceneLoader 出口表（资源图直达，由宿主 _build_panel 直接读）
##   2. 战略图 Api：出生 L1 直连邻村（TravelPlanner 邻接表，按路程升序）、
##      来路上下文（SceneLoader）、出生聚落/开局主街的名字与场景图映射。
##
## 约定：_host = hd2d_gate_prompt（Node）回引，_init 注入；选项框布局与旅行
## 编排仍在宿主。出生聚落的场景图是开局主街（不是 L1 给的 l1_settlement_xx），
## 映射口径见 scene_map_id_for。

const TITLES_PATH := "res://config/scene_map/map_titles.json"

var _host: Node = null
var _titles_cache: Dictionary = {}


func _init(host: Node) -> void:
	_host = host


## 战略图 Api（GameRoot 常驻装配 _strategic_map/Content/Api；未装配/未初始化返回 null）
func api() -> Node:
	var root: Node = _host._root
	if root == null:
		return null
	var sm: Node = root.get("_strategic_map")
	if sm == null or not is_instance_valid(sm):
		return null
	var content: Node = sm.get_node_or_null("Content")
	var node: Node = content.get_node_or_null("Api") if content != null else null
	if node != null and node.has_method("is_initialized") and node.is_initialized():
		return node
	return null


## 玩家当前锚聚落（api 维护：开局在战略图外场景时保持出生聚落）
func anchor_id(api_node: Node) -> String:
	if api_node != null and api_node.has_method("get_player_settlement"):
		var sid := String(api_node.get_player_settlement())
		if not sid.is_empty():
			return sid
	return ""


## 附近聚落 = 锚聚落的路网直连邻村（TravelPlanner 邻接表），按路程升序。
## 项：{ref: SettlementRef, length: float, open: bool(map_id 已开放)}
func nearby_villages(api_node: Node, anchor: String) -> Array:
	var out: Array = []
	if api_node == null or anchor.is_empty():
		return out
	var planner = api_node.get_travel_planner() if api_node.has_method("get_travel_planner") else null
	if planner == null or not planner.has_method("neighbors"):
		return out
	var nb: Dictionary = planner.neighbors(anchor)
	for sid: String in nb.keys():
		var ref: Resource = api_node.get_settlement_ref(sid) \
				if api_node.has_method("get_settlement_ref") else null
		if ref == null:
			continue
		out.append({
			"ref": ref,
			"length": float(nb[sid]),
			"open": not str(ref.get("map_id")).is_empty(),
		})
	out.sort_custom(func(a, b): return float(a["length"]) < float(b["length"]))
	return out


## 邻村 → 场景图 map_id：出生聚落的场景图是开局主街，其余照 SettlementRef.map_id。
## 否则在主街看到的"达拉集"会把人送到另一张同名城图，回家链路不对称。
func scene_map_id_for(api_node: Node, settlement_id: String, ref: Resource) -> String:
	var mid := str(ref.get("map_id"))
	if api_node != null and api_node.has_method("get_home_settlement_id") \
			and api_node.has_method("get_home_map") and settlement_id == String(api_node.get_home_settlement_id()):
		var home := String(api_node.get_home_map())
		if not home.is_empty():
			return home
	return mid


## 当前所在地显示名：优先战略图锚聚落的 SettlementRef.name（聚落图无报幕标题），
## 否则回退 map_titles / map_id。给目的地"回 <出发地>"用。
func current_place_name(map_id: String) -> String:
	var api_node := api()
	var sid := anchor_id(api_node)
	if api_node != null and not sid.is_empty() and api_node.has_method("get_settlement_ref"):
		var ref: Resource = api_node.get_settlement_ref(sid)
		if ref != null:
			var nm := str(ref.get("name"))
			if not nm.is_empty():
				return nm
	return title_or_id(map_id if not map_id.is_empty() else _host._owner_map_id())


## 舆图瓦片名：报幕表 title，未配置回退 map_id
func title_or_id(map_id: String) -> String:
	var t := _title_of(map_id)
	return t if not t.is_empty() else map_id


## 来路上下文（SceneLoader 记录；非城门链来的为空）
func return_context() -> Dictionary:
	var sl: Node = _host._root.scene_loader if _host._root != null else null
	if sl != null and sl.has_method("get_gate_return_context"):
		return sl.get_gate_return_context()
	return {}


## 地区名（map_titles.json title；未配置回退空串）
func _title_of(map_id: String) -> String:
	if _titles_cache.is_empty() and ResourceLoader.exists(TITLES_PATH):
		var f := FileAccess.open(TITLES_PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_titles_cache = parsed
	if _titles_cache.has(map_id) and _titles_cache[map_id] is Dictionary:
		return String(_titles_cache[map_id].get("title", ""))
	return ""
