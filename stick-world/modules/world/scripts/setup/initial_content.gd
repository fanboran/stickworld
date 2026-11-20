extends Node
## 新游戏初始内容生成器 —— NPC 与战场敌人的 spawn。
##
## 职责：
## - 聚落仓库预置
## - NPC 村民生成（含职业分配与装具，经 TownLifeAPI，town_life 模块实现）
## - 遭遇战战场敌方生成（启动战斗）
##
## （初始建筑 InitialBuildingsList 链随旧 2D 村图清退删除——HD-2D 图建筑由
##   CityGen/布局器生成；搬运系统的仓库预置 spawn_initial_warehouse 保留）
##
## 由 GameRoot._ready 挂载为 InitialContent 子节点并调用 setup(root)。

var _root: GameRoot


func setup(root: GameRoot) -> void:
	_root = root


## 预置主街东端民居（搬运系统送货/取货点）：placeholder 兼任仓库，
## 与 InitialBuildingsList 的初始布局衔接成完整主街——
## 西村口民居(-51) → 石造仓库(-34) → 铁匠铺(-17) → 宅邸地标(1) → 东侧民居(17)，
## 全部落在出生土路区（cell -40±40 的净空带内，不长树），巷道 2 格。
func spawn_initial_warehouse() -> void:
	var construction_api: Node = _root.get_construction_api() if _root.has_method("get_construction_api") else null
	if construction_api != null and construction_api.has_method("spawn_operational_building"):
		construction_api.spawn_operational_building("placeholder", 17, 16)


# ─────────────────────────────── NPC 生成 ────────────────────────────────

