class_name ArrowProjectile
extends Area2D
const StickProf := preload("res://core/services/stick_prof.gd")
## 箭矢投影物 -- 弓（WeaponType.BOW）远程攻击发射。
##
## 复刻 SWL Arrow 类特性：
## - **抛物线弹道**（SWL Arrow.launchY/AimAngle）：固定重力积分，近距离平射、
##   远距高弧越顶——弓手站后排抛射不被友军前排挡箭
## - **单体碰撞命中**（SWL OnTriggerEnter2D，无范围伤害字段——见
##   docs/技术/参考/SWL-单位行为完整翻译.md §7）：箭碰谁谁中，一箭一人。
##   本作纵深轴压缩（视觉近≠逻辑近）用**加宽 y 容差**等效原作"擦到就中"
##   的观感，命中仍是纯单体碰撞语义，不引入范围伤害
## - 爆头判定 causesHeadShotAnimation：命中点在目标上部 1/4 → 爆头（管线加值+爆头死亡动画）
## - 插身 doesStickIn：命中后箭钉在受击者身上，随其移动，停留一段时间后淡出
##   （宿主死亡即脱离冻结，见 _freeze_stuck_arrow——死亡动画抖动不再甩箭）
## - 对雕像减伤 0.3 / 对巨人减伤 0.66（DamagePipeline 内处理）
## - 伤害走 DamagePipeline 单入口（复刻 Unit.Damage 语义）
## - 拉弓力度 drawPower 决定伤害（WeaponMount 传入）

# ─────────────────────────────── 常量 ────────────────────────────────
## 命中判定半径（px）：箭到目标碰撞体中心的横向（x）容差
const HIT_RADIUS: float = 25.5
## 纵深压缩系数：HD-2D 俯角投影把画布域地面纵深压进视觉域，压缩率
## k = sin(俯角)（hd2d_projection.gd：TILT_DEG=26.0 → squash_k ≈ 0.4384，
## FxLibrary.remap_pos → Hd2dMapBase.remap_fx_pos 的同一地面线协议）。
## 视觉近 ≠ 逻辑近——屏幕上 1px 纵深差对应画布域 1/k ≈ 2.28px（"约 2.3 倍
## 俯角压带"）。命中判定在画布域进行，y 容差按 k 的倒数放宽。
const DEPTH_SQUASH_K: float = 0.4384
## 命中判定纵向（y）容差 = HIT_RADIUS ÷ k ≈ 58.2px：视觉上与横向 25.5px
## 同宽的"擦到就中"判定带。SWL 原作没有范围命中（§7 实装要点对照表），
## 此容差是纵深轴换算的等效实现，不是 AOE。
const HIT_Y_TOLERANCE: float = HIT_RADIUS / DEPTH_SQUASH_K
## 击退力度系数（与近战一致：伤害 × KNOCKBACK_PER_DAMAGE）
const KNOCKBACK_PER_DAMAGE: float = 12.0
## 爆头判定：命中点相对目标碰撞体中心向上超过此比例 × 身高 → 爆头
const HEADSHOT_Y_RATIO := 0.22
## 箭插地留存时间（s），之后淡出（复刻 fadeOutOver）
const STUCK_LIFETIME: float = 4.0
## 爆头判定身高（目标碰撞体典型高度，px）
const BODY_HEIGHT := 97.5
## 落地判定：下落段相对出射点下降超过此值 → 插地（SWL InGroundArrows）
const GROUND_DROP: float = 375.0
## 兜底寿命（s）：超时强制插地（防极端弹道永生）
const MAX_FLIGHT_TIME: float = 6.0

# ─────────────────────────────── 弹体外观 ────────────────────────────────
## 弹体外观种类（发射方按武器身份选：弓=箭 / 弩=短矢 / 投石索=石弹）。
## **箭矢场景不拆**——三套外观共用同一场景与整条弹道链路，只换 Sprite 的贴图与缩放；
## 矛投射物场景（spear_projectile.tscn）自带贴图，不调本组接口即保持原样。
const VISUAL_ARROW := 0
const VISUAL_BOLT := 1
const VISUAL_STONE := 2
## 跨模块武器枚举与弹体贴图经 stick_rig api 契约取（units 已依赖 stick_rig，
## 不新增长边；弹体贴图归 stick_rig 资产，见 api.gd PROJECTILE_*_TEX）
const RigApi := preload("res://modules/stick_rig/api.gd")
## 弹体贴图（箭 = 既有 arrow.png；弩矢 / 石弹由 tools/dev/weapon_sprites.py 程序绘制）
const TEX_ARROW: Texture2D = RigApi.PROJECTILE_ARROW_TEX
const TEX_BOLT: Texture2D = RigApi.PROJECTILE_BOLT_TEX
const TEX_STONE: Texture2D = RigApi.PROJECTILE_STONE_TEX
## 弹体缩放（箭沿用 arrow.tscn 的 0.26；短矢略大；石弹近 1:1 才看得出是圆的）
const VISUAL_SCALES: Dictionary = {
	VISUAL_ARROW: Vector2(0.26, 0.26),
	VISUAL_BOLT: Vector2(0.30, 0.30),
	VISUAL_STONE: Vector2(0.55, 0.55),
}

