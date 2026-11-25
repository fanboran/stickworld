extends RefCounted
## 击退连锁（撞飞后排）——群体割韭菜第三式的几何与参数助手（纯逻辑零回引）。
##
## 语义（战斗线「群体割韭菜」三式的击退项）：重击武器（锤/投石索，WeaponStats
## knockback_chain=true 显式分配）把受击者撞飞时，若其身后近处还有敌人，
## 撞击对**后排**造成连锁伤 + 二次击退——前排被砸飞砸进人堆，后排跟着挨打。
## 链式只传播一跳（CHAIN_MAX_DEPTH=1）：连锁伤害不再继续撞飞第三人，
## 防人堆里无限共振。
##
## 职责（结算本体在 damage_pipeline._apply_knockback_chain，本文件不引用它——
## 防循环 preload）：find_rear 找后排 + build_chain_params 造连锁子参数包。
##
## 判定几何：沿击退方向（攻击者→受击者）在受击者身后 CHAIN_SEARCH_DIST 内
## 找敌人——取"在受击者正后方锥面内最近者"（点积 > CHAIN_BEHIND_DOT）。

## 搜索半径（px）：受击者身后多远内有人算"撞进人堆"（约两个身位）
const CHAIN_SEARCH_DIST: float = 110.0
## 后方锥面判定：后排相对"击退方向"的点积下限（≥ 此值才算身后）
const CHAIN_BEHIND_DOT: float = 0.3
## 连锁伤害系数：后排吃首发的此比例
const CHAIN_DAMAGE_FACTOR: float = 0.4
## 二次击退系数：后排被撞退的力度（首发的此比例）
const CHAIN_KNOCKBACK_FACTOR: float = 0.5
## 连锁硬直（s）：后排被撞的顿挫
const CHAIN_STUN: float = 0.2
## 最大连锁深度（1 = 只撞一跳——前排砸进人堆伤到后排为止）
const CHAIN_MAX_DEPTH: int = 1


## 找受击者身后的连锁目标（无战斗语境/无人 = null）。
## battle = 战斗实例；attacker_faction = 攻击方阵营（后排 = 它的敌军）；
## push_dir = 击退方向（攻击者→受击者单位向量）。
static func find_rear(victim: Node2D, push_dir: Vector2, battle: Node,
		attacker_faction: int) -> Node:
	if victim == null or not is_instance_valid(victim) or push_dir == Vector2.ZERO:
		return null
	if battle == null or not battle.has_method("get_alive_enemies_of"):
		return null
	if attacker_faction == 0:
		return null
	var vpos: Vector2 = victim.global_position
	var cos_limit := CHAIN_BEHIND_DOT
	var best: Node = null
	var best_d: float = CHAIN_SEARCH_DIST
	for e in battle.get_alive_enemies_of(attacker_faction):
		if e == null or not is_instance_valid(e) or e == victim:
			continue
		if not (e is Node2D):
			continue
		var to: Vector2 = (e as Node2D).global_position - vpos
		var d: float = to.length()
		if d <= 1.0 or d > CHAIN_SEARCH_DIST:
			continue
		if to.normalized().dot(push_dir) < cos_limit:
			continue
		if d < best_d:
			best_d = d
			best = e
	return best


## 构造连锁子伤害参数包（经 p.get_script() 复制 Params 类型——零跨类引用）。
## 撞击者 = 被撞飞的人（inflictor=victim：击退方向自然成立，且接管×2 等
## 攻击者特权不会误挂到连锁上）；类型 = SPLASH（不可格挡/不可暴击）。
static func build_chain_params(victim: Node, p) -> RefCounted:
	var params_script: GDScript = p.get_script()
	var sub: RefCounted = params_script.new(p.amount * CHAIN_DAMAGE_FACTOR, victim)
	sub.set("type", 4)  ## DAMAGE_TYPE.SPLASH（枚举序见 damage_pipeline）
	sub.set("is_blockable", false)
	sub.set("is_crit", false)
	sub.set("knockback", p.knockback * CHAIN_KNOCKBACK_FACTOR)
	sub.set("knockback_chain", false)
	sub.set("chain_depth", p.chain_depth + 1)
	sub.set("stun_time", CHAIN_STUN)
	sub.set("is_status", false)
	sub.set("armor_pen", p.armor_pen)
	return sub
