extends Node
## 占领反哺消费端（C6 先行）：territory_captured → 焦点城归附人口 + 战利品。
##
## 只处理玩家作为攻方的易手；AI 互战不反哺玩家。经济内核不订阅 EventBus，
## 由 world 组合根把世界事件翻译成经济动作（保持 economy 零出向）。

var _root: Node = null
var _api: Node = null


func setup(root: Node) -> void:
	_root = root
	_api = root.get_tree().get_first_node_in_group("economy_api")
	var bus := root.get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("territory_captured"):
		bus.territory_captured.connect(_on_captured)


func _on_captured(_settlement_id: String, from_faction: String, to_faction: String) -> void:
	if to_faction != "player" or from_faction == "player":
		return
	if _api == null or not _api.is_initialized():
		return
	_api.apply_conquest_rewards(2)
	if _api.followers != null:
		_api.followers.add_renown(3)