## 生成 NPC 村民，按职业分布两簇落脚（批次 4 配比分配），不接管（AI 接管）。
##
## 分布设计（[提案/待定]，依据 village_a 布局：硬化区 -1280~1280、仓库
## X 480~992、铁匠占位工位 X=1120、右城墙 1900、左侧森林带 -2160~-1280）：
##   - 右簇（i=0~4）：1100 + 180*i → 1100~1820，贴铁匠占位工位与仓库右缘
##     （沿用批次 1~3 的村民区，避开仓库 PassageBarrier）；
##   - 左簇（i=5~9）：-250 - 180*(i-5) → -250~-970，靠左侧资源带方向——
##     伐木/挖矿的劳作点在村外森林，就近落脚少跑通勤。
## 超界 fallback 保留（其他地图复用时防越界）。
## on_progress(done, total)：逐村民细分进度回调（可空）——供加载屏副进度条。
func spawn_npcs(map: Node2D, spawn_y: float, on_progress: Callable = Callable()) -> void:
	# NPC 生成在东侧民居右缘之外，避开民居 PassageBarrier（cell 17~33, X 544~1088，
	# 建筑与美术升级线批次 6 布局）；右簇起点 1100 与两簇设计对齐（铁匠工位 X=1120）
	var npc_start_x: float = 1100.0
	# HD-2D 街（2026-09-14）：地图可声明按语义预排的落脚点（铁砧旁/森林带资源点旁
	# /街市），取代 2D 村图的两簇硬编码坐标
	var spawn_points: Array = []
	if map.has_method("get_npc_spawn_points"):
		spawn_points = map.get_npc_spawn_points()
	# 经济内核在役：场景村民 = 聚落人口的可视投影（不再走旧 3 职业配比）。
	# 第 0 人「你」绑玩家实体，其余人逐个 spawn 并绑 entity_id；人口增减由
	# 经济内核驱动（后续桥接批补增删实体的运行时同步）。
	var economy: Node = get_tree().get_first_node_in_group("economy_api") if is_inside_tree() else null
	var use_economy: bool = economy != null and economy.is_initialized()
	var people: Array = economy.get_people() if use_economy else []
	var npc_count: int = maxi(0, people.size() - 1) if use_economy else _root.NPC_COUNT
	var npcs: Array = []
	for i in npc_count:
		# 先上报再干活：副进度条这一格代表「本村民即将开始」（与建筑同一口径）
		if on_progress.is_valid():
			on_progress.call(i, npc_count)
		var x: float = npc_start_x + 180.0 * float(i) if i < 5 else -250.0 - 180.0 * float(i - 5)
		var y: float = spawn_y
		if spawn_points.size() > 0:
			var sp: Vector2 = spawn_points[i % spawn_points.size()]
			x = sp.x
			y = sp.y
		# 确保在地图边界内（village_a 右簇最远 1770 < map_right-100=2060，不触发）
		if x > map.map_right - 100.0:
			x = npc_start_x + randf_range(0.0, 400.0)
		elif x < map.map_left + 100.0:
			x = randf_range(-400.0, -100.0)
		var npc: Node2D = map.spawn_entity(_root._STICKMAN_ENTITY_SCENE, Vector2(x, y))
		if npc != null:
			# 修正 Y：让脚部对齐落脚面（HD-2D 图 origin 即视觉脚线/billboard 脚锚，
			# 不上移；2D 图 origin=髋、脚在 origin+foot_offset，仍需上移校正）
			if npc.get("foot_offset") != null \
					and not (npc.has_method("is_on_billboard_map") and npc.is_on_billboard_map()):
				npc.global_position.y = y - npc.foot_offset
			if npc.has_method("set_user_controlled"):
				npc.set_user_controlled(false)  # NPC 不被接管，AIController 自动接管
			# 注入 ConstructionAPI 引用（统一走 api，2026-08 审计收敛），使 NPC 可被派工（§15 阶段 0.4）
			if npc.has_method("set_construction_manager") and _root.get_construction_api() != null:
				npc.set_construction_manager(_root.get_construction_api())
			# 注入 ResourcesApi 引用（村民劳作/采集入库经实体注入链取账本——
			# BehaviorHarvest 只走注入不做节点名兜底查找，缺注入 = 静默不入账）
			if npc.has_method("set_resources_api") and _root._resources_api != null:
				npc.set_resources_api(_root._resources_api)
			# 注入 FormationSystem 引用（编队职责查询，AIController 决策过滤）
			if npc.has_method("set_formation_system") and _root._formation_system != null:
				npc.set_formation_system(_root._formation_system)
			# 村民身份标志（批次 4）：与职业解耦——待业/被征用离岗后仍是村民
			#（wander 闲逛作用域），战斗/敌方单位无此标志（duck 写入，无类型依赖）
			npc.set("is_villager", true)
			if use_economy and i + 1 < people.size():
				economy.bind_entity(String(people[i + 1].get("id", "")), str(npc.get_instance_id()))
			npcs.append(npc)
		# 逐个让帧：实体实例化+依赖注入分帧，加载动画不断流
		# （headless 分叉理由同上：frame_post_draw 永不发射，见 spawn_initial_buildings）
		if i % 2 == 1 and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
	if use_economy:
		# 经济内核在役：玩家实体绑「你」，不再跑旧职业配比（旧资源线退役中）
		var player: Node2D = _root.get_player_entity() if _root.has_method("get_player_entity") else null
		if player != null and not people.is_empty():
			economy.bind_entity(String(people[0].get("id", "")), str(player.get_instance_id()))
		if on_progress.is_valid():
			on_progress.call(npc_count, npc_count)
		return
	# 批量配比分配（town_life 模块：各职业不超过 min(quota, 工位容量)，
	# 配额满待业 wander；契约见 modules/town_life/api.gd）
	var stats: Dictionary = TownLifeAPI.assign_village_jobs(npcs)
	# stdout 证据：配比总览 + 逐村民职业/工位（视觉/日志验收材料）
	print_debug("[TownLife] 聚落配比: 在职=%s 待业=%d（共 %d 人）" % [stats.get("jobs", {}), stats.get("idle", 0), npcs.size()])
	for npc in npcs:
		if npc == null or not is_instance_valid(npc):
			continue
		var pid := String(npc.get_profession()) if npc.has_method("get_profession") else ""
		if pid.is_empty():
			print_debug("[TownLife]   %s 待业（聚落闲逛）" % npc.name)
			continue
		var prof: Dictionary = TownLifeAPI.get_profession(pid)
		var site_desc: String = "资源点(%s)" % prof.get("product", "?")
		var site_def := String(prof.get("work_site_def", ""))
		if not site_def.is_empty():
			var site: Dictionary = TownLifeAPI.get_work_site(npc, site_def)
			site_desc = "工位 X=%d" % int((site.get("pos", Vector2()) as Vector2).x) if not site.is_empty() else "无可用工位"
		print_debug("[TownLife]   %s 职业=%s(%s) %s" % [npc.name, prof.get("name_zh", pid), pid, site_desc])
	# 本子阶段收尾上报（此时村民实体+职业分配全部落定）
	if on_progress.is_valid():
		on_progress.call(_root.NPC_COUNT, _root.NPC_COUNT)


