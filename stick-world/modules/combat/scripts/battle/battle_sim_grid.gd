extends RefCounted
## battle_sim_grid.gd —— BattleSim 空间网格/存活位图子域助手（规模化批拆出，
## 行数棘轮口径：battle_sim 宿主只留 SoA/积分/武器时序，网格探查与邻域查询归本文件）。
##
## 纪律：
## - 状态全部留在宿主（SoA：pos_x/pos_y/entities 等），本助手经 s 回引读取，
##   只持网格/存活位图自身状态（纯派生快照，跨刻重建）；
## - 宿主保留同名薄壳（_rebuild_grid/_sid_alive/query_neighbor_ids(_ellipse)/
##   separation_push_ellipse），外部消费点（entity_motion 的 sim 分离/让路 /
##   battle_sim 自身运动与武器推进）调用面一字不动；
## - 存活位图按物理帧快照（帧内死亡下一帧生效），与 map_base/battle_instance
##   的按帧存活缓存同口径。

## 网格 cell 边长（与 map_base.GRID_CELL 同值，px）
const GRID_CELL: float = 64.0
## 宿主 BattleSim 回引（SoA/实体表读取；禁类型标注防循环 preload）
var s = null
## 攻城障碍宿主（BattleInstance；null = 野战零开销——clip_axis 的 x 钳边查它）
var siege_host: Node = null

## cell key(Vector2i) → Array[int]（sid 列表，普通 Array 引用语义）
var _grid: Dictionary = {}
## 存活位图（每物理帧一次 is_dead 快照）：逐邻居存活检查从 Node 方法调用降为
## 数组索引——96v96 每刻数千次 is_dead() 反射曾是分离扫描最大固定成本
var _alive := PackedByteArray()
var _alive_frame: int = -1


func _init(host) -> void:
	s = host


# ─────────────────────────────── 网格重建 ────────────────────────────────

## 空间网格重建（每刻，O(n) 分桶）：固体阻挡与分离推力共用同一快照——同刻内
## 位置一致，回放确定性不受遍历序影响（桶内 sid 升序）。
func rebuild() -> void:
	_grid.clear()
	var n: int = s.entities.size()
	for sid in n:
		if not sid_alive(sid):
			continue
		var key := Vector2i(floori(s.pos_x[sid] / GRID_CELL),
				floori(s.pos_y[sid] / GRID_CELL))
		var cell: Variant = _grid.get(key)
		if cell == null:
			cell = []
			_grid[key] = cell
		cell.append(sid)


## 存活位图刷新（每物理帧一次 O(n)；帧内死亡下一帧生效）
func refresh_alive() -> void:
	var n: int = s.entities.size()
	_alive.resize(n)
	for sid in n:
		var e: Node = s.entities[sid]
		if e != null and is_instance_valid(e) and not e.is_dead():
			_alive[sid] = 1
		else:
			_alive[sid] = 0
	_alive_frame = Engine.get_physics_frames()


## 位图惰性对齐物理帧（sim.tick 之外的分离开销入口：实体 AI 拍在 tick 之后跑，
## 同帧直接用 tick 刷新的快照；跨帧则补刷）
func ensure_alive() -> void:
	if _alive_frame != Engine.get_physics_frames():
		refresh_alive()


## sid 活性检查（引用存在且有效且未死；异常释放路径的防御）
func sid_alive(sid: int) -> bool:
	if sid < 0 or sid >= _alive.size():
		return false
	return _alive[sid] == 1


# ─────────────────────────────── 邻域查询 ────────────────────────────────

