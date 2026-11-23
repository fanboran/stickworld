extends RefCounted
## 交互控制器子域：城街人物探测与对话请求 + 交互键展示名。
##
## 由 InteractionController 持有（setup 时 new），宿主只转发任务/探测调用。
## 本类不认识 world 的对话服务——按组 `dialogue_npc` 找实体、发 EventBus 请求，
## 内容与条件筛选全归 world 侧；units 侧只负责"玩家按了交互键、这里有人"。

## 城街人物对话判定范围（比资源点略宽：人物站立/待机有轻微位移，且不要玩家贴脸）
const X_RANGE: float = 72.0
const Y_RANGE: float = 90.0
## 城街人物实体组（world StreetDialogueService 挂身份）
const GROUP := "dialogue_npc"

var _entity: Node2D = null


func _init(entity: Node2D) -> void:
	_entity = entity


## 附近可交谈的城街人物 → 交互目标字典（无则空）。优先级由宿主决定（人物在
## 掉落物/资源点之前）。判定：组内 + meta dialogue_npc_id + 存活 + 矩形范围。
func find_target() -> Dictionary:
	var npc := _nearest_npc()
	if npc == null:
		return {}
	return {
		"target": npc, "kind": "dialogue_npc",
		"hint": "按%s与%s交谈" % [interact_key(), String(npc.get_meta("dialogue_npc_name", "路人"))],
		"center_x": npc.global_position.x, "hint_y": npc.global_position.y - 96.0,
	}


## 打开对话：只发请求（EventBus），不关心对话内容/面板。
func open(npc: Node2D) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	var npc_id := String(npc.get_meta("dialogue_npc_id", ""))
	if npc_id.is_empty():
		return
	var bus := _entity.get_node_or_null("/root/EventBus") if _entity != null else null
	if bus != null and bus.has_signal("dialogue_requested"):
		bus.dialogue_requested.emit(npc_id)


## 交互键展示名（InputBindings 单一真相源；玩家改键后提示文案自动跟随）。
## 缺绑定/缺 autoload 时回退 "F"（= 动作表默认键，不引入第二份配置）。
static func interact_key() -> String:
	var hint := ""
	if InputBindings != null:
		hint = String(InputBindings.action_key_hint("user_control/interact"))
	return hint if not hint.is_empty() else "F"


func _nearest_npc() -> Node2D:
	if _entity == null or not is_instance_valid(_entity) or _entity.get_tree() == null:
		return null
	var best: Node2D = null
	var best_dist: float = INF
	for node in _entity.get_tree().get_nodes_in_group(GROUP):
		var npc := node as Node2D
		if npc == null or not is_instance_valid(npc) or not npc.is_inside_tree():
			continue
		if not npc.has_meta("dialogue_npc_id") or String(npc.get_meta("dialogue_npc_id", "")).is_empty():
			continue
		if npc.has_method("is_dead") and npc.is_dead():
			continue
		var dx: float = absf(npc.global_position.x - _entity.global_position.x)
		var dy: float = absf(npc.global_position.y - _entity.global_position.y)
		if dx > X_RANGE or dy > Y_RANGE:
			continue
		if dx + dy < best_dist:
			best_dist = dx + dy
			best = npc
	return best
