class_name BattleSim
extends RefCounted
## D 刀：数据化批模拟内核 —— 参战 AI 单位的模拟状态离开场景树，进 SoA 扁平数组，
## 系统以紧凑循环批量推进；场景树里的 StickmanEntity 降级为渲染/受击代理。
##
## 详见 docs/项目/交接/战斗规模化30fps.md §十（整体迁移版设计）。
##
## 迁移范围（96v96 每刻的绝对大头）：
##   - 移动积分 + 固体阻挡 + 边界 clamp（替代 move_and_slide：逐轴 AABB 钳边，
##     单位=固体互不位移——SWL 同款语义，翻译档 §7.1.2；转向力椭球只弯折
##     意图不挪位置）
##   - 群体分离转向力（separation_push_ellipse：每刻一次网格重建 + 内联邻域
##     循环，普通 Array 引用语义——PackedArray 存容器是值拷贝）
##   - 击退冲量衰减
##   - 武器冷却推进 + 命中帧（strike）计时 + 远程放箭计时（替代 192 个
##     WeaponMount._physics_process 与 rig 动画位置轮询——sim 是时序权威，
##     渲染侧攻击动画只是观感）
## 不迁移（保持 Node 侧）：
##   - AI 决策/行为状态机（低频决策，行为库与实体深度耦合）
##   - DamagePipeline / 箭矢弹道 / 状态效果 / 存血量（低频事件链，
##     HealthComponent 仍是血量权威）
##   - 接管单位（玩家交互链不动，不注册 sim）
##
## 教训落实（§十 重开必读）：
##   - 整链一次切换（移动+分离+冷却+命中同批循环），A/B 开关保底回退
##   - 邻域遍历内联循环，禁止 Callable 回调
##   - 网格 cell 用普通 Array（引用语义）
##   - SoA 用 PackedFloat32Array/PackedInt32Array；需要引用语义的（实体表/
##     strike 表/网格 cell）用普通 Array/Dictionary

## 分离检测半径：与实体链同源（formation 模块单一真相源——批模拟不再抄副本）
## 椭圆双轴口径（创始人 2026-09-30 观感裁决）：横向 X / 纵深 Y（竖长卡纵深加大），
## 判定已椭圆化；网格扫描用外接圆半径（两轴取大）不漏人。
## 批模拟只在战斗里跑 → 直接取**战斗域超级大档**（2026-10-14 创始人裁决
## 「垂直碰撞开到超级大」，口径见 formation_spacing.gd 战斗域段）
const _FormationAPI := preload("res://modules/formation/api.gd")
const SEPARATION_RADIUS: float = _FormationAPI.SEPARATION_RADIUS_X_BATTLE
const SEPARATION_RADIUS_X: float = _FormationAPI.SEPARATION_RADIUS_X_BATTLE
const SEPARATION_RADIUS_Y: float = _FormationAPI.SEPARATION_RADIUS_Y_BATTLE
const SEPARATION_SCAN_RADIUS: float = maxf(SEPARATION_RADIUS_X, SEPARATION_RADIUS_Y)
## 固体碰撞箱半宽/半深（px，SWL 真值直译，翻译档 §7.1.2）：x 半宽 20 = 身体箱
## 0.75u×52/2（序列化 boxCollider2d 宽 0.675~0.747u，取整十）；y 半深 24 = 机动
## 间隙口径——SWL 战斗本质一维（x 接敌纵深，ROW_GAP 0.9u 是行间 x 距），y 无
## 真值语义；本仓 y = 战线纵深轴，半深取 SWL 行距换算量级（0.9u×52/2≈23），
## 相邻行 100px 列距下出生零重叠、|Δy|>48 可相互穿过（不掉进 1D 拥堵）。
## 语义（裁决#40b）：单位=固体，任何单位不被其他单位位移——SWL PushApart 基类
## 本就是空方法（唯一 override 只有弓手"被挤后自己退 0.35u"），移动方撞他人
## 箱体贴边停/滑动（逐轴钳到箱边界，y 轴独立 = 天然滑动）。
const SOLID_HALF_W: float = 20.0
const SOLID_HALF_H: float = 24.0
## 击退衰减（与 stickman_entity.KNOCKBACK_DECAY 成对同值，2026-10-05 统一为
## sim 链标定值 700；批1 双链契约测试落地后退役成对常量）
const KNOCKBACK_DECAY: float = 700.0
## 空间网格 cell（与 map_base.GRID_CELL 同值）
const GRID_CELL: float = 64.0

