extends Node
## 全局事件总线 —— 模块间解耦的核心通信机制。
##
## 使用方式：
##   发布（广播）： EventBus.game_paused.emit()
##   订阅（监听）： EventBus.game_paused.connect(_on_game_paused)
##
## 约定：事件名用 snake_case，见名知意；参数放在信号声明里。
## 注意：
## - 资源/科技/组织/建筑等状态变更信号由对应模块 api.gd 自建并转发，EventBus 不重复声明。
## - 本文件只保留"已实际接线"的信号（2026-08 审计清理 35 个零引用信号）；
##   实现新系统时按当时契约重新声明，不要预先占位。
## - 单向广播（生产 emit 无订户，UI/外部接入时连接）：
##   game_saved（SaveManager 广播）、battle_settled（结算载荷，测试断言在用）、
##   battle_started/battle_ended（战斗生命周期）、selection_changed/squad_created/order_issued（编队 UI 数据通道）
## - 已接线原"预留"信号：balance_changed（organization default_behavior_writer 热重载回读）、
##   team_ai_stance_changed（combat team_ai_hud 调试 HUD）
## - chunk_loaded/chunk_unloaded 不走 EventBus：scene_loader 自带同名信号是唯一通道
##   （chunk 流式为预留接口，EventBus 版零订户已下线）

# 信号是公共 API，供其他模块 connect/emit。
# @warning_ignore("unused_signal") 对每个信号逐条标注，因为该注解只作用于下一条语句。

# ─────────────────────────────── 游戏生命周期 ───────────────────────────────

@warning_ignore("unused_signal") signal game_started
@warning_ignore("unused_signal") signal game_loaded(slot_index: int)
@warning_ignore("unused_signal") signal game_saving(slot_index: int)
@warning_ignore("unused_signal") signal game_saved(slot_index: int)
@warning_ignore("unused_signal") signal game_paused
@warning_ignore("unused_signal") signal game_resumed

# ─────────────────────────────── 世界演化（M2 账面层）───────────────────────
# 日脉冲（无参纯节拍）：EnvironmentSystem 昼夜钟跨 24 回绕发射；
# 消费方 SystemSetup 核心域接线 → WorldLedger.advance_day（离屏城账面推进）
@warning_ignore("unused_signal") signal world_day_advanced

# ─────────────────────────────── 资源 / 经济 ────────────────────────────────
# 资源变化/不足信号：由 resources/api.gd 自建信号承担（4 参），EventBus 不重复声明

# ─────────────────────────────── 配置 / 平衡 ──────────────────────────────

# 平衡配置变更：BalanceConfig → 订阅方（运行时热重载数值）
@warning_ignore("unused_signal") signal balance_changed

# ─────────────────────────────── 建筑 / 建设 ────────────────────────────────
# 建筑开工/完工/拆除/受损/升级信号：由 construction/api.gd 自建信号承担，EventBus 不重复声明

# ─────────────────────────────── 战斗 ────────────────────────────────

