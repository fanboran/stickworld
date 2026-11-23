extends Node
## 战斗模块公共 API -- 外部只能通过此文件调用战斗系统功能。
##
## 详见 docs/技术/架构/场景与战斗/场景与战斗架构.md §8.2。
## P0 阶段委托给 BattleDirector（GameRoot.BattleDirector 节点）。
##
## ⚠️ 契约说明（2026-08-22 修正）：模块API契约.md §六 的"战略级"接口拆解如下——
##   - initiate_battle：由 start_battle（实体级）承接，战略图触发属阶段 1+ 设计空间；
##   - issue_order：已实现（委托 TacticalOrders，经 CommandChain 逐层下达）；
##   - user_control_commander：本属 player_control 职责（UserControlInterface），不在本模块。
## 以本文件实际签名为准。
##
## 公共类型契约：TargetFinder（公共目标选择核心，反编译参考实装 A）为对外公共类，
## units 的战斗 AI（behavior_attack.gd）经其静态方法 find_target() 选目标。
## 该引用属 headless 防御性路径 preload（行内 audit-exempt 标记），见审计工具豁免清单。
##
## 编队职责查询契约：FormationSystem 为 combat 内部类，units 侧禁止 class_name/preload
## 引用——实例经 world 装配器注入 StickmanEntity.set_formation_system(fs: Node)（弱类型
## Node），units 侧（ai_controller.gd）只依赖 duck 协议（has_method 门禁，未注入时放行）：
##   - is_work_allowed(unit: Node, work_type: String) -> bool（未注入/未编队视为允许）
##   - is_unit_squad_following(unit: Node) -> bool（未注入视为不跟随）
## 工作类型字符串对齐 FormationSystem.WorkType（units/ai_controller.gd 持本地常量副本
## WORK_COMBAT/WORK_BUILD/WORK_HAUL/WORK_TRANSPORT/WORK_FORAGE，避免跨模块依赖；
## WORK_HAUL 为全员基础能力，is_work_allowed 恒放行。

# ─────────────────────────────── 类型契约出口 ────────────────────────────────
## 批模拟内核脚本（battle_sim.gd）——units 侧 sim 接线（set_battle_sim 注入的
## 实例类型）经本常量引用，禁止直连 class_name BattleSim（重命名即静默断多处，
## 见 stick_rig/api.gd 导 ANIMS_SCRIPT 先例）。类型注解与静态调用共用。
const BATTLE_SIM_SCRIPT: GDScript = preload("res://modules/combat/scripts/battle/battle_sim.gd")
## 战斗账面语境（world FOCUS 守城编排经本常量取类型，不直连内部文件）
const BATTLE_CONTEXT_SCRIPT: GDScript = preload("res://modules/combat/scripts/battle/battle_context.gd")
## 战斗实例（world 侧读 FACTION_* 槽位常量/State 枚举；类型契约出口）
const BATTLE_INSTANCE_SCRIPT: GDScript = preload("res://modules/combat/scripts/battle/battle_instance.gd")
## 守军生成纯管道（world FOCUS 守城投影复用，不直连内部文件）
const GARRISON_SPAWNER_SCRIPT: GDScript = preload("res://modules/combat/scripts/battle/garrison_spawner.gd")

## 战斗结算消费端（C1 征服循环）——setup 时自装配为本节点子节点：
## battle_settled → 守军扣减/打赢即易手/归属染色，随 GameRoot 子树生灭
const OUTCOME_SINK_SCRIPT: GDScript = preload("res://modules/combat/scripts/battle/battle_outcome_sink.gd")

## 出征入口（C2 征服循环）——setup 时自装配为本节点子节点：
## conquest_requested → 校验/旅行/守军落阵/接敌开战（带 BattleContext），
## 随 GameRoot 子树生灭
const LAUNCHER_SCRIPT: GDScript = preload("res://modules/combat/scripts/battle/conquest_launcher.gd")


# ─────────────────────────────── 运行时 ────────────────────────────────
## BattleDirector 实例引用（由 GameRoot 装配时注入）
var _director: Node = null

## FormationSystem 实例引用（由 GameRoot 装配时注入，用于跨图编队快照）
var _formation: Node = null

## TacticalOrders 实例引用（由 GameRoot 装配时注入，issue_order 委托目标）
var _tactical_orders: Node = null


## 注入 BattleDirector 引用（由 GameRoot._setup_combat_system 调用）
func setup(director: Node) -> void:
	_director = director
	_ensure_outcome_sink()
	_ensure_launcher()