# ─────────────────────────────── SoA 数据 ────────────────────────────────
## 位置（权威；每刻积分后写回实体）
var pos_x := PackedFloat32Array()
var pos_y := PackedFloat32Array()
## AI 意图速度（px/s，实体侧 ai_move/加速曲线算好后写入；0=停）
var intent_x := PackedFloat32Array()
var intent_y := PackedFloat32Array()
## 击退冲量速度（px/s，随刻线性衰减）
var kb_x := PackedFloat32Array()
var kb_y := PackedFloat32Array()
## 阵营（0=未参战不注册；1/2=参战）
var faction := PackedInt32Array()
## 武器冷却剩余（s）
var cooldown := PackedFloat32Array()
## foot_offset（Y clamp 用，脚部参考系对齐旧链 global_position.y 语义）
var foot_off := PackedFloat32Array()
## 待结算近战 strike 槽下标（-1=无）；对应 _strikes 引用表
var strike_slot := PackedInt32Array()
## strike 已推进时长（s，发起后累计——含动画起播宽限语义）
var strike_elapsed := PackedFloat32Array()
## 待结算远程放箭计时（-1=无）：到点触发 _strikes 槽里的远程结算
var ranged_timer := PackedFloat32Array()

# ─────────────────────────────── 引用表（普通 Array/Dictionary）───────────────────────────────
## sid → StickmanEntity（引用语义；死亡淡出 queue_free 后由 unregister 清理）
var entities: Array = []
## 近战/远程待结算槽（sim 登记时打包武器参数，crossing 时回调 WeaponMount 结算）
## 元素：null（空槽）或 Dictionary（见 register_strike / register_ranged）
var _strikes: Array = []
var _free_slots: Array = []
## 空间网格：cell key → Array[int]（sid 列表，普通 Array 引用语义）
var _grid: Dictionary = {}
## 网格键编码：int 键替代 Vector2i（逐格构造+哈希是分离/阻挡扫描热环成本；
## (cx+4096)*8192 + (cy+4096)，|格坐标|<4096 无碰撞）
const _CELL_KEY_OFFSET: int = 4096
const _CELL_KEY_STRIDE: int = 8192
## 边界（由 BattleInstance.setup_sim 从 map 注入；Y 语义与旧链一致：
## 实体 y ∈ [ground_y - foot_offset, ground_bottom - foot_offset]）
var map_left: float = 0.0
var map_right: float = 8192.0
var ground_y: float = 450.0
var ground_bottom: float = 882.0
## 是否启用（A/B 开关；BattleInstance 构造时决定，运行期不变）
var enabled: bool = true


## A/B 开关唯一裁决点：环境变量 STICK_BATTLE_SIM 优先（"0"=关/其余=开），
## 未设置时读 ProjectSettings sim/battle_sim（默认开）。
static func is_enabled() -> bool:
	var env := OS.get_environment("STICK_BATTLE_SIM")
	if not env.is_empty():
		return env != "0"
	return bool(ProjectSettings.get_setting("sim/battle_sim", true))


## 注入战场边界（BattleInstance.setup_sim 调用，值来自 map）
func set_bounds(p_left: float, p_right: float, p_gy: float, p_gb: float) -> void:
	map_left = p_left
	map_right = p_right
	ground_y = p_gy
	ground_bottom = p_gb


## 注册参战单位，返回 sid（<0 = 注册失败）。
## 接管单位不进 sim（玩家交互链不动）；注册即接管移动/冷却/命中时序。
func register_unit(unit: Node, p_faction: int) -> int:
	if unit == null or not is_instance_valid(unit):
		return -1
	if unit.has_method("is_user_controlled") and unit.is_user_controlled():
		return -1
	var sid: int = entities.size()
	entities.append(unit)
	pos_x.append(unit.global_position.x)
	pos_y.append(unit.global_position.y)
	intent_x.append(0.0)
	intent_y.append(0.0)
	kb_x.append(0.0)
	kb_y.append(0.0)
	faction.append(p_faction)
	cooldown.append(0.0)
	var fo: float = float(unit.get("foot_offset")) if "foot_offset" in unit else 45.0
	foot_off.append(fo)
	strike_slot.append(-1)
	strike_elapsed.append(0.0)
	ranged_timer.append(-1.0)
	_strikes.append(null)
	unit.set_meta("battle_sim_sid", sid)
	return sid