@warning_ignore("unused_signal") signal battle_started(battle_id: String)
## victory = 玩家阵营胜（BattleInstance.player_faction 基准，C2 征服循环修正；
## 未设置 player_faction 时默认攻方 = 旧 attacker 语义兼容）
@warning_ignore("unused_signal") signal battle_ended(battle_id: String, victory: bool)
## 战斗结算载荷：在 battle_ended **之前**发射（结算数据先到，胜负随后），
## battle_ended 保持二元胜负语义不变。summary 携带
## result/reason/duration/player_wins/player_faction/casualties/alive——
## 监听方不必回查已 queue_free 的 BattleInstance。
## 发射方：BattleInstance._end
@warning_ignore("unused_signal") signal battle_settled(battle_id: String, summary: Dictionary)
# 领土易手（BattleOutcomeSink -> 叙事/情报类消费端）：守方战败"打赢即易手"落地时发射
# （完整版蓝图 §3.2，征服外壳 C1）。settlement_id = 目标城聚落 id；from/to_faction =
# 变更前后政权 id（WorldState.factions 键口径）。战略图染色不走本信号——
# sink 直调 world_map api.set_tile_owner（归属染色管道预定接线入口）；
# 本信号供编年史/战争情报/成政权节点判定等后续批次消费。
## 发射方：BattleOutcomeSink._on_battle_settled
@warning_ignore("unused_signal") signal territory_captured(settlement_id: String, from_faction: String, to_faction: String)
# 地块归属变更广播（C4 全消费端同步）：world_map api.set_tile_owner（归属累积表
# 唯一入口，战斗结算/离屏战争/成政权声明都汇于此）应用易手后发射。tile_key =
# 城块染色口径 id（"city_%03d"，L1 包 tile_id 同键）；from/to_owner = 变更前后
# 政权 id（WorldState.factions 键口径）。消费端：L3 城块覆染层 / L1 政权列表与
# 详情面板刷新等战略图即时知情链路；写作方只经 set_tile_owner，不直发本信号。
## 发射方：world_map api.set_tile_owner
@warning_ignore("unused_signal") signal territory_owner_changed(tile_key: String, from_owner: String, to_owner: String)
# 战争开始（WorldWarLedger -> 战略图战争情报 M3）：离屏账面对推开战即广播。
# war_id = 账本 pair_key（"攻>守"，战场唯一键）；target_settlement_id = 目标城
# 聚落 id；attacker/defender_faction = 政权 id（WorldState.factions 键口径）。
## 发射方：WorldWarLedger._declare_wars
@warning_ignore("unused_signal") signal war_started(war_id: String, target_settlement_id: String, attacker_faction: String, defender_faction: String)
# 战争收场（WorldWarLedger -> 战略图战争情报 M3）：outcome ∈ {captured 攻占易手,
# defended 守城战守方胜, abandoned 放弃/耗尽, void 一方灭国清算就地终结}。
# 与 war_started 同键成对；captured 时 territory_captured 已先行易手广播。
## 发射方：WorldWarLedger._capture / _progress_wars / 灭国清算 / on_focus_defense_resolved
@warning_ignore("unused_signal") signal war_ended(war_id: String, target_settlement_id: String, attacker_faction: String, defender_faction: String, outcome: String)
# FOCUS 城真实守城战请求（WorldWarLedger -> world FocusDefenseService）：
# 账本对玩家在场的 FOCUS 城宣战后，把「账面战争」升级为当前场景的真实战斗。
# staging_ids = 攻方接壤城聚落 id（攻方兵力投影来源，结算时按阵亡扣账面）。
# 发射前置：目标城 sim_tier=FOCUS ∧ owner=玩家 ∧ 玩家当前所在聚落 = 目标城；
# 服务侧校验失败/战斗互斥时发 focus_defense_resolved(outcome="deferred")，
# 账本把该战争降回账面推进（玩家不在该图时退化为账本结算）。
## 发射方：WorldWarLedger._declare_wars / _progress_wars（账面转真实升级）
@warning_ignore("unused_signal") signal focus_defense_requested(settlement_id: String, attacker_faction: String, defender_faction: String, staging_ids: Array)
# FOCUS 守城战收场（world FocusDefenseService -> WorldWarLedger）：outcome ∈
# {captured 攻方破城, defended 守方守住, deferred 未开战/降级账面, aborted 中途离图/读档取消}。
# captured 时 BattleOutcomeSink 已先行写 owner 并广播 territory_captured；
# 账本只按 outcome 收场自己的战争登记，不重复写归属（防双算）。
## 发射方：FocusDefenseService
@warning_ignore("unused_signal") signal focus_defense_resolved(settlement_id: String, attacker_faction: String, outcome: String)
# 出征请求（战略图 UI -> ConquestLauncher，征服外壳 C2）：settlement_id = 目标城
# 聚落 id（CityState.settlement_id 同键）。发射方（strategic_map_controller 转发
# TravelDialog.attack_confirmed）先关战略图再发射；launcher 侧做完整校验
# （防重入/账面/兵力/战斗互斥），拒绝时经 ui_notification 反馈原因。
## 发射方：strategic_map_controller._on_attack_confirmed
@warning_ignore("unused_signal") signal conquest_requested(settlement_id: String)
# 战场规模脉动（BattleInstance -> 战斗氛围层/可观测性）：alive_units = 双方**存活**
# 单位总数（接战规模的近似口径，伤亡会自然回落）。随胜负清点同拍（0.5s）低频广播，
# start() 时先发一次初值；battle_ended 即战场消亡，不发 0（订阅方按 ended 收声）。
## 发射方：BattleInstance.start / _physics_tick
@warning_ignore("unused_signal") signal battle_engagement_changed(battle_id: String, alive_units: int)
# 镜头震屏请求（克制口径）：接管单位出手命中 / 接管单位被命中 → CameraRig。
# intensity = 世界 px 偏移（1~3 量级）。AI 互殴不震屏——观战视角震屏只会晕，
# 震屏只服务"玩家亲手打/被打"的临场感。
## 发射方：WeaponStrike.do_strike（命中结算后）/ DamagePipeline.apply（接管目标受击后）
@warning_ignore("unused_signal") signal camera_shake_requested(intensity: float)
# 阵营 AI 姿态变更（TeamAi -> 调试 HUD/测试断言）：from/to_stance 值序
# 0=GARRISON/1=DEFEND/2=ATTACK（对齐 dump Team.Stance 枚举序）
@warning_ignore("unused_signal") signal team_ai_stance_changed(battle_id: String, faction: int, from_stance: int, to_stance: int, reason: String)
# 单位行为状态机切换（BehaviorStateMachine.travel -> AI 决策可视化，纯可观测性）：
# entity = 所属单位（含 AIController），from/to_behavior = 切换前后行为名
#（from 可为空 = 初始 travel），params = travel 透传参数（诊断上下文，只读勿改）。
# 每次切换必发（含号令/看门狗/决策层路径——travel 是唯一入口）；纯可观测性信号，
# 订户仅 debug_gui 的 AI 决策可视化窗口（不开窗即零订户成本），决策逻辑零改动（埋点只在 travel 末尾追加 emit）。
## 发射方：BehaviorStateMachine.travel
@warning_ignore("unused_signal") signal ai_behavior_switched(entity, from_behavior: String, to_behavior: String, params: Dictionary)

