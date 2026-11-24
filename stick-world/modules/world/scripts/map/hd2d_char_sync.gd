extends RefCounted
## hd2d_char_sync.gd —— HD-2D 角色同步链（hd2d_map_base 的「2D 实体 → 3D char 宿主」
## 喂入域，2026-11 性能批拆出：行数棘轮口径 + 职责内聚）。
##
## 每渲染帧一遍：实体 → char_rig_3d 宿主的摆位/动画/档位/皮肤/姿态/血条镜像。
## 性能设计（勿回退成逐帧反射）：
##  - 每实体记录（_recs）缓存逐帧恒定的身份件：billboard 宿主、血条节点、
##    观测口引用、能力位（caps 位集）、上次下发的武器/盾/盾姿态；
##  - 外设段（劳作条/武器/皮肤/姿态）按实例 id 低两位错峰 2/4 拍——都是离散
##    状态镜像，显示滞后 ≤4 帧不可见，换来每帧只碰 1/4 单位；
##  - 血条快照按条图集回读节拍（4 帧一拍，见 char_bar_atlas.READ_EVERY）拉取；
##  - 渐隐 alpha 是唯一逐帧外设（连续量）。
##
## 生命周期：宿主 map 实例持有一份（RefCounted 随 map 释放）；延迟绑定，
## 地图重复 _ready 时用 reset() 清记录。
## 每实体记录：{ch=宿主, caps=能力位集, visual=观测口, mount=武器挂载, bar=血条节点,
## bar_ready=数据模式已切, wpn/shd/sw/si = 上次下发的武器/盾/盾姿态}
var _recs: Dictionary = {}
## 空镜像状态哨兵（无观测口实体用，避免逐帧建字典）
const _EMPTY_MS := {}
## 地面抬升查询可用性（HD 世界实现决定；逐帧 has_method 无意义——整场景恒定）
var _ground_lift_on: bool = true
## 本帧是否到「血条快照重拍」拍点（4 帧一拍，与 char_bar_atlas.READ_EVERY 同拍）
var _bar_feed_due: bool = true
## 能力位（rec["caps"] 的位定义）
const CAP_BRACKET := 1
const CAP_WORLD_POS := 2
const CAP_ANIM := 4
const CAP_ANIM_SPEED := 8
const CAP_AIM_PITCH := 16
const CAP_TIER := 32
const CAP_ALPHA := 64
const CAP_WORK := 128
const CAP_WEAPON := 256
const CAP_SHIELD := 512
const CAP_SKIN := 1024
const CAP_STANCE := 2048
const CAP_BAR := 4096
const CAP_USER_CTRL := 8192
const CAP_VISUAL_MIRROR := 16384


## 换图/重装时清记录（地图重复 _ready 或地图实例换代）
func reset() -> void:
	_recs.clear()


