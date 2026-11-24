extends RefCounted
## 火柴人运动助手 —— 从 stickman_entity 拆出的移动/分离逻辑（§7.1）。
##
## 职责：
## - 地形/持盾移速倍率查询（_terrain_speed_mult / _blocking_speed_mult）
## - 加速/减速与移动动画公式（_handle_acceleration / _handle_deceleration）
## - AI 驱动移动（_handle_ai_input）与班内归队转向
##   分离/让路/站定侧移推力在子域 entity_separation.gd（行数棘轮拆出）；
##   位置互推已退役——固体碰撞语义见 battle_sim._clip_axis 与非 sim 链
##   stickman_entity._update_solid_collision_mask
## - 统一移动处理（_apply_movement：方向 → 朝向/加速/奔跑 → velocity，sim 分支逐行保留）
##
## 速度/朝向/AI 意图状态字段（_current_speed/_is_running/_facing/_ai_move_dir/
## _ai_running）与公共 ai_move/ai_stop/get_armor_factor 留实体，本类只承载方法体。
## tests/dev/bench_units_main.gd 经实体 _handle_ai_input 壳直呼（契约壳留实体侧）。

## 实体回引（构造注入；Node 不参与引用计数，无循环持有）
var _entity: Node = null
## 群体分离/让路子域（行数棘轮拆出；状态缓存随助手）
const ScriptSeparation := preload("res://modules/units/scripts/entity/entity_separation.gd")
## 让路常量转发（behavior_move 经 ScriptEntityMotion.YIELD_* 读取的跨文件口径）
const YIELD_AHEAD_DOT: float = ScriptSeparation.YIELD_AHEAD_DOT
const YIELD_LATERAL_FORCE: float = ScriptSeparation.YIELD_LATERAL_FORCE
var _separation: RefCounted = null


func _init(entity: Node) -> void:
	_entity = entity
	_separation = ScriptSeparation.new(entity)


# ─────────────────────────────── 运动常量 ────────────────────────────────
## walk 动画基准速率（速度=WALK_ANIM_BASE 时 anim_speed=1.0）。滑步/倍速治理
## 2026-10-06：基准必须=满走速 WALK_SPEED(160)——旧值 75 是 32→24px 换轨遗留，
## 配 ×1.4 倍率后满走播速 2.99×、满跑 2.87×，全员 locomotion 约三倍速播放
## ＝"画面像开倍速+滑步"的总根
const WALK_ANIM_BASE: float = 160.0
## run 动画基准速率（跑速=RUN_ANIM_BASE 时 anim_speed=1.0）＝RUN_SPEED(320)，
## 动画速率随跑速联动——跑得越快步频越快，防滑步
const RUN_ANIM_BASE: float = 320.0
## 动画整体播放倍率（1.0=原作步频直出；历史值 1.4 是无设计档出处的遗留加速，
## 2026-10-06 创始人验收"画面跟开了倍速一样"后复位）
const ANIM_SPEED_MULT: float = 1.0
## 切到 idle 的速度阈值（减速停止判定；原实体常量随减速公式迁入）
const IDLE_THRESHOLD: float = 5.0
## 编队接口（归队同业与分离椭圆真相源共用）
const _FormationAPI := preload("res://modules/formation/api.gd")
## 聚拢转向混入系数（班内一次性归队方向向量的混入权重；待实测校准）
const COHESION_STEER_FORCE: float = 0.8


## 获取当前脚下地形的移动速度倍率（土路=1.0，非土路=0.8）。
func _terrain_speed_mult() -> float:
	# _map_has_terrain_mult：set_map_reference 时缓存的方法存在性（免每帧字符串反射）
	if _entity._map_ref != null and is_instance_valid(_entity._map_ref) and _entity._map_has_terrain_mult:
		return _entity._map_ref.get_move_speed_mult_at_x(_entity.global_position.x)
	return 1.0


