extends RefCounted
## 战斗系统集成测试公共 setup。
##
## 从 test_selection_formation.gd 拆分（原 _run_tests_async / _spawn_test_units 逻辑），
## 供框选/编队/号令/战斗UI 四个测试文件复用：
## - 加载 game_root.tscn 并等待地图与实体生成
## - 取消玩家接管、切换到 BATTLE 模式
## - 获取 SelectionSystem / FormationSystem / TacticalOrders / CommandChain / UI 引用
## - 生成测试单位

const ScriptStickmanEntity := preload("res://modules/units/scripts/stickman_entity.gd")
const STICKMAN_SCENE: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
# 等待规范化（tests/README 硬规矩"等就绪不数帧"）：boot 就绪用条件等待而非数帧
const TestHelpers := preload("res://tests/core/test_helpers.gd")

## 测试单位起始 X
const UNIT_X_START: float = 1500.0
## 测试单位间距
const UNIT_SPACING: float = 80.0

## 加载的 GameRoot 实例
var game_root: Node = null
## 系统引用（setup 后可用）
var selection: Node = null
var formation: Node = null
var tactical: Node = null
var command_chain: Node = null
var map: Node2D = null
var battle_panel: Control = null
var minimap: Control = null
## 测试单位列表（spawn_test_units 后可用）
var units: Array = []


## 启动 GameRoot 并等待系统就绪（async）。
## host: 测试场景根节点（负责 add_child game_root）。
func start(host: Node) -> void:
	var packed := load("res://modules/world/scenes/game_root.tscn") as PackedScene
	if packed == null:
		# FATAL 兜底：此分支仅独立跑触达（batch 不用本 helper），GameRoot 未起、
		# 无音频/无 UI 缓存可清，直退即可——不引 TestRunner 保持 helper 零依赖面
		print("[FATAL] 无法加载 game_root.tscn")
		host.get_tree().quit(1)
		return
	game_root = packed.instantiate()
	# 战斗测试需要空旷初始图（启动直连后默认开局图是 HD-2D 主街布景）
	game_root.set("boot_map_id_override", "battlefield")  # HD-2D 城郊战场开机（旧 2D 演练场已随旧 2D 图清退删除）
	host.add_child(game_root)
	# 等 boot 完成再跑断言：载入屏在模态栈语义下是强模态（屏蔽 ESC/不接管时间），boot 未完断言会被吞。
	# `_boot_world_phase` 初值就是 false，窗口化启动时装配跨帧进行——只看它会在一开始（还没开装）
	# 就误判「已就绪」（验收台曾因此报 SquadCard 未装配）；连同 `_initial_map_loaded` 一起等，
	# 后者只有第一张图真加载过才置位。headless 下装配同步完成，两个条件同时为真，语义不变。
	# 条件等待 + 90s 超时防挂：headless 下 bake 已短路、数十帧内就绪；窗口化出图场景要真加载
	# 首图（地形烘焙/贴图），慢机器上 10s 不够——超时只告警，各套件对 map/系统引用的
	# assert_not_null 会兜住红。
	await TestHelpers.await_condition(
			func() -> bool: return game_root.get("_boot_world_phase") == false \
					and bool(game_root.get("_initial_map_loaded")),
			90.0, "GameRoot boot 完成（地图就绪/载入屏淡出）")
	# 固定 settle：boot 翻 false 后仍有个位数帧的实体/装饰延迟 spawn，无单一可用
	# 就绪条件可轮询（spawn 完成无信号），保留有界 8 帧缓冲。
	for i in 8:
		await host.get_tree().process_frame
	# 取消玩家接管（避免干扰）
	_release_user_control_player()
	# 切到 BATTLE 模式激活 SelectionSystem
	var dispatcher: Node = game_root.input_dispatcher
	if dispatcher != null:
		dispatcher.set_mode(PlayerControlAPI.Mode.BATTLE)
	# 固定 settle：模式切换经 dispatcher 分发到各系统是跨帧传播（无完成信号），
	# 保留有界 2 帧缓冲；后续 selection/formation 引用由各套件断言兜底。
	for i in 2:
		await host.get_tree().process_frame
	selection = game_root.get_selection_system()
	formation = game_root.get_formation_system()
	tactical = game_root.get_tactical_orders()
	command_chain = game_root.get_command_chain()
	map = game_root.get_current_map()
	battle_panel = game_root.get_battle_panel()
	minimap = game_root.get_minimap()


