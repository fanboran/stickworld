class_name WeaponStats
extends RefCounted
## 武器类型数值表 —— 八类武器的战斗身份（伤害/攻速/射程/穿透/特殊行为）单一真相源。
##
## 分层（谁定义什么）：
##   - 本表 = **武器类型**身份：射程/攻速/破甲/横扫/穿透/击退倍率/眩晕/弹道。
##     同类武器所有兵种共享（斧就是慢而重，无论谁拿）。
##   - config/units/stickmen.tres 行 = **兵种**数值：base_attack（一次挥击伤害）、
##     base_hp、attack_cooldown。WeaponBalance.apply 按 WEAPON_DEF_ID 映射覆盖
##     WeaponMount（兵种 HP/伤害锚点）。
##   - 本表 cooldown 为该武器类型的**基准攻速**；兵种行 attack_cooldown 非空时
##     覆盖它（兵种档优先——矛士 2.0s 持阵节奏 vs 戟兵 1.7s 横扫节奏同持长柄）。
##
## 群体割韭菜（多目标按武器分配，不是所有武器都有）：
##   - sweep_count > 1 = **横扫**（扇形多目标吃满伤）——戟 3 人/扇形 100°；
##     number_of_units_that_can_hit 消费端在 weapon_strike.collect_strike_targets。
##   - pierce_max > 1 = **穿透**（贯穿一直线，主目标之后沿线延伸）——矛二连刺
##     （近战直线）/ 弩三连穿（弹道直线）；falloff = 每多穿一人伤害乘子。
##   - knockback_mult ≥ 1.6 + chain 系数 = **击退撞飞后排**（物理连锁）——锤/
##     投石索把人撞进人堆，后排挨连锁伤（knockback_chain.gd 结算）。
##
## 几刀死口径（基准兵 HP 40，详见 docs/项目/交接/战斗平衡表.md）：
##   剑 12×4 刀 / 斧 18×3 刀 / 锤 15×3 刀 / 矛 15×3 刀 / 戟 14×3 刀 /
##   弓 10+爆头 / 弩 25×2 刀 / 投石索 8×5 刀（钝击骚扰定位）

# ─────────────────────────────── 武器类型 ────────────────────────────────
# 本地常量副本（对齐 StickRigAPI.WeaponType 枚举序；先例 behavior_profiles.gd——
# 避免跨类依赖，枚举移位由测试 test_weapon_stats 钉死）
const SWORD: int = 0
const SPEAR: int = 1
const BOW: int = 2
const PICKAXE: int = 3
const STAFF: int = 4
const MERIC: int = 5
const NONE: int = 6
const AXE: int = 7
const HAMMER: int = 8
const HALBERD: int = 9
const CROSSBOW: int = 10
const SLING: int = 11

## 弹道种类（RANGEDProjectileKind）：NONE 近战 / BOW 弓抛射 / CROSSBOW 弩平射 /
## SLING 投石索抛物线钝击。weapon_ranged 按此分派发射参数。
enum ProjectileKind { NONE, BOW, CROSSBOW, SLING }

# ─────────────────────────────── 武器表 ────────────────────────────────
## 字段说明（缺省 = 表尾 DEFAULTS 兜底）：
##   damage_mult        伤害乘子（一次挥击伤害 = 兵种 base_attack × 此值；
##                      1.0 = 直接用兵种行 base_attack。把"武器威力差异"从
##                      兵种行拆出来——同一 base_attack 换武器即换战果）
##   cooldown           基准攻击冷却（s；兵种行 attack_cooldown 优先）
##   range              攻击射程（px）
##   second_line        二线射程（px，0 = 无二线；SWL attackRangeSecondLine 语义）
##   armor_pen          破甲 [0,1]：无视目标护甲减伤的比例（0.6 = 只吃 40% 减伤）
##   sweep_count        横扫人数（扇形多目标吃满伤；1 = 单体）
##   sweep_half_angle   横扫扇形半角（度）
##   pierce_max         穿透人数上限（含主目标；1 = 不穿透）
##   pierce_extra       穿透延伸距离（px，主目标之后沿方向继续判定）
##   pierce_falloff     穿透伤害乘子（第 2 人起每人是主目标的此倍数）
##   knockback_mult     击退倍率（× 基准 damage×KNOCKBACK_PER_DAMAGE）
##   knockback_chain    击退连锁（true = 受击者被撞进后排时后排吃连锁伤——
##                      物理撞飞按武器显式分配，不是所有武器都有）
##   stun_time          眩晕时长（s；0 = 无眩晕——受击硬直只有默认 0.2s）
##   anti_charge        拒马反击 [0,1]：冲锋中的敌人撞上长柄的即时反击概率
##                      （矛/戟守阵：贴脸冲锋者吃半伤反击+顿挫）
##   projectile         弹道种类（ProjectileKind）
##   proj_speed         弹道初速（px/s；弓/弩/投石索）
##   proj_gravity       弹道重力（px/s²；抛射高重力，平射低重力）
##   pierce_projectile  弹道穿透（true = 弹体贯穿继续飞，projectile 侧消费）
const DEFAULTS: Dictionary = {
	"damage_mult": 1.0,
	"cooldown": 1.0,
	"range": 80.0,
	"second_line": 0.0,
	"armor_pen": 0.0,
	"sweep_count": 1,
	"sweep_half_angle": 55.0,
	"pierce_max": 1,
	"pierce_extra": 0.0,
	"pierce_falloff": 0.5,
	"knockback_mult": 1.0,
	"knockback_chain": false,
	"stun_time": 0.0,
	"anti_charge": 0.0,
	"projectile": ProjectileKind.NONE,
	"proj_speed": 0.0,
	"proj_gravity": 0.0,
	"pierce_projectile": false,
}