## 持盾移速倍率（盾姿态分层，计划 5）：举盾时读 WeaponMount 上的档案
## block_move_mult（SPEAR 0.8），未举盾/无字段 = 1.0。
func _blocking_speed_mult() -> float:
	var weapon_mount: Node2D = _entity.weapon_mount
	if weapon_mount == null or not is_instance_valid(weapon_mount):
		return 1.0
	# is_blocking 方法/block_move_mult 字段存在性不变 → 首次查一次记布尔（每帧反射免了）
	if not _entity._wm_checked:
		_entity._wm_checked = true
		_entity._wm_has_blocking = weapon_mount.has_method("is_blocking")
		_entity._wm_has_block_move_mult = "block_move_mult" in weapon_mount
	if not _entity._wm_has_blocking or not weapon_mount.is_blocking():
		return 1.0
	if _entity._wm_has_block_move_mult:
		return float(weapon_mount.block_move_mult)
	return 1.0


## 移速倍率链（地形×档案×减速态×持盾×护甲）——加速/减速/换档斜坡共用，
## 单点维护防漂移（原减速路径漏 slow_mult 一项，斜坡化后两路同源）
func _speed_mult_chain() -> float:
	var se: Node = _entity.get_status_effects()
	if not _entity._se_checked:
		_entity._se_checked = true
		_entity._se_has_stun = se != null and se.has_method("has_stun")
		_entity._se_has_speed_mult = se != null and se.has_method("get_speed_mult")
	# slow_mult：SLOW 状态减速倍率（无组件/无方法 = 1.0；存在性走缓存布尔）
	var slow_mult: float = 1.0
	if se != null and _entity._se_has_speed_mult:
		slow_mult = se.get_speed_mult()
	# 主控移速加成（SWL USER_CONTROLLED_SPEED=1.3 真值直译，翻译档 §7.1.1）：
	# 接管单位全移速 ×1.3——操控"身手更矫健"的三特权之一（伤害 ×2 在
	# damage_pipeline、攻速 ×1.3 在 weapon_mount 冷却链）
	var uc_mult: float = 1.3 if _entity.user_controlled else 1.0
	return _terrain_speed_mult() * _entity.move_speed_mult * slow_mult \
			* _blocking_speed_mult() * _entity.armor_speed_factor * uc_mult


func _handle_acceleration(delta: float, allow_run: bool = true) -> void:
	var mult: float = _speed_mult_chain()
	var walk_cap: float = _entity.WALK_SPEED * mult
	var run_cap: float = _entity.RUN_SPEED * mult
	# 攻击动画期间不切移动动画（SWL 攻击与移动解耦：走 A 边跑边拉弓，
	# 动画播完由 rig animation_finished 回切；否则 run/walk 每帧覆盖拉弓动画）
	var attacking: bool = _entity._current_anim.begins_with("attack")
	if _entity._is_running:
		# 换档斜坡（批3）：跑档速度不瞬设——加速度限幅逼近跑速（SWL walkPower/Run
		# 力模型的连续速度观感等价物；walk→run 瞬跳 160→320 是速度硬跳观感源）；
		# 步频随爬升速度联动（攻击期间不动动画速率）
		_entity._current_speed = move_toward(_entity._current_speed, run_cap, _entity.accel * delta)
		if not attacking:
			_entity._visual.set_anim_speed(_entity._current_speed / RUN_ANIM_BASE * ANIM_SPEED_MULT)
		return
	_entity._current_speed += _entity.accel * delta
	if allow_run and _entity._current_speed >= walk_cap:
		# 进跑档只翻档位不跳速度——速度由跑档分支斜坡爬升
		_entity._is_running = true
		if not attacking:
			_entity._visual.play("run")
	else:
		# 不允许跑时，速度封顶在 walk_cap（受地形影响）
		_entity._current_speed = minf(_entity._current_speed, walk_cap)
		if not attacking and _entity._current_anim != "walk" and _entity._current_anim != "run":
			_entity._visual.play("walk")
		if _entity._current_anim == "walk" and not _entity._is_running:
			_entity._visual.set_anim_speed(_entity._current_speed / WALK_ANIM_BASE * ANIM_SPEED_MULT)


