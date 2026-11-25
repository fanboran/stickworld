class_name BattleDirector
extends Node
## 多战场调度 -- 挂到 GameRoot.BattleDirector，管理多个 BattleInstance。
##
## 详见 docs/技术/架构/场景与战斗/场景与战斗架构.md §2.2（BattleDirector）、§8.1。
## 职责：在指定地图上启动/结束战斗实例，查询活跃战斗。
## P0 阶段只支持单战场，但保留多战场接口供后续扩展。

const ScriptBattleInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")
## 战斗账面语境脚本（C1 征服循环：start_battle_at 可选透传给 BattleInstance.setup）
const ScriptBattleContext := preload("res://modules/combat/scripts/battle/battle_context.gd")

# ─────────────────────────────── 装配注入（拆 world→combat 依赖环）────────────────────────────
## 地图上战斗锚点节点路径（由装配层注入，默认与 WorldAPI.PATH_MAP_BATTLE_ANCHOR 一致）
@export var battle_anchor_path: NodePath = NodePath("BattleAnchor")
## 地图上建筑宿主节点路径（由装配层注入，默认与 WorldAPI.PATH_MAP_BUILDING_HOST 一致）
@export var building_host_path: NodePath = NodePath("BuildingHost")
## 地图上实体宿主节点路径（由装配层注入，真相源 WorldAPI.PATH_MAP_ENTITY_HOST；
## 空 = 未注入，BattleInstance 的小兵渲染代理回落地图根）
@export var entity_host_path: NodePath = NodePath()

# ─────────────────────────────── 运行时 ────────────────────────────────
## 活跃的 BattleInstance 列表
var _battles: Array = []
## 号令/编队系统引用（SystemSetup 装配注入，start_battle_at 透传给 BattleInstance 的阵营 AI）
var _tactical_orders: Node = null
var _formation_system: Node = null


## 注入号令系统引用（SystemSetup 装配时调用；既有注入模式复制）
func set_tactical_orders(orders: Node) -> void:
	_tactical_orders = orders


## 注入编队系统引用（SystemSetup 装配时调用）
func set_formation_system(formation: Node) -> void:
	_formation_system = formation


## 兜底裁剪已释放的战斗实例（正常路径经 battle_finished 信号在结束时及时注销；
## 此处仅覆盖异常路径：外部直接 free、场景树整体卸载等漏发信号的场景）。
func _process(_delta: float) -> void:
	if _battles.is_empty():
		return
	var alive: Array = []
	for b in _battles:
		if is_instance_valid(b):
			alive.append(b)
	_battles = alive


## 在指定地图上启动一场战斗。
## attacker_units / defender_units: StickmanEntity 数组
## player_faction: 玩家阵营（battle_ended 的 victory 语义基准；默认攻方 = 旧语义兼容）
## context: 战斗账面语境（攻/守方政权 + 目标城，battle_context.gd；缺省 null =
## 无账面语境，结算不动 WorldState 账面——旧野战路径零回归）
## 返回创建的 BattleInstance（失败返回 null）
func start_battle_at(map: Node2D, attacker_units: Array, defender_units: Array,
		player_faction: int = ScriptBattleInstance.FACTION_ATTACKER,
		context: ScriptBattleContext = null) -> Node:
	if map == null:
		push_error("[BattleDirector] map 为空，无法启动战斗")
		return null
	var anchor: Node2D = map.get_node_or_null(battle_anchor_path)
	if anchor == null:
		push_error("[BattleDirector] 地图缺少 BattleAnchor 节点")
		return null
	var bi: Node = ScriptBattleInstance.new()
	bi.name = "BattleInstance"
	bi.setup(map, entity_host_path, context)
	if player_faction != ScriptBattleInstance.FACTION_ATTACKER:
		bi.set_player_faction(player_faction)
	# 装配注入透传（P6 阵营 AI：enable_team_ai 时 TeamAi 消费号令/编队引用）
	if bi.has_method("set_order_refs"):
		bi.set_order_refs(_tactical_orders, _formation_system)
	for u in attacker_units:
		bi.add_unit(u, ScriptBattleInstance.FACTION_ATTACKER)
	for u in defender_units:
		bi.add_unit(u, ScriptBattleInstance.FACTION_DEFENDER)
	anchor.add_child(bi)
	bi.start()
	_battles.append(bi)
	# 订阅结束信号：战斗结束时（_end 内、queue_free 前）及时注销本实例，防 _battles 膨胀
	bi.battle_finished.connect(_on_battle_finished)
	# W1 TeamAi 生产启用（裁决 2026-09-12：战场默认开，配置可关；组织界面与AI状态
	# 接线总体方案 §2.5）：延迟到帧末执行——同帧内专属调用方先行注册带 overrides
	# 的阵营，到点经 get_team_ai 守卫幂等跳过，不吞专属 overrides；
	# battle_sim 观察场同帧直启亦不受扰动。
	if _team_ai_enabled():
		call_deferred("_enable_team_ai_production", bi)
	return bi


