extends RefCounted
## plan_materializer.gd —— CityGen plan 前排 → Building 实体的物化域（construction_manager 职责拆分）。
##
## 烘卡只做视觉（3D 街景照摆），实体承载玩法（工位 / 交互区 / 注册表——工位·招兵·仓库·
## 生产·住房五链的宿主）。SPN-3 性能口径第一档：按图物化——每图一聚落，进图物化本图
## 前排（10~40 栋无外部视觉的 Node2D 壳，轻量）；窗口级懒物化归 M4 焦点实体化。
##
## 两个入口：
##   · materialize(map)——进图首烘（set_map 调一次，map meta 幂等）：整排物化；
##   · sync(map)——布局运行期重建后的增量（主街按经济清单生长：楼建成一栋街上多一栋）：
##     plan 前排里带经济座号（instance_id）而场上还没有对应实体的条目补物化；已在场的
##     按实体上的 plan_instance_id 认——**不重建**（已有楼的卡与位置不因新楼加入而变，
##     city_gen_live 的增量稳定契约），只在该楼换卡 / 外侧重排时把落位对齐到新 plan。
##     无座号的条目（档位图）不归本口管，它们在首烘时已整排物化。
##
## 约定：_mgr = ConstructionManager 回引（_init 注入）；目录 / 注册表 / 编号仍归管理器，
## 本域只做「plan 条目 → 场景实例 → 落位 → 登记」这一段。

## building_gen 公共契约（L1，跨模块 preload 仅限 api.gd 的合规出口）——
## plan 物化的管线 def → 运行时 def 映射查它（INT-4 单源）
const _BuildingGenAPI: GDScript = preload("res://modules/building_gen/api.gd")

## 占地条带宽（px）：同管理器 CELL_PX（PlacementMetrics 换轨只动 L0 一处）
const CELL_PX: float = PlacementMetrics.CELL_PX

## plan 物化幂等标记（挂 map 上，防 set_map 重复触发）
const MATERIALIZED_META := "_plan_buildings_materialized"
## 物化实体上的经济座号（主街清单条目带 instance_id 才打；增量物化按它认「已在场」）
const INSTANCE_META := "plan_instance_id"

var _mgr = null   # ConstructionManager 回引（禁循环 preload 故不标类型）


func _init(mgr) -> void:
	_mgr = mgr


## 进图首烘：整排物化。幂等：map meta 标记；换图时旧实体随 BuildingHost / 注册表一起清
## （管理器 set_map 头部）。非布局图（无 get_plan_buildings）自然跳过。
func materialize(map: Node2D) -> void:
	if map == null or not map.has_method("get_plan_buildings"):
		return
	if map.has_meta(MATERIALIZED_META):
		return
	map.set_meta(MATERIALIZED_META, true)
	var entries: Array = map.get_plan_buildings()
	if entries.is_empty():
		return
	var host: Node2D = map.get("building_host") if "building_host" in map else null
	var grid: Node = map.get("placement_grid") if "placement_grid" in map else null
	if host == null:
		push_warning("[ConstructionManager] plan 物化跳过：map.building_host 不存在")
		return
	var spawned: int = 0
	for entry: Variant in entries:
		if materialize_one(map, host, grid, entry):
			spawned += 1
	print_verbose("[ConstructionManager] plan 物化: %d/%d 栋 (%s)" % [spawned, entries.size(), map.name])


## 增量物化（布局运行期重建后）：返回新物化的栋数
func sync(map: Node2D) -> int:
	if map == null or not map.has_meta(MATERIALIZED_META) \
			or not map.has_method("get_plan_buildings"):
		return 0   # 还没走过首烘（或不是布局图）：整排归 set_map
	var host: Node2D = map.get("building_host") if "building_host" in map else null
	if host == null:
		return 0
	var grid: Node = map.get("placement_grid") if "placement_grid" in map else null
	var entries: Array = map.get_plan_buildings()
	var by_id: Dictionary = {}
	for entry: Variant in entries:
		var iid := str((entry as Dictionary).get("instance_id", ""))
		if not iid.is_empty():
			by_id[iid] = entry
	var done: Dictionary = {}
	for child: Node in host.get_children():
		if not child.has_meta(INSTANCE_META):
			continue
		var iid2 := str(child.get_meta(INSTANCE_META))
		done[iid2] = true
		if by_id.has(iid2):
			_realign(map, grid, by_id[iid2], child)
	var spawned: int = 0
	for iid: String in by_id:
		if not done.has(iid) and materialize_one(map, host, grid, by_id[iid]):
			spawned += 1
	return spawned


