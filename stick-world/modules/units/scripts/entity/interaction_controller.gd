extends Node
## 火柴人交互控制器 —— 玩家按交互键交互 + 交互提示弹窗。
##
## 职责：
## - 查找当前可交互目标（工地 / 仓库 / 兵营 / 资源点 / 城街人物）并返回提示文字
## - 玩家按交互键执行交互（交付材料 / 敲击建造 / 取放材料 / 招兵 / 采集 / 交谈）
## - 交互提示弹窗（挂到地图前景层，跟随目标显示；实现下沉 interaction_hint.gd）
##
## 子域助手（本文件只留目标优先级编排与动作分派）：
##   - interaction_hint.gd    世界空间提示弹窗（节点懒建/定位/文案）
##   - interaction_dialogue.gd 城街人物探测/对话请求/交互键展示名
##
## 由 StickmanEntity._ready 挂载为 InteractionController 子节点并调用 setup(entity)，
## 由实体 _unhandled_input / _physics_process 驱动。

const ScriptDialogue := preload("res://modules/units/scripts/entity/interaction_dialogue.gd")
const ScriptHint := preload("res://modules/units/scripts/entity/interaction_hint.gd")

var _entity: Node2D = null
## 城街人物探测/对话（子域助手）
var _dialogue: RefCounted = null
## 交互提示弹窗（子域助手）
var _hint: RefCounted = null

## 交互 X 范围：建筑左右各内缩 1 格（16 格建筑 → 角色需在中间 14 格内）
const INTERACT_CELL_INSET: float = PlacementMetrics.CELL_PX
## 交互垂直范围外延容忍（px）
const INTERACT_VERT_TOL: float = 30.0
## 工地主体高度（与 ConstructionProject._create_barrier 默认障碍高一致）
const PROJECT_BODY_HEIGHT: float = 292.5

## 采集判定范围（与资源点中心的 X/Y 距离，px；地面带宽 3 格内可采）
const HARVEST_X_RANGE: float = 54.0
const HARVEST_Y_RANGE: float = 72.0
## 单次采集量（一次敲击动作的产出；数值口径自然数不膨胀，与村民伐木/采矿每拍同速）
const HARVEST_PER_ACTION: int = 9
## 手动采集入库的 region（与开局资源、建造扣减同账）
const HARVEST_REGION: String = "test_region"

## ResourcesApi 惰性缓存（挂 GameRoot 下，名字固定；经模块 API 入库，不直连内部）
var _resources_api_cache: Node = null


func setup(entity: Node2D) -> void:
	_entity = entity
	_dialogue = ScriptDialogue.new(entity)
	_hint = ScriptHint.new(entity)


# ─────────────────────────────── 玩家交互（按交互键）────────────────────────────────

## 玩家 User Control 时按交互键：仓库取放材料、工地交付/建造、资源点采集、
## 城街人物交谈（键位 = InputMap 动作 user_control/interact，InputBindings 单一真相源）。
func try_interact() -> void:
	var info: Dictionary = _find_interact_target()
	if info.is_empty():
		return
	var target = info.get("target", null)
	if target == null:
		return
	match String(info.get("kind", "")):
		"project":
			var project: RefCounted = target as RefCounted
			if _entity.is_carrying():
				project.deliver_material()
				_entity.set_carrying(false)
			elif not project.needs_material():
				# 敲击一次：推进建造进度 + 播放 build 动画 + 敲击音
				# （长动作必须有过程反馈：采集有、建造没有就是不一致）
				var per_hit: float = project.total_work / 8.0
				project.add_build_progress(per_hit)
				_entity.set_action_anim("build")
				_entity.set_player_build_timer(1.8)
				_play_world_sfx("build_hit")
		"warehouse":
			# 建筑交互菜单（预制框架）：建材取放保留 + 村仓（RegionStorage
			# 物品视图经 ContainerScreen 存取）+ 占位动作
			_open_building_menu(target as Node2D, "仓库")
		"barracks":
			# 招兵（成败与原因通知由 RecruitManager 内发，交互层零通知职责；
			# 但**听觉反馈**在这里：花资源招兵是重要动作，成败各给一声）
			if _entity.get_organization_api() != null \
					and _entity.get_organization_api().has_method("recruit"):
				var result: Variant = _entity.get_organization_api().recruit()
				var ok: bool = result is Dictionary and bool((result as Dictionary).get("ok", false))
				AudioManager.play_event("ui_confirm" if ok else "ui_denied")
		"resource":
			_try_harvest_resource_node(target as Node2D)
		"dialogue_npc":
			_dialogue.open(target as Node2D)
		"ground_item":
			_pickup_ground_item(target as Node2D)
		"loot":
			_open_loot_container(target as Node2D)