## 邻域查询：返回半径内存活邻居 sid（PackedInt32Array，含死者过滤——
## 死者不再参与推挤/感知）。AI 侧分离/威胁计数消费；无 Callable，一次分配。
func query_neighbor_ids(pos: Vector2, radius: float) -> PackedInt32Array:
	ensure_alive()
	var out := PackedInt32Array()
	var min_c := Vector2i(floori((pos.x - radius) / GRID_CELL), floori((pos.y - radius) / GRID_CELL))
	var max_c := Vector2i(floori((pos.x + radius) / GRID_CELL), floori((pos.y + radius) / GRID_CELL))
	for cy in range(min_c.y, max_c.y + 1):
		for cx in range(min_c.x, max_c.x + 1):
			var cell: Variant = _grid.get(Vector2i(cx, cy))
			if cell == null:
				continue
			for sid_v: int in cell:
				var sid: int = sid_v
				if not sid_alive(sid):
					continue
				var dx: float = s.pos_x[sid] - pos.x
				if dx > radius or dx < -radius:
					continue
				var dy: float = s.pos_y[sid] - pos.y
				if dy > radius or dy < -radius:
					continue
				if dx * dx + dy * dy > radius * radius:
					continue
				out.append(sid)
	return out


## 椭圆邻域查询（让路扫描专用）：行收窄——扁椭圆（X 56 ≪ Y 220）按每格行
## 最近 |dy| 求该行的 x 半宽，外接圆 7×7≈49 格探查收窄到 ~15-20 格；返回
## 仍在椭圆内的存活邻居（逐对判定与 query_neighbor_ids + ed 过滤一致）。
func query_neighbor_ids_ellipse(pos: Vector2, rx: float, ry: float) -> PackedInt32Array:
	ensure_alive()
	var out := PackedInt32Array()
	var inv_rx: float = 1.0 / rx
	var inv_ry: float = 1.0 / ry
	var min_cy := floori((pos.y - ry) / GRID_CELL)
	var max_cy := floori((pos.y + ry) / GRID_CELL)
	for cy in range(min_cy, max_cy + 1):
		var row_lo: float = float(cy) * GRID_CELL
		var row_dy: float = 0.0
		if pos.y < row_lo:
			row_dy = row_lo - pos.y
		elif pos.y > row_lo + GRID_CELL:
			row_dy = pos.y - (row_lo + GRID_CELL)
		var k: float = 1.0 - (row_dy * inv_ry) * (row_dy * inv_ry)
		if k <= 0.0:
			continue
		var halfw: float = rx * sqrt(k)
		var min_cx := floori((pos.x - halfw) / GRID_CELL)
		var max_cx := floori((pos.x + halfw) / GRID_CELL)
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get(Vector2i(cx, cy))
			if cell == null:
				continue
			for sid_v: int in cell:
				var sid: int = sid_v
				if not sid_alive(sid):
					continue
				var dx: float = s.pos_x[sid] - pos.x
				var dy: float = s.pos_y[sid] - pos.y
				var ex: float = dx * inv_rx
				var ey: float = dy * inv_ry
				if ex * ex + ey * ey >= 1.0:
					continue
				out.append(sid)
	return out


# ─────────────────────────────── 固体阻挡 ────────────────────────────────

