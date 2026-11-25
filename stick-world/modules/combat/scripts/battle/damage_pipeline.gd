class_name DamagePipeline
extends RefCounted
## SWL 式单入口伤害管线（复刻 Unit.Damage(amount, direction, inflictor, isHeadShot,
## isBlockable, damageType, isCrit) 语义）。
##
## 与原版一致的分层：
##   ① 入参打包 DamageParameters（伤害来源上下文）
##   ② 修饰链（结算前）：爆头加值 / 暴击倍率 / 格挡减免 / 单位类型减伤（雕像 0.3、巨人 0.66）
##   ③ 入血结算：HealthComponent.take_damage
##   ④ 反伤链（结算后）：暴击自伤 critBonusDamageInflictedToSelf + ApplyDamageReflect
##      （受击方 reflect_damage 配置反弹给攻击者，受 CanReceiveReflectDamage 约束）
##   ⑤ 表现链（结算后）：受击方向动画 / 血溅 / 音效钩子 / 死亡处理
##      （爆头致死打 died_from_headshot 标记 → 播 Death-Headshot 动画，原版 Kill(isHeadShot)）
##
## 数值来源原则：**加值还是倍率，跟原版字段保持一致**，不要顺手改语义。
##   - 爆头 = Unit.headShotBonusDamage（**加值**，每单位配置）→ 加算，不是 ×1.5
##   - 暴击 = isCrit（倍率，各武器可调）+ critBonusDamageInflictedToSelf（**自伤代价**）
##
## 所有伤害（近战/箭矢/法术/反伤/溅射）必须经 apply() 进入，禁止绕过直调
## HealthComponent.take_damage——这是原版 Damage 单入口的复刻核心。

# ─────────────────────────────── 伤害类型 ────────────────────────────────
enum DAMAGE_TYPE { MELEE, RANGED, SPELL, REFLECT, SPLASH }

## 击退连锁结算助手（撞飞后排——锤/投石索的群体割韭菜第三式；见 knockback_chain.gd）
const KnockbackChain := preload("res://modules/combat/scripts/battle/knockback_chain.gd")

## 对巨型单位（巨人）减伤系数（复刻 DAMAGE_REDUCTION_TO_MASSIVE = 0.66）
const DAMAGE_REDUCTION_TO_MASSIVE := 0.66
## 对雕像减伤系数（复刻 DAMAGE_REDUCTION_TO_STATUE = 0.3）
const DAMAGE_REDUCTION_TO_STATUE := 0.3


## 伤害参数包（对应 Unit.DamageParameters）
class Params:
	extends RefCounted
	## 伤害数值
	var amount: float = 0.0
	## 施加者实体（可为 null：环境/溅射）
	var inflictor: Node = null
	## 受击方向（攻击者→受击者单位向量；决定受击动画朝向/是否背后受击）
	var direction: Vector2 = Vector2.ZERO
	## 是否爆头（箭矢头部命中；爆头有额外加成/动画）
	var is_head_shot: bool = false
	## 爆头加伤（原版 Unit.headShotBonusDamage：**加值**，非倍率；每单位配置）
	var head_shot_bonus_damage: float = 10.0
	## 是否可被格挡（法术/反伤不可格挡）
	var is_blockable: bool = true
	## 伤害类型
	var type: DAMAGE_TYPE = DAMAGE_TYPE.MELEE
	## 是否暴击
	var is_crit: bool = false
	## 暴击伤害倍率（各武器可调，缺省 ×2）
	var crit_damage_multiplier: float = 2.0
	## 暴击自伤（原版 critBonusDamageInflictedToSelf：暴击的代价，如剑崩断反伤自己）
	var crit_self_damage: float = 0.0
	## 溅射半径（>0 时对周围敌人溅射）
	var splash_radius: float = 0.0
	## 溅射系数（对主目标外的单位）
	var splash_modifier: float = 0.5
	## 击退冲量（0=无击退；近战/箭矢按 damage×16×武器击退倍率传入）
	var knockback: float = 0.0
	## 击退连锁（撞飞后排：true 且 knockback>0 时，受击者被撞进人堆会对后排
	## 造成连锁伤+二次击退——knockback_chain.gd 结算；按武器显式分配）
	var knockback_chain: bool = false
	## 连锁深度（0=首发伤害；连锁子伤害带 1——防无限递归）
	var chain_depth: int = 0
	## 破甲 [0,1]：无视目标护甲减伤的比例（斧 0.6/弩 0.85——护甲按此折算）
	var armor_pen: float = 0.0
	## 眩晕时长（s；>0 且目标支持时覆盖默认受击硬直 0.2s——锤 0.9 深度眩晕）
	var stun_time: float = 0.0
	## 是否状态伤害（DOT tick：不播受击动画/不硬直/不触发反伤，只扣血）
	var is_status: bool = false

	func _init(p_amount: float = 0.0, p_inflictor: Node = null) -> void:
		amount = p_amount
		inflictor = p_inflictor


