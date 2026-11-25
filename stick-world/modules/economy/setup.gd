class_name EconomySetup
extends RefCounted
## economy 模块自装配器（AR-1 装配下沉样板）：只在 GameRoot 收尾挂一个
## EconomyAPI 节点，不占加载屏步骤数。
##
## 新开局：WorldState.new_run_started → api.setup(run_seed)；
## 读档：EventBus.game_loaded → api._on_game_loaded 恢复；
## 两者之外（dev 场景/测试裸树）api 保持未初始化，UI 判 is_initialized()。

const ApiScript := preload("res://modules/economy/api.gd")


## 挂载并返回 EconomyAPI 节点；重复调用幂等（已有同名节点则复用）。
static func assemble(root: Node) -> Node:
	if root == null:
		return null
	var existing := root.get_node_or_null("EconomyAPI")
	if existing != null:
		return existing
	var api: Node = ApiScript.new()
	api.name = "EconomyAPI"
	root.add_child(api)
	# 新开局信号：连接放这里（API 不进 autoload，生命周期随 GameRoot）
	var ws := root.get_node_or_null("/root/WorldState")
	if ws != null and ws.has_signal("new_run_started"):
		ws.new_run_started.connect(func() -> void:
			api.setup(int(ws.get("run_seed")), String(ws.get("player_origin")))
		)
	# 若装配晚于新开局（例如测试直接搭 GameRoot 后手动 start_new_run），
	# 用现有 run_seed/城市域补一次初始化；读档路径此时 cities 通常为空，
	# 不会误建（随后 game_loaded 恢复）。
	if ws != null and int(ws.get("run_seed")) != 0 and not (ws.get("cities") as Dictionary).is_empty():
		api.call_deferred("setup", int(ws.get("run_seed")), String(ws.get("player_origin")))
	return api