## 八类武器身份表（注释 = 差异化定位一句话；数值推导见战斗平衡表）
const WEAPONS: Dictionary = {
	# 剑（均衡）：标准射程/标准攻速/无特长——各武器对照的基准线
	SWORD: {
		"cooldown": 1.0,
		"range": 80.0,
	},
	# 矛（长距/拒马/二线）：射程超剑一倍 + 二线隔排刺击 + 拒马反击 +
	# 直线二连刺（穿透一线）
	SPEAR: {
		"cooldown": 1.2,
		"range": 140.0,
		"second_line": 180.0,
		"pierce_max": 2,
		"pierce_extra": 60.0,
		"pierce_falloff": 0.5,
		"anti_charge": 0.6,
		"knockback_mult": 0.8,
	},
	# 弓（抛射）：超远射程抛物线越顶，箭矢单体碰撞+爆头加值（既有链路）
	BOW: {
		"cooldown": 2.0,
		"range": 780.0,
		"projectile": ProjectileKind.BOW,
		"proj_speed": 850.0,
		"proj_gravity": 2000.0,
	},
	# 镐（工兵）：生产工具，战斗下位（低威力劈砸）
	PICKAXE: {
		"damage_mult": 0.8,
		"cooldown": 0.8,
		"range": 80.0,
	},
	# 法杖（施法）：中距不可格挡魔法飞弹 + 命中点爆炸（既有 AOE 链路）
	STAFF: {
		"cooldown": 7.0,
		"range": 360.0,
		"projectile": ProjectileKind.NONE,
	},
	# 祭司（治疗）：无攻击（heal_* 行为档案族驱动，本表仅射程兜底）
	MERIC: {
		"range": 400.0,
	},
	# 斧（慢/破甲/击倒）：1.6s 重劈、无视六成护甲、击倒顿挫+击退加力
	AXE: {
		"damage_mult": 1.0,
		"cooldown": 1.6,
		"range": 75.0,
		"armor_pen": 0.6,
		"knockback_mult": 1.3,
		"stun_time": 0.5,
	},
	# 锤（慢/击倒/眩晕）：1.7s 重砸、深度眩晕、击退最重+撞飞后排连锁——割韭菜重锤
	HAMMER: {
		"damage_mult": 1.0,
		"cooldown": 1.7,
		"range": 70.0,
		"armor_pen": 0.3,
		"knockback_mult": 2.0,
		"knockback_chain": true,
		"stun_time": 0.9,
	},
	# 戟（横扫多目标）：长柄 + 100° 扇形最多 3 人吃满伤——群体割韭菜主力
	HALBERD: {
		"damage_mult": 1.0,
		"cooldown": 1.7,
		"range": 110.0,
		"armor_pen": 0.2,
		"sweep_count": 3,
		"sweep_half_angle": 100.0,
		"anti_charge": 0.3,
	},
	# 弩（穿甲/慢装填）：2.8s 装填、平射直线三连穿、无视 85% 护甲——破甲远程
	CROSSBOW: {
		"cooldown": 2.8,
		"range": 640.0,
		"armor_pen": 0.85,
		"projectile": ProjectileKind.CROSSBOW,
		"proj_speed": 1200.0,
		"proj_gravity": 300.0,
		"pierce_projectile": true,
		"pierce_max": 3,
		"pierce_falloff": 0.7,
	},
	# 投石索（钝击/短距）：短程抛石、击退最重（2.5×）+撞飞后排连锁——钝击骚扰
	SLING: {
		"damage_mult": 1.0,
		"cooldown": 1.2,
		"range": 300.0,
		"armor_pen": 0.1,
		"knockback_mult": 2.5,
		"knockback_chain": true,
		"projectile": ProjectileKind.SLING,
		"proj_speed": 520.0,
		"proj_gravity": 2400.0,
	},
}


## 远程出手判据（perform_attack 分派）：弹道武器（弓/弩/投石索）+ 杖施法豁免。
## 返回 true 走延迟远程结算（attack_ranged），false 走近战命中帧结算。
static func is_ranged_cast(weapon_type: int) -> bool:
	if weapon_type == STAFF:
		return true
	return int(get_stats(weapon_type)["projectile"]) != int(ProjectileKind.NONE)


## 取武器身份行（未知类型 = DEFAULTS 副本；返回合并后新字典，调用方可改）
static func get_stats(weapon_type: int) -> Dictionary:
	var out: Dictionary = DEFAULTS.duplicate()
	var row: Variant = WEAPONS.get(weapon_type, null)
	if row is Dictionary:
		for k in row.keys():
			out[k] = row[k]
	return out


## 攻击冷却（兵种档优先：stickmen 行 attack_cooldown 非空用它，否则武器基准）
static func effective_cooldown(weapon_type: int, unit_cooldown: float) -> float:
	return unit_cooldown if unit_cooldown > 0.0 else float(get_stats(weapon_type)["cooldown"])


## 一次挥击伤害（兵种 base_attack × 武器乘子）
static func effective_damage(weapon_type: int, base_attack: float) -> float:
	return base_attack * float(get_stats(weapon_type)["damage_mult"])
