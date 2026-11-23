extends RefCounted
## behavior_attack_summon.gd —— 召唤护卫子域助手（SWL MagikillAi.ShouldCastSummon
## 直译；自 behavior_attack 下沉，行数棘轮口径）。
##
## 语义：档案 summon_count>0 且冷却就绪且敌人进入施法距离时，在自身两侧召唤脆皮
## 护卫（minidon）挡脸——原版法师的生存方案（替代自创风筝）。**同时存活数封顶
## summon_count**：护卫阵亡后才补召（仍受冷却），否则一场长仗每 12s 无限拉人，
## 场上人口爆炸（2026-09-01 观察场反馈根因）。
##
## 宿主保留 `_update_summon(dist, delta)` 薄壳；档案参数经 h._p 读取，实体经
## h.entity 回引（禁类型标注防循环 preload）。

## 宿主 behavior_attack 回引
var h = null
## 召唤冷却剩余（s）
var _summon_cd: float = 0.0
## 本施法者召唤的护卫（存活跟踪：召唤封顶用）
var _summons_alive: Array = []


func _init(host) -> void:
	h = host


## 每 AI 拍推进（宿主 update 调）：清理死者 → 封顶判定 → 冷却/距离门 → 召唤。
func tick(dist: float, delta: float) -> void:
	var count: int = h._pv_summon_count
	if count <= 0:
		return
	# 清理失效/死亡引用，统计存活（原地压缩：原 filter + lambda 每拍新建数组/
	# Callable，召唤系逐拍热路径；参数不注解 Node——数组里存有已释放对象时
	# 类型转换直接报错"Cannot convert Object to Object"，靠 is_instance_valid 兜底）
	var write: int = 0
	for i in _summons_alive.size():
		var s = _summons_alive[i]
		if is_instance_valid(s) and not (s.has_method("is_dead") and s.is_dead()):
			_summons_alive[write] = s
			write += 1
	if write < _summons_alive.size():
		_summons_alive.resize(write)
	if _summons_alive.size() >= count:
		return
	_summon_cd -= delta
	if _summon_cd > 0.0:
		return
	if dist > _trigger_range():
		return
	_summon_cd = h._p("summon_cooldown", 12.0)
	var spawned: Array = _spawn_minidons(mini(count - _summons_alive.size(), count))
	_summons_alive.append_array(spawned)
	if not spawned.is_empty() and h._cap_play_attack:
		h.entity.play_attack()  # 施法动画（Magikill-Spell1）


## 召唤触发距离：施法距离内（贴太远召了也白召）
func _trigger_range() -> float:
	var weapon: Node = h.entity.get_weapon() if h._cap_get_weapon else null
	return weapon.attack_range if weapon != null and "attack_range" in weapon else 280.0


## 生成 count 个护卫：复用 stickman_entity 场景，同阵营参战、持剑、脆皮
func _spawn_minidons(count: int) -> Array:
	var scene: PackedScene = load("res://modules/units/scenes/stickman_entity.tscn")
	if scene == null:
		push_warning("[BehaviorAttack] 护卫场景加载失败，取消召唤")
		return []
	var host: Node = h.entity.get_parent()
	if host == null:
		push_warning("[BehaviorAttack] 施法者无宿主节点，取消召唤")
		return []
	# SWL SpawnMinion 协程 + SummonGroundScorch 地面焦痕语义：护卫从施法者
	# **面朝方向的正前方**冒出（横版语义"前"= facing ±x，2026-09-01 反馈修正——
	# 此前用指向目标的二维向量，目标 y 漂移时出生点跑纵深处 = "正上方"观感），
	# 沿纵深 y 排开；地面焦痕 FX 待素材批次补
	var facing: float = 1.0
	if h.entity != null and h.entity.has_method("get_facing"):
		facing = float(h.entity.get_facing())
	var spawned: Array = []
	# 9q：出生 y 以施法者**脚部** y 为基准（root 参考系不随 body_scale 对齐，
	# 缩放单位的脚部必须按 foot_offset 换算——foot_offset 已随 body_scale 缩放）
	var caster_foot: float = float(h.entity.get("foot_offset")) if "foot_offset" in h.entity else 0.0
	var feet_y: float = h.entity.global_position.y + caster_foot
	for i in count:
		var e: Node2D = scene.instantiate()
		host.add_child(e)
		# SWL minidon 体型：比常规兵种小一圈（原版为 Minion prefab 配置，
		# 本项目经 body_scale 数据字段等价实现；渲染+判定+血条同步缩放）
		if e.has_method("set_body_scale"):
			e.set_body_scale(h._p("summon_body_scale", 0.65))
		var lateral_y: float = (float(i) - (count - 1) * 0.5) * 44.0
		# 9q：护卫脚落在"法师脚部 y + 纵深排开"上，root 反推（护卫自身 foot_offset 已随缩放）
		var e_foot: float = float(e.get("foot_offset")) if "foot_offset" in e else 0.0
		e.global_position = Vector2(h.entity.global_position.x + facing * 72.0,
				feet_y + lateral_y - e_foot)
		if e.has_method("set_user_controlled"):
			e.set_user_controlled(false)
		if e.has_method("set_faction") and h.entity.has_method("get_faction"):
			e.set_faction(h.entity.get_faction())
		# 参战注册（BattleInstance.add_unit：内部会回填 battle_instance 引用）
		if h.entity.has_method("get_battle_instance"):
			var bi: Node = h.entity.get_battle_instance()
			if bi != null and is_instance_valid(bi) and bi.has_method("add_unit"):
				bi.add_unit(e, h.entity.get_faction())
		var wm: Node = e.get_node_or_null("WeaponMount")
		if wm != null:
			wm.weapon_type = 0  # SWORD
		var hc = e.get("health_component")
		if hc != null:
			var hp: float = h._p("summon_hp", 40.0)
			hc.set("max_hp", hp)
			hc.set("hp", hp)
		spawned.append(e)
	return spawned
