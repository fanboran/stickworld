extends RefCounted
## hd2d_relayout.gd —— HD-2D 布局图运行期重建的宿主侧收口域（hd2d_street_map 职责拆分）。
##
## 为什么存在：3D 街景按新布局重搭后（hd2d_world.relayout），宿主侧一切**由布局 / 边界
## 推导**出来的东西都停在旧状态，画面与 2D 宿主对不上——
##   墙外移了而 2D 碰撞墙还在旧墙线（玩家被空气墙挡住）｜城门传送带与弹窗触发带留在
##   城内（村民在街心被瞬移）｜出口触发器不在新边界上｜实体与相机的可行走范围没扩
##   （走不进新长出来的一段）｜新楼的占地没封锁（玩家把楼盖进烘卡里）｜新楼正好长在
##   站着的人身上（人留在楼里）｜并进城内的野地树还立着、还采得到。
## apply() 一次收完。相机与小地图的边界不在本图手上（GameRoot 持有），由
## Hd2dStreetMap.city_relayouted 信号交 GameRoot 收。
##
## 只动「上一次由布局立出来的」东西：节点按固定名找到旧的换掉；占地封锁记下上次封的
## 格、只解这些（别人的封锁不碰）；野地只清新墙线以内的。
##
## 约定：_map = 宿主地图（Hd2dMapBase）回引，_init 注入（同 hd2d_gate_portals 的姿势）。

var _map: Hd2dMapBase   # 宿主地图回引（同模块 class_name 直标）

## 上次 apply 封锁的格（cell_x）：下次先解封这些再按新布局封——不用 clear_blockage
## 整表清，那会连带撤掉别的系统打的封锁
var _blocked_cells: Array = []


func _init(map: Hd2dMapBase) -> void:
	_map = map


## 街景重建后收口（顺序：先定边界，后面每一步都读新边界 / 新墙线）
func apply() -> void:
	var hd: Node3D = _map._hd
	if hd == null or not is_instance_valid(hd):
		return
	_map._apply_hd_bounds()
	_swap("HD2DSolids", func() -> void: _map._build_solid_bodies(hd))
	_evict_from_buildings(hd)
	_swap("GatePortals", func() -> void: _map._build_gate_portals())
	_swap("ChunkTriggers", func() -> void: _map._build_exit_triggers())
	_refresh_entity_bounds()
	_reblock_built_up()
	_clear_wilderness(hd)
	_map._derive_building_baseline()


## 新楼的楼基带里正好站着人（街上闲逛的村民 / 玩家）：碰撞恢复要等下一次 move_and_slide，
## 站定不动的人会一直留在楼里——直接挪到楼基带下沿外的行走带（x 不动；与城门传送带
## 同一种直接改 global_position 的做法）。实心表前 n 项 = 楼基带（同 _build_solid_bodies）
func _evict_from_buildings(hd: Node3D) -> void:
	if not hd.has_method("get_solid_rects"):
		return
	var n: int = (hd.call("get_building_rects") as Array).size()
	var i := 0
	for r: Variant in hd.call("get_solid_rects"):
		if i >= n:
			break
		i += 1
		var x0: float = float(r[0]) * _map.CELL_PX
		var x1: float = float(r[1]) * _map.CELL_PX
		var y_top: float = float(r[2]) if r.size() > 2 else _map.walk_back_y
		var y_bot: float = float(r[3]) if r.size() > 3 else _map.walk_front_y
		for e: Variant in _map.get_entities():
			if e is Node2D and is_instance_valid(e):
				var body := e as Node2D
				var p := body.global_position
				if p.x > x0 and p.x < x1 and p.y > y_top - 40.0 and p.y < y_bot:
					body.global_position.y = minf(y_bot + 6.0, _map.get_ground_bottom())


## 换掉宿主下一个固定名的节点并重建：立即 free——relayout 当帧就要有新碰撞墙，
## queue_free 会让新旧碰撞墙并存一帧
func _swap(node_name: String, rebuild: Callable) -> void:
	var old: Node = _map.get_node_or_null(NodePath(node_name))
	if old != null:
		_map.remove_child(old)
		old.free()
	rebuild.call()


## 已在场实体的行走约束跟着新边界走（出生时注入的 map_left/right 是旧值）
func _refresh_entity_bounds() -> void:
	for e: Variant in _map.get_entities():
		if e != null and is_instance_valid(e) and e.has_method("set_ground_constraints"):
			e.set_ground_constraints(_map.ground_y, _map.ground_bottom, _map.map_left,
					_map.map_right, _map._origin_space_walk_band())


## 占地网格：范围扩到新边界；解掉上次封的格，再按新布局封一遍（前排楼卡带 + 城墙带）
func _reblock_built_up() -> void:
	var grid: Node = _map.placement_grid
	if grid == null:
		return
	var left_cell := floori(_map.map_left / _map.CELL_PX) - 2
	var right_cell := ceili(_map.map_right / _map.CELL_PX) + 2
	grid.expand_range(left_cell, right_cell - left_cell)
	for c: Variant in _blocked_cells:
		grid.set_blocked(int(c), false)
	var before: Dictionary = {}
	for c: int in range(left_cell, right_cell + 1):
		before[c] = grid.is_blocked(c)
	_map._block_built_up_cells()
	_blocked_cells = []
	for c: int in range(left_cell, right_cell + 1):
		if grid.is_blocked(c) and not bool(before[c]):
			_blocked_cells.append(c)


## 并进城内的野地清场：新墙线以内的资源点连同其自然物卡一并清掉（城内不留可采的
## 树 / 矿，也不让树立在新楼里）。采集 AI 对目标中途失效已有重寻位（behavior_harvest）
func _clear_wilderness(hd: Node3D) -> void:
	var wall_px: float = _map.get_wall_px()
	if wall_px <= 0.0:
		return
	if hd.has_method("free_nature_cards_inside"):
		hd.call("free_nature_cards_inside", wall_px)
	var layer: Node2D = _map.decoration_layer
	if layer == null or not is_instance_valid(layer):
		return
	for n: Node in layer.get_children():
		if n is Node2D and absf((n as Node2D).position.x) < wall_px:
			n.free()