## 帧末回调：对攻守双方启用 TeamAi（见 start_battle_at 注释）。
## overrides 不传——机制参数统一走 personality 单一档案（难度键已随难度层退役）；
## 已注册阵营（带 overrides 的专属调用方）跳过，保留其 overrides 语义。
func _enable_team_ai_production(bi: Node) -> void:
	if bi == null or not is_instance_valid(bi) or not bi.has_method("enable_team_ai"):
		return
	for faction in [ScriptBattleInstance.FACTION_ATTACKER, ScriptBattleInstance.FACTION_DEFENDER]:
		if bi.has_method("get_team_ai") and bi.get_team_ai(faction) != null:
			continue  # 专属调用方已注册（幂等守卫：不重注册、不吞 overrides）
		bi.enable_team_ai(faction)


## TeamAi 战场启用开关（BalanceConfig category=ai 惯例档案；裁决：战场默认开，
## 观察场对照可显式配 false）。读 ai.personality.global 行 team_ai_enabled 键，
## 缺载/缺键 = 默认开（生产可观测优先）。
func _team_ai_enabled() -> bool:
	if BalanceConfig == null or not is_instance_valid(BalanceConfig):
		return true
	var row: Variant = BalanceConfig.get_value("ai.personality.global")
	if row is Dictionary:
		return bool(row.get("team_ai_enabled", true))
	return true


## 战斗结束回调（BattleInstance.battle_finished）：及时注销，防 _battles 残留失效引用
func _on_battle_finished(battle: Node) -> void:
	_battles.erase(battle)


## 是否有进行中的战斗
func has_active_battle() -> bool:
	for b in _battles:
		if is_instance_valid(b) and b.has_method("is_active") and b.is_active():
			return true
	return false


## 获取所有进行中的战斗
func get_active_battles() -> Array:
	var result: Array = []
	for b in _battles:
		if is_instance_valid(b) and b.has_method("is_active") and b.is_active():
			result.append(b)
	return result


## 获取当前登记的所有战斗（结束的实例经 battle_finished 信号及时注销，不再保留）
func get_all_battles() -> Array:
	return _battles


# ─────────────────────────────── 攻城战（阶段 F §5.7.6）──────────────────────────────────

## 在城镇地图上启动攻城战（不切换场景，城镇地图即战场）。
## attacker_units: 攻城方单位, defender_units: 守城方单位
## siege_side: 0=从左侧攻城, 1=从右侧攻城
## 返回创建的 BattleInstance（失败返回 null）
func start_siege_battle(map: Node2D, attacker_units: Array, defender_units: Array, siege_side: int = 1) -> Node:
	if map == null:
		push_error("[BattleDirector] map 为空，无法启动攻城战")
		return null
	# 查找城墙，确定攻城方 spawn 位置
	var wall_x: float = _find_outermost_wall_x(map, siege_side)
	var spawn_x: float = wall_x + 200.0 if siege_side == 1 else wall_x - 200.0
	# 设置攻城方单位位置
	var ground_y: float = map.ground_y if "ground_y" in map else 810.0
	var ground_bottom: float = map.ground_bottom if "ground_bottom" in map else 1080.0
	var mid_y: float = (ground_y + ground_bottom) * 0.5
	for i in range(attacker_units.size()):
		var u: Node2D = attacker_units[i]
		if is_instance_valid(u):
			u.global_position = Vector2(spawn_x, mid_y + (i % 5) * 30 - 60)
	# 复用 start_battle_at 在城镇地图上启动战斗
	return start_battle_at(map, attacker_units, defender_units)


## 查找最外层城墙的 X 坐标（攻城方从该侧接近）
func _find_outermost_wall_x(map: Node2D, siege_side: int) -> float:
	var building_host: Node2D = map.get_node_or_null(building_host_path)
	var map_left: float = map.map_left if "map_left" in map else 0.0
	var map_right: float = map.map_right if "map_right" in map else 8192.0
	if building_host == null:
		return map_right if siege_side == 1 else map_left
	var wall_x: float = map_right if siege_side == 1 else map_left
	for building in building_host.get_children():
		if building.has_method("is_wall") and building.is_wall():
			var bx: float = building.global_position.x
			if siege_side == 1:
				wall_x = max(wall_x, bx)
			else:
				wall_x = min(wall_x, bx)
	return wall_x


# ─────────────────────────────── 战场持续性（阶段 F §5.7.8）──────────────────────────────────

## 标记玩家离开战场，AI 接管。
## P0 简化：仅标记 + BattleInstance 继续 tick。完整 AI 指挥在 P1+ 实现。
func mark_player_absent(battle: Node) -> void:
	if battle != null and battle.has_method("set_player_present"):
		battle.set_player_present(false)


## 标记玩家返回战场
func mark_player_present(battle: Node) -> void:
	if battle != null and battle.has_method("set_player_present"):
		battle.set_player_present(true)