# ─────────────────────────────── 运行时 ────────────────────────────────
## 飞行速度矢量（px/s；vel.y 每帧 += gravity×delta = 抛物线）
var _vel: Vector2 = Vector2.RIGHT * 640.0
## 重力（px/s²；0 = 直线弹道，兼容旧调用）
var _gravity: float = 0.0
var _damage: float = 10.0
var _shooter: Node = null
var _target: Node = null
## 已飞行距离（保留给调试/可能的射程判定）
var _traveled: float = 0.0
## 出射高度（落地判定基准）
var _launch_y: float = 0.0
## 已飞行时间（s；抛物线解算模式下与 _solve_time 比较判落地）
var _flight_time: float = 0.0
## 解算飞行时间（s，>0 = 抛物线解算模式）：飞满后继续沿弹道下落到瞄准点地面线
## （_solve_ground_y）才插地——落点≈目标脚下，散布 miss 自然越过插在敌阵里；
## 0 = 未传（旧调用），退回 GROUND_DROP 深度判定
var _solve_time: float = 0.0
## 瞄准点地面线（y；solve_time 模式下插地判定线）
var _solve_ground_y: float = 0.0
## 拉弓力度 0~1（SWL drawPower：满弓伤害更高）
var _draw_power: float = 1.0
## 已插地/插身（停止飞行，等待淡出）
var _stuck: bool = false
## 插地淡出计时
var _stuck_timer: float = 0.0
## 命中后是否插在受击者身上（原版 Arrow.doesStickIn 字段：插身上的箭 ≠
## InGroundArrows 插地的箭，两条路径）。true = 命中后钉在目标身上随其移动。
@export var does_stick_in: bool = true
## 在飞伤害登记目标（11d MissingArrowsTolerance 估计口径）：发射时锁定，
## 箭矢终态（命中任意敌人/插地）扣减其 incoming_arrow_damage
var _registered_target: Node = null
## 目标 Collider 引用缓存（setup 时解析一次）：箭雨场景每物理帧数百次
## 目标身体位置查询免 get_node 路径解析；引用失效时回落实时查找
var _target_collider: Node2D = null
## 本箭碰撞形状节点（_ready 缓存）：Area2D 判定带的形状真相源（见 _ready）
var _collision_shape: CollisionShape2D = null
## 插身宿主（_stick_into_deferred 换父后记录）：宿主死亡时箭脱离冻结（修乱飞）
var _stuck_host: Node = null
## 弹体外观种类（VISUAL_*；默认箭——未调 set_projectile_kind 的既有调用方零变化）
var _visual_kind: int = VISUAL_ARROW
# ── 弹体武器身份（发射方 WeaponStats 落载；穿透=贯穿跳数/递减，钝击=击退倍率）
var pierce_left: int = 0
var pierce_falloff: float = 0.7
var kb_mult: float = 1.0
var armor_pen: float = 0.0
var chain_flag: bool = false
## 已命中目标（穿透路径防同一目标二次结算）
var _hit_targets: Array = []
## 视觉域/目标定位子域（wrap_root/apply_offset/ground_line_y/target_body_pos；
## 出弓脚线/插身基线差状态随迁 _vis）
var _vis: RefCounted = null
## 插身动线子域（stick_into/freeze/host_is_dead；插身状态留宿主）
var _stuck_mgr: RefCounted = null