func _handle_deceleration(delta: float) -> void:
	if _entity._is_running:
		# 换档斜坡（批3）：退档不瞬降（原 run→walk 为 320→160 瞬跳+立即换 walk）——
		# 速度保留由下方减速段统一下坡；跑速带内维持跑步步态（步频随速度联动，
		# 不提前换 walk——高速播 walk=快走滑步），掉进走速带自然换档
		_entity._is_running = false
	# 攻击动画期间不切移动动画（同 _handle_acceleration：走 A 保护）
	var attacking: bool = _entity._current_anim.begins_with("attack")
	if _entity._current_speed > 0:
		_entity._current_speed -= _entity.decel * delta
		if _entity._current_speed <= IDLE_THRESHOLD:
			_entity._current_speed = 0.0
			if not attacking:
				_entity._visual.play("idle")
		elif _entity._current_speed > _entity.WALK_SPEED * _speed_mult_chain():
			# 跑速带内减速：跑步步态+步频联动
			if not attacking:
				if _entity._current_anim != "run":
					_entity._visual.play("run")
				_entity._visual.set_anim_speed(_entity._current_speed / RUN_ANIM_BASE * ANIM_SPEED_MULT)
		else:
			if not attacking and _entity._current_anim == "idle":
				_entity._visual.play("walk")
			if _entity._current_anim == "walk" and not attacking:
				_entity._visual.set_anim_speed(_entity._current_speed / WALK_ANIM_BASE * ANIM_SPEED_MULT)


# ─────────────────────────────── AI 输入处理 ────────────────────────────────

## AI 驱动移动：根据 _ai_move_dir 处理加速/减速/动画，复用与玩家输入相同的物理逻辑。
## 移动方向叠加群体分离（防叠人/1字长蛇，行业 soft-body separation 简化版）
## 与友军让路绕行（9k，仅非战斗态——见 _yield_enabled）。意图归零时清让路缓存
##（接近槽位/到位后绕行分量归零）。
func _handle_ai_input(delta: float) -> void:
	var dir: Vector2 = _entity._ai_move_dir
	var _ptS := StickProf.t0()
	dir = _separation.apply(dir)
	StickProf.t1("分离转向", _ptS)
	dir = _apply_cohesion(dir)
	_apply_movement(delta, dir, _entity._ai_running, false)


## 固体互撞层切换（裁决#40b 非 sim 战斗链；sim 链由 battle_sim._clip_axis 承担）：
## 战斗活跃期 collision_mask 开单位层（2）——move_and_slide 贴边停/滑动，站定
## 单位 kinematic 不被推动 = 任何单位不被他人位移；聚落期关闭（只撞地形），
## 劳作穿行保持原软分离观感。状态变化才 set（免每帧触发引擎重排）。
func update_solid_collision_mask() -> void:
	var bi: Node = _entity._battle_instance
	var active: bool = bi != null and is_instance_valid(bi) 			and (not bi.has_method("is_active") or bi.is_active())
	var want: int = 1 | (2 if active else 0)
	if want == _entity.collision_mask and not _entity._solid_mask_dirty:
		return
	_entity._solid_mask_dirty = false
	_entity.collision_mask = want


## 分离不反转意图薄壳（test_combat_feedback 经 GDScript 静态直调契约）
static func _sep_no_reverse(mixed: Vector2, dir_n: Vector2) -> Vector2:
	return ScriptSeparation._sep_no_reverse(mixed, dir_n)


## 班内一次性归队（SWL 滞回+节流直译；内核 formation/squad_cohesion——
## JOIN/SETTLE 滞回进/出判定、0.4s 触发节流、接战/避战战斗优先全在内核门控）。
## 非归队态内核返回 ZERO（零施力：不打扰任务执行——站桩不拉、行军不扰、
## 接战不吸）；归队态返回指向锚点的方向向量，此处归一混入移动意图
## （掉队站桩单位由此获得一次归队移动，落定后回原任务）。
## 规模化批：归队转向建议按 AI 决策拍重算，拍间复用（查询链含行为反射）
var _cohesion_cache := Vector2.ZERO