## 单入口：所有伤害由此进入。
## target: 受击实体（需有 HealthComponent 子节点，可为 StickmanEntity 或雕像建筑）
## 返回实际生效的伤害值（0 = 被完全格挡/无效）。
static func apply(target: Node, p: Params) -> float:
	if target == null or not is_instance_valid(target):
		return 0.0
	var health: Node = target.get_node_or_null("HealthComponent") if target.has_method("get_node_or_null") else null
	if health == null or health.is_dead():
		return 0.0

	var final_amount: float = p.amount

	# ── ① 修饰链（结算前）──
	# 爆头加值：原版 headShotBonusDamage 是**加值字段**（每单位配置），不是倍率。
	# 早前实现的固定 ×1.5 是把"数据驱动"译成了"硬编码"，这里改回加算。
	if p.is_head_shot:
		final_amount += p.head_shot_bonus_damage
	# 暴击（倍率；各武器可调）
	if p.is_crit:
		final_amount *= p.crit_damage_multiplier
	# 主控伤害加成（SWL userControlledDamageMultiplier=2 真值直译，翻译档
	# §7.1.1）：接管单位直伤翻倍——"一人成军"的爽感来源（攻速 ×1.3 在
	# weapon_mount 冷却链、移速 ×1.3 在 entity_motion 速度链，三特权同批）
	if p.inflictor != null and is_instance_valid(p.inflictor) \
			and p.inflictor.has_method("is_user_controlled") and p.inflictor.is_user_controlled():
		final_amount *= 2.0
	# 单位类型减伤（原版：雕像 0.3 / 巨人 0.66，仅对可格挡类直伤生效；
	# 创始人裁决 2026-10-16：×0.3 扩展到**一切建筑**——箭矢打建筑钝化）
	if p.type != DAMAGE_TYPE.REFLECT:
		if _is_building_like(target):
			final_amount *= DAMAGE_REDUCTION_TO_STATUE
		elif _is_massive(target):
			final_amount *= DAMAGE_REDUCTION_TO_MASSIVE
	# 护甲减伤（背包装备系统：三件加和，get_armor_factor 单入口；
	# 反伤不吃护甲——那是对自己身体的伤害。破甲：armor_pen 比例的无视——
	# 斧 0.6 = 只吃四成减伤，弩 0.85 = 几乎全透，护甲重算见战斗平衡表）
	if p.type != DAMAGE_TYPE.REFLECT and target.has_method("get_armor_factor"):
		final_amount *= lerpf(float(target.get_armor_factor()), 1.0, clampf(p.armor_pen, 0.0, 1.0))
	# 格挡判定（举盾姿态 + 正面来袭 + 概率）：减伤 85%，播放格挡动画；
	# 不可格挡类型（法术/反伤/溅射）跳过。成功格挡后进入 blockResetInterval 冷却。
	var blocked := false
	if p.is_blockable and _try_block(target, p.direction):
		blocked = true
		final_amount *= 0.15
		if target.has_method("play_block"):
			target.play_block()

	# ── ② 入血结算 ──
	health.take_damage(final_amount, p.inflictor)
	# Kill(isHeadShot) 语义：爆头致死打标记，死亡处理播 Death-Headshot 专属动画
	# （普通死亡与爆头死亡在原版是两条动画，见 stickman_entity._on_died）
	if p.is_head_shot and health.is_dead() and "died_from_headshot" in health:
		health.died_from_headshot = true

	# ── ③ 反伤链：暴击自伤（critBonusDamageInflictedToSelf）──
	# 原版暴击不是纯增益——暴击者自己也要吃伤害（Swordwrath 暴击会崩断剑）。
	# 自伤走 apply 单入口，但强制 is_crit=false / is_blockable=false，避免递归与"挡自己的暴击"。
	if p.is_crit and p.crit_self_damage > 0.0 and p.inflictor != null \
			and is_instance_valid(p.inflictor) and p.inflictor != target:
		var self_p: Params = Params.new(p.crit_self_damage, null)
		self_p.type = DAMAGE_TYPE.REFLECT
		self_p.is_blockable = false
		self_p.is_crit = false
		apply(p.inflictor, self_p)

	# 状态伤害（DOT tick）到此为止：不反弹、不受击反应（is_status 语义）
	if p.is_status:
		return final_amount

	# ── ④ 反伤链：ApplyDamageReflect（受击方把伤害反弹给攻击者）──
	# 反伤量是**受击方**的配置（WeaponMount.reflect_damage，原版 CanReceiveReflectDamage
	# 侧约束在攻击者）；REFLECT 类型不反弹（防自伤/反伤互相打穿递归）。
	if p.type != DAMAGE_TYPE.REFLECT and p.inflictor != null \
			and is_instance_valid(p.inflictor) and p.inflictor != target:
		_try_reflect(target, p.inflictor)

	# ── ⑤ 表现链（结算后）──
	# 受击方向动画 + 物理击退（击退量由调用方给定，SWL PushPower 语义）
	if p.knockback > 0.0 and target.has_method("apply_hit_reaction") and p.inflictor != null:
		var dir: Vector2 = (target.global_position - p.inflictor.global_position).normalized()
		target.apply_hit_reaction(dir, p.knockback)
	# 眩晕（重击武器：锤深度眩晕/斧击倒顿挫——覆盖默认 0.2s 受击硬直）
	if p.stun_time > 0.0 and not p.is_status and target.has_method("set_hit_stun"):
		target.set_hit_stun(p.stun_time)
	# 击退连锁（撞飞后排：受击者被撞进人堆，后排吃连锁伤+二次击退——
	# 物理连锁按武器显式分配：锤/投石索。REFLECT/状态伤不连锁）
	if p.knockback_chain and p.knockback > 0.0 \
			and p.type != DAMAGE_TYPE.REFLECT and not p.is_status:
		_apply_knockback_chain(target, p)
	# 溅射（主目标已结算，对半径内其他敌方按 splash_modifier 结算）
	if p.splash_radius > 0.0 and p.inflictor != null:
		_apply_splash(target, p)

	# 伤害飘字（Demo 打磨：白=普通 / 金=暴击·爆头；表现层经 FxLibrary，不回写战斗逻辑）。
	# 传 target 让数字跟随目标（命中后目标继续移动/被击退，定死出生点=蹦空气）。
	# 格挡命中不飘字：格挡动画/音效已是反馈，×0.15 的碎数字只会糊屏。
	if final_amount > 0.0 and not blocked and target is Node2D:
		var crit_look: bool = p.is_crit or p.is_head_shot
		FxLibrary.spawn_damage_text(target.get_tree(), (target as Node2D).global_position, final_amount, crit_look, target)

	# 接管单位被命中 → 克制震屏（2.5px；AI 站位不震，见 EventBus 信号注）
	if final_amount > 0.0 and target.has_method("is_user_controlled") \
			and target.is_user_controlled() and EventBus != null:
		EventBus.camera_shake_requested.emit(2.5)

	return final_amount