# ─────────────────────────────── Demo 引导（演示冲刺）────────────────────────────────

# ─────────────────────────────── 战斗编队（§14.4）────────────────────────────────
# 框选/选择变化：SelectionSystem -> UI
@warning_ignore("unused_signal") signal selection_changed(unit_ids: Array)
# 编队创建：FormationSystem -> UI、Organization
@warning_ignore("unused_signal") signal squad_created(squad_id: String, unit_ids: Array)
# 号令下达（source_tier=发令层级，0=玩家直接指挥）：TacticalOrders -> UI、Units
@warning_ignore("unused_signal") signal order_issued(order_type: int, target_squad_id: String, source_tier: int)
# 任命指挥官：Organization -> UI
@warning_ignore("unused_signal") signal commander_assigned(squad_id: String, unit_id: int)

# ─────────────────────────── 指挥链接力（跨模块观测，UI-W3）───────────────────────────
# combat 域 CommandChain 的逐跳接力信号镜像（command_chain.gd 发射处原样转发，链逻辑不变）。
# 落 EventBus 的原因（UI 方案 §五.5 提案口径）：指挥链视图归 organization/ui，消费的是
# 战斗域信号——走 EventBus 全局广播免去跨模块取节点，形态对齐 team_ai_stance_changed 先例。
# relay_started：单跳起跑，eta = 本跳传输层传播秒数（hop 0 = 玩家跳）
@warning_ignore("unused_signal") signal relay_started(relay_id: String, order_type: int, from_org: String, to_org: String, hop_index: int, eta: float)
# relay_arrived：单跳抵达/停驻结局，outcome 七态（delivered/relayed/rejected_noncombat/
# dropped_leaderless/dropped_invalid/dropped_no_squad/dropped_no_formation）
@warning_ignore("unused_signal") signal relay_arrived(relay_id: String, order_type: int, from_org: String, to_org: String, hop_index: int, outcome: String)