## 生成 count 个测试单位（不接管，AI 接管），追加到 units。
func spawn_test_units(count: int) -> void:
	if map == null:
		return
	var spawn_y: float = map.ground_y + (map.ground_bottom - map.ground_y) * 0.5
	for i in count:
		var x: float = UNIT_X_START + i * UNIT_SPACING
		var e: Node2D = map.spawn_entity(STICKMAN_SCENE, Vector2(x, spawn_y))
		if e == null:
			continue
		# 不再修 Y：HD-2D 图 origin 即视觉脚线（_origin_space_walk_band），
		# 旧 2D 图"origin=髋部、spawn_y-foot_offset 对脚"的语义已随 2D 链路退役
		if e.has_method("set_user_controlled"):
			e.set_user_controlled(false)
		units.append(e)


## 取消玩家接管（避免输入干扰测试）
func _release_user_control_player() -> void:
	if map == null:
		return
	for e in map.get_entities():
		if e is ScriptStickmanEntity and e.has_method("is_user_controlled") and e.is_user_controlled():
			e.set_user_controlled(false)


## 重置单位瞬态（用例边界防残留）：清残余速度 / AI 移动分量，取消接管。
## 不传 list 时重置全部测试单位。用于消除"前一用例的移动/击退/User Control 状态
## 泄漏进后一用例"的顺序依赖（先例：test_melee_combat.gd _test_cooldown——
## 位置/速度须在等待上一用例效果落地后最后确定）。
func reset_units(list: Array = []) -> void:
	var targets: Array = list if not list.is_empty() else units
	for u in targets:
		if u == null or not is_instance_valid(u):
			continue
		# AI 移动分量清零（公开方法；无该方法时退回白盒直写）
		if u.has_method("ai_stop"):
			u.ai_stop()
		elif u.get("_ai_move_dir") != null:
			u.set("_ai_move_dir", Vector2.ZERO)
		# 残余速度清零（CharacterBody2D.velocity）
		if "velocity" in u:
			u.velocity = Vector2.ZERO
		# 取消接管（接管单位不受 AI 驱动，会改变后一用例的跟随/攻击前提）
		if u.has_method("set_user_controlled"):
			u.set_user_controlled(false)


## 单位选择判定锚点（视觉域，与 SelectionSystem._unit_anchor 走同一公开地图
## 协议）：优先 Range 框经 entity_hover_rect 取中心（HD-2D billboard 几何：
## 底边贴视觉脚线、高 156×深度缩放，中心随深度变化）；无 Range 时回退 origin
## 经 remap 上提半个 billboard 身高。HD-2D 图 origin 直绘视觉脚线，实体 canvas
## 域 global_position 与角色视觉不重合——框选/点选用例必须用本锚点构造判定
## 几何，否则锚点偏移随深度变化会 flaky。
func anchor_for_unit(u: Node2D) -> Vector2:
	if map == null or u == null or not is_instance_valid(u):
		return Vector2.ZERO
	var rng: CollisionShape2D = u.get_node_or_null("Range") as CollisionShape2D
	if rng != null and rng.shape is RectangleShape2D:
		return map.entity_hover_rect(rng.global_position,
				(rng.shape as RectangleShape2D).size, u).get_center()
	var p: Vector2 = u.global_position
	return map.remap_fx_pos(p) - Vector2(0, 78.0 * map.depth_scale_at(p.y))


## 包含指定下标单位的最小世界矩形（带 padding）——围绕视觉域锚点构造
## （见 anchor_for_unit），与生产框选判定域（_unit_anchor）同域同几何。
func rect_for_units(indices: Array, padding: float = 25.0) -> Rect2:
	var min_x: float = INF
	var max_x: float = -INF
	var min_y: float = INF
	var max_y: float = -INF
	for i in indices:
		if i >= units.size():
			continue
		var u: Node2D = units[i]
		if not is_instance_valid(u):
			continue
		var p: Vector2 = anchor_for_unit(u)
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	return Rect2(min_x - padding, min_y - padding, (max_x - min_x) + padding * 2.0, (max_y - min_y) + padding * 2.0)