## 已在场实体的落位对齐：加层换了卡（宽变）→ 这栋与它外侧各楼的落位都跟着变，实体
## 挪到新 plan 的格位上（占地先释放再按新格位占；注册表编号不变）
func _realign(map: Node2D, grid: Node, entry: Variant, building: Node) -> void:
	var typed: Building = building as Building
	if typed == null:
		return
	var plan_cells: float = float((entry as Dictionary).get("cells", 0.0))
	var center: float = float((entry as Dictionary).get("x", 0.0))
	if plan_cells <= 0.0:
		return
	var cell_x: int = floori(center - plan_cells * 0.5)
	var width: int = ceili(center + plan_cells * 0.5) - cell_x
	if typed.cell_x == cell_x and typed.width == width:
		return
	var def: Dictionary = _mgr._catalog.get_def(typed.def_id)
	var def_width: int = int(def.get("width", width)) if not def.is_empty() else width
	var k: float = float(width) / float(def_width) if def_width > 0 else 1.0
	if grid != null and grid.has_method("release"):
		grid.release(building)
	typed.cell_x = cell_x
	typed.width = width
	(building as Node2D).scale = Vector2(k, k)
	var baseline: float = float(map.call("get_plan_baseline_y", float((entry as Dictionary).get("z", 0.6)))) \
			if map.has_method("get_plan_baseline_y") else 0.0
	(building as Node2D).global_position = Vector2((center - plan_cells * 0.5) * CELL_PX,
			baseline - typed.get_collision_bottom_local() * k)
	if grid != null and grid.has_method("occupy_force"):
		grid.occupy_force(cell_x, width, building)


## 物化单栋：管线 def 查映射（无映射=纯视觉卡，跳过不算错）→ 实例化场景 →
## 视觉壳模式 + 按宽比缩放 → 贴卡落位 → occupy_force + 注册进 _buildings。
## 落位口径：x 贴卡精确左沿（非取整格——3D 卡是视觉真相源，实体几何随它）；
## y = 卡脚基线 − 碰撞底×缩放（缩放后碰撞底的实际伸长按比例折算）。
func materialize_one(map: Node2D, host: Node2D, grid: Node, entry: Variant) -> bool:
	var pipeline_def: String = str((entry as Dictionary).get("def", ""))
	var def_id: String = _BuildingGenAPI.runtime_def_for_pipeline(pipeline_def)
	if def_id.is_empty() or not _mgr._catalog.is_registered(def_id):
		return false
	var plan_cells: float = float((entry as Dictionary).get("cells", 0.0))
	var center: float = float((entry as Dictionary).get("x", 0.0))
	if plan_cells <= 0.0:
		return false
	var cell_x: int = floori(center - plan_cells * 0.5)
	var width: int = ceili(center + plan_cells * 0.5) - cell_x
	var scene: PackedScene = _mgr._catalog.get_scene(def_id)
	if scene == null:
		return false
	var building: Node = scene.instantiate()
	if building == null or not building is Node2D:
		push_warning("[ConstructionManager] plan 物化场景实例化失败: %s" % def_id)
		return false
	var typed: Building = building as Building
	# def 宽（32px 轨美术原生格数）→ plan 宽（实际占格）统一缩放：障碍/交互区/
	# 工位整体随缩；外部视觉已关（视觉壳），缩放只对齐玩法几何与卡脚印
	var def: Dictionary = _mgr._catalog.get_def(def_id)
	var def_width: int = int(def.get("width", width)) if not def.is_empty() else width
	var scale_factor: float = float(width) / float(def_width) if def_width > 0 else 1.0
	(building as Node2D).scale = Vector2(scale_factor, scale_factor)
	if typed != null:
		typed.def_id = def_id
		typed.cell_x = cell_x
		typed.width = width
		# 城市既有建筑：3D 卡永在，拆实体=视觉与玩法失联 → 不可拆
		typed.is_terrain = true
		if not def.is_empty() and typed.has_method("apply_building_def"):
			typed.apply_building_def(def)
		# plan 物化标记：存档侧据此跳过（plan 确定性重生成，不归 DB 管）
		typed.set_meta("plan_generated", true)
		var iid := str((entry as Dictionary).get("instance_id", ""))
		if not iid.is_empty():
			typed.set_meta(INSTANCE_META, iid)
	host.add_child(building)
	if typed != null:
		typed.set_visual_shell_only(true)
		if typed.has_method("set_map_reference"):
			typed.set_map_reference(map)
	var baseline: float = float(map.call("get_plan_baseline_y", float((entry as Dictionary).get("z", 0.6)))) \
			if map.has_method("get_plan_baseline_y") else 0.0
	var world_x: float = (center - plan_cells * 0.5) * CELL_PX
	var cbl: float = typed.get_collision_bottom_local() if typed != null else 0.0
	(building as Node2D).global_position = Vector2(world_x, baseline - cbl * scale_factor)
	if typed != null:
		typed.set_state(Building.State.OPERATIONAL)
	# 占用（含 blocked 态格——封锁本就来自同一建筑的 3D 卡带）
	if grid != null and grid.has_method("occupy_force"):
		grid.occupy_force(cell_x, width, building)
	# 注册进管理表（get_nearest_warehouse/编号查询等玩法链消费）
	var building_id := "%04d" % _mgr._next_building_id
	_mgr._next_building_id += 1
	building.set_meta("building_id", building_id)
	_mgr._buildings[building_id] = building
	_mgr._building_to_id[building] = building_id
	_mgr._on_buildings_changed()
	return true