## 翻包：打开 ContainerScreen 翻检尸体遗物（模态自动暂停；转移原语走
## items 域 ItemTransfer）。窗口实例由 inventory 模块装配并注册，经其 API 入口打开。
func _open_loot_container(corpse: Node2D) -> void:
	if corpse == null or not corpse.has_meta("loot"):
		return
	var loot: ItemContainer = corpse.get_meta("loot")
	if loot == null or loot.is_empty():
		return
	# 容器窗口归 inventory 模块所有：经其契约入口打开，不跨模块全树找屏幕节点
	InventoryAPI.open_container_screen(loot, "翻检遗物")


## 拾取地面掉落物（死亡物品直接落地）：经 InventoryAPI 取全局背包服务，
## 列表制余量留地（超单类上限的部分留在地上）。听觉反馈：取到入账音，
## 一件没取（该类已满）拒绝音。
func _pickup_ground_item(item: Node2D) -> void:
	if item == null or not is_instance_valid(item) or not item.has_method("take_all"):
		return
	var service: Node = InventoryAPI.get_service()
	if service == null or service.inventory == null:
		return
	var taken: int = item.take_all(service.inventory.bag)
	if taken > 0:
		_play_world_sfx("harvest_gain")
	else:
		AudioManager.play_event("ui_denied")


## 建筑交互菜单（预制框架）：actions 数据驱动，后续建筑（工坊/商店）只注册
## 新 action 零改框架。村仓经 RegionStorage 桥 resources（区域粒度暂全局视图，
## 地图区域 id 接线后收紧）。
func _open_building_menu(_building: Node2D, building_name: String) -> void:
	var carrying: bool = _entity.is_carrying()
	var actions: Array = [
		{"label": ("放回建材" if carrying else "拿起建材"),
		 "callback": func() -> void: _entity.set_carrying(not carrying)},
		{"label": "打开村仓（资源存取）",
		 "callback": Callable(self, "_open_region_storage")},
		{"label": "进入内景", "enabled": false},
	]
	# 建筑菜单归 inventory 模块所有：经其契约入口打开
	InventoryAPI.open_building_menu(building_name, actions)


## 打开村仓（RegionStorage 物品视图：资源品 def ↔ 经济台账；账本端口在此绑定，items 零出向）。
func _open_region_storage() -> void:
	var backend: RegionStorageBackend = ResourcesStorageBackend.new(_get_resources_api())
	var storage := RegionStorage.new("", backend)
	InventoryAPI.open_container_screen(storage, "村口仓库")


## 按住 F 的连续交互（采集手感）：动作锁解除后自动续作，由实体物理帧驱动。
## 单次按下仍走 try_interact（_unhandled_input），本方法只负责"按住"的续采。
## 键位走 InputMap action（user_control/interact，InputBindings 单一真相源）。
func try_hold_interact() -> void:
	if not Input.is_action_pressed("user_control/interact"):
		return
	# 城街人物不在"按住连发"语义内：按住交互键对着人不应每物理帧重开对话窗
	# （单击进入对话，走开/ESC 关闭；连发只服务采集/敲击类持续动作）
	var target: Dictionary = _find_interact_target()
	if String(target.get("kind", "")) == "dialogue_npc":
		return
	# 敲击动作锁期间不重复触发（1.8s 一拍，与单次交互同节奏）
	if float(_entity.get("_player_build_timer")) > 0.0:
		return
	try_interact()


