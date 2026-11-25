## Units 模块公共接口契约
##
## 本模块提供火柴人角色系统的**实体与行为侧**，包括：
## - StickmanEntity: 物理+碰撞外壳（CharacterBody2D），持有渲染骨架（骨架本体归 stick_rig）
## - AIController: 🆕 AI 决策大脑（行为状态机调度，详见 §7.1/§7.2）
## - BehaviorStateMachine: 🆕 行为状态机
## - BehaviorBase / BehaviorIdle / BehaviorMove: 🆕 行为节点
##
## 渲染骨架（StickmanRig / StickmanSkeleton / StickmanAnims / StickmanWeapon，
## 含动画资产与武器表现组件）已拆分至 stick_rig 模块（L1），跨模块取用经
## stick_rig/api.gd 契约出口（ANIMS_SCRIPT / RIG_SCENE_PATH / WeaponType 等）。
## 实体侧经 WeaponMount.WeaponType / WEAPON_SCENE_PATHS 的 const 转发保持旧引用点。
##
## 外部模块应通过 StickmanRig 的公共 API 与骨架交互（实现归 stick_rig）：
##   - play(anim_name: String)          播放动画
##   - get_current_anim() -> String      获取当前动画名
##   - get_bone_by_id(id: int) -> Node2D 获取骨骼节点
##   - get_bone_ids() -> Array           获取所有骨骼 ID
##
## StickmanEntity 公共 API：
##   - set_user_controlled(bool)               切换玩家接管
##   - is_user_controlled() -> bool            查询 User Control 状态
##   - get_facing() -> int               朝向（1=右，-1=左）
##   - get_current_anim() -> String      当前动画名
##   - ai_move(dir: Vector2, run: bool)  🆕 AI 设定移动方向
##   - ai_stop()                         🆕 AI 停止移动
##   - get_ai_controller() -> Node       🆕 获取 AIController 引用
##   - set_ground_constraints(...)       注入地面约束参数
##   - set_map_reference(map: Node2D)    注入地图引用
##
## AIController 公共 API：
##   - get_current_behavior() -> String  当前行为名（idle/move/...）
##   - get_state_machine() -> BehaviorStateMachine  状态机引用
##
## 常量：
##   - StickmanRig.ANIM_IDLE / ANIM_WALK / ANIM_ATTACK / ANIM_DEAD
##   - StickRigAPI.WeaponType (SWORD, SPEAR, BOW, PICKAXE, STAFF, MERIC, NONE；WeaponMount 转发)
##   - StickmanEntity.WALK_SPEED / RUN_SPEED / BASE_SCALE（实例数值，可被平衡校准覆盖）
##
## 信号：
##   （当前模块不对外发射信号，预留扩展）
##
## ⚠️ 契约说明（2026-08 审计收敛）：本文件为"类型契约 + 资源路径"层——
## 外部模块通过全局 class_name（StickmanEntity 等）与公共方法交互，
## 实体场景路径统一经 UnitsAPI 常量引用（替代直接 preload 内部路径）。
class_name UnitsAPI
extends RefCounted


## 火柴人实体场景资源（外部模块实例化实体应使用此常量，替代直接 preload 内部路径）
const STICKMAN_ENTITY_SCENE: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
## 地面掉落物（死亡/惩罚落物；world 组件经本契约取场景，不直连内部路径）
const GROUND_ITEM_SCENE: PackedScene = preload("res://modules/units/scenes/components/ground_item.tscn")