## 发射参数：初速度矢量、伤害、射手、目标、拉弓力度（0~1）、重力（缺省 0=直线，兼容旧调用）、
## 解算飞行时间（>0 = 抛物线解算模式）、瞄准点地面线（solve_time 模式下插地判定线，
## 0 = 飞满 solve_time 即插）。
## 抛物线模式下 vel 含竖直初速（WeaponMount 按目标距离解算）。
func setup(vel: Vector2, dmg: float, shooter: Node, target: Node = null, draw_power: float = 1.0, gravity: float = 0.0, solve_time: float = 0.0, solve_ground_y: float = 0.0) -> void:
	_vel = vel
	_gravity = gravity
	_damage = dmg
	_shooter = shooter
	_target = target
	_draw_power = clampf(draw_power, 0.0, 1.0)
	_solve_time = maxf(0.0, solve_time)
	_solve_ground_y = solve_ground_y
	rotation = _vel.angle()
	# 11d 在飞伤害登记目标（终态扣减，见 _clear_incoming）
	if target != null and is_instance_valid(target) and "incoming_arrow_damage" in target:
		_registered_target = target
		# 目标 Collider 引用顺手缓存（_target_body_pos 每物理帧消费）
		_target_collider = target.get_node_or_null("Collider") as Node2D

func _ready() -> void:
	# 箭在空中飞行：挂绝对高层（高于 y 排序单位 z≈0~140），落点不被单位身体盖住
	z_as_relative = false
	z_index = 900
	body_entered.connect(_on_body_entered)
	_launch_y = global_position.y
	_vis = preload("res://modules/units/scripts/weapons/arrow_visual.gd").new(self)
	_vis.wrap_root()
	_stuck_mgr = preload("res://modules/units/scripts/weapons/arrow_stuck.gd").new(self)
	_setup_collision_shape()


## 武器类型 → 弹体外观（单一真相源：weapon_ranged 的两条出手路径都经这里取）。
## 只有弩 / 投石索有自己的飞行外观，其余弹道武器（弓）沿用箭。
static func visual_kind_for_weapon(weapon_type: int) -> int:
	match weapon_type:
		RigApi.WeaponType.CROSSBOW:
			return VISUAL_BOLT
		RigApi.WeaponType.SLING:
			return VISUAL_STONE
		_:
			return VISUAL_ARROW


## 按武器身份换弹体外观（实例化后、入场前调用；不调用＝箭）。
## 只换 Sprite 的贴图与缩放——碰撞形状由 _setup_collision_shape 按脚本常量重建，
## 与外观无关（三套弹体共用同一判定口径）。
func set_projectile_kind(kind: int) -> void:
	_visual_kind = kind
	var spr := get_node_or_null("Sprite") as Sprite2D
	if spr == null:
		return
	match kind:
		VISUAL_BOLT:
			spr.texture = TEX_BOLT
		VISUAL_STONE:
			spr.texture = TEX_STONE
		_:
			spr.texture = TEX_ARROW
	spr.scale = VISUAL_SCALES.get(kind, VISUAL_SCALES[VISUAL_ARROW])


## 碰撞形状真相源（脚本，场景 tscn 里的形状只是编辑器占位——箭/矛两个场景
## 共用本脚本，形状口径不允许各自漂移）：**竖直胶囊**（长轴沿世界 y），
## 半径 = HIT_RADIUS（x 容差）、半长 = HIT_Y_TOLERANCE（y 纵深容差），
## 与手动锁定路径的椭圆判定（x 25.5 / y 58.2）同口径。胶囊随根节点旋转会
## 跟着弹道歪斜，_physics_process 每帧反旋把它钉在世界系竖直方向——
## 纵深容差永远作用在纵深轴上。
func _setup_collision_shape() -> void:
	for ch in get_children():
		if ch is CollisionShape2D:
			_collision_shape = ch
			break
	if _collision_shape == null:
		_collision_shape = CollisionShape2D.new()
		add_child(_collision_shape)
	var cap := CapsuleShape2D.new()
	cap.radius = HIT_RADIUS
	cap.height = 2.0 * HIT_Y_TOLERANCE
	_collision_shape.shape = cap
	_collision_shape.rotation = -rotation


func _physics_process(delta: float) -> void:
	var _pt := StickProf.t0()
	_physics_tick(delta)
	StickProf.t1("箭矢", _pt)


