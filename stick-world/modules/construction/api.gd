extends Node
## construction 模块公共接口契约
##
## 外部模块只能通过本文件定义的信号和方法与本模块交互。
## 禁止跨模块直接引用 construction 内部脚本的方法。
##
## 建设层 —— 负责建筑和奇观的建造、升级、拆除、修理。

# ===== 公共信号 =====

## 建筑建造完成
signal building_completed(building_id: String, region_id: String)

## 建筑已拆除
signal building_removed(building_id: String, region_id: String)

## 建筑受损
@warning_ignore("unused_signal")
signal building_damaged(building_id: String, damage_amount: float)

## 建筑升级完成
@warning_ignore("unused_signal")
signal building_upgraded(building_id: String, old_tier: int, new_tier: int)

## 建筑修理完成
@warning_ignore("unused_signal")
signal building_repaired(building_id: String)


# ===== 内部引用（在 setup 中绑定） =====

var _manager: ConstructionManager
var _is_initialized: bool = false


# ===== 初始化 =====

## 注入内部管理器引用（参数用 Node 避免 api 表面暴露内部类型，2026-08 审计收敛）
func setup(manager: Object) -> void:
	_manager = manager as ConstructionManager
	_is_initialized = true
	# 转发 manager 的完工/拆除/升级/修理信号为 api.gd 的公共信号
	if not manager.building_completed.is_connected(_on_building_completed):
		manager.building_completed.connect(_on_building_completed)
	if not manager.building_removed.is_connected(_on_building_removed):
		manager.building_removed.connect(_on_building_removed)
	if manager.has_signal("building_upgraded") and not manager.building_upgraded.is_connected(_on_building_upgraded):
		manager.building_upgraded.connect(_on_building_upgraded)
	if manager.has_signal("building_repaired") and not manager.building_repaired.is_connected(_on_building_repaired):
		manager.building_repaired.connect(_on_building_repaired)


# ─────────────────────────────── manager 信号转发 ────────────────────────────────

func _on_building_completed(building_id: String, region_id: String) -> void:
	building_completed.emit(building_id, region_id)


func _on_building_removed(building_id: String, region_id: String) -> void:
	building_removed.emit(building_id, region_id)


func _on_building_upgraded(building_id: String, old_level: int, new_level: int) -> void:
	building_upgraded.emit(building_id, old_level, new_level)


func _on_building_repaired(building_id: String) -> void:
	building_repaired.emit(building_id)


# ===== 建造 =====

## 开工建造
## [P] region_id 属于玩家控制区域, org_id 存在且标签=ENGINEERING
## [Q] 创建一个 Construction Project, building 状态=PLANNED
func start_construction(region_id: String, building_type: String, org_id: String) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.start_construction(region_id, building_type, org_id)


## 开工建造（指定位置 cell_x，可选 width 覆盖 def 宽度；baseline_y=落位深度 px，
## ≤0 时由地图按自身口径推导——建造菜单传鼠标点击深度，见 BuildMenu._placement_baseline）
func start_construction_at(region_id: String, building_type: String, cell_x: int, org_id: String = "", width: int = -1, baseline_y: float = -1.0) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.start_construction_at(region_id, building_type, cell_x, org_id, width, baseline_y)


## 直接生成 OPERATIONAL 状态建筑（绕过建造过程，用于初始建筑/仓库预置）。
## [P] def_id 已注册（get_registered_def_ids 包含它）
func spawn_operational_building(def_id: String, cell_x: int, width: int = 1, baseline_y: float = -1.0) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.spawn_operational_building(def_id, cell_x, width, baseline_y)


## 注入当前地图（供项目实例化建筑使用；地图切换时调用）
func set_map(map: Node2D) -> void:
	if _is_initialized:
		_manager.set_map(map)


## 布局运行期重建后的增量物化：把当前地图 CityGen plan 前排里新多出来的条目补成 Building
## 实体，已在场的对齐到新落位（主街按经济清单生长——楼建成一栋街上多一栋，实体随之）。
## GameRoot 在地图的 city_relayouted 信号里调。返回新物化的栋数。
func sync_plan_buildings() -> int:
	if not _is_initialized:
		return 0
	return _manager.sync_plan_buildings()


# ===== 工作委派 / 仓库查询（2026-08 收敛：AI 侧此前直调 manager 内部方法） =====

## 查询某工人当前派工的项目（无派工返回 null；build/haul 两族任务都绑定项目）
func get_worker_project(worker: Node) -> RefCounted:
	if not _is_initialized:
		return null
	return _manager.get_worker_project(worker)