# ─────────────────────────────── 战场敌人 ────────────────────────────────

## 遭遇战战场生成敌方火柴人并启动战斗（battlefield 退役后的 dev 直达入口，
## 出征与领地架构 §4.3——正式进图不再自动调用，由 tests/dev/verify_battle.gd
## 等验证脚本直达组织遭遇战）。
## 玩家方（allies：玩家 + 随行编队）为进攻方，阵营靠血条区分、不染身体。
## count: 敌方数量（默认 4，dev 场景可调）。
## 默认步兵补位：allies 少于 MIN_DEFAULT_INFANTRY 时补 spawn 基础步兵
## （玩家没带队伍也能打像样的仗），返回补位后的 allies 列表。
func spawn_battlefield_enemies(map: Node2D, allies: Array, count: int = 4) -> Array:
	if map == null:
		return allies
	# 默认步兵补位（战场应有基础部队，见 GDD §6.7 战场地图）
	var min_infantry: int = 3
	var current: int = 0
	for a in allies:
		if is_instance_valid(a) and not (a.has_method("is_dead") and a.is_dead()):
			current += 1
	var extra: Array = []
	while current < min_infantry:
		var inf: Node2D = _spawn_ally_unit(map, current)
		if inf == null:
			break
		extra.append(inf)
		current += 1
	allies.append_array(extra)
	if allies.is_empty():
		return allies
	var spawn_y: float = map.ground_y + (map.ground_bottom - map.ground_y) * 0.5
	var enemies: Array = []
	# 敌方在战场右端（玩家从左侧进入）
	for i in count:
		var x: float = map.map_right - 250.0 - i * 60.0
		var e: Node2D = map.spawn_entity(_root._STICKMAN_ENTITY_SCENE, Vector2(x, spawn_y))
		if e == null:
			continue
		# 修正 Y：让脚部对齐 spawn_y（口径同 spawn_npcs：HD-2D origin 即脚线不动）
		if e.get("foot_offset") != null \
				and not (e.has_method("is_on_billboard_map") and e.is_on_billboard_map()):
			e.global_position.y = spawn_y - e.foot_offset
		# 不接管（AI 接管）
		if e.has_method("set_user_controlled"):
			e.set_user_controlled(false)
		enemies.append(e)
	# 启动战斗：玩家方（进攻）vs 敌方（防守）
	if not enemies.is_empty():
		_root.start_test_battle(allies, enemies)
		print_verbose("[GameRoot] 遭遇战已启动: %d 友军（含 %d 默认步兵） vs %d 敌军" % [allies.size(), extra.size(), enemies.size()])
	return allies


## spawn 一个默认蓝方步兵（玩家侧基础部队），返回实体。
func _spawn_ally_unit(map: Node2D, idx: int) -> Node2D:
	if map == null:
		return null
	var spawn_y: float = map.ground_y + (map.ground_bottom - map.ground_y) * 0.5
	var x: float = map.map_left + 250.0 + 70.0 * idx
	var e: Node2D = map.spawn_entity(_root._STICKMAN_ENTITY_SCENE, Vector2(x, spawn_y))
	if e == null:
		return null
	# 修正 Y：让脚部对齐 spawn_y（口径同 spawn_npcs：HD-2D origin 即脚线不动）
	if e.get("foot_offset") != null \
			and not (e.has_method("is_on_billboard_map") and e.is_on_billboard_map()):
		e.global_position.y = spawn_y - e.foot_offset
	if e.has_method("set_user_controlled"):
		e.set_user_controlled(false)
	if e.has_method("set_construction_manager") and _root.get_construction_api() != null:
		e.set_construction_manager(_root.get_construction_api())
	if e.has_method("set_formation_system") and _root._formation_system != null:
		e.set_formation_system(_root._formation_system)
	return e