## 自装配出征入口（幂等，按子节点名查重——GameRoot 菜单往返重建时重跑装配
## 不叠挂；launcher 挂本节点下随 GameRoot 生灭，EventBus 连接自动断开。
## launcher 的 director 缺省经 _director 反查——setup 先装配后挂子，注入序安全）
func _ensure_launcher() -> void:
	if get_node_or_null(^"ConquestLauncher") != null:
		return
	var launcher := Node.new()
	launcher.set_script(LAUNCHER_SCRIPT)
	launcher.name = "ConquestLauncher"
	add_child(launcher)


## 自装配战斗结算消费端（幂等，按子节点名查重——GameRoot 菜单往返重建时
## 重跑装配不叠挂；sink 挂本节点下随 GameRoot 生灭，EventBus 连接自动断开）
func _ensure_outcome_sink() -> void:
	if get_node_or_null(^"BattleOutcomeSink") != null:
		return
	var sink := Node.new()
	sink.set_script(OUTCOME_SINK_SCRIPT)
	sink.name = "BattleOutcomeSink"
	add_child(sink)


## 注入 FormationSystem 引用（跨图编队快照/恢复用）
func setup_formation_system(formation: Node) -> void:
	_formation = formation


## 注入 TacticalOrders 引用（由 SystemSetup 装配，issue_order 用）
func set_tactical_orders(tactical: Node) -> void:
	_tactical_orders = tactical


# ─────────────────────────────── 创建战斗 ────────────────────────────────

## 在指定地图上启动一场战斗。
## attacker_units / defender_units: StickmanEntity 数组
## player_faction: 玩家阵营（battle_ended 的 victory 语义基准；默认攻方 = 旧语义兼容）
## 返回 BattleInstance（失败返回 null）
func start_battle(map: Node2D, attacker_units: Array, defender_units: Array,
		player_faction: int = 1) -> Node:
	if _director == null:
		push_warning("[CombatApi] BattleDirector 未注入")
		return null
	return _director.start_battle_at(map, attacker_units, defender_units, player_faction)


# ─────────────────────────────── 号令下达 ────────────────────────────────

## 对指定小队下达战术号令（委托 TacticalOrders，经 CommandChain 逐层延迟下达）。
## order_type 见 TacticalOrders.OrderType；source_tier 0=玩家直接指挥。
## 返回是否受理（小队不存在/无战斗职责时拒绝）。
func issue_order(order_type: int, squad_id: String, target_pos: Vector2 = Vector2.ZERO,
		source_tier: int = 0) -> bool:
	if _tactical_orders == null:
		push_warning("[CombatApi] TacticalOrders 未注入")
		return false
	return _tactical_orders.issue(order_type, squad_id, target_pos, source_tier)


# ─────────────────────────────── 查询 ────────────────────────────────

func has_active_battle() -> bool:
	if _director == null:
		return false
	return _director.has_active_battle()


func get_active_battles() -> Array:
	if _director == null:
		return []
	return _director.get_active_battles()


# ─────────────────────────────── 编队跨图快照 ────────────────────────────────

## 导出全部编队快照（跨图前调用，含 preset/职责/排长）。
func export_squads() -> Array:
	if _formation == null:
		return []
	if _formation.has_method("export_squads"):
		return _formation.export_squads()
	return []


## 解散全部编队（旧图实体即将销毁前调用，防 freed 引用残留）。
func disband_all_squads() -> void:
	if _formation != null and _formation.has_method("disband_all_squads"):
		_formation.disband_all_squads()


## 在新地图重建编队（快照 + 新旧实体映射）。
func restore_squads(snapshots: Array, entity_map: Dictionary) -> void:
	if _formation != null and _formation.has_method("restore_squads"):
		_formation.restore_squads(snapshots, entity_map)


# ─────────────────────────── 编队存档（读档完整性批次）────────────────────────────

## 导出编队 + 编制（存档链路；save_handler 经本契约调用，成员/排长以实体 iid 为键，
## 由 save_handler 换算成 entities 表稳定键。{} = 模块缺位/无编队）。
func export_for_save() -> Dictionary:
	if _formation == null:
		return {}
	if _formation.has_method("export_for_save"):
		return _formation.export_for_save()
	return {}


## 从存档行重建编队 + 编制（save_handler 存档恢复编排调用）。
## data = formation 行 JSON；entity_map = 存档 entity_id → 活实体。返回恢复班数。
func restore_from_save(data: Dictionary, entity_map: Dictionary) -> int:
	if _formation == null:
		return 0
	if _formation.has_method("restore_from_save"):
		return _formation.restore_from_save(data, entity_map)
	return 0


## 读档清场（读档完整性批次）：只清编队本地态、不触组织侧——语义与撞车根因见
## FormationSystem.clear_squads_for_load。存档恢复编排用本方法替代 disband_all_squads。
func clear_squads_for_load() -> void:
	if _formation != null and _formation.has_method("clear_squads_for_load"):
		_formation.clear_squads_for_load()
