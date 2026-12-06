class_name ExploreHandler
extends Node
## EXPLORE 模式输入处理器。
##
## 详见 docs/技术/架构/场景与战斗/场景与战斗架构.md §二.2、§7.5。
## 激活时：找到当前地图的玩家 StickmanEntity（或默认第一个），设置 user_controlled=true。
## 停用时：设置 user_controlled=false（BATTLE / INDOOR 两个子模式除外——保持接管）。
##
## 实际 WASD 输入由 StickmanEntity._physics_process 读取（P0 简化），
## 后续阶段可重构为 handler 显式下发 move_command。

# PlayerControlAPI 是全局 class_name，无需 preload

## 当前接管的实体
var _user_controlled_entity: Node2D = null
## GameRoot 引用（用于查找当前地图）
var _game_root: Node = null


# ─────────────────────────────── 生命周期 ────────────────────────────────

func _ready() -> void:
	pass


## 装配注入（SystemSetup 调用）：替代父链遍历反查 game_root（2026-08 收敛）
func setup(game_root: Node) -> void:
	_game_root = game_root


# ─────────────────────────────── 模式回调 ────────────────────────────────

func _on_mode_activated(_mode: int) -> void:
	_user_control_player_entity()


## 模式停用。切到 BATTLE（玩家 Q 键进入战斗姿态）或 INDOOR（走进建筑交互区）时
## **保持接管**——玩家继续控制火柴人（WASD 移动 + 左键挥砍）。
## INDOOR 是 EXPLORE 的子模式（`地图与场景图.md` §5.4.1：WASD 不变、复用本 handler）。
## 在这里释放接管还会把玩家卡死：楼的出区判定只认「当前受控实体」，接管一放，
## `interior_exited` 就被过滤掉、模式退不出 INDOOR，而移动 / 攻击 / 交互全挂在
## user_controlled 上。
func _on_mode_deactivated(_mode: int, new_mode: int) -> void:
	# BATTLE / INDOOR 都保持接管：战斗姿态下继续控制本人（框选只作用于其他单位）；
	# 室内模式只是"站在建筑门前带"（HD-2D 交互区覆盖整栋），玩家照常走。
	# 释放控制会让真身掉回 AI（ExploreHandler 恢复时若按类找第一个实体还会抓错 NPC）。
	if new_mode == PlayerControlAPI.Mode.BATTLE or new_mode == PlayerControlAPI.Mode.INDOOR:
		return
	_release_user_control()


# ─────────────────────────────── 接管逻辑 ────────────────────────────────

func _user_control_player_entity() -> void:
	var entity := _find_player_entity()
	if entity == null:
		push_warning("[ExploreHandler] 未找到可接管实体")
		return
	if entity.has_method("set_user_controlled"):
		entity.set_user_controlled(true)
	_user_controlled_entity = entity


func _release_user_control() -> void:
	if _user_controlled_entity == null or not is_instance_valid(_user_controlled_entity):
		_user_controlled_entity = null
		return
	if _user_controlled_entity.has_method("set_user_controlled"):
		_user_controlled_entity.set_user_controlled(false)
	_user_controlled_entity = null


func _find_player_entity() -> Node2D:
	if _game_root == null:
		push_warning("[ExploreHandler] game_root 未注入（setup 未调用？）")
		return null
	var map: Node2D = _game_root.get_current_map()
	if map == null:
		return null
	# 优先找已标记 user_controlled 的
	if map.has_method("get_user_controlled_entity"):
		var p: Node2D = map.get_user_controlled_entity()
		if p != null:
			return p
	# 玩家真身标记（game_root_map_flow spawn 时 set_meta）：INDOOR→EXPLORE 恢复时
	# 玩家已不再标记 user_controlled，而街边 NPC / 村民也都是 StickmanEntity——
	# 直接取第一个会接管到 NPC 身上，玩家永远变回 AI（干净存档首局必现）。
	if map.has_method("get_entities"):
		for e in map.get_entities():
			if e is Node2D and (e as Node).has_meta("player_avatar"):
				return e
	# 兜底：首个可接管实体（首帧玩家还没打上真身标记时的老路径）
	if map.has_method("get_entities"):
		for e in map.get_entities():
			if e is CharacterBody2D and e.has_method("set_user_controlled"):
				return e
	return null


# ─────────────────────────────── 公共 API ────────────────────────────────

func get_user_controlled_entity() -> Node2D:
	return _user_controlled_entity
