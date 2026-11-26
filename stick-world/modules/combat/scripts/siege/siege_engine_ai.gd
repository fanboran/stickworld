extends RefCounted
## 攻城器械动线 —— 冲车破门 / 攻城塔登城 / 投石车压制的三条推进-作业循环。
##
## （战斗线「攻城战」批次；宿主 = SiegeStructure，本类持宿主回引无自持状态。
##  器械不是 AI 单位——不走行为状态机，只按节奏推进与作业，被守军当
##  "敌结构"攻击（TargetFinder 阵营敌序列含结构）——拆器械是守军正解。）
##
## - 冲车 ram：向城门推进 → 贴门重击（RAM_BASH，对建筑 ×0.3 后仍是大额——
##   破门主力；徒手士兵打门是下策）
## - 攻城塔 tower：向城墙推进 → 贴墙展开（deployed=true → 该处开攀登通道，
##   塔身转为静态掩体）
## - 投石车 catapult：原地驻射 → 对最近敌兵集群抛石（CATAPULT_LOB 节奏，
##   落点 AOE 溅射 + 器械重伤城门/城墙段——远程压制）

## 宿主结构（SiegeStructure；kind 决定循环）
var _host: Node = null

# ── 冲车参数（资产数值口径：小位数；战斗平衡表 §攻城）──
## 推进速度（px/s；重器械比士兵慢一档）
const RAM_SPEED: float = 55.0
## 贴门作业距离（px）
const RAM_ENGAGE_DIST: float = 70.0
## 撞门节奏（s/击）
const RAM_BASH_CD: float = 2.5
## 单击撞门伤害（对建筑 ×0.3 后 ≈ 36/击——城门 120 HP 约 10 撞 ≈ 25s 破门）
const RAM_BASH_DAMAGE: float = 120.0

## 攻城塔参数
const TOWER_SPEED: float = 40.0
## 贴墙展开距离（px）
const TOWER_DEPLOY_DIST: float = 80.0

## 投石车参数
## 抛石节奏（s/轮；远程压制的低频重锤）
const CATAPULT_CD: float = 5.0
## 石弹伤害（落点主目标全额、AOE 半额）
const CATAPULT_DAMAGE: float = 30.0
## 落点 AOE 半径（px）
const CATAPULT_AOE: float = 90.0
## 射程（px；比弓远一档，压城墙与门楼）
const CATAPULT_RANGE: float = 1100.0
## 石弹飞行时间（s；抛物线观感由弹体自行积分）
const CATAPULT_FLIGHT: float = 1.6

## 计时（作业节拍）
var _bash_cd: float = 0.0
var _lob_cd: float = 0.0


func _init(host: Node) -> void:
	_host = host
	# 首拍错峰（同批器械不同时作业；0.5~1.0 首延迟）
	_bash_cd = 1.0
	_lob_cd = randf_range(1.0, 2.5)


## 推进-作业循环（宿主 _process 调；delta 已由宿主经引擎暂停门）
func tick(delta: float) -> void:
	match str(_host.kind):
		"ram":
			_tick_ram(delta)
		"tower":
			_tick_tower(delta)
		"catapult":
			_tick_catapult(delta)


## 冲车：向最近敌门推进 → 贴门重击
func _tick_ram(delta: float) -> void:
	var gate: Node = _find_target_structure(["gate"])
	if gate == null:
		return
	var gate_x: float = (gate as Node2D).global_position.x
	var dir: float = signf(gate_x - _host.global_position.x)
	var dx: float = absf(_host.global_position.x - gate_x)
	if dx > RAM_ENGAGE_DIST:
		_host.position.x += dir * RAM_SPEED * delta
		return
	# 贴门：周期撞门（DamagePipeline 单入口；建筑 ×0.3 在管线内）
	_bash_cd -= delta
	if _bash_cd <= 0.0:
		_bash_cd = RAM_BASH_CD
		var p := DamagePipeline.Params.new(RAM_BASH_DAMAGE, _host)
		p.direction = Vector2(dir, 0.0)
		p.type = DamagePipeline.DAMAGE_TYPE.MELEE
		p.is_blockable = false
		DamagePipeline.apply(gate, p)
		FxPool.spawn_burst_dir(_host.get_tree(), FxLibrary.HIT_DUST,
				FxLibrary.remap_pos(_host.get_tree(),
						(gate as Node2D).global_position) + Vector2(0, -30),
				p.direction, false)


