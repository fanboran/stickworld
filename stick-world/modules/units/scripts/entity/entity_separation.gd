extends RefCounted
## entity_separation.gd —— 实体群体分离/让路子域（行数棘轮口径，从 entity_motion
## 拆出）。
##
## 职责：AI 移动方向的群体分离转向力（RTS soft-body separation 简化版）、
## 非战斗态友军让路横织（9k）。
## 位置互推已随固体碰撞语义退役（裁决#40b）——本文件只弯折移动意图/返回推力，
## 从不直接挪位置。
##
## 纪律：无自持实体状态，构造注入 entity 回引；分离扫描缓存（_sep_cache/
## _yield_cache/_yield_on）按实体 AI 决策拍刷新，拍间复用（96v96 性能口径）。
## 让路开关读战斗实例（战斗期由分离椭圆对推开，不织行——裁决#32）。

const _FormationAPI := preload("res://modules/formation/api.gd")
## 椭圆分离双轴（纵半径 = 前排间距量级；单一真相源 formation_spacing）
const SEPARATION_RADIUS_X: float = _FormationAPI.SEPARATION_RADIUS_X
const SEPARATION_RADIUS_Y: float = _FormationAPI.SEPARATION_RADIUS_Y
## 分离推力系数（叠加到 AI 移动方向）
const SEPARATION_FORCE: float = 1.6
## 让路触发门槛：友军相对移动意图方向的前向点积 ≥ 此值才算"挡在去路上"（9k）
const YIELD_AHEAD_DOT: float = 0.35
## 让路横向绕行强度上限（叠加进移动方向的垂直分量权重；0.9 ≈ 最大偏航约 42°）
const YIELD_LATERAL_FORCE: float = 0.9

const _SteeringMath := preload("res://modules/units/scripts/entity/entity_steering_math.gd")

## 实体回引（Node 不参与引用计数，无循环持有）
var _entity: Node = null
## 让路绕行缓存（sim 链）：AI 决策同拍重算、帧间持有（免逐帧邻居分配，偏航不抖）
var _yield_cache: Vector2 = Vector2.ZERO
## 让路闸门缓存（规模化批）：反射链按 AI 决策拍重估，拍间复用
var _yield_on: bool = true
## 分离推力缓存（规模化批）：椭圆扫描是实体侧大项——决策拍重算复用
var _sep_cache := Vector2.ZERO


func _init(entity: Node) -> void:
	_entity = entity


## 移动意图入口（_handle_ai_input 调用）：零意图清让路缓存，其余叠加分离/让路转向。
func apply(dir: Vector2) -> Vector2:
	if dir == Vector2.ZERO:
		_yield_cache = Vector2.ZERO
		return dir
	return _separation(dir)


## 让路开关（裁决#32）：友军让路横织只属非战斗赶路——战斗期接敌方向被友军
## 挡住时靠分离椭圆对推开（SWL PushApart 语义），织行在战场观感上即"绕来绕去不打"。
func _yield_enabled() -> bool:
	if not _entity.has_method("get_battle_instance"):
		return true
	var bi: Node = _entity.get_battle_instance()
	return bi == null or not is_instance_valid(bi) \
			or not bi.has_method("is_active") or not bi.is_active()


## 椭圆分离归一距离（1.0=椭圆边界，<1 过近）：横向/纵深双轴口径——
## 实现迁转向几何子域（entity_steering_math，薄壳保留调用点不变）
func _sep_ellipse_d(offset: Vector2, rx: float, ry: float) -> float:
	return _SteeringMath.sep_ellipse_d(offset, rx, ry)


## 分离半径解析（战斗域超级大档，2026-10-14 创始人裁决「碰撞体积再大一圈、
## 尤其垂直开到超级大」）：战斗活跃期用战斗域 56/220（Y = 立绘视觉足印
## ≈屏高 97/投影压缩 0.44，球阵被物理摊成宽浅横列），城镇/劳作维持基础值
## 48/110——工位间距 96 < 超级大纵轴，全局放大 = 全镇互推乱套
func _sep_radii() -> Vector2:
	if _entity.has_method("get_battle_instance"):
		var bi: Node = _entity.get_battle_instance()
		if bi != null and is_instance_valid(bi) \
				and bi.has_method("is_active") and bi.is_active():
			return Vector2(_FormationAPI.SEPARATION_RADIUS_X_BATTLE,
					_FormationAPI.SEPARATION_RADIUS_Y_BATTLE)
	return Vector2(SEPARATION_RADIUS_X, SEPARATION_RADIUS_Y)


## 分离不反转意图（批3 治"分离推挤换边"）：SWL PushApart 推的是刚体位置、
## 从不反转移动意图——归一混合下逆意图分量一旦压过意图本身，单位就会倒着走
## （朝向翻转/热锅蚂蚁源头之一）。反向推力压过走力 = **零速顶住**（SWL 走力
## 对抗推力的失速观感；velocity=0 自动落进卡死看门狗的无意图豁免，压阵单位
## 不再被误判卡死吃随机推力）；否则按横向分量偏航全速前进。前向/顶住二值，
## 硬重叠交给静态分离的位置修正。
static func _sep_no_reverse(mixed: Vector2, dir_n: Vector2) -> Vector2:
	if mixed.dot(dir_n) < 0.0:
		return Vector2.ZERO
	return mixed.normalized()