## 对资源点执行一次采集：harvest 扣储量 → 经 ResourcesApi 入库 → 播放敲击动作。
func _try_harvest_resource_node(rn: Node2D) -> void:
	if rn == null or not is_instance_valid(rn) or not rn.has_method("harvest"):
		return
	var gained: int = rn.harvest(HARVEST_PER_ACTION)
	if gained <= 0:
		# 采不到（枯竭/超距）要有明确负反馈，否则玩家以为按键失灵。
		# 同时给一个短动作锁：按住 F 时 try_hold_interact 每物理帧重试，
		# 不锁就会把"拒绝"变成连打（即使有节流也是 6~7 次/秒的嗡嗡声）
		AudioManager.play_event("ui_denied")
		_entity.set_player_build_timer(0.6)
		return
	var api: Node = _get_resources_api()
	if api != null and api.has_method("produce"):
		api.produce(String(rn.get_resource_id()), gained, HARVEST_REGION, "手动采集")
	# 入账音是"给玩家的反馈"：只在玩家手动采集时响（NPC 自动劳作不发，
	# 否则城镇里会一直叮咚）；敲击音留在资源点模型层（那是"世界里的声音"）
	_play_world_sfx("harvest_gain")
	_entity.set_action_anim("build")
	_entity.set_player_build_timer(1.8)


## 世界音效出口：统一带上实体的世界坐标。spatial 事件据此做距离衰减 + 左右定位
## （屏外 40 人混战不再与耳边采集等响）；调用点保持哑巴，策略全在 AudioManager 表里。
func _play_world_sfx(event_name: String) -> void:
	if _entity == null or not is_instance_valid(_entity):
		return
	AudioManager.play_event(event_name, _entity.global_position)


## 获取 ResourcesApi（spawn 时由 GameRoot 经 set_resources_api 注入；采集入库
## 必须走模块 API）。未注入（测试直生实体）时返回 null，由调用方跳过入账。
func _get_resources_api() -> Node:
	if _resources_api_cache != null and is_instance_valid(_resources_api_cache):
		return _resources_api_cache
	if _entity != null and _entity.has_method("get_resources_api"):
		_resources_api_cache = _entity.get_resources_api()
	return _resources_api_cache


## 找采集范围内的最近资源点（resource_node 组全局扫描，地图内节点数 ~几十，开销可忽略）
## 枯竭点跳过（采空后隐藏待重生，按 F 无反馈观感差）
func _find_nearest_resource_node() -> Node2D:
	var best: Node2D = null
	var best_dist: float = INF
	for node in _entity.get_tree().get_nodes_in_group("resource_node"):
		var rn := node as Node2D
		if rn == null or not is_instance_valid(rn) or not rn.is_inside_tree():
			continue
		if rn.has_method("is_depleted") and rn.is_depleted():
			continue
		var dx: float = absf(rn.global_position.x - _entity.global_position.x)
		var dy: float = absf(rn.global_position.y - _entity.global_position.y)
		if dx > HARVEST_X_RANGE or dy > HARVEST_Y_RANGE:
			continue
		if dx + dy < best_dist:
			best_dist = dx + dy
			best = rn
	return best


## 邻近带遗物的尸体（翻包探测；判定口径与资源点同款矩形，走地图实体表）
func _find_nearest_lootable_corpse() -> Node2D:
	var map_ref: Node2D = _entity.get_map_reference() if _entity.has_method("get_map_reference") else null
	if map_ref == null or not is_instance_valid(map_ref) or not map_ref.has_method("get_entities"):
		return null
	var best: Node2D = null
	var best_dist: float = INF
	for node in map_ref.get_entities():
		var c := node as Node2D
		if c == null or not is_instance_valid(c) or c == _entity:
			continue
		if not c.has_meta("loot"):
			continue
		var loot: ItemContainer = c.get_meta("loot")
		if loot == null or loot.is_empty():
			continue
		var dx: float = absf(c.global_position.x - _entity.global_position.x)
		var dy: float = absf(c.global_position.y - _entity.global_position.y)
		if dx > HARVEST_X_RANGE or dy > HARVEST_Y_RANGE:
			continue
		if dx + dy < best_dist:
			best_dist = dx + dy
			best = c
	return best


# ─────────────────────────────── 交互目标检测 ────────────────────────────────