## 攻城塔：向城墙推进 → 贴墙展开（开攀登通道）
func _tick_tower(delta: float) -> void:
	if bool(_host.get("deployed")):
		return
	var wall: Node = _find_target_structure(["wall", "gate"])
	if wall == null:
		return
	var wall_x: float = (wall as Node2D).global_position.x
	var dx: float = absf(_host.global_position.x - wall_x)
	if dx > TOWER_DEPLOY_DIST + float(wall.get("half_w")):
		var dir: float = signf(wall_x - _host.global_position.x)
		_host.position.x += dir * TOWER_SPEED * delta
		return
	# 贴墙：展开（deployed → has_passage_at 开攀登通道；塔身转为静态掩体）
	_host.set("deployed", true)
	_host.queue_redraw()


## 投石车：驻射最近敌兵，落点 AOE + 对敌结构重伤
func _tick_catapult(delta: float) -> void:
	_lob_cd -= delta
	if _lob_cd > 0.0:
		return
	_lob_cd = CATAPULT_CD
	var target: Node = _find_enemy_cluster()
	if target == null:
		return
	var my_pos: Vector2 = _host.global_position
	var tpos: Vector2 = (target as Node2D).global_position
	if my_pos.distance_to(tpos) > CATAPULT_RANGE:
		return
	_lob_stone(tpos)


## 最近敌方结构（优先级种类表；无存活匹配返回 null）
func _find_target_structure(kinds: Array) -> Node:
	if _host.battle == null or not is_instance_valid(_host.battle):
		return null
	var structures: Array = _host.battle.get_siege_structures() \
			if _host.battle.has_method("get_siege_structures") else []
	var best: Node = null
	var best_d: float = INF
	for s in structures:
		if s == null or not is_instance_valid(s) or s == _host:
			continue
		if s.is_dead() or not (s.get("kind") in kinds):
			continue
		var d: float = absf((s as Node2D).global_position.x - _host.global_position.x)
		if d < best_d:
			best_d = d
			best = s
	return best


## 最近敌兵（投石车目标选举；无战斗语境/无敌兵返回 null）
func _find_enemy_cluster() -> Node:
	if _host.battle == null or not is_instance_valid(_host.battle):
		return null
	var enemies: Array = _host.battle.get_alive_enemies_of(_host.faction_id) \
			if _host.battle.has_method("get_alive_enemies_of") else []
	var best: Node = null
	var best_d: float = INF
	for e in enemies:
		if e == null or not is_instance_valid(e) or not (e is Node2D):
			continue
		if e.has_method("is_dead") and e.is_dead():
			continue
		# 只砸兵不砸结构（结构伤走冲车/己方落点波及）
		if e.has_method("is_building") and e.is_building():
			continue
		var d: float = (e as Node2D).global_position.distance_to(_host.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


## 抛石结算：飞行延迟后落点 AOE（主目标全额 + 半径内半额溅射 + 击退）。
## 石弹飞行用计时器近似（抛物线视觉由落点尘土+ AO E 火花传达——石弹弹道
## 实体化归弹药线后续，此处先保证压制节奏与结算正确）。
func _lob_stone(target_pos: Vector2) -> void:
	var host: Node = _host
	var timer := host.get_tree().create_timer(CATAPULT_FLIGHT)
	timer.timeout.connect(func() -> void:
		if not is_instance_valid(host) or host.is_dead():
			return
		_impact_stone(host, target_pos))


## 落点结算（timer 到点；host 仍在场才生效）
func _impact_stone(host: Node, impact: Vector2) -> void:
	var battle: Node = host.get("battle")
	var enemies: Array = battle.get_alive_enemies_of(host.faction_id) \
			if battle != null and battle.has_method("get_alive_enemies_of") else []
	var p0 := DamagePipeline.Params.new(CATAPULT_DAMAGE, host)
	p0.type = DamagePipeline.DAMAGE_TYPE.SPLASH
	p0.is_blockable = false
	p0.splash_radius = CATAPULT_AOE
	p0.splash_modifier = 0.5
	p0.knockback = CATAPULT_DAMAGE * 2.0
	p0.direction = Vector2.DOWN
	for e in enemies:
		if e == null or not is_instance_valid(e) or not (e is Node2D):
			continue
		if e.has_method("is_dead") and e.is_dead():
			continue
		if (e as Node2D).global_position.distance_to(impact) <= CATAPULT_AOE:
			DamagePipeline.apply(e, p0)
	# 落点尘土（压制观感；FxPool 节流兜底）
	FxPool.spawn_burst_dir(host.get_tree(), FxLibrary.HIT_DUST,
			FxLibrary.remap_pos(host.get_tree(), impact), Vector2.UP, false)