func _apply_cohesion(dir: Vector2) -> Vector2:
	var host: Node = _FormationAPI.get_active_host()
	if host == null or not is_instance_valid(host):
		return dir
	if _entity._ai_tick_counter % _entity._ai_rate_div == _entity._ai_phase % _entity._ai_rate_div:
		_cohesion_cache = host.get_unit_cohesion_steer(_entity)
	var steer: Vector2 = _cohesion_cache
	if steer == Vector2.ZERO:
		return dir
	return (dir + steer.normalized() * COHESION_STEER_FORCE).normalized()


## 群体分离：扫描附近过近的单位（地图空间网格邻域查询），距离越近推力越强，
## 叠加到移动方向（RTS 单位移动标准做法）。9k 群体让路：友军挡在移动意图
## 方向上时叠加横向绕行分量，纵队蛇形穿过友军密集区而非顶着分离力对顶。
## 静态分离（soft-body 位置修正）已随固体碰撞语义退役（裁决#40b：任何单位
## 不被其他单位位移——SWL Unit.PushApart 基类为空方法，翻译档 §7.1.2）。
## 站位不再由互推维持：sim 链逐轴固体阻挡（battle_sim._clip_axis）/Node 链
## 单位层物理互撞（battle 期 collision_mask 开单位层，move_and_slide 贴边滑动）
## 接管"不穿人"；本类的 _apply_separation 转向力保留（只弯折移动方向，不挪人）。


## 统一移动处理（玩家与 AI 共用）：方向 → 朝向/加速/奔跑 → velocity。
## run=true 强制奔跑；allow_run=false 时不会自动加速到奔跑（NPC 散步）。
## sim 模式：velocity 照算（动画曲线/速度标量与旧链完全同源），
## 但不落 move_and_slide——末尾写入 sim 意图，由批循环积分。
func _apply_movement(delta: float, dir: Vector2, run: bool, allow_run: bool) -> void:
	if dir != Vector2.ZERO:
		if dir.length() > 1.0:
			dir = dir.normalized()
		if dir.x != 0:
			# facing 滞回（批3 源治热锅蚂蚁）+ 朝向节流走闸（SWL
			# DIRECTION_CHANGE_FREQUENCY=0.5 直译）：反向意图连续持续
			# FACING_PERSIST_SECS 才放行翻面请求——节流窗内保持原朝向
			# （人向新向走、脸缓半拍转——SWL 转身节奏），瞬时反号攒不满
			# 滞回窗根本翻不动；节流兜底低频翻转
			var side := 1 if dir.x > 0 else -1
			if _entity.note_move_facing(side, delta):
				_entity.try_set_facing(side)
		else:
			_entity.note_move_facing(0, delta)
		if run:
			_entity._is_running = true
			# 换档斜坡（批3）：强制跑同样不瞬跳——AI run/walk 意图切换即速度
			# 硬跳的主源；加速度限幅逼近跑速（步频随速度联动）
			var run_target: float = _entity.RUN_SPEED * _terrain_speed_mult() * _entity.move_speed_mult
			_entity._current_speed = move_toward(_entity._current_speed, run_target, _entity.accel * delta)
			_entity._visual.play("run")
			_entity._visual.set_anim_speed(_entity._current_speed / RUN_ANIM_BASE * ANIM_SPEED_MULT)
		else:
			_handle_acceleration(delta, allow_run)
		_entity.velocity = dir * _entity._current_speed
	else:
		_handle_deceleration(delta)
		if _entity._current_speed > 0:
			# 保留方向但减速
			var v_dir = _entity.velocity.normalized() if _entity.velocity.length() > 0.001 else Vector2.ZERO
			_entity.velocity = v_dir * _entity._current_speed
		else:
			_entity.velocity = Vector2.ZERO
	if _entity._sim_active():
		_entity._sim.set_intent(_entity._sim_sid, _entity.velocity)