## 溅射：对主目标周围（不含主目标）的敌方单位结算。
static func _apply_splash(main_target: Node, p: Params) -> void:
	var battle: Node = null
	if p.inflictor.has_method("get_battle_instance"):
		battle = p.inflictor.get_battle_instance()
	if battle == null or not battle.has_method("get_enemies_of"):
		return
	var main_faction: int = main_target.get("faction_id") if "faction_id" in main_target else 0
	# 溅射目标 = 主目标同阵营（即施法者的敌方阵营）的其他单位
	for enemy in battle.get_enemies_of(p.inflictor.get("faction_id") if "faction_id" in p.inflictor else 0):
		if enemy == null or not is_instance_valid(enemy) or enemy == main_target:
			continue
		if "faction_id" in enemy and enemy.faction_id != main_faction:
			continue
		var d: float = enemy.global_position.distance_to(main_target.global_position)
		if d <= p.splash_radius:
			var sub: Params = Params.new(p.amount * p.splash_modifier, p.inflictor)
			sub.type = DAMAGE_TYPE.SPLASH
			sub.is_blockable = false
			apply(enemy, sub)


## 击退连锁（撞飞后排）结算本体：几何/参数构造归 knockback_chain.gd
## （纯逻辑助手，零回引本管线——防循环 preload），本函数负责找人与入管。
static func _apply_knockback_chain(target: Node, p: Params) -> void:
	if p.chain_depth >= KnockbackChain.CHAIN_MAX_DEPTH:
		return
	if p.inflictor == null or not is_instance_valid(p.inflictor) \
			or not (target is Node2D) or not target.has_method("get_faction"):
		return
	var battle: Node = p.inflictor.get_battle_instance() \
			if p.inflictor.has_method("get_battle_instance") else null
	var attacker_faction: int = p.inflictor.get("faction_id") \
			if ("faction_id" in p.inflictor) else 0
	# 击退方向 = 攻击者→受击者；沿它找受击者身后的最近敌（后排）
	var push_dir: Vector2 = p.direction
	if push_dir == Vector2.ZERO and p.inflictor is Node2D:
		push_dir = ((target as Node2D).global_position
				- (p.inflictor as Node2D).global_position).normalized()
	var rear: Node = KnockbackChain.find_rear(target as Node2D, push_dir, battle, attacker_faction)
	if rear == null:
		return
	var sub: Params = KnockbackChain.build_chain_params(target, p) as Params
	apply(rear, sub)
	# 连锁命中火花（克制反馈；FxPool 自带节流，开销常量级）
	if rear is Node2D and sub.amount > 0.0:
		FxLibrary.spawn_damage_text((rear as Node2D).get_tree(),
				(rear as Node2D).global_position, sub.amount, false, rear as Node2D)