## 固体阻挡（裁决#40b，SWL 真值语义翻译档 §7.1.2）：移动方 x 轴试走后查网格
## 邻居，与任一存活邻居的固体箱重叠即钳回箱边界（贴边停）；y 轴独立同法——
## 两轴分别钳 = 沿箱边自然滑动。被挡者零位移（没有对称互推：SWL PushApart
## 基类为空，站定单位从不被他人搬运）。网格快照是本刻重建值，帧内位移由
## 扫描半径 ±2 cell 覆盖（箱 40×48 ≪ GRID_CELL 64）。
func clip_axis(sid: int, is_x: bool, delta: float, vx: float, vy: float) -> void:
	var move: float = (vx if is_x else vy) * delta
	if move == 0.0:
		return
	var half_w: float = s.SOLID_HALF_W
	var half_h: float = s.SOLID_HALF_H
	var px: float = s.pos_x[sid]
	var py: float = s.pos_y[sid]
	var nx: float = px + (move if is_x else 0.0)
	var ny: float = py + (0.0 if is_x else move)
	var min_cx := floori((nx - half_w * 2.0) / GRID_CELL)
	var max_cx := floori((nx + half_w * 2.0) / GRID_CELL)
	var min_cy := floori((ny - half_h * 2.0) / GRID_CELL)
	var max_cy := floori((ny + half_h * 2.0) / GRID_CELL)
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get(Vector2i(cx, cy))
			if cell == null:
				continue
			for oid_v: int in cell:
				var oid: int = oid_v
				if oid == sid or not sid_alive(oid):
					continue
				var ox: float = s.pos_x[oid]
				var oy: float = s.pos_y[oid]
				# AABB 对 AABB（全员同尺寸箱，半和 = 2×半宽/半深）
				if absf(nx - ox) >= half_w * 2.0 or absf(ny - oy) >= half_h * 2.0:
					continue
				if is_x:
					# 钳到对方箱边界（贴边停）；已在边界内侧时零位移防抖动
					if move > 0.0:
						nx = minf(nx, ox - half_w * 2.0)
					else:
						nx = maxf(nx, ox + half_w * 2.0)
				else:
					if move > 0.0:
						ny = minf(ny, oy - half_h * 2.0)
					else:
						ny = maxf(ny, oy + half_h * 2.0)
	# 攻城障碍钳边（攻城战：墙/门/房/行进中塔在 x 跨度上挡通行，只挡自身
	# 纵深带——传单位 y；云梯/攻城塔开攀登通道放行，同样只在通道自己的纵深
	# 带内；城门/墙段破坏后天然通道，判定在宿主子域）
	if is_x and siege_host != null and siege_host.has_method("get_siege"):
		var siege: Variant = siege_host.get_siege()
		if siege != null and siege.has_method("clamp_x"):
			nx = siege.clamp_x(px, nx, half_w, py)
	s.pos_x[sid] = nx
	s.pos_y[sid] = ny


# ─────────────────────────────── 分离推力 ────────────────────────────────
## 椭圆分离推力查询（X/Y 双轴口径，实体链 _apply_separation 的 sim 消费端）：
## 行收窄探查 + 逐对椭圆归一距离判定（<1 过近，权重 1-ed），返回归一反向权重和。
func separation_push_ellipse(sid: int) -> Vector2:
	ensure_alive()
	var px: float = s.pos_x[sid]
	var py: float = s.pos_y[sid]
	var total_x: float = 0.0
	var total_y: float = 0.0
	var rx: float = s.SEPARATION_RADIUS_X
	var ry: float = s.SEPARATION_RADIUS_Y
	var inv_rx: float = 1.0 / rx
	var inv_ry: float = 1.0 / ry
	var min_cy := floori((py - ry) / GRID_CELL)
	var max_cy := floori((py + ry) / GRID_CELL)
	for cy in range(min_cy, max_cy + 1):
		var row_lo: float = float(cy) * GRID_CELL
		var row_dy: float = 0.0
		if py < row_lo:
			row_dy = row_lo - py
		elif py > row_lo + GRID_CELL:
			row_dy = py - (row_lo + GRID_CELL)
		var k: float = 1.0 - (row_dy * inv_ry) * (row_dy * inv_ry)
		if k <= 0.0:
			continue
		var halfw: float = rx * sqrt(k)
		var min_cx := floori((px - halfw) / GRID_CELL)
		var max_cx := floori((px + halfw) / GRID_CELL)
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get(Vector2i(cx, cy))
			if cell == null:
				continue
			for oid_v: int in cell:
				var oid: int = oid_v
				if oid == sid or not sid_alive(oid):
					continue
				var dx: float = px - s.pos_x[oid]
				var dy: float = py - s.pos_y[oid]
				var d_sq: float = dx * dx + dy * dy
				if d_sq <= 0.0:
					continue
				var ex: float = dx * inv_rx
				var ey: float = dy * inv_ry
				var e_sq: float = ex * ex + ey * ey
				if e_sq >= 1.0:
					continue
				var dist: float = sqrt(d_sq)
				var w: float = 1.0 - sqrt(e_sq)
				total_x += dx / dist * w
				total_y += dy / dist * w
	return Vector2(total_x, total_y)