## 从建筑 PassageBarrier CollisionShape2D 读取真实世界边界。
## 返回 {left, right, center, top, bottom} 或回退到 width*32 估算。
func _get_building_barrier_bounds(building: Node2D) -> Dictionary:
	var pb: Node = building.get_node_or_null("PassageBarrier") if building.has_method("get_node_or_null") else null
	if pb != null:
		for child in pb.get_children():
			if child is CollisionShape2D and (child as CollisionShape2D).shape is RectangleShape2D:
				var cs: CollisionShape2D = child as CollisionShape2D
				var s: RectangleShape2D = (cs.shape as RectangleShape2D)
				var cx: float = cs.global_position.x
				var cy: float = cs.global_position.y
				return {
					"left": cx - s.size.x * 0.5, "right": cx + s.size.x * 0.5, "center": cx,
					"top": cy - s.size.y * 0.5, "bottom": cy + s.size.y * 0.5,
				}
	# 回退：用 width 属性估算（垂直按基线向上 PROJECT_BODY_HEIGHT）
	var w: int = int(building.get("width")) if "width" in building else 2
	var left_x: float = building.global_position.x
	var map: Node2D = _entity.get_map()
	var baseline: float = _map_building_baseline(map, 0, 1)
	return {
		"left": left_x,
		"right": left_x + float(w) * PlacementMetrics.CELL_PX,
		"center": left_x + float(w) * PlacementMetrics.CELL_PX * 0.5,
		"top": baseline - PROJECT_BODY_HEIGHT, "bottom": baseline,
	}


## 地图建筑基线（px，画布域）：取值逻辑收敛在 core/constants/placement_metrics.gd
## （HD-2D 逐格楼线 → 旧图 ground_y + building_baseline_offset 回退），
## 与 construction 侧共用同一真相源。
func _map_building_baseline(map: Node2D, cell_x: int, width: int) -> float:
	return PlacementMetrics.baseline_at(map, cell_x, width)


## 实体 X 是否位于建筑横向中间 (width-2) 格区间内（左右各内缩 1 格；宽度不足时退化为整体）
func _is_x_in_building_zone(zone_left: float, zone_right: float) -> bool:
	var zl: float = zone_left + INTERACT_CELL_INSET
	var zr: float = zone_right - INTERACT_CELL_INSET
	if zr <= zl:
		zl = zone_left
		zr = zone_right
	return _entity.global_position.x >= zl and _entity.global_position.x <= zr


## 实体 Y 是否在建筑垂直范围（上下各外延 INTERACT_VERT_TOL）内
func _is_y_in_building_zone(top: float, bottom: float) -> bool:
	return _entity.global_position.y >= top - INTERACT_VERT_TOL and _entity.global_position.y <= bottom + INTERACT_VERT_TOL


## 附近地面掉落物（拾取探测；判定口径与资源点同款矩形，走 ground_item 组扫描）
func _find_nearest_ground_item() -> Node2D:
	var best: Node2D = null
	var best_dist: float = INF
	for node in _entity.get_tree().get_nodes_in_group("ground_item"):
		var g := node as Node2D
		if g == null or not is_instance_valid(g) or not g.is_inside_tree():
			continue
		var dx: float = absf(g.global_position.x - _entity.global_position.x)
		var dy: float = absf(g.global_position.y - _entity.global_position.y)
		if dx > HARVEST_X_RANGE or dy > HARVEST_Y_RANGE:
			continue
		if dx + dy < best_dist:
			best_dist = dx + dy
			best = g
	return best


## 检测实体是否在工地交互范围内（横向中间 (width-2) 格 + 垂直在主体范围内）。
func _is_near_project(project: RefCounted) -> bool:
	var left_x: float = float(project.cell_x) * PlacementMetrics.CELL_PX
	var right_x: float = left_x + float(project.width) * PlacementMetrics.CELL_PX
	if not _is_x_in_building_zone(left_x, right_x):
		return false
	var baseline: float
	if project.baseline_y > 0.0:
		baseline = float(project.baseline_y)
	else:
		var map: Node2D = _entity.get_map()
		baseline = _map_building_baseline(map, int(project.cell_x), int(project.width))
	return _is_y_in_building_zone(baseline - PROJECT_BODY_HEIGHT, baseline)


## 检测实体是否在建筑 PassageBarrier 交互范围内（横向中间 (width-2) 格 + 垂直在范围内）。
func _is_near_building(building: Node2D) -> bool:
	var bounds: Dictionary = _get_building_barrier_bounds(building)
	if not _is_x_in_building_zone(float(bounds.left), float(bounds.right)):
		return false
	return _is_y_in_building_zone(float(bounds.top), float(bounds.bottom))