## 建筑/雕像判定（is_in_group("statue"/"building") 或 has_method；裁决
## 2026-10-16：建筑统一吃 ×0.3 减伤——箭矢打建筑钝化，雕像不再单列）
static func _is_building_like(target: Node) -> bool:
	if target.is_in_group("statue") or target.is_in_group("building"):
		return true
	if target.has_method("is_statue") and target.is_statue():
		return true
	return target.has_method("is_building") and target.is_building()


## 巨型单位判定（group "massive" 或 mass 阈值字段）
static func _is_massive(target: Node) -> bool:
	return target.is_in_group("massive") or (target.has_method("is_massive") and target.is_massive())


## 格挡尝试：委托目标 WeaponMount 的姿态格挡（持盾 + 举盾姿态 + 正面 + 概率）。
## 成功后通知 WeaponMount 启动 blockResetInterval 冷却。
static func _try_block(target: Node, incoming_dir: Vector2) -> bool:
	var wm: Node = target.get_node_or_null("WeaponMount")
	if wm == null or not wm.has_method("is_shield_blocking"):
		return false
	var blocked: bool = wm.is_shield_blocking(incoming_dir)
	if blocked and wm.has_method("notify_block_succeeded"):
		wm.notify_block_succeeded()
	return blocked


## 反伤尝试（原版 Unit.ApplyDamageReflect）：受击方 WeaponMount 配了 reflect_damage
## 时，把等量伤害反弹给攻击者。攻击者免疫条件走 CanReceiveReflectDamage 虚方法
## 语义（缺省可被反伤）：优先查攻击者 WeaponMount 挂件（免疫通常配在武器挂点上），
## 其次攻击者实体本体；都没有 → 缺省可被反伤。反伤本身 REFLECT 类型、不可格挡、
## 不可暴击。
static func _try_reflect(target: Node, inflictor: Node) -> void:
	var wm: Node = target.get_node_or_null("WeaponMount")
	if wm == null or not "reflect_damage" in wm:
		return
	var amount: float = float(wm.get("reflect_damage"))
	if amount <= 0.0:
		return
	var receiver_wm: Node = inflictor.get_node_or_null("WeaponMount") \
			if inflictor.has_method("get_node_or_null") else null
	if receiver_wm != null and receiver_wm.has_method("can_receive_reflect_damage") \
			and not receiver_wm.can_receive_reflect_damage():
		return
	if inflictor.has_method("can_receive_reflect_damage") \
			and not inflictor.can_receive_reflect_damage():
		return
	var p: Params = Params.new(amount, target)
	p.type = DAMAGE_TYPE.REFLECT
	p.is_blockable = false
	p.is_crit = false
	apply(inflictor, p)
