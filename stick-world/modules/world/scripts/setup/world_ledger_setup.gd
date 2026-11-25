class_name WorldLedgerSetup extends RefCounted
## 世界账面装配器（M2 世界模型整合）——AR-1 装配下沉模式的最小样板。
##
## 职责：把 EventBus.world_day_advanced → WorldLedger.advance_day 的接线
## 绑定到常驻桥节点（GameRoot 子节点）。**必须走节点绑定的原因**：lambda/
## 静态 Callable 无绑定对象，GameRoot 重建（菜单往返 change_scene_to_file）
## 后重跑装配会叠连旧连接造成多倍日 tick；方法绑定的连接随宿主节点释放
## 自动断开，天然幂等。同 root 重复装配另有护栏（按桥节点名查重）。
##
## M3 扩充（W7/W8 离屏战争）：同一日脉冲桥同批推进战争账本
## WorldWarLedger——先内政（WorldLedger 补员/成长）后战争（结算吃当日
## 补员）。战争账是 runtime 账（wars/休战/邻接不进存档）：桥监听
## EventBus.game_loaded（读档）与 WorldState.new_run_started（新开局，该信号
## 在 WorldState 不在 EventBus）调 war.reset()——读档/新开局战争重置，
## GameRoot 重建则随桥生灭整体换新实例。
##
## 生命周期：桥节点随 GameRoot 子树生灭；本装配器自身 RefCounted 无状态。

const ScriptLedger := preload("res://core/entities/world_ledger.gd")
const ScriptWarLedger := preload("res://core/entities/world_war_ledger.gd")


## 桥节点：连接绑定自身方法（_on_day/_on_reset），宿主释放即断连。
class Bridge extends Node:
	## 战争账本实例（runtime 账，随桥生灭；类型见 ScriptWarLedger）
	var war = null


	func _ready() -> void:
		EventBus.world_day_advanced.connect(_on_day)
		EventBus.game_loaded.connect(_on_reset)
		EventBus.focus_defense_resolved.connect(_on_focus_defense_resolved)
		WorldState.new_run_started.connect(_on_reset)
		war = ScriptWarLedger.new()
		war.host = self


	func _on_day() -> void:
		ScriptLedger.advance_day(WorldState)
		war.advance_day(WorldState)


	## 读档/新开局：战争账重置（runtime 不进存档，世界账面城数据不动）
	func _on_reset(_arg: int = -1) -> void:
		war.reset()
		war.set_player_present("")


	## FOCUS 真实守城收场（world FocusDefenseService → 账本收场/降级）
	func _on_focus_defense_resolved(settlement_id: String, attacker_id: String,
			outcome: String) -> void:
		war.on_focus_defense_resolved(settlement_id, attacker_id, outcome)


	## 玩家所在聚落下行注入（FocusDefenseService.map_loaded 调用；空 = 不在聚落）
	func set_player_present(settlement_id: String) -> void:
		war.set_player_present(settlement_id)


## 装配入口（幂等）。root 传 GameRoot；桥挂其下随树生灭。
static func assemble(root: Node) -> void:
	if root == null:
		return
	if root.get_node_or_null(^"WorldDayPulseBridge") != null:
		return
	var bridge := Bridge.new()
	bridge.name = "WorldDayPulseBridge"
	root.add_child(bridge)