## 注销（尸体淡出 queue_free 的 _exit_tree 路径 / 战斗结束清场）。
## SoA 不做紧凑收缩（战斗时长内注销量有限，墓位零成本）；entity 引用置 null，
## 批循环跳过 null 与 freed。
func unregister_unit(unit: Node) -> void:
	if unit == null or not unit.has_meta("battle_sim_sid"):
		return
	var sid: int = int(unit.get_meta("battle_sim_sid"))
	unit.remove_meta("battle_sim_sid")
	if sid < 0 or sid >= entities.size():
		return
	_drop_strike(sid)
	entities[sid] = null


func _drop_strike(sid: int) -> void:
	var slot: int = strike_slot[sid]
	if slot >= 0 and slot < _strikes.size() and _strikes[slot] != null:
		var info: Dictionary = _strikes[slot]
		if int(info.get("owner_sid", -1)) == sid:
			_strikes[slot] = null
			_free_slots.append(slot)
	strike_slot[sid] = -1
	ranged_timer[sid] = -1.0


# ─────────────────────────────── 意图 / 击退 / 冷却 API ────────────────────────────────

## AI 意图速度写入（实体侧 _apply_movement 算好总速度后调用）。
func set_intent(sid: int, vel: Vector2) -> void:
	intent_x[sid] = vel.x
	intent_y[sid] = vel.y


## 击退冲量注入（受击方向 × 力度；实体 apply_hit_reaction 的 sim 转发）。
func add_knockback(sid: int, vel: Vector2) -> void:
	kb_x[sid] = vel.x
	kb_y[sid] = vel.y


## 读当前位置（AI/武器 sim 模式距离判定用）
func get_pos(sid: int) -> Vector2:
	return Vector2(pos_x[sid], pos_y[sid])


## 冷却读写（WeaponMount sim 模式的冷却真相源）
func get_cooldown(sid: int) -> float:
	return cooldown[sid]


func set_cooldown(sid: int, t: float) -> void:
	cooldown[sid] = t