func tick(m) -> void:
	if m._hd == null or not m._hd.has_method("spawn_character"):
		return
	_ground_lift_on = m._hd.has_method("get_ground_lift_world")
	var pf: int = Engine.get_process_frames()
	_bar_feed_due = (pf & 3) == 0
	var frame_phase: int = pf & 3
	var alive: Dictionary = {}
	for e in m.get_entities():
		# freed 实体（观察场清场等）先于类型判断——对已释放对象做 is 运算会报
		# "Trying to cast a freed object"
		if not is_instance_valid(e) or e is not Node2D:
			continue
		# 只有火柴人角色有 billboard：箭矢/法术弹等弹道体也挂在 entity_host
		# （武器远程开火的 parent = 实体父节点），此前每支箭被生成一个整版
		# SubViewport billboard（idle 鬼影立在插箭点上）+ play("<null>")
		# 动画状态机三连报错（str(null) 字面化）+ 每箭一个 SubViewport 的浪费
		if e is not StickmanEntity:
			continue
		var body := e as Node2D
		# 2D 骨架树已随「视觉唯一骨架」删除（实体侧按图自删）：全部实体直接
		# 走 billboard 镜像，动画数据源 = 实体 _current_anim（状态先行推进）
		var id: int = e.get_instance_id()
		var ch: Node3D = m._char_map.get(id)
		if ch == null or not is_instance_valid(ch):
			ch = m._hd.spawn_character()
			m._char_map[id] = ch
		alive[id] = ch
		# 能力位/血条节点/观测口一次性解析（性能批）：这些逐帧恒定，原实现逐帧
		# has_method ×十余次 + get_node_or_null("HealthBar") 是同步链的固定税
		var rec = _recs.get(id, null)
		if rec == null or rec.get("ch", null) != ch:
			rec = {}
			_recs[id] = rec
			_build_rec(e, body, ch, rec)
		# 无类型别名 = 动态调用的合规面（char_rig_3d 的喂入 API 不是 Node3D 成员；
		# 实体侧 get_facing/is_dead/get_action_progress/get_equip_skin 同理）
		var h = ch
		var b = body
		# 帧成本分账（STICK_PROF=1）：同步链分「核心」（摆位/动画/档位）与
		# 「外设」（渐隐/劳作条/武器/皮肤/姿态/血条）两段——判缓存该压哪段
		var pt_core: int = StickProf.t0()
		var caps: int = int(rec["caps"])
		# user_controlled 玩家：脚下四角框走 3D（同空间同相机；2D 画布框会与角色脱钩）
		if caps & CAP_BRACKET:
			h.set_bracket_visible((caps & CAP_USER_CTRL) != 0 and e.is_user_controlled())
			# y 行走带 → 3D 纵深 z（道具/树同一映射，遮挡自动正确）；1 格 = CELL_PX
		var z: float = (body.position.y - m.depth_y_min) / m.CELL_PX
		var vel: Vector2 = (body as CharacterBody2D).velocity if body is CharacterBody2D else Vector2.ZERO
		var moving: bool = vel.length_squared() > 25.0
		# 台面/台后地面抬升：落点在路肩前缘以内且墙内 → 脚底抬到台面标高
		var lift: float = 0.0
		if _ground_lift_on:
			lift = float(m._hd.get_ground_lift_world(body.position.x / m.CELL_PX, z))
		var flipped: bool = b.get_facing() < 0
		h.set_world_pos(body.position.x / m.CELL_PX, z, flipped,
				m.depth_scale_at(body.position.y), lift)
		# 探针对账口：喂入时刻的原始 2D 坐标（零公式同空间比对用）
		h.last_fed_xz = Vector2(body.position.x, body.position.y)
		# 动画镜像（战场观感重构批1 #8/#9）：走 visual_controller 镜像观测口——
		# 单次变体/同名重播序号/循环速率都从这出；播完回切由实体侧软件计时驱动。
		var visual: Variant = rec.get("visual")
		var ms: Dictionary = visual.get_mirror_anim_state() 				if (caps & CAP_VISUAL_MIRROR) else _EMPTY_MS
		var anim: String = str(ms.get("anim", ""))
		if anim.is_empty():
			anim = str(body.get("_current_anim"))
		if anim.is_empty():
			anim = "walk" if moving else "idle"
		h.set_anim(anim, int(ms.get("seq", -1)), str(ms.get("swap", "")))
		if caps & CAP_ANIM_SPEED:
			h.set_anim_speed(float(ms.get("speed", 1.0)))
		if caps & CAP_AIM_PITCH:   # 拉弓瞄准俯仰（SWL Archer._currentAim 镜像）
			h.set_aim_pitch(float(ms.get("aim_pitch", 0.0)))
		# LOD 频率透传（规模化批）：实体侧档位频率 → 隐藏 rig 推进频率
		#（-1 未下发保持全速；接管单位恒全速——玩家视点所在身体）
		if caps & CAP_TIER:
			var uc: bool = (caps & CAP_USER_CTRL) != 0 and e.is_user_controlled()
			h.set_perf_tier(2, 60.0 if uc else float(e.get("lod_anim_hz")))
		StickProf.t1("同步核心", pt_core)
		var pt_ex: int = StickProf.t0()
		# 尸体渐隐（#8）：实体死亡后自身 modulate.a 由淡出 tween 逐帧压低，
		# 镜像整卡透明度同步跟值——实体 queue_free 那帧卡已近全透明，无瞬删跳变
		#（唯一必须逐帧的外设：淡出是连续量）
		if (caps & CAP_ALPHA) and b.is_dead():
			h.set_master_alpha(float((body as CanvasItem).modulate.a))
		# 其余外设（劳作条/武器/盾/皮肤/盾姿态）都是**离散状态镜像**（换装、
		# 举盾、进度档），按实例 id 分桶错峰 2/4 拍——逐帧轮询它们的反射调用
		#（dynamic get + 观测口）在 100 单位混战里是同步链最贵的一段，而显示
		# 滞后 ≤2-4 帧（30fps 下 66-133ms）在这些状态上不可见。
		var phase: int = id & 3
		if phase == frame_phase:
			# 劳作进度镜像：billboard 自带 3D 头顶条（-1 = 隐藏；采集/派工/搬运同源）
			if caps & CAP_WORK:
				h.set_work_progress(float(b.get_action_progress()))
			# 武器/工具镜像：2D 骨架已隐藏，武器须挂进 billboard 内部骨架
			# （职业识别走武器——工具不渲染 = 村民"没有职业"的观感）
			if caps & CAP_WEAPON:
				var mount = rec["mount"]
				if is_instance_valid(mount):
					var wt: int = int(mount.get("weapon_type"))
					if wt != int(rec.get("wpn", -1)):
						rec["wpn"] = wt
						h.set_weapon_type(wt)
					if caps & CAP_SHIELD:
						var sh: bool = bool(mount.shield_visual_enabled())
						if sh != bool(rec.get("shd", false)):
							rec["shd"] = sh
							h.set_shield_visible(sh)
			if caps & CAP_SKIN:
				h.set_equip_skin(b.get_equip_skin())   # 护甲皮肤镜像（幂等快路径）
			# 盾姿态镜像（盾姿态分层，计划 5）：2D 侧换装依赖 rig（billboard 图为 null
			# 不生效），经 VisualController 观测口拿当前生效 walk/idle 动画名，镜像层
			# 自行换装（举盾行军 block_walk / 举盾待命 block_crouch 在 billboard 可见）
			if caps & CAP_STANCE:
				var stance: Dictionary = visual.get_stance_anims()
				var walk_a := str(stance.get("walk", ""))
				var idle_a := str(stance.get("idle", ""))
				if walk_a != str(rec.get("sw", "")) or idle_a != str(rec.get("si", "")):
					rec["sw"] = walk_a
					rec["si"] = idle_a
					h.set_stance_anims(walk_a, idle_a)
		# 血条随骨架进 billboard：2D 血条切数据模式（停画、状态机照跑——在战/
		# 掉血/悬浮/LOD 语义全留实体侧），快照喂镜像（画布坐标与 3D 投影对不上，
		# 2D 直画会飘；数据模式 = 同一实现两处渲染）。
		# 快照按条图集回读节拍喂（4 帧一拍，见 char_bar_atlas.READ_EVERY）——
		# 条图集本就 15Hz 出图，逐帧建快照字典纯浪费
		if caps & CAP_BAR:
			var bar = rec["bar"]
			if not bool(rec.get("bar_ready", false)):
				rec["bar_ready"] = true
				bar.set_crowd_data_mode(true)
			if _bar_feed_due:
				h.apply_health_state(bar.call("get_bar_state"))
		StickProf.t1("同步外设", pt_ex)
	# 清理已消失实体（死亡/切图）
	for id in m._char_map.keys():
		if not alive.has(id):
			# 无类型取值：卡可能在场景切换等路径被释放，类型化赋值会炸
			# "invalid previously freed instance"
			var ch = m._char_map[id]
			if ch != null and is_instance_valid(ch):
				ch.queue_free()
			m._char_map.erase(id)
			_recs.erase(id)