func _physics_tick(delta: float) -> void:
	# 暂停冻结由引擎总闸负责（本节点 PAUSABLE，暂停期箭矢悬停）；
	# 步长经 sim_delta 携带速度档（弹道积分随档位缩放）
	if TimeManager != null:
		delta = TimeManager.sim_delta(delta)
	_vis.apply_offset()
	if _stuck:
		# 宿主死亡冻结（修"乱飞"）：插身箭钉在宿主骨骼上随宿主走，宿主死亡
		# 动画（倒地/抖动）会带着箭乱甩——宿主一死立即脱离回场景根，就地
		# 冻结姿态沿用既有淡出计时（计时不清零，插身多久就淡出多久）
		if _stuck_host != null and is_instance_valid(_stuck_host) and _stuck_mgr.host_is_dead(_stuck_host):
			_stuck_mgr.freeze()
		# 插地淡出（SWL fadeOutOver）
		_stuck_timer += delta
		if _stuck_timer >= STUCK_LIFETIME:
			queue_free()
		elif _stuck_timer >= STUCK_LIFETIME - 1.0:
			modulate.a = (STUCK_LIFETIME - _stuck_timer) / 1.0
		return
	# 抛物线积分：vel.y += g·dt（重力 y 向下为正）
	_vel.y += _gravity * delta
	var step := _vel * delta
	position += step
	_traveled += step.length()
	_flight_time += delta
	rotation = _vel.angle()
	# 碰撞形状反旋钉世界系竖直（见 _setup_collision_shape 注释）：纵深容差
	# 只作用于纵深轴，不随弹道角歪斜
	if _collision_shape != null:
		_collision_shape.rotation = -rotation
	# 手动命中检测（近战同款：不依赖物理碰撞）：**椭圆容差**——x 半轴
	# HIT_RADIUS、y 半轴 HIT_Y_TOLERANCE（纵深轴按 1/k 加宽，见常量注释）。
	# _target 是发射时锁定的敌方目标，无需阵营复查
	if _target != null and is_instance_valid(_target):
		var d: Vector2 = global_position - _vis.target_body_pos(_target)
		var nx: float = d.x / HIT_RADIUS
		var ny: float = d.y / HIT_Y_TOLERANCE
		if nx * nx + ny * ny <= 1.0:
			_hit(_target)
			return
	# 落地判定（两条路径）：
	# ① 抛物线解算模式（solve_time>0）：飞满解算时间后沿弹道继续下落，越过
	#    瞄准点地面线即插——落点≈目标脚下，miss 自然插在敌阵（修复"低于出射点
	#    500px 才插地=贴地小半圆插前线"观感 bug，2026-09-01 观察场反馈 9c）
	# ② 旧调用（solve_time=0）：下落段低于出射点 GROUND_DROP，或兜底寿命到
	var landed: bool = false
	if _solve_time > 0.0:
		landed = _flight_time >= _solve_time \
				and (_solve_ground_y <= 0.0 or global_position.y >= _solve_ground_y)
		if _solve_time > 0.0 and _flight_time >= _solve_time + MAX_FLIGHT_TIME:
			landed = true  # 解算模式兜底（防极端弹道永生）
	else:
		landed = (_vel.y > 0.0 and global_position.y >= _launch_y + GROUND_DROP) \
				or _flight_time >= MAX_FLIGHT_TIME
	if landed:
		AudioManager.play_event("arrow_hit", global_position)
		_stick_ground()


func _on_body_entered(body: Node2D) -> void:
	if _stuck:
		return
	if body == _shooter:
		return
	# 阵营过滤（SWL Arrow 碰撞只检敌方）：友军不挡箭不被打——
	# 抛物线下落段穿过己方人群时，误伤前排背后是"攻击友军"观感的根因
	if not _is_enemy(body):
		return
	# 命中实体本体（CharacterBody2D）
	if body is CharacterBody2D:
		_hit(body)


## 命中阵营判定：同阵营必不命中；任一方未参战（0）或射手信息缺失时保持可命中
## （兼容无阵营的测试桩/中立目标）
func _is_enemy(body: Node) -> bool:
	if _shooter == null or not is_instance_valid(_shooter):
		return true
	if not body.has_method("get_faction") or not _shooter.has_method("get_faction"):
		return true
	var f_shooter: int = _shooter.get_faction()
	var f_body: int = body.get_faction()
	if f_shooter == 0 or f_body == 0:
		return true
	return f_shooter != f_body


## 爆头判定：命中点高于目标身体中心 HEADSHOT_Y_RATIO × BODY_HEIGHT。
## 命中 y 差先按 1/k 折回视觉域再比阈值（与 HIT_Y_TOLERANCE 同口径换算）：
## 命中判定带已按纵深轴 1/k 加宽（视觉 1px 纵深 = 画布 2.28px），爆头阈值带
## 若仍是画布口径，纵深偏移的命中会被误判成爆头。数值待实测校准。
func _is_headshot(target: Node, hit_pos: Vector2) -> bool:
	var body_pos: Vector2 = _vis.target_body_pos(target)
	var dy_visual: float = (body_pos.y - hit_pos.y) / DEPTH_SQUASH_K
	return dy_visual > BODY_HEIGHT * HEADSHOT_Y_RATIO