## 查找当前可交互目标及提示文字。返回 {target, kind, hint, center_x, hint_y} 或空。
## 优先级：工地 > 仓库 > 兵营 > 城街人物 > 地面掉落物 > 尸体遗物 > 资源点
##（建设/招兵是主动操作；人物优先于捡拾/采集，避免贴脸时误捡脚边物）。
func _find_interact_target() -> Dictionary:
	var key := ScriptDialogue.interact_key()
	if _entity.get_construction_manager() != null:
		# 优先：工地
		var project: RefCounted = _entity.get_construction_manager().get_nearest_project(_entity.global_position)
		if project != null and _is_near_project(project):
			var left_x: float = float(project.cell_x) * PlacementMetrics.CELL_PX
			var right_x: float = left_x + float(project.width) * PlacementMetrics.CELL_PX
			var cx: float = (left_x + right_x) * 0.5
			var hint: String = ""
			if _entity.is_carrying():
				hint = "按%s交付材料" % key
			elif project.needs_material():
				hint = "材料不足，等待搬运"
			else:
				hint = "按%s敲击建造" % key
			return {"target": project, "kind": "project", "hint": hint, "center_x": cx, "hint_y": -1.0}
		# 仓库
		var warehouse: Node2D = _entity.get_construction_manager().get_nearest_warehouse(_entity.global_position)
		if warehouse != null and _is_near_building(warehouse):
			var bounds: Dictionary = _get_building_barrier_bounds(warehouse)
			var hint: String = ""
			if _entity.is_carrying():
				hint = "按%s放回材料" % key
			else:
				hint = "按%s拿起建材" % key
			return {"target": warehouse, "kind": "warehouse", "hint": hint, "center_x": float(bounds.center), "hint_y": -1.0}
	# 兵营（招兵，游戏循环深化批次 1）：经 OrganizationApi 转发 RecruitManager
	var org_api: Node = _entity.get_organization_api()
	if org_api != null and org_api.has_method("find_nearest_barracks"):
		var barracks: Node2D = org_api.find_nearest_barracks(_entity.global_position)
		if barracks != null and _is_near_building(barracks):
			var bar_bounds: Dictionary = _get_building_barrier_bounds(barracks)
			return {"target": barracks, "kind": "barracks", "hint": String(org_api.get_recruit_hint()),
					"center_x": float(bar_bounds.center), "hint_y": -1.0}
	# 城街人物（有名字的聚落人物）：优先于掉落物/资源点——玩家走近一个站着的人，
	# 意图通常是说话而不是捡他脚边的东西
	var npc_info: Dictionary = _dialogue.find_target() if _dialogue != null else {}
	if not npc_info.is_empty():
		return npc_info
	# 地面掉落物（死亡物品直接落地，按 F 拾取进背包）——就近优先于尸体遗物/资源点
	var drop := _find_nearest_ground_item()
	if drop != null:
		var drop_count: int = int(drop.get("count")) if "count" in drop else 1
		var drop_name: String = String(drop.call("get_display_name")) if drop.has_method("get_display_name") else "掉落物"
		return {"target": drop, "kind": "ground_item",
				"hint": "按%s拾取 %s×%d" % [key, drop_name, drop_count],
				"center_x": drop.global_position.x, "hint_y": drop.global_position.y - 72.0}
	# 尸体遗物（翻包，items 域容器交互）：附近有带遗物的尸体优先于资源点
	var corpse: Node2D = _find_nearest_lootable_corpse()
	if corpse != null:
		return {"target": corpse, "kind": "loot", "hint": "按%s翻检遗物" % key,
				"center_x": corpse.global_position.x, "hint_y": corpse.global_position.y - 92.0}
	# 资源点（采集）
	var rn: Node2D = _find_nearest_resource_node()
	if rn != null:
		var hint: String = "按%s采集%s（剩 %d）" % [key, rn.get_display_name(), rn.amount]
		return {"target": rn, "kind": "resource", "hint": hint,
				"center_x": rn.global_position.x, "hint_y": rn.global_position.y - 72.0}
	return {}


# ─────────────────────────────── 交互提示弹窗 ────────────────────────────────

## 更新交互提示（玩家 User Control 时，靠近目标在目标上方显示弹窗）。
## 由实体 _physics_process 每帧调用；节点/样式/定位全在 interaction_hint.gd。
func update_hint() -> void:
	if _hint == null:
		return
	var info: Dictionary = {}
	if _entity.is_user_controlled() and _entity.get_map() != null:
		info = _find_interact_target()
	_hint.update(info)
