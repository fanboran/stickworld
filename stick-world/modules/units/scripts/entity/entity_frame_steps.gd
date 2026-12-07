extends RefCounted
## 帧步进助手 —— 实体每物理帧的执行顺序（宿主 _physics_tick 的方法体所在）。
##
## 顺序即契约：死亡/眩晕早退 → 时间缩放与 y 排序 → 玩家输入或 AI 决策 →
## sim 分支（移动/分离/边界交给 BattleSim）→ 移动积分 → 回血/击退/硬直 →
## 地面与地图边界钳制 → markers 同步 → 建造计时/交互提示。
## 状态全留宿主，经 _entity 读写；子组件引用也经宿主取。

const ScriptEntityDeath := preload("res://modules/units/scripts/entity/entity_death.gd")

var _entity: Node = null


func _init(entity: Node) -> void:
	_entity = entity


func tick(delta: float) -> void:
	# 死亡收口（2026-08-31 审计 P0-1）：尸体没有物理帧——不跑 AI、不减速回切
	# （正是这套回切把 0.8s 死亡动画在 0.25s 内覆盖成 walk/idle，尸体"站起来"）、
	# 不做分离推挤（尸体不当墙、不滑行）、不受击退。
	if _entity.is_dead():
		# Collider 禁用计时与尸体淡出驱动在 entity_death.gd tick_corpse
		_entity._death.tick_corpse(delta)
		_entity._sync_markers_transform()
		return
	# 眩晕（SWL StunSystem 语义）：既不跑 AI 也不移动，瘫在原地
	if _entity.is_stunned():
		_entity.velocity = Vector2.ZERO
		_entity._ai_move_dir = Vector2.ZERO
		_entity._sync_markers_transform()
		return
	# 暂停冻结由引擎总闸负责（本实体 PAUSABLE：暂停期物理/AI/AnimationPlayer
	# 一并冻结——原 is_paused 自查与"暂停冻结动画"补丁随换闸删除）；
	# 步长经 sim_delta 携带速度档（AI/计时/动画节奏随档位缩放）
	if TimeManager != null:
		delta = TimeManager.sim_delta(delta)
		# y 排序（2.5D 遮挡正确性）：y 越大 z 越高——修"远处单位盖住近处单位的
		# 手/武器"。sim 模式由 BattleSim._write_back 批量写（同一写回点），跳过
	if not _entity._sim_active():
		var zi := int(_entity.global_position.y * 0.1)
		if zi != _entity.z_index:
			_entity.z_index = zi
	# 仅在被 User Control 时处理玩家输入
	if _entity.user_controlled:
		_entity._user_control._handle_player_input(delta)
		_entity._regen.tick_user_control_regen(delta)
	else:
		# AI 控制：先让 AIController 决策（设置 _ai_move_dir），再处理移动。
		# 战斗性能优化：AI 决策与行为状态机降到 30Hz（隔物理帧、传倍增 delta
		# 保持计时/加速度速率；移动仍逐帧平滑；相位按实例奇偶均摊负载）
		_entity._ai_tick_counter += 1
		if _entity._ai_has_physics_update \
				and _entity._ai_tick_counter % _entity._ai_rate_div == _entity._ai_phase % _entity._ai_rate_div:
			_entity._ai_controller.physics_update(delta * float(_entity._ai_rate_div))
		var _ptm := StickProf.t0()
		_entity._handle_ai_input(delta)
		StickProf.t1("实体AI输入", _ptm)
		# 静态分离（soft-body 位置互推）已随固体碰撞语义退役（裁决#40b：
		# 任何单位不被其他单位位移）。非 sim 战斗的"不穿人"由本体的单位层
		# 物理互撞承担（_update_solid_collision_mask：battle 期 mask 开单位层，
		# move_and_slide 贴边停/滑动；聚落期关闭保持原软分离观感）。
		if not _entity._sim_active():
			_entity._motion.update_solid_collision_mask()

	if _entity._sim_active():
		# sim 模式：移动/分离/边界/击退衰减/z_index 全由 BattleSim 批处理；
		# 实体只保留 AI 决策节流 + 意图速度标量/动画 + 硬直/markers。
		_entity._regen.tick_rest_hp_recovery(delta)
		if _entity._hit_stun_timer > 0.0:
			_entity._hit_stun_timer = maxf(0.0, _entity._hit_stun_timer - delta)
		_entity._sync_markers_transform()
		# 玩家建造动画计时（按F敲击后 1.8 秒解除动作锁定）——接管单位不入 sim，
		# 此分支实际不可达；保留判定防未来注册口径变化时漏计时
		if _entity._player_build_timer > 0.0:
			_entity._player_build_timer -= delta
			_entity.set_action_progress(1.0 - _entity._player_build_timer / 1.8)
			if _entity._player_build_timer <= 0.0:
				_entity._player_build_timer = 0.0
				_entity.hide_action_progress()
				_entity.clear_action()
		return

	# 火柴人可在地面范围内上下左右移动（详见 §7.1.1）
	_entity.velocity += _entity._knockback_velocity
	# 零位移早退（perf/battle-30fps）：合成速度≈0 时跳过 move_and_slide——
	# CharacterBody2D 即便零位移也要付一次 body_test_motion 碰撞查询，而全工程
	# 无 is_on_floor/is_on_wall 消费，满编单位逐刻白付；站位由下方 Y/X clamp
	# 维持，减速停止由 _apply_movement 显式写 velocity 完成。击退中非零照常执行。
	if not _entity.velocity.is_zero_approx():
		# 倍速作用于位移积分（暂停原语化）：放大合成速度=放大本帧步长
		# （move_and_slide 为扫掠检测，步长放大不隧穿）；积分后还原语义速度，
		# 下帧由 AI/输入路径重新赋值
		var prev_velocity: Vector2 = _entity.velocity
		if TimeManager != null:
			_entity.velocity = prev_velocity * TimeManager.speed_factor()
		_entity.move_and_slide()
		_entity.velocity = prev_velocity
	# 脱战回血：脱离火线 5s 后 HP 缓慢恢复（上限 25% max_hp；接管单位走接管慢回）
	_entity._regen.tick_rest_hp_recovery(delta)
	# 击退冲量衰减（衰减常量在 entity_death.gd，与 battle_sim.KNOCKBACK_DECAY 同值纪律）
	if _entity._knockback_velocity != Vector2.ZERO:
		var kb_len: float = _entity._knockback_velocity.length()
		var dec: float = ScriptEntityDeath.KNOCKBACK_DECAY * delta
		if kb_len <= dec:
			_entity._knockback_velocity = Vector2.ZERO
		else:
			_entity._knockback_velocity = _entity._knockback_velocity.normalized() * (kb_len - dec)
	# 受击硬直计时递减
	if _entity._hit_stun_timer > 0.0:
		_entity._hit_stun_timer = maxf(0.0, _entity._hit_stun_timer - delta)
	# Y 范围约束：脚部保持在 [ground_y, ground_bottom] 内（口径见
	# _ground_constraints_origin_space 注——HD-2D 图直用，2D 图内收 foot_offset）
	var y_min: float = _entity.ground_y if _entity._ground_constraints_origin_space else _entity.ground_y - _entity.foot_offset
	var y_max: float = _entity.ground_bottom if _entity._ground_constraints_origin_space else _entity.ground_bottom - _entity.foot_offset
	_entity.global_position.y = clampf(_entity.global_position.y, y_min, y_max)
	# X 边界约束
	_entity.global_position.x = clampf(_entity.global_position.x, _entity.map_left, _entity.map_right)
	_entity._sync_markers_transform()
	# 玩家建造动画计时（按F敲击后 1.8 秒解除动作锁定）
	if _entity._player_build_timer > 0.0:
		_entity._player_build_timer -= delta
		_entity.set_action_progress(1.0 - _entity._player_build_timer / 1.8)
		if _entity._player_build_timer <= 0.0:
			_entity._player_build_timer = 0.0
			_entity.hide_action_progress()
			_entity.clear_action()
	# 玩家交互提示（靠近仓库/工地时显示）
	_entity._interaction.update_hint()
	# 按住 E 连续采集（动作锁解除后自动续作）
	if _entity.user_controlled:
		_entity._interaction.try_hold_interact()