# ─────────────────────────────── 场景 / 地图 / 旅行（§14.1 / §14.2）────────────────────────────────
# 旅行请求：战略图 -> SceneLoader（玩家点击聚落进入场景图）。
# travel_mode 取 WorldAPI.TravelMode（WALK/FAST_TRAVEL；此处用 int 避免 core 依赖模块类），
# 调试期 WALK 同为直达（步行道路场景 E4/F6 接管后走 RoadMap 流程）
@warning_ignore("unused_signal") signal travel_requested(map_id: String, travel_mode: int)
# 地图加载完成：SceneLoader -> UI / Environment
@warning_ignore("unused_signal") signal map_loaded(map_id: String, map_type: int)
# 地图卸载完成：SceneLoader -> UI
@warning_ignore("unused_signal") signal map_unloaded(map_id: String)
# Chunk 加载/卸载走 scene_loader 自带信号（生产消费方连本地信号，chunk 流式为预留接口）
# 旅行开始：SceneLoader -> UI / WorldClock
@warning_ignore("unused_signal") signal travel_started(from_id: String, to_id: String, mode: int)
# 旅行完成：SceneLoader -> UI
@warning_ignore("unused_signal") signal travel_completed(to_id: String)
# 战略图打开：world_map -> UI / InputDispatcher
@warning_ignore("unused_signal") signal strategic_map_opened
# 战略图关闭：world_map -> UI / InputDispatcher
@warning_ignore("unused_signal") signal strategic_map_closed
# 战略图层级切换请求：HUD 层级按钮 -> system_setup（装配方统一分派视图互斥与场景图输入暂停）
# level: "L1"（本省地块）/ "L2"（地区）/ "L3"（大世界）
@warning_ignore("unused_signal") signal strategic_map_level_requested(level: String)
# ─────────────────────────────── UI 通用信号 ───────────────────────────────

@warning_ignore("unused_signal") signal ui_notification(title: String, body: String, level: String)
# 城街人物对话请求（units InteractionController -> world StreetDialogueService）：
# npc_id = 实体 meta("dialogue_npc_id")，对应 config/dialogues/street_npcs.json。
# 发射方只负责"玩家按交互键点了这个人"，对话内容/条件筛选归 world 侧服务。
## 发射方：modules/units/scripts/entity/interaction_controller.gd try_interact
@warning_ignore("unused_signal") signal dialogue_requested(npc_id: String)
# 接管开始：UserControlInterface -> UI、Units、TimeManager
@warning_ignore("unused_signal") signal user_control_started(entity)
# 接管结束：UserControlInterface -> UI、Units、TimeManager
@warning_ignore("unused_signal") signal user_control_ended(entity)
# 玩家真身阵亡（StickmanEntity -> world PlayerDeathService）：带
# meta("player_avatar")=true 的实体死亡时发射。语义是"玩家本人倒下"——
# 惩罚（掉落部分行囊/铜币、在本方聚落复活、短暂虚弱）与 UI 提示由消费端统一落地；
# 真身可能在玩家接管他人时（非 user_controlled）死亡，所以本信号不看接管态。
## 发射方：modules/units/scripts/entity/entity_death.gd on_died
@warning_ignore("unused_signal") signal player_avatar_died(entity)
# 玩家当前接管单位阵亡（StickmanEntity -> world PlayerDeathService）：
# 仅非真身的 user_controlled 实体死亡时发射（真身走 player_avatar_died）。
# 语义 = 退出接管、无惩罚（实体按常规战损掉落/尸体淡出）。
## 发射方：modules/units/scripts/entity/entity_death.gd on_died
@warning_ignore("unused_signal") signal user_controlled_unit_died(entity)

# ─────────────────────────────── 调试可见性（debug_gui → 生产解耦）──────────────────────────────
# 调试覆盖层显隐广播：生产代码（如 resource_node 调试标签）订阅此信号，
# 避免生产模块直接依赖 debug_gui autoload（2026-08 修复依赖反转）。
@warning_ignore("unused_signal") signal debug_visibility_changed(visible: bool)

# ─────────────────────────────── 室内 / 建筑交互（§5.2）──────────────────────────────

# 进入室内交互区：Building -> InputDispatcher、UI
@warning_ignore("unused_signal") signal interior_entered(building_id: int)
# 离开室内交互区：Building -> InputDispatcher、UI
@warning_ignore("unused_signal") signal interior_exited(building_id: int)
# 传送进入大建筑：Building -> GameRoot
@warning_ignore("unused_signal") signal mega_interior_entered(building_id: int, map_id: String)
# 从大建筑返回：MegaInteriorMap -> GameRoot

# ─────────────────────────────── 通用工具 ────────────────────────────────

# safe_emit 已移除（2026-08-22）：改用类型化 .emit()，信号名拼写错误在编译期暴露。
