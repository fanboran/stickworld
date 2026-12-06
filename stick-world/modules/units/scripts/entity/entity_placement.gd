extends RefCounted
## 实体落位域（StickmanEntity 子域）：地面约束/地图引用注入、物理障碍查询、脱困。
##
## 状态字段全部留宿主（ground_y/ground_bottom/map_left/map_right/
## _ground_constraints_origin_space/_map_ref/_map_has_query/_map_has_terrain_mult），
## 本助手持宿主回引，经 _host 访问；宿主保留同名公共 API 转发壳（外部 duck-typing
## 直调 set_ground_constraints / set_map_reference / is_position_blocked / escape_stuck）。

var _host = null


func _init(host) -> void:
	_host = host


## 由 MapInstance.spawn_entity 调用，注入地面约束参数（§7.1.1）
func set_ground_constraints(p_ground_y: float, p_ground_bottom: float,
		p_map_left: float, p_map_right: float, p_origin_space: bool = false) -> void:
	_host.ground_y = p_ground_y
	_host.ground_bottom = p_ground_bottom
	_host.map_left = p_map_left
	_host.map_right = p_map_right
	# 口径翻转时重摆物理脚印：注入发生在 add_child 之后（_ready 已跑过，
	# Collider 当时按默认 2D 口径摆）——origin 空间须把箱挪回脚线
	var flag_changed: bool = _host._ground_constraints_origin_space != p_origin_space
	_host._ground_constraints_origin_space = p_origin_space
	if flag_changed:
		_host._apply_scale()


## 由 MapInstance.spawn_entity 调用，注入地图引用（供通行障碍查询，§7.1.2）
func set_map_reference(p_map: Node2D) -> void:
	_host._map_ref = p_map
	# 方法存在性随注入的地图而定 → 注入时查一次记布尔，免每物理帧 has_method 反射
	_host._map_has_query = p_map != null and p_map.has_method("query_neighbors")
	_host._map_has_terrain_mult = p_map != null and p_map.has_method("get_move_speed_mult_at_x")


## 物理查询：实体的 Collider 形状位于 pos 时是否与任何物理体（建筑/工地障碍/其他实体）碰撞。
## 排除自身（否则查询自己的位置永远命中自己）。用于脱困采样判定与测试。
func is_position_blocked(pos: Vector2) -> bool:
	var col := _host.get_node_or_null("Collider") as CollisionShape2D
	if col == null or col.shape == null:
		return false
	var space: PhysicsDirectSpaceState2D = _host.get_world_2d().direct_space_state
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = col.shape
	query.collision_mask = _host.collision_mask
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [_host.get_rid()]
	query.transform = Transform2D(0.0, pos)
	return not space.intersect_shape(query, 1).is_empty()


## 脱离卡死（H 键 / HUD 脱困按钮）：随机传送到附近空旷地带。
## 以当前位置为中心，半径 200px 起随机采样（每圈 24 次），用物理查询
## 判定空旷（is_position_blocked）；逐级扩大到 3200px；仍找不到则沿左右
## 线性扫描最近空旷点；兜底回地图中心。只动 X（Y 由地面约束管理）。
func escape_stuck() -> void:
	var map_ref: Node = _host._map_ref
	if map_ref == null or not is_instance_valid(map_ref):
		return
	var world_left: float = float(map_ref.map_left) if "map_left" in map_ref else -100000.0
	var world_right: float = float(map_ref.map_right) if "map_right" in map_ref else 100000.0
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var radius: float = 200.0
	var found: bool = false
	while radius <= 3200.0 and not found:
		for attempt in range(24):
			var probe_x: float = _host.global_position.x + rng.randf_range(-radius, radius)
			probe_x = clampf(probe_x, world_left + 50.0, world_right - 50.0)
			if not is_position_blocked(Vector2(probe_x, _host.global_position.y)):
				_host.global_position.x = probe_x
				found = true
				break
		radius *= 2.0
	# 随机采样未命中（密集建筑区）：沿左右线性扫描最近的空旷点
	if not found:
		for step in range(20, 4001, 20):
			for s in [-1.0, 1.0]:
				var probe_x: float = _host.global_position.x + s * step
				probe_x = clampf(probe_x, _host.map_left + 50.0, _host.map_right - 50.0)
				if not is_position_blocked(Vector2(probe_x, _host.global_position.y)):
					_host.global_position.x = probe_x
					found = true
					break
			if found:
				break
	if not found:
		_host.global_position.x = (_host.map_left + _host.map_right) * 0.5