func _separation(dir: Vector2) -> Vector2:
	var dir_n := dir.normalized()
	# sim 模式：走 sim 网格快照的内联推力查询（无逐邻居 Node 遍历）
	if _entity._sim_active():
		var result := dir
		# 分离/让路/闸门全部 AI 决策拍重算拍间复用（_sep_cache/_yield_cache/
		# _yield_on 注——96v96 逐 tick 全量是实体侧最大单项）
		var on_beat: bool = _entity._ai_tick_counter % _entity._ai_rate_div \
				== _entity._ai_phase % _entity._ai_rate_div
		if on_beat:
			_sep_cache = _entity._sim.separation_push_ellipse(_entity._sim_sid)
			_yield_on = _yield_enabled()
		if _sep_cache != Vector2.ZERO:
			result = _sep_no_reverse(result + _sep_cache * SEPARATION_FORCE, dir_n)
		if not _yield_on:
			_yield_cache = Vector2.ZERO
		elif on_beat:
			_yield_cache = _sim_ally_yield(dir_n)
		if _yield_cache != Vector2.ZERO:
			result = (result + _yield_cache).normalized()
		return result
	var map_ref: Node2D = _entity._map_ref
	if map_ref == null or not is_instance_valid(map_ref) or not _entity._map_has_query:
		return dir
	# 帧率优化：分离扫描隔物理帧跑（与静态分离共用帧计数）；
	# 相位按实例奇偶错开（批3 错峰）——全场不再同刻同拍扫描修正
	if _entity._sep_frame_counter % _entity._sep_rate_div != _entity._sep_phase:
		return dir
	var push := Vector2.ZERO
	var yield_side: float = 0.0
	var yield_mag: float = 0.0
	var yield_on: bool = _yield_enabled()
	var radii: Vector2 = _sep_radii()
	var scan: float = maxf(radii.x, radii.y)
	for e in map_ref.query_neighbors(_entity.global_position, scan):
		if e == _entity or not is_instance_valid(e):
			continue
		if not (e is CharacterBody2D):
			continue
		if e.has_method("is_dead") and e.is_dead():
			continue
		var offset: Vector2 = _entity.global_position - e.global_position
		var dist: float = offset.length()
		var ed: float = _sep_ellipse_d(offset, radii.x, radii.y)
		if ed >= 1.0 or dist <= 0.001:
			continue
		# 越近推力越大（椭圆归一距离的 1-ed 线性权重）
		push += offset.normalized() * (1.0 - ed)
		# 9k 让路（非战斗态）：仅友军计入"挡路"（同阵营 + 前向锥面内；权重随椭圆距离×前向点积衰减）
		if yield_on and "faction_id" in e and e.faction_id == _entity.faction_id:
			var ahead: float = -offset.normalized().dot(dir_n)
			if ahead > YIELD_AHEAD_DOT:
				var w: float = (1.0 - ed) * ahead
				yield_mag += w
				# cross(意图方向, 挡路者相对位)：判挡路者偏意图向哪一侧（Godot 2D y 向下）
				yield_side += signf(dir_n.x * -offset.y - dir_n.y * -offset.x) * w
	if push == Vector2.ZERO and yield_mag <= 0.0:
		return dir
	var result := dir
	if push != Vector2.ZERO:
		result = _sep_no_reverse(result + push * SEPARATION_FORCE, dir_n)
	if yield_mag > 0.0:
		result = (result + _ally_yield_lateral(dir_n, yield_side, yield_mag)).normalized()
	return result


## sim 链让路扫描（9k）：BattleSim 批数据直读（query_neighbor_ids_ellipse/get_pos/
## get_faction，与 separation_push/set_intent 同一注入引用的既有公共面），免 Node
## 遍历。椭圆行收窄查询（yield 只吃椭圆内邻居——外接圆里椭圆外的候选本来就被
## ed>=1 过滤，收窄不改变逐对判定结果）。
## 返回横向绕行分量（无友军挡路 = 零向量）。
func _sim_ally_yield(dir_n: Vector2) -> Vector2:
	var sim = _entity._sim
	var my_pos: Vector2 = sim.get_pos(_entity._sim_sid)
	var my_faction: int = _entity.faction_id
	var side: float = 0.0
	var mag: float = 0.0
	var radii: Vector2 = _sep_radii()
	for oid in sim.query_neighbor_ids_ellipse(my_pos, radii.x, radii.y):
		if sim.get_faction(oid) != my_faction:
			continue
		var to: Vector2 = sim.get_pos(oid) - my_pos
		var dist: float = to.length()
		var ed: float = _sep_ellipse_d(to, radii.x, radii.y)
		if dist <= 0.001 or ed >= 1.0:
			continue
		var ahead: float = to.dot(dir_n) / dist
		if ahead <= YIELD_AHEAD_DOT:
			continue
		var w: float = (1.0 - ed) * ahead
		mag += w
		side += signf(dir_n.x * to.y - dir_n.y * to.x) * w
	if mag <= 0.0:
		return Vector2.ZERO
	return _ally_yield_lateral(dir_n, side, mag)


## 由挡路累计解横向绕行分量（9k；实现与不变式注释迁转向几何子域，
## 薄壳保留调用点不变）
func _ally_yield_lateral(dir_n: Vector2, side: float, mag: float) -> Vector2:
	return _SteeringMath.ally_yield_lateral(dir_n, side, mag,
			_entity.get_instance_id(), YIELD_LATERAL_FORCE)


## 测试壳：分离不反转意图纯函数（test_combat_feedback 直调契约）
func sep_no_reverse(mixed: Vector2, dir_n: Vector2) -> Vector2:
	return _sep_no_reverse(mixed, dir_n)