## 同步记录装配（每实体一次）：解析能力位 + 缓存血条节点/观测口引用。
## 只在首次见到该实体（或 billboard 宿主换新）时跑——逐帧路径只读记录。
func _build_rec(e: Node, body: Node2D, ch: Node3D, rec: Dictionary) -> void:
	var caps := 0
	if ch.has_method("set_bracket_visible"):
		caps |= CAP_BRACKET
	if ch.has_method("set_world_pos"):
		caps |= CAP_WORLD_POS
	if ch.has_method("set_anim"):
		caps |= CAP_ANIM
	if ch.has_method("set_anim_speed"):
		caps |= CAP_ANIM_SPEED
	if ch.has_method("set_aim_pitch"):
		caps |= CAP_AIM_PITCH
	if ch.has_method("set_perf_tier"):
		caps |= CAP_TIER
	if ch.has_method("set_master_alpha"):
		caps |= CAP_ALPHA
	if ch.has_method("set_work_progress") and body.has_method("get_action_progress"):
		caps |= CAP_WORK
	if ch.has_method("set_weapon_type"):
		caps |= CAP_WEAPON
	if ch.has_method("set_shield_visible"):
		var mount: Node = body.get("weapon_mount")
		if mount != null and is_instance_valid(mount) and mount.has_method("shield_visual_enabled"):
			caps |= CAP_SHIELD
	if ch.has_method("set_equip_skin"):
		caps |= CAP_SKIN
	if ch.has_method("set_stance_anims"):
		caps |= CAP_STANCE
	if is_instance_valid(e) and e.has_method("is_user_controlled"):
		caps |= CAP_USER_CTRL
	# 观测口（VisualController）与血条节点：引用一次性解析，勿逐帧反射
	var visual: Variant = body.get("_visual")
	var has_visual: bool = visual != null and is_instance_valid(visual)
	if has_visual and visual.has_method("get_mirror_anim_state"):
		caps |= CAP_VISUAL_MIRROR
	rec["visual"] = visual if has_visual else null
	var mount2: Node = body.get("weapon_mount")
	rec["mount"] = mount2 if mount2 != null and is_instance_valid(mount2) else null
	var bar: Node = body.get_node_or_null("HealthBar")
	if (bar != null and bar.has_method("set_crowd_data_mode")
			and bar.has_method("get_bar_state") and ch.has_method("apply_health_state")):
		caps |= CAP_BAR
		rec["bar"] = bar
		rec["bar_ready"] = false
	else:
		rec["bar"] = null
	rec["caps"] = caps
	rec["ch"] = ch
	rec["wpn"] = -1
	rec["shd"] = false
	rec["sw"] = ""
	rec["si"] = ""