## 邻域查询：返回半径内存活邻居 sid（PackedInt32Array，含死者过滤——
## 死者不再参与推挤/感知）。AI 侧分离/威胁计数消费；无 Callable，一次分配。
func query_neighbor_ids(pos: Vector2, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var min_cx := floori((pos.x - radius) / GRID_CELL)
	var max_cx := floori((pos.x + radius) / GRID_CELL)
	var min_cy := floori((pos.y - radius) / GRID_CELL)
	var max_cy := floori((pos.y + radius) / GRID_CELL)
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get((cx + _CELL_KEY_OFFSET) * _CELL_KEY_STRIDE + cy + _CELL_KEY_OFFSET)
			if cell == null:
				continue
			for sid_v: int in cell:
				var sid: int = sid_v
				if not _sid_alive(sid):
					continue
				var dx: float = pos_x[sid] - pos.x
				if dx > radius or dx < -radius:
					continue
				var dy: float = pos_y[sid] - pos.y
				if dy > radius or dy < -radius:
					continue
				if dx * dx + dy * dy > radius * radius:
					continue
				out.append(sid)
	return out


## 分离软引导推力（旧链 entity_motion.gd _apply_separation 的 sim 版）：
## 半径内存活邻居的归一化反向权重和（1 - dist/radius 线性），循环内联在本方法——
## 替代旧链逐邻居 Node 遍历与中间数组分配。
func separation_push(sid: int, radius: float) -> Vector2:
	var px: float = pos_x[sid]
	var py: float = pos_y[sid]
	var total_x: float = 0.0
	var total_y: float = 0.0
	var radius_sq: float = radius * radius
	var min_cx := floori((px - radius) / GRID_CELL)
	var max_cx := floori((px + radius) / GRID_CELL)
	var min_cy := floori((py - radius) / GRID_CELL)
	var max_cy := floori((py + radius) / GRID_CELL)
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get((cx + _CELL_KEY_OFFSET) * _CELL_KEY_STRIDE + cy + _CELL_KEY_OFFSET)
			if cell == null:
				continue
			for oid_v: int in cell:
				var oid: int = oid_v
				if oid == sid or not _sid_alive(oid):
					continue
				var dx: float = px - pos_x[oid]
				var dy: float = py - pos_y[oid]
				var d_sq: float = dx * dx + dy * dy
				if d_sq >= radius_sq or d_sq <= 0.0:
					continue
				var dist: float = sqrt(d_sq)
				var w: float = 1.0 - dist / radius
				total_x += dx / dist * w
				total_y += dy / dist * w
	return Vector2(total_x, total_y)


## 椭圆分离推力查询（X/Y 双轴口径，实体链 _apply_separation 的 sim 消费端）：
## 邻域扫描用外接圆半径，逐对判定走椭圆归一距离（<1 过近，权重 1-ed）。
## 规模化批行收窄：椭球横轴 56px ≪ 外接圆 220px——按行取椭圆在 x 轴的
## 半宽 span_x = rx*sqrt(1-(dy/ry)^2)，整行完全落在椭球外的格直接跳过
##（逐对判定条件不变 = 结果与全扫逐位一致；49 格探查压到 ~16 格）
func separation_push_ellipse(sid: int) -> Vector2:
	var px: float = pos_x[sid]
	var py: float = pos_y[sid]
	var total_x: float = 0.0
	var total_y: float = 0.0
	var rx: float = SEPARATION_RADIUS_X
	var inv_rx: float = 1.0 / rx
	var inv_ry: float = 1.0 / SEPARATION_RADIUS_Y
	var min_cy := floori((py - SEPARATION_RADIUS_Y) / GRID_CELL)
	var max_cy := floori((py + SEPARATION_RADIUS_Y) / GRID_CELL)
	var row_half := GRID_CELL * 0.5
	for cy in range(min_cy, max_cy + 1):
		# 本行带到 py 的最近 |dy|（行带内可能出现的最小 |dy|）：椭球在该行
		# 最远伸到 px ± rx*sqrt(1-(dy_near/ry)^2)——按最大伸展取格（保守
		# 超集，不漏候选）；行带最近边已超椭球 → 整行无候选可过判定
		var row_center := float(cy) * GRID_CELL + row_half
		var dy_near: float = maxf(0.0, absf(row_center - py) - row_half)
		if dy_near >= SEPARATION_RADIUS_Y:
			continue
		var q := 1.0 - (dy_near / SEPARATION_RADIUS_Y) * (dy_near / SEPARATION_RADIUS_Y)
		var span_x: float = rx * sqrt(q)
		var min_cx := floori((px - span_x) / GRID_CELL)
		var max_cx := floori((px + span_x) / GRID_CELL)
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get((cx + _CELL_KEY_OFFSET) * _CELL_KEY_STRIDE + cy + _CELL_KEY_OFFSET)
			if cell == null:
				continue
			for oid_v: int in cell:
				var oid: int = oid_v
				if oid == sid or not _sid_alive(oid):
					continue
				var dx: float = px - pos_x[oid]
				var dy: float = py - pos_y[oid]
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


## 读邻居阵营（批量感知用）
func get_faction(sid: int) -> int:
	return faction[sid]


## sid 活性检查（引用存在且有效且未死；异常释放路径的防御）
func _sid_alive(sid: int) -> bool:
	var e: Node = entities[sid]
	if e == null or not is_instance_valid(e):
		return false
	return not e.is_dead()


# ─────────────────────────────── 攻击登记 ────────────────────────────────

## 登记近战 strike（WeaponMount.perform_attack sim 分支调用）。
## 结算时回调 weapon.sim_strike_now()（复用旧结算链：AOE/hitstop）。
## hit_time 由登记方解析为绝对秒（Hit 事件真值；无事件数据时按动画时长 ×
## fallback 比例换算）——sim 无动画进度概念，只收绝对秒。
func register_strike(sid: int, weapon: Node, hit_time: float) -> void:
	_drop_strike(sid)
	var slot: int = _alloc_slot()
	_strikes[slot] = {
		"owner_sid": sid,
		"weapon": weapon,
		"hit_time": hit_time,
		"kind": "melee",
	}
	strike_slot[sid] = slot
	strike_elapsed[sid] = 0.0


## 登记远程延迟结算（弓放箭 / 杖施法）：delay 到点回调 weapon.sim_fire_now()。
func register_ranged(sid: int, weapon: Node, target: Node, delay: float) -> void:
	_drop_strike(sid)
	var slot: int = _alloc_slot()
	_strikes[slot] = {
		"owner_sid": sid,
		"weapon": weapon,
		"target": target,
		"kind": "ranged",
	}
	strike_slot[sid] = slot
	ranged_timer[sid] = delay


func _alloc_slot() -> int:
	if not _free_slots.is_empty():
		return _free_slots.pop_back()
	_strikes.append(null)
	return _strikes.size() - 1


# ─────────────────────────────── 批循环 ────────────────────────────────

## 系统顺序契约（确定性模拟核心 P0，docs/技术/架构/场景与战斗/确定性模拟核心.md）：
## 顺序是确定性的一部分——同类事件同一刻的结算顺序改变，回放/复现即漂移。
## 新系统只允许**追加到既有系统之间有明确语义理由的位置**并同步更新本表。
## 现表：①网格重建（固体阻挡+转向力共用） → ②移动积分（固体阻挡+击退+边界）
## → ③武器冷却/strike → ④写回渲染代理。P1 找目标/命中事件、P3 编队将插入：
## 目标 → 编队 → 积分 → 命中结算 → 写回（对齐 SW3 FindTargetAi → Movement/Formation
## → MeleeAttack 的系统序）。旧①「分离互推」随固体碰撞语义退役（裁决#40b：
## 任何单位不被其他单位位移——SWL PushApart 基类本为空方法，翻译档 §7.1.2）。
## 每物理刻推进（BattleInstance._physics_process 开头调用）。
func tick(delta: float) -> void:
	var n: int = entities.size()
	if n == 0:
		return
	_rebuild_grid()
	_tick_motion(delta)
	_tick_weapon(delta)
	_write_back(n)


## 空间网格重建（每刻，O(n) 分桶）：固体阻挡与 separation_push_ellipse 转向力
## 共用同一快照——同刻内位置一致，回放确定性不受遍历序影响（桶内 sid 升序）。
func _rebuild_grid() -> void:
	_grid.clear()
	var n: int = entities.size()
	for sid in n:
		if not _sid_alive(sid):
			continue
		var key := (floori(pos_x[sid] / GRID_CELL) + _CELL_KEY_OFFSET) * _CELL_KEY_STRIDE 				+ floori(pos_y[sid] / GRID_CELL) + _CELL_KEY_OFFSET
		var cell: Variant = _grid.get(key)
		if cell == null:
			cell = []
			_grid[key] = cell
		cell.append(sid)


## 固体阻挡（裁决#40b，SWL 真值语义翻译档 §7.1.2）：移动方 x 轴试走后查网格
## 邻居，与任一存活邻居的固体箱重叠即钳回箱边界（贴边停）；y 轴独立同法——
## 两轴分别钳 = 沿箱边自然滑动。被挡者零位移（没有对称互推：SWL PushApart
## 基类为空，站定单位从不被他人搬运）。网格快照是本刻重建值，帧内位移由
## 扫描半径 ±2 cell 覆盖（箱 40×48 ≪ GRID_CELL 64）。
func _clip_axis(sid: int, is_x: bool, delta: float, vx: float, vy: float) -> void:
	var move: float = (vx if is_x else vy) * delta
	if move == 0.0:
		return
	var px: float = pos_x[sid]
	var py: float = pos_y[sid]
	var nx: float = px + (move if is_x else 0.0)
	var ny: float = py + (0.0 if is_x else move)
	var min_cx := floori((nx - SOLID_HALF_W * 2.0) / GRID_CELL)
	var max_cx := floori((nx + SOLID_HALF_W * 2.0) / GRID_CELL)
	var min_cy := floori((ny - SOLID_HALF_H * 2.0) / GRID_CELL)
	var max_cy := floori((ny + SOLID_HALF_H * 2.0) / GRID_CELL)
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var cell: Variant = _grid.get((cx + _CELL_KEY_OFFSET) * _CELL_KEY_STRIDE + cy + _CELL_KEY_OFFSET)
			if cell == null:
				continue
			for oid_v: int in cell:
				var oid: int = oid_v
				if oid == sid or not _sid_alive(oid):
					continue
				var ox: float = pos_x[oid]
				var oy: float = pos_y[oid]
				# AABB 对 AABB（全员同尺寸箱，半和 = 2×半宽/半深）
				if absf(nx - ox) >= SOLID_HALF_W * 2.0 or absf(ny - oy) >= SOLID_HALF_H * 2.0:
					continue
				if is_x:
					# 钳到对方箱边界（贴边停）；已在边界内侧时零位移防抖动
					if move > 0.0:
						nx = minf(nx, ox - SOLID_HALF_W * 2.0)
					else:
						nx = maxf(nx, ox + SOLID_HALF_W * 2.0)
				else:
					if move > 0.0:
						ny = minf(ny, oy - SOLID_HALF_H * 2.0)
					else:
						ny = maxf(ny, oy + SOLID_HALF_H * 2.0)
	pos_x[sid] = nx
	pos_y[sid] = ny


## 运动：意图+击退积分（逐轴固体阻挡）、击退衰减、边界 clamp。
func _tick_motion(delta: float) -> void:
	var n: int = entities.size()
	var decay: float = KNOCKBACK_DECAY * delta
	var y_min_off := ground_y
	var y_max_off := ground_bottom
	for sid in n:
		if not _sid_alive(sid):
			continue
		var vx: float = intent_x[sid] + kb_x[sid]
		var vy: float = intent_y[sid] + kb_y[sid]
		_clip_axis(sid, true, delta, vx, vy)
		_clip_axis(sid, false, delta, vx, vy)
		# 击退衰减（线性，旧链同语义）
		var kbx: float = kb_x[sid]
		var kby: float = kb_y[sid]
		if kbx != 0.0 or kby != 0.0:
			var k_len: float = sqrt(kbx * kbx + kby * kby)
			if k_len <= decay:
				kb_x[sid] = 0.0
				kb_y[sid] = 0.0
			else:
				var k: float = (k_len - decay) / k_len
				kb_x[sid] = kbx * k
				kb_y[sid] = kby * k
		# 边界 clamp（Y 以脚部参考系，X 旧链同语义）
		var fo: float = foot_off[sid]
		var py: float = pos_y[sid]
		var y_min: float = y_min_off - fo
		var y_max: float = y_max_off - fo
		if py < y_min:
			pos_y[sid] = y_min
		elif py > y_max:
			pos_y[sid] = y_max
		var px: float = pos_x[sid]
		if px < map_left:
			pos_x[sid] = map_left
		elif px > map_right:
			pos_x[sid] = map_right


## 武器：冷却推进 + 近战 strike 命中帧 crossing + 远程放箭到点。
## crossing 回调 WeaponMount.sim_strike_now()（结算链复用旧代码）。
func _tick_weapon(delta: float) -> void:
	var n: int = entities.size()
	for sid in n:
		if not _sid_alive(sid):
			continue
		var cd: float = cooldown[sid]
		if cd > 0.0:
			cooldown[sid] = cd - delta if cd > delta else 0.0
		var slot: int = strike_slot[sid]
		if slot < 0:
			continue
		var info: Dictionary = _strikes[slot]
		if info == null:
			strike_slot[sid] = -1
			continue
		var w: Node = info["weapon"]
		if w == null or not is_instance_valid(w):
			_strikes[slot] = null
			_free_slots.append(slot)
			strike_slot[sid] = -1
			ranged_timer[sid] = -1.0
			continue
		if info["kind"] == "ranged":
			var rt: float = ranged_timer[sid]
			if rt > 0.0:
				ranged_timer[sid] = rt - delta if rt > delta else 0.0
			if rt <= 0.0:
				# 到点：远程结算（放箭/施法），清槽
				strike_slot[sid] = -1
				ranged_timer[sid] = -1.0
				_strikes[slot] = null
				_free_slots.append(slot)
				w.sim_fire_now()
		else:
			var el: float = strike_elapsed[sid] + delta
			strike_elapsed[sid] = el
			if el >= float(info["hit_time"]):
				# 命中帧到点（sim 为时序权威；渲染侧攻击动画只是观感）
				strike_slot[sid] = -1
				_strikes[slot] = null
				_free_slots.append(slot)
				w.sim_strike_now()


## 批量写回渲染代理：位置 / velocity（箭矢预判消费）/ z_index。
func _write_back(n: int) -> void:
	for sid in n:
		var e: Node = entities[sid]
		if e == null or not is_instance_valid(e) or e.is_dead():
			continue
		var px: float = pos_x[sid]
		var py: float = pos_y[sid]
		e.global_position = Vector2(px, py)
		e.velocity = Vector2(intent_x[sid] + kb_x[sid], intent_y[sid] + kb_y[sid])
		var zi: int = int(py * 0.1)
		if zi != e.z_index:
			e.z_index = zi