func _hit(target: Node) -> void:
	AudioManager.play_event("arrow_hit", global_position)
	# 箭矢终态：扣减在飞伤害估计（无论实际命中者是否登记目标——估计口径允许偏差）
	_clear_incoming()
	# ── 伤害走 DamagePipeline 单入口（SWL Unit.Damage 复刻）──
	# SWL 箭伤 = drawPower 一次算定，无飞行时间衰减（RWR kill_decay 私货已回退：
	# 命中即全额结算，远近同伤——射程内的每一箭都是等威胁的）
	var p := DamagePipeline.Params.new(_damage * (0.6 + 0.4 * _draw_power), _shooter)
	p.direction = _vel.normalized()
	p.type = DamagePipeline.DAMAGE_TYPE.RANGED
	p.armor_pen = armor_pen
	p.knockback_chain = chain_flag
	# 爆头：箭命中点在目标上部（causesHeadShotAnimation 语义）
	p.is_head_shot = _is_headshot(target, global_position)
	# 爆头加值/暴击参数取自射手的武器配置（原版 Unit.headShotBonusDamage 等字段
	# 是**每单位**配置的，不在管线里写死）
	var wm: Node = _shooter.get_node_or_null("WeaponMount") if _shooter != null else null
	if wm != null:
		p.head_shot_bonus_damage = _num(wm, "head_shot_bonus_damage", p.head_shot_bonus_damage)
		p.crit_damage_multiplier = _num(wm, "crit_damage_multiplier", p.crit_damage_multiplier)
		p.crit_self_damage = _num(wm, "crit_bonus_damage_inflicted_to_self", p.crit_self_damage)
		if _num(wm, "crit_chance", 0.0) > 0.0 and randf() < _num(wm, "crit_chance", 0.0):
			p.is_crit = true
	var dealt: float = DamagePipeline.apply(target, p)
	# 登记攻击者（防集火；与近战一致）
	if _shooter != null and _shooter.has_method("get_battle_instance"):
		var battle: Node = _shooter.get_battle_instance()
		if battle != null and is_instance_valid(battle) and battle.has_method("register_attacker"):
			battle.register_attacker(target, _shooter)
	if dealt > 0.0 and target.has_method("apply_hit_reaction"):
		target.apply_hit_reaction(_vel.normalized(), dealt * KNOCKBACK_PER_DAMAGE * kb_mult)
	# 穿透（贯穿一直线，弩）：弹体继续飞，伤害递减，同一目标不二次结算——
	# 锁定目标已中即清（后续目标走 Area2D 物理碰撞路径），跳数耗尽才停
	if pierce_left > 0 and not _hit_targets.has(target):
		_hit_targets.append(target)
		pierce_left -= 1
		_damage *= pierce_falloff
		if _target == target:
			_target = null
			_registered_target = null
			_target_collider = null
		return
	# doesStickIn：箭钉在受击者身上随其移动，停留后淡出；否则就地消失
	if does_stick_in and is_instance_valid(target):
		_stuck_mgr.stick_into(target)
	else:
		queue_free()




## 读取节点上的数值属性（属性不存在或类型不符时返回缺省值）。
static func _num(node: Node, prop: String, fallback: float) -> float:
	if node == null or not prop in node:
		return fallback
	var v: Variant = node.get(prop)
	return float(v) if v != null else fallback


## 插地：箭停在原地并倾斜，等待淡出（复刻 SetSpriteRendererForInGround + fadeOutOver）
func _stick_ground() -> void:
	_stuck = true
	_stuck_timer = 0.0
	# 箭矢终态：扣减在飞伤害估计（这箭没打中任何人，登记作废）
	_clear_incoming()
	# 监测引用失效（目标死后箭还在飞 → 立即插地）
	if _target != null and not is_instance_valid(_target):
		_target = null
	# 视觉：插地角度微微下倾
	rotation = _vel.angle() + 0.15
## 扣减登记目标头上的在飞伤害估计（11d MissingArrowsTolerance 估计口径；
## 箭矢所有终态调用一次，幂等：_registered_target 置空防重复扣减）
func _clear_incoming() -> void:
	if _registered_target == null:
		return
	if is_instance_valid(_registered_target) and "incoming_arrow_damage" in _registered_target:
		_registered_target.incoming_arrow_damage = maxf(
				0.0, _registered_target.incoming_arrow_damage - _damage)
	_registered_target = null