## 尝试自动派工（Job 板认领：挑最近项目并按提示词定族，返回是否派工成功）。
## hint = {"can_build": bool, "can_haul": bool, "has_warehouse": bool}，
## 缺省两族皆可（与旧调用面兼容）。
func try_assign_worker(worker: Node, hint: Dictionary = {}) -> bool:
	if not _is_initialized:
		return false
	return _manager.try_assign_worker(worker, hint)


## 查询某工人当前持有的 Job 板任务（{kind: "build"/"haul", project}；未派工返回 {}）
func get_worker_job(worker: Node) -> Dictionary:
	if not _is_initialized:
		return {}
	return _manager.get_worker_job(worker)


## 持有任务的族别刷新（材料到货/耗尽在 build ↔ haul 间换向）。
## 返回刷新后的任务视图（无可领族/未持任务返回 {}）。
func refresh_worker_job(worker: Node, hint: Dictionary = {}) -> Dictionary:
	if not _is_initialized:
		return {}
	return _manager.refresh_worker_job(worker, hint)


## 查询距 pos 最近的仓库建筑（无则返回 null）
func get_nearest_warehouse(pos: Vector2) -> Node2D:
	if not _is_initialized:
		return null
	return _manager.get_nearest_warehouse(pos)


## 查询距 pos 最近的建造项目（无则返回 null）
func get_nearest_project(pos: Vector2) -> RefCounted:
	if not _is_initialized:
		return null
	return _manager.get_nearest_project(pos)


## 注册可派工工人（工人实体注入 construction 引用时调用；重复注册自动去重）
func register_worker(worker: Node) -> void:
	if not _is_initialized:
		return
	_manager.register_worker(worker)


## 取消注册工人（实体销毁时应调用，防止派工池悬垂引用）
func unregister_worker(worker: Node) -> void:
	if not _is_initialized:
		return
	_manager.unregister_worker(worker)


## 空闲工人名单（拷贝；招兵/人口统计消费，organization 域经本 api 查询）
func get_available_workers() -> Array:
	if not _is_initialized:
		return []
	return _manager.get_available_workers()


# ===== 查询 =====

## 查询地块内的所有建筑 ID
func get_buildings_in_region(region_id: String) -> Array[String]:
	if not _is_initialized:
		return []
	return _manager.get_buildings_in_region(region_id)


## 查询单个建筑的状态
func get_building_state(building_id: String) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.get_building_state(building_id)


## 建筑是否已解锁（奖励闭环消费端对外查询；未解锁类型 start_construction* 会拒建）。
## 未初始化环境返回 true（不阻断测试/工具直达）
func is_def_unlocked(def_id: String) -> bool:
	if not _is_initialized:
		return true
	return _manager.is_def_unlocked(def_id)


# ===== 升级 =====

## 升级建筑
## [P] building 状态=OPERATIONAL, 科技满足升级条件
## [Q] building 状态=UPGRADING
func upgrade_building(building_id: String) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.upgrade_building(building_id)


# ===== 拆除 =====

## 拆除建筑
## [Q] 资源部分回收, building 状态=DESTROYED
## 注意：building_removed 信号由 manager.demolish_building 内部 emit，
##       通过 setup() 注册的转发回调自动 emit api.gd.building_removed，这里不重复 emit。
func demolish_building(building_id: String) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.demolish_building(building_id)


# ===== 修理 =====

## 修理建筑
## [P] building 状态=DAMAGED
func repair_building(building_id: String, org_id: String) -> Dictionary:
	if not _is_initialized:
		return {"ok": false, "error": "模块未初始化"}
	return _manager.repair_building(building_id, org_id)


# ===== 存档对接（SaveHandler 经本契约调用，禁止直调内部 manager，2026-08-15 审计收敛）=====

## 保存建筑与建造项目到 DB（由 SaveHandler 在 EventBus.game_saving 回调中调用）
func save_to_db(db: Object, slot_id: int, map_id: String) -> void:
	if not _is_initialized:
		return
	_manager.save_to_db(db, slot_id, map_id)


## 从 DB 恢复建筑与建造项目（由 SaveHandler 在读档恢复流程中调用）
func load_from_db(db: Object, slot_id: int, map_id: String) -> void:
	if not _is_initialized:
		return
	_manager.load_from_db(db, slot_id, map_id)


## 读档后刷新城墙地形遮罩（manager 内部实现，经契约暴露给存档恢复流程）
func refresh_city_terrain_mask() -> void:
	if not _is_initialized:
		return
	_manager._update_city_terrain_mask()