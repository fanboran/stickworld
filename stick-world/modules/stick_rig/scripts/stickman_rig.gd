@tool
class_name StickmanRig
extends Skeleton2D
## 火柴人渲染骨架（主控制器）
##
## Skeleton2D + Bone2D 主控制器：协调骨骼、纹理、动画、武器；Inspector 可调厚度/颜色/缩放/武器。
## 身体色不做身份染色：阵营识别走血条（HealthBarIndicator），职业识别走武器变体；
## 火柴人身体恒为 Skeleton.DEFAULT_BODY，任何按阵营/职业改身体色的做法都不在此处开口子。

const Skeleton := preload("res://modules/stick_rig/scripts/stickman_skeleton.gd")
const Anims := preload("res://modules/stick_rig/scripts/stickman_anims.gd")
const Weapon := preload("res://modules/stick_rig/scripts/stickman_weapon.gd")
## 装备皮肤（护甲/头盔分档外观；units 经实体 feed spec，本类只管按档落地）
const Armor := preload("res://modules/stick_rig/scripts/stickman_armor.gd")
## 装备皮肤子域（spec 归一化/幂等/批渲染重建触发；见 stickman_rig_skin.gd）
const SkinDomain := preload("res://modules/stick_rig/scripts/stickman_rig_skin.gd")
const OverlayScript := preload("res://modules/stick_rig/scripts/procedural_overlay.gd")
const BatchRig := preload("res://modules/stick_rig/scripts/stickman_batch_rig.gd")
## 低帧率分桶子域（阈值/重估/叠加层同步；机制注释随码迁移）
const StaggerDomain := preload("res://modules/stick_rig/scripts/stickman_rig_stagger.gd")
## 分桶重估节拍（s）：fps 引擎侧每秒更新，1s 重估防档位抖动
const STAGGER_REEVAL: float = 1.0

# ===== 动画状态名（公共 API 用） =====
const ANIM_IDLE := "idle"
const ANIM_WALK := "walk"
const ANIM_RUN := "run"
const ANIM_ATTACK := "attack"
const ANIM_DEAD := "dead"
const ANIM_DEAD_HEADSHOT := "dead_headshot"
const ANIM_HIT := "hit"
const ANIM_HIT_FRONT := "hit_front"
const ANIM_HIT_BACK := "hit_back"

# ===== 武器类型枚举（待扩展） =====
enum WeaponType { SWORD, SPEAR, BOW, SHIELD, UNARMED }

# ===== Inspector 可调参数 =====
@export var stick_scale: float = 1.0:
	set(v):
		stick_scale = v
		_rebuild_pending = true
@export var thickness_scale: float = 1.0:
	set(v):
		thickness_scale = v
		_rebuild_pending = true
@export var weapon_color: Color = Skeleton.DEFAULT_WEAPON:
	set(v):
		weapon_color = v
		_rebuild_pending = true
@export var guard_color: Color = Skeleton.DEFAULT_GUARD:
	set(v):
		guard_color = v
		_rebuild_pending = true
@export var outline_color: Color = Skeleton.DEFAULT_OUTLINE:
	set(v):
		outline_color = v
		_rebuild_pending = true
@export var weapon_scene: PackedScene:
	set(v):
		weapon_scene = v
		_refresh_weapon(Skeleton.WEAPON_ATTACH_R)
@export var offhand_scene: PackedScene:
	set(v):
		offhand_scene = v
		_refresh_weapon(Skeleton.WEAPON_ATTACH_L)
## 逐实例强制矢量肢体（HD-2D 搬运 sprite_*）；进树前设置，不碰全局环境变量。
@export var force_vector_limbs: bool = false

# ===== 运行时引用 =====
var _bones: Dictionary = {}
var _sprites: Dictionary = {}
## 装备皮肤部件表（StickmanArmor.build 产物；键 = 部件名，值含 cont/fill/stroke）
var _armor: Dictionary = {}
## 装备皮肤子域（spec 状态在子域；宿主只留 apply/get 薄壳）
var _skin = SkinDomain.new()
## 批渲染层（MultiMesh 桶；null = 旧矢量部件路径——编辑器/A-B 对照/回滚）
var _batch: RefCounted = null
var _anim_player: AnimationPlayer
var _anim_tree: AnimationTree
var _state_machine: AnimationNodeStateMachinePlayback
var _current_anim: String = ANIM_IDLE
var _weapon_r: Node2D
var _weapon_l: Node2D
var _rebuild_pending: bool = false
## 描边补偿当前已应用的画布缩放（-1 = 未初始化，首帧强制应用一次）
var _outline_canvas_scale: float = -1.0
## 上次描边补偿的 rig 自身缩放（body_scale 变化时触发重补偿，与画布缩放同口径）
var _outline_rig_scale: float = -1.0
## 受击插播计时（>0 表示正在受击动画，倒计时结束后回切到 _hit_return_to）
var _hit_timer: float = -1.0
## 死亡终态（2026-08-31 观察场审计）：dead/dead_headshot 播出后置位，
## rig 层拒绝一切后续动画请求（受击插播/硬直回切/攻击都不会再覆盖死亡动画）。
## 场景：单位在受击硬直中被补刀打死——_on_died 播 dead，但 _hit_timer 仍在
## 倒计时，计时到 0 travel(_hit_return_to) 会把死亡动画覆盖回站立（"尸体站起来"）。
var _dead: bool = false
## 受击前状态（动画播完后回切）
var _hit_return_to: String = ANIM_IDLE
## 已发送 animation_finished 的 state（防重复触发；离开该 state 后重置）
var _finished_sent_state: String = ""
## ── 小兵渲染代理（§十四 crowd_renderer）──
## hook 有效 = 本 rig 退居代理模式：AnimationTree 停用、rig 隐藏（武器由
## 代理 reparent 出去自驱）、play/play_hit 播报给代理；animation_finished
## 由代理检测 t ≥ 动画时长后经本信号补发（消费方无感知）。解除 hook
## （接管/退出代理）即恢复富管线。
var _crowd_hook: Callable = Callable()


## 进入/退出小兵代理模式。进入时停动画、藏 rig；退出时恢复（可见 + LOD
## 下一拍自动重设动画频率；接管单位勿进入代理）。
func set_crowd_hook(hook: Callable) -> void:
	_crowd_hook = hook
	var on: bool = hook.is_valid()
	visible = not on
	if on:
		# 完全暂停档：动画停（hz=0 短路见 set_anim_update_hz）+ 解算/推进冻结
		set_anim_update_hz(0.0)
		if _anim_tree != null and _anim_tree.active:
			_anim_tree.active = false
	else:
		# 恢复：交给 LOD 下一拍重设（或立即全速，接管场景由实体侧再调）
		visible = true


## 是否处于小兵渲染代理模式（LOD 的 rig 可见性/动画频率管辖据此让位）
func is_crowd_proxied() -> bool:
	return _crowd_hook.is_valid()
## 动画事件派发状态：当前跟踪的动画名
var _event_anim: String = ""
## 动画事件派发状态：上一帧播放位置（用于检测重播/循环回绕）
var _event_last_pos: float = -1.0
## 动画事件派发状态：本轮已发射的事件键集合（"事件名@时间"）
var _fired_events: Dictionary = {}

## ── LOD 动画节流（战斗级，UnitLodDirector 驱动；未接入时零变化）──
## 程序化叠加层引用（_init_procedural_overlay 时缓存，hz 变化时同步转发）
var _overlay: Node2D = null
## 驱动模式：true = AnimationTree 自动处理已停用（active=false），由本节点
## 按节流频率手动 advance 推进。一旦进入就不再回退自动处理（见 set_anim_update_hz）。
var _anim_driven: bool = false
## 当前动画更新频率（Hz；<=0 完全暂停，>=60 全速每帧推进）
var _adv_hz: float = 0.0
## 节流档累积器（真实渲染帧 delta 累积，达到 1/hz 批量 advance）
var _adv_accum: float = 0.0
## 显式暂停闸门（set_anim_paused 置位）：暂停优先于 LOD 档，冻结累积推进
var _pause_gate: bool = false

## 姿态推进帧戳（规模化批）：最近一次动画推进发生的渲染帧号。HD-2D 宿主
## （char_rig_3d）变化门控据此跳写（槽位行跨帧持久，未推进帧零成本无闪断）。
## 自动模式每帧刷新；LOD 驱动模式只在真推进帧刷新；暂停期不刷新。
var last_advance_frame: int = -1
## （骨架解算限频机制 _solve_hz/_solve_accum 已随刀③删除：修改器栈默认禁用、
##   骨架内部处理永久关闭，见 _init_ik 注——无解算可限频。历史机制存档：
##   曾用 set_process_internal 逐帧开关按 min(动画hz,30) 限频修改栈解算；
##   execute_modifications 脱离内部处理调用会把 IK 结果直写骨骼致肢体塌折，
##   不可用作手动解算出口——刀③若重做代码解算，需解析解自管姿态、绕开
##   非持久 override，参考 docs/技术/架构/场景与战斗/战斗与AI.md §TwoBoneIK。）

## ── 低帧率分桶（stagger 补偿，96 满编渲染侧墙专项；机制与收益史在
## stickman_rig_stagger.gd 子域——阈值常量/重估/叠加层同步都在那边）──
var _stagger = StaggerDomain.new()   # RefCounted 子域实例（随 rig 释放）
var _stagger_seed: int = 0
## 当前桶数（1 = 关闭；重估见子域 reeval）
var _stagger_k: int = 1
## 桶数重估计时器（fps 引擎侧每秒更新，1s 重估防档位抖动）
var _stagger_timer: float = 0.0
## 分桶总开关（set_anim_update_hz 第二参下发；HD-2D 宿主链传 false——
## 该链槽位门控已把跳帧行写成本归零，分桶只剩姿态冻结帧的代价）
var _stagger_enabled: bool = true

## 动画播放结束信号（反编译参考实装 C）：LOOP_NONE 动画播完时发射（对应传奇 UpdateFinishAnimation）。
## 供攻击播完回切、受击播完回切、未来动作节奏（如 build 敲击）等使用。
signal animation_finished(anim_name: String)

## 动画内嵌事件信号（复刻 Spine animations[].events[] / 传奇 AnimationSpec.Events[]）。
## 播放位置越过事件时间点时发射一次；切状态或播放位置回退（重播/循环）后重新计数。
## 事件由 tools/baking/spine_import.gd 从解包 Spine JSON 导出为动画元数据：
##   Hit（命中帧）/ Sound（音效，value=音效名）/ Drawn（弓拉满）/ Mine（矿工敲击）。
## 消费方（WeaponMount）一律读真值，禁止再写"命中帧 = 动画进度 × 拍脑袋比例"。
signal animation_event(anim_name: String, event_name: String, value: String)


# ============================================================
#  生命周期
# ============================================================

func _ready() -> void:
	_init_bones()
	_init_ik()
	_init_animations()
	_init_weapons()
	# 程序化叠加层（Stick Fight 关节物理/惯性风格；纯算法，动画之上叠加）
	_init_procedural_overlay()


## 通知路由：VISIBILITY_CHANGED——重新可见时补一次批渲染 pose 写入（不可见期
## flush 跳过并保留脏标记，此通知兜底"LOD FAR 档隐藏 → 回到近档"的首帧；
## 旧矢量路径无此需求）。（INTERNAL_PROCESS 标脏分支已随刀③删除：骨架内部
## 处理永久关闭、不再有解算落地帧，姿态脏标记源只剩动画推进与叠加层。）
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		if _batch != null and is_visible_in_tree():
			_batch.mark_dirty()


## 程序化叠加层改写骨骼/IK 标记后的通知（叠加层 _on_frame 每次实际叠加后调用；
## 批渲染 pose 缓冲随之标脏，旧矢量路径无操作——节点树直接渲染无需快照）
func notify_pose_dirty() -> void:
	if _batch != null:
		_batch.mark_dirty()


## 隔帧计数（战斗性能优化）：动画结束/事件检测为"越过时间点"语义，
## 30Hz 采样不漏事件（最多晚 1 帧触发），196 单位混战省一半逐帧检测开销
var _tick_frame_counter: int = 0


func _process(delta: float) -> void:
	if _state_machine == null and _anim_tree != null:
		_state_machine = _anim_tree.get("parameters/playback")
	if _rebuild_pending:
		_rebuild_pending = false
		_do_rebuild()
	# 描边屏幕像素恒定：画布缩放变化时批量刷描边宽（缩放变化=滚轮/改窗，低频事件；
	# 平时每帧只有一次取矩阵+浮点比较的开销。编辑器内不补偿，保持设计空间观感）
	if not Engine.is_editor_hint() and not outline_zoom_external:
		_update_outline_zoom()
	# 批渲染 pose 脏标记（自动驱动模式）：AnimationTree 自主推进，无法感知姿态
	# 变化帧，保守每帧标脏（无动画树则姿态恒定，跳过）
	if _batch != null and not _anim_driven and _anim_tree != null:
		_batch.mark_dirty()
	# LOD 驱动模式推进：自动处理已停用，按节流频率手动 advance（先于事件轮询，
	# 保证 _check_animation_finished/_check_animation_events 读到最新播放位置）
	if _anim_driven and _anim_tree != null and not _pause_gate:
		# 低帧率分桶重估（低频；见 _stagger_k 注）
		_stagger_timer -= delta
		if _stagger_timer <= 0.0:
			_stagger_timer = STAGGER_REEVAL
			_reeval_stagger()
		# 节流累积每帧照加（含分桶跳过帧）：跳过帧不累积会让推进帧只推单帧
		# delta，动画时间流速 = 墙钟/k（k=2 半速慢动作）；累积后推进帧一次
		# 推进整个累积量，动画时间与墙钟同步。
		if _adv_hz < 60.0:
			_adv_accum += delta
		# 分桶推进门：跳过帧跳「动画推进」，批渲染 flush 尾部按桶门控——
		# 姿态源只剩动画 track（持久 bone pose）与叠加层（绝对设置=基准+偏移，
		# 跳过帧保持上次值），跳过帧显示连续无闪烁。（刀③前的历史坑存档：
		# 当时解算跑修改器栈的非持久 override，跳解算帧渲染回退未解算姿态
		# = "肢体飞"；栈已禁用，该约束不复存在。）
		if _stagger_k <= 1 \
				or Engine.get_process_frames() % _stagger_k == _stagger_seed % _stagger_k:
			var adv := 0.0
			if _adv_hz >= 60.0:
				adv = delta
			elif _adv_accum >= 1.0 / _adv_hz:
				adv = _adv_accum
				_adv_accum = 0.0
			if adv > 0.0:
				_anim_tree.advance(adv)
				last_advance_frame = Engine.get_process_frames()
				# 批渲染：本帧推进改写姿态 → 标脏（flush 在 _process 尾部消费）
				if _batch != null:
					_batch.mark_dirty()
	# 自动模式帧戳刷新（规模化批）：未接 LOD 时 AnimationTree 每帧自主推进
	# 姿态恒变——门控消费方据此视作恒脏（与旧逐帧全写行为一致）
	if not _anim_driven:
		last_advance_frame = Engine.get_process_frames()
	# 受击插播倒计时：动画播完回切到受击前状态（反编译参考实装 B）
	if _hit_timer > 0.0:
		_hit_timer -= delta
		if _hit_timer <= 0.0 and _state_machine != null and not _dead:
			_state_machine.travel(_hit_return_to)
			_current_anim = _hit_return_to
	# 批渲染 pose 快照：此处骨骼 = 本帧最终合成姿态（推进 + 解算 + 程序化叠加）。
	# 分桶跳过帧不写缓冲（缓冲保持推进帧的解算后姿态，显示连续无闪烁）；
	# 跳过帧解算的 mark_dirty 保留，推进帧 flush 一次补写到最新。
	if _batch != null and (_stagger_k <= 1 \
			or Engine.get_process_frames() % _stagger_k == _stagger_seed % _stagger_k):
		_batch.flush()
	_tick_frame_counter += 1
	if _tick_frame_counter % 2 != 0:
		return
	# 动画结束检测（反编译参考实装 C）：LOOP_NONE 动画播完发射 animation_finished
	_check_animation_finished()
	# 动画内嵌事件派发（Spine events[] 复刻）：越过事件时间点时发射 animation_event
	_check_animation_events()


## LOOP_NONE 动画播完检测：当前 state 播放位置 >= 动画长度时发射 animation_finished（仅一次）。
## 对应传奇 AnimationSystem.UpdateFinishAnimation；供攻击/受击等单次动画结束驱动回切或后续逻辑。
func _check_animation_finished() -> void:
	if _state_machine == null:
		return
	var cur: String = _state_machine.get_current_node()
	if cur.is_empty() or cur == "Start" or cur == _finished_sent_state:
		return
	# 只对 LOOP_NONE 动画发结束信号（循环动画永不结束）；
	# 循环属性按变体真源判（池变体与基础动画资源不同，见 _resolve_state_anim）
	var anim: Animation = null
	if _anim_player != null:
		var res_name := _resolve_state_anim(cur)
		if _anim_player.has_animation(res_name):
			anim = _anim_player.get_animation(res_name)
	if anim == null or anim.loop_mode != Animation.LOOP_NONE:
		return
	var len: float = _state_machine.get_current_length()
	var pos: float = _state_machine.get_current_play_position()
	if len > 0.0 and pos >= len - 0.02:
		_finished_sent_state = cur
		animation_finished.emit(cur)


## 动画内嵌事件派发：当前动画播放位置越过 anim_events 中任一事件时间点 → 发射一次。
## 事件表来自动画资源元数据（spine_import 从 Spine JSON 导出；无元数据则静默跳过）。
## 事件表按动画名缓存（元数据运行期不变），免每隔帧 get_meta 反射。
## 重播判定：切换动画、或播放位置回退（LOOP 动画回绕 / 重新 travel）→ 清空已发集合。
var _events_cache: Dictionary = {}

func _check_animation_events() -> void:
	if _state_machine == null or _anim_player == null:
		return
	var cur: String = _state_machine.get_current_node()
	if cur.is_empty() or cur == "Start":
		return
	# 事件表取状态节点当前引用的变体资源（池变体 Hit 时刻与基础动画不同，
	# 见 _resolve_state_anim）；发射名保持状态名（消费方按状态过滤）
	var res_name := _resolve_state_anim(cur)
	if not _anim_player.has_animation(res_name):
		return
	var events: Array
	if _events_cache.has(res_name):
		events = _events_cache[res_name]
	else:
		var anim: Animation = _anim_player.get_animation(res_name)
		events = []
		if anim != null and anim.has_meta("anim_events"):
			events = anim.get_meta("anim_events")
		_events_cache[res_name] = events
	if events.is_empty():
		return
	var pos: float = _state_machine.get_current_play_position()
	if cur != _event_anim or pos < _event_last_pos - 0.001:
		_event_anim = cur
		_fired_events = {}
	_event_last_pos = pos
	for e in events:
		var t: float = float(e["time"])
		if pos < t:
			continue
		# 同帧多事件（如 Sound + Hit 同时点）各发一次：键含时间以区分
		var key: String = "%s@%.4f" % [e["name"], t]
		if _fired_events.has(key):
			continue
		_fired_events[key] = true
		animation_event.emit(cur, str(e["name"]), str(e["string"]))


# ============================================================
#  初始化
# ============================================================

## 程序化叠加层：创建为骨架子节点，动画之上叠加惯性/呼吸/弹性（非 IK 骨骼 + IK 手目标）
func _init_procedural_overlay() -> void:
	if get_node_or_null("ProceduralOverlay") != null:
		return
	var overlay := Node2D.new()
	overlay.name = "ProceduralOverlay"
	overlay.set_script(OverlayScript)
	add_child(overlay)
	# OverlayScript 非 @tool：编辑器里本节点是 placeholder 实例，setup 不可调用。
	# overlay 是纯运行时动态效果（速度惯性/攻击回弹/受击抖动），编辑器内无需接线；
	# 未接线的 overlay 有 _skeleton 空值守卫，_physics_process 会静默返回。
	if not Engine.is_editor_hint():
		overlay.call("setup", self, self)
	_overlay = overlay


func _init_bones() -> void:
	var colors := _make_colors()
	# 批渲染开关（默认开；旧矢量部件路径原样保留做 A/B 对照与回滚，编辑器恒走旧路径）
	var batch_on: bool = not Engine.is_editor_hint() and not force_vector_limbs and BatchRig.is_enabled()
	var batch: RefCounted = BatchRig.new() if batch_on else null
	if get_node_or_null("hip") != null:
		Skeleton.reorder_render_order(self)
		_bones = Skeleton.collect_nodes(self)["bones"]
		# .tscn 骨骼 + 运行时矢量肢体（场景不再预置贴图精灵）
		if not batch_on:
			_sprites = Skeleton.build_limbs(self, _bones, thickness_scale, colors)
	else:
		# 首次打开：从零构建骨骼 + 矢量肢体（批渲染路径只建骨骼，部件归 MultiMesh 桶）
		var result := Skeleton.build_from_scratch(self, thickness_scale, colors, not batch_on)
		_bones = result["bones"]
		_sprites = result["sprites"]
	# 护甲皮肤：身体部件压到骨最前（覆盖序），再挂全量护甲部件（隐藏起步）。
	# 必须在 batch.setup 之前建好——批渲染 setup 扫描 rig 树里的可见部件。
	Armor.reorder_limbs_before_bones(self)
	_skin.install(self)
	if batch != null:
		if batch.setup(self, _bones, thickness_scale, colors):
			_batch = batch
		else:
			# 批渲染构建失败（骨骼缺失等）：回退旧矢量路径，行为与旧版完全一致
			_sprites = Skeleton.build_limbs(self, _bones, thickness_scale, colors)


## 组装颜色表（矢量肢体直接消费）
## body 恒为 Skeleton.DEFAULT_BODY：身体不做身份染色（见类头）。
func _make_colors() -> Dictionary:
	return {
		"body": Skeleton.DEFAULT_BODY,
		"weapon": weapon_color,
		"guard": guard_color,
		"outline": outline_color,
	}



func _init_ik() -> void:
	# 运行时通过遍历骨骼修正 bone_idx，避免 .tscn 中写死的索引和实际不匹配
	var stack := get_modification_stack()
	if stack == null:
		push_warning("[IK] modification_stack 为 null，IK 不会执行")
		return
	# 强制每个实例拥有独立的 modification stack 副本，避免多实例共享同一资源导致 IK 冲突
	if not Engine.is_editor_hint():
		var unique_stack := stack.duplicate(true) as SkeletonModificationStack2D
		if unique_stack != null:
			set_modification_stack(unique_stack)
			stack = unique_stack
	# 构建骨骼名->索引映射
	var bone_name_to_idx: Dictionary = {}
	for idx in range(get_bone_count()):
		var b := get_bone(idx)
		if b:
			bone_name_to_idx[b.name] = idx
	# NodePath 解析失败的修改器必须整条移除（收集后倒序删，避免中途移位）。
	# 约束：TwoBoneIK 的 joint idx 在 tscn 里是"写死的历史值"，只有 NodePath 解析
	# 成功时才会被 _init_ik 按骨名校正。解析失败却保留修改器 = 残留 idx 继续生效，
	# 会误驱动别的骨骼——08-30"独立场景全身横躺 ~90°"事故根因：骨链重排后
	# 腿 IK NodePath 失配，残留 idx (0,1)=新链的 (hip,spine_root)，腿 IK 把
	# 根骨 hip 拽向脚部目标 → 全身横躺（详见 tools/baking/render_weapon_check.gd 头注释）。
	var _dead_mods: PackedInt64Array = []
	for i in range(stack.modification_count):
		var mod := stack.get_modification(i) as SkeletonModification2DTwoBoneIK
		if mod == null:
			push_warning("[IK] modification ", i, " 不是 TwoBoneIK")
			continue
		# 通过 NodePath 找到 Bone2D 节点，再用名称查实际索引
		var bone1 := get_node_or_null(mod.joint_one_bone2d_node) as Bone2D
		var bone2 := get_node_or_null(mod.joint_two_bone2d_node) as Bone2D
		if bone1 == null or bone2 == null:
			push_warning("[IK] mod ", i, " 关节骨 NodePath 解析失败（bone1=",
					mod.joint_one_bone2d_node, " bone2=", mod.joint_two_bone2d_node,
					"），已移除该修改器，防止残留 joint idx 误驱动其他骨骼")
			_dead_mods.append(i)
			continue
		var idx1: int = bone_name_to_idx.get(bone1.name, -1)
		if idx1 >= 0:
			mod.joint_one_bone_idx = idx1
		var idx2: int = bone_name_to_idx.get(bone2.name, -1)
		if idx2 >= 0:
			mod.joint_two_bone_idx = idx2
		# 检查目标节点
		var target := get_node_or_null(mod.target_nodepath) as Node2D
		if target == null:
			push_warning("[IK] mod ", i, ": target NodePath 解析失败: ", mod.target_nodepath)
	for j in range(_dead_mods.size() - 1, -1, -1):
		stack.delete_modification(_dead_mods[j])
	# 延迟一帧启用 IK：Skeleton2D + IK 在 _ready 后首帧不保证解算，
	# 先禁用栈、等一个帧周期再启用，让解算自然完成（替代"前 0.25s 模拟移动"的 workaround）
	if not Engine.is_editor_hint():
		# 刀③（2026-09-11）：修改器栈默认**不启用**，并停掉骨架内部处理。
		# 实测（headless 96，方差 ±0.15 ticks）：开栈 9.6~10.1 / 关栈 9.9 /
		# 关栈+停 internal **14.7** ticks/s——栈的解算数学只占 ~0.3，
		# **Skeleton2D internal 全套（pose 缓存/传播/修改管线骨架）占 ~4.4
		# ticks**，栈不生效时是纯空载。姿态实测无差：骨骼姿态由动画 track
		# 持久驱动（写 bone pose），栈的解算 override 每帧被动画覆盖——与
		# 征服线（agent/conquest-loop 批次 4h「IK 栈不解算实锤」）交叉印证。
		# STICK_RIG_IK=1 开回旧行为（A/B 兜底；编辑器模式不受影响，栈保持
		# tscn 原样供实时调试）。
		if OS.get_environment("STICK_RIG_IK") != "1":
			set_process_internal(false)
			return
		stack.enabled = false
		call_deferred("_enable_ik_stack", stack)


func _enable_ik_stack(stack: SkeletonModificationStack2D) -> void:
	if stack != null and is_instance_valid(stack):
		stack.enabled = true


func _init_animations() -> void:
	_anim_player = get_node_or_null("AnimationPlayer") as AnimationPlayer
	_anim_tree = get_node_or_null("AnimationTree") as AnimationTree
	if _anim_player == null:
		return
	# AnimationPlayer 是骨架（StickmanRig）的子节点，root_node = ".." 指向骨架自身；
	# 动画 track 路径（如 "thigh_outer"、"hip/lower_torso/..."）相对骨架根解析。
	_anim_player.root_node = NodePath("..")
	# 编辑器模式下断开 AnimationTree 的 anim_player，避免 state machine
	# 把 idle pose 应用到骨骼，阻止 IK 实时调试。运行时由 setup_tree 重新关联。
	if Engine.is_editor_hint():
		if _anim_tree != null:
			_anim_tree.active = false
			_anim_tree.anim_player = NodePath()
		return
	Anims.setup_player(_anim_player)
	if _anim_tree != null:
		_state_machine = Anims.setup_tree(_anim_tree, _anim_player)


func _init_weapons() -> void:
	if Engine.is_editor_hint():
		return
	_refresh_weapon(Skeleton.WEAPON_ATTACH_R)
	_refresh_weapon(Skeleton.WEAPON_ATTACH_L)


# ============================================================
#  武器刷新
# ============================================================

func _refresh_weapon(bone_id: int) -> void:
	# 清除旧武器
	var old := _weapon_r if bone_id == Skeleton.WEAPON_ATTACH_R else _weapon_l
	if is_instance_valid(old):
		old.queue_free()
	if bone_id == Skeleton.WEAPON_ATTACH_R:
		_weapon_r = null
	else:
		_weapon_l = null
	# 未配置武器场景则跳过挂载：武器由实体 WeaponMount 统一管理（挂 hand 骨骼）
	var scene: PackedScene = weapon_scene if bone_id == Skeleton.WEAPON_ATTACH_R else offhand_scene
	if scene == null:
		return
	var instance := Weapon.attach(scene, bone_id, _bones)
	if instance != null:
		if bone_id == Skeleton.WEAPON_ATTACH_R:
			_weapon_r = instance
		else:
			_weapon_l = instance


# ============================================================
#  颜色/缩放重建
# ============================================================

func _do_rebuild() -> void:
	if _batch != null:
		# 批渲染路径：重烘桶实例的局部变换与颜色（不重建节点）
		_batch.reconfigure(thickness_scale, _make_colors())
		return
	Skeleton.apply_colors(_sprites, _make_colors())
	# 重建不涉及描边宽度，但 thickness_scale 变更会重建填充宽——
	# 强制下帧重应用当前画布缩放的描边补偿（否则按旧缓存跳过，描边回退设计宽）
	_outline_canvas_scale = -1.0


## 应用装备皮肤 spec（{head/chest/legs: 0..3}，缺键 = 无护甲）——子域归一化+幂等
func apply_equip_skin(spec: Dictionary) -> void:
	_skin.apply(self, spec)


## 当前装备皮肤 spec
func get_equip_skin() -> Dictionary:
	return _skin.get_spec()


## 外部驱动描边补偿开关（HD-2D SubViewport 内 rig 无相机：画布缩放恒 1，
## 本地自动补偿会把 zoom=1 的宽度烘进纹理，billboard 被世界变焦放大后描边
## 等比变粗）。宿主经 set_outline_canvas_scale 推世界 zoom 进来，本侧自动
## 补偿停用防互相覆盖。
var outline_zoom_external := false

## 外部驱动版补偿：s = 宿主世界 zoom（语义与 _update_outline_zoom 的画布
## 缩放一致——纹理将被放大的倍率），宽度按其收放，屏幕宽度恒定。
func set_outline_canvas_scale(s: float) -> void:
	if not is_inside_tree():
		return
	if absf(s - _outline_canvas_scale) < 0.001 and absf(absf(scale.x) - _outline_rig_scale) < 0.001:
		return
	_outline_canvas_scale = s
	_outline_rig_scale = absf(scale.x)
	var eff: float = Skeleton.outline_world_width(s * absf(scale.x))
	if _batch != null:
		_batch.set_outline_width(eff)
	else:
		Skeleton.apply_outline_zoom(_sprites, eff)
		Armor.apply_outline_zoom(_armor, eff)


func _update_outline_zoom() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport()
	if vp == null:
		return
	var s: float = vp.get_canvas_transform().get_scale().x
	var rig_scale: float = absf(scale.x)
	if absf(s - _outline_canvas_scale) < 0.001 and absf(rig_scale - _outline_rig_scale) < 0.001:
		return
	_outline_canvas_scale = s
	_outline_rig_scale = rig_scale
	var eff: float = Skeleton.outline_world_width(s * rig_scale)
	if _batch != null:
		_batch.set_outline_width(eff)
	else:
		Skeleton.apply_outline_zoom(_sprites, eff)
		Armor.apply_outline_zoom(_armor, eff)


# ============================================================
#  公共 API
# ============================================================

func play(anim_name: String) -> void:
	# 小兵代理模式：播报即完成（状态机已停，由 CrowdRenderer 插值驱动；
	# 死亡变体的 base 归一化不需要——预编译表按变体名索引）
	if _crowd_hook.is_valid():
		_crowd_hook.call(anim_name)
		return
	if _state_machine == null:
		if _anim_tree != null:
			_state_machine = _anim_tree.get("parameters/playback")
	if _state_machine == null:
		return
	# 死亡终态：dead 前缀动画（含变体池 dead_v2/dead_headshot_* 等）置位后
	# 拒绝一切其他动画请求（见 _dead 注释）。变体名动态换入 dead/dead_headshot
	# 状态节点后 travel 标准状态（不增状态节点，set_state_animation 同款机制）。
	if anim_name.begins_with("dead"):
		_dead = true
		_hit_timer = -1.0
		if anim_name != ANIM_DEAD and anim_name != ANIM_DEAD_HEADSHOT and _anim_tree != null:
			var sm: AnimationNodeStateMachine = _anim_tree.tree_root as AnimationNodeStateMachine
			var base: String = ANIM_DEAD_HEADSHOT if anim_name.begins_with("dead_headshot") else ANIM_DEAD
			Anims.set_state_animation(sm, base, anim_name)
			anim_name = base
	elif _dead:
		return
	# 切换到非 walk 动画时重置播放速率
	if _anim_player != null and anim_name != ANIM_WALK:
		_anim_player.speed_scale = 1.0
	# 重播同一个一次性动画（连续攻击/连续受击）：travel 到**当前** state 是空操作，
	# 播放位置会停在片尾（LOOP_NONE 播完位置钳在 length）→ 动画不会重头播，
	# 内嵌 Hit 事件的时间一上来就被越过，第二次及以后的攻击会瞬间结算。
	# 用 start() 强制重新起播，保证每次挥剑都完整走一遍命中帧。
	if _state_machine.get_current_node() == anim_name and _is_oneshot(anim_name):
		_state_machine.start(anim_name)
		# 重播 = 新一轮播放周期：清除"已发结束信号"标记，否则第二刀播完
		# _check_animation_finished 判 cur == _finished_sent_state 直接跳过，
		# animation_finished 不发射 → 攻击播完不回切（移动锁下表现为卡死）
		_finished_sent_state = ""
		_current_anim = anim_name
		return
	_state_machine.travel(anim_name)
	_current_anim = anim_name


## 动画是否为一次性（LOOP_NONE，播完停在片尾）；找不到的动画按一次性处理。
## 按动画名缓存判定结果：动画资源 loop_mode 运行期不变，而 _is_oneshot 的消费点
## set_anim_speed 每物理帧都会走（walk 速率匹配），has_animation/get_animation
## 每帧反射是大群单位的稳定浪费。
var _oneshot_cache: Dictionary = {}


func _is_oneshot(anim_name: String) -> bool:
	var cached: Variant = _oneshot_cache.get(anim_name)
	if cached != null:
		return cached
	if _anim_player == null or not _anim_player.has_animation(anim_name):
		_oneshot_cache[anim_name] = true
		return true
	var anim: Animation = _anim_player.get_animation(anim_name)
	var result: bool = anim != null and anim.loop_mode == Animation.LOOP_NONE
	_oneshot_cache[anim_name] = result
	return result


## 动态换主状态节点的动画资源（盾姿态分层，计划 5）：
## walk↔block_walk、idle↔block_crouch、attack_spear↔block_attack_N——不增状态节点，
## 机制同死亡变体池。事件/完成信号按 state 名派发（animation_event/finished 发
## "attack_spear" 等状态名），换动画不影响 weapon_mount 命中帧订阅。
## 返回是否成功（动画未入库/状态不存在时 false，调用方自行回退）。
func set_state_anim(state_name: String, anim_name: String) -> bool:
	if _anim_tree == null or _anim_player == null:
		return false
	if not _anim_player.has_animation(anim_name):
		return false
	var sm: AnimationNodeStateMachine = _anim_tree.tree_root as AnimationNodeStateMachine
	if sm == null or not sm.has_node(state_name):
		return false
	Anims.set_state_animation(sm, state_name, anim_name)
	return true


## 暂停冻结动画（TimeManager 暂停门禁配套，修复"暂停只停位移肢体还动"）：
## AnimationPlayer 速率归零；恢复时回 1.0（walk 速率由移动代码下一帧重设）。
## LOD 驱动模式下同步置闸门：显式暂停优先于 LOD 档（冻结手动推进，
## 否则暂停期间被节流的单位动画仍会走——AnimationTree 不理会 AnimationPlayer 的
## speed_scale，闸门是驱动模式下暂停真正生效的通道）。
func set_anim_paused(paused: bool) -> void:
	_pause_gate = paused
	_adv_accum = 0.0
	if _anim_player == null:
		return
	_anim_player.speed_scale = 0.0 if paused else 1.0


## 设置动画更新频率（Hz，战斗级 LOD 节流，UnitLodDirector 经实体转发调用）：
##   hz <= 0 ：完全暂停（停用自动处理，保留当前 pose，状态推进冻结）
##   0 < hz < 60 ：按该频率节流推进（累积真实 delta，达到 1/hz 批量 advance）
##   hz >= 60 ：全速（每帧 advance 真实 delta，与 IDLE 自动处理等价）
##
## 实现说明（为什么不用 MANUAL 回调、也不把 active 置回 true）：实测 Godot 4.7，
## 运行时切换 process_callback 或重新 set_active(true) 后，AnimationTree 激活首帧
## 会向状态机发送 seek(0)，AnimationNodeStateMachinePlayback 被整体重置回 Start
## （源码 animation_node_state_machine.cpp "seek to 0 (means reset)" 分支）——
## 攻击/受击动画位置丢失、命中帧事件重发（重复伤害）。因此一旦进入驱动模式
## （active=false + 手动 advance）就不再回退自动处理；deactivate 不重置状态机，
## advance 是同步推进（状态机过渡/播放位置/事件检测照常），全速档与自动处理行为等价。
## p_use_stagger：低帧率分桶开关（默认 true＝2D 链原行为；HD-2D 宿主链传
## false，见 _stagger_enabled 注）。
func set_anim_update_hz(hz: float, p_use_stagger: bool = true) -> void:
	if _crowd_hook.is_valid():
		return  # 代理模式恒停（LOD 每拍重设在此短路，动画由 CrowdRenderer 驱动）
	if _anim_tree == null:
		return
	_stagger_enabled = p_use_stagger
	_adv_hz = hz
	# 逐单位相位错开：推进累积器随机初相，群体在低频档各自的"跳步帧"
	# 互相错开——远观是纷杂的步态差异，而不是全体同步的定格-跳步（人群动画
	# 惯用手法；hz ≥ fps 时每帧都推进，相位无可见影响）
	_adv_accum = randf() * (1.0 / hz) if hz > 0.0 else 0.0
	if hz <= 0.0:
		_anim_driven = false
		_stagger.on_hz_stop(self)
		if _anim_tree.active:
			_anim_tree.active = false
		_forward_overlay_hz(0.0)
		return
	_anim_driven = true
	if _anim_tree.active:
		_anim_tree.active = false
	# 低帧率分桶：桶相位随机化（与推进累积器的随机初相同款人群错峰思路），
	# 桶数待 _process 重估（timer 归零下帧即估）
	_stagger.on_hz_set(self)
	# 批渲染：节拍节奏变化，补一次 pose 快照（防档位切换期漏帧）
	if _batch != null:
		_batch.mark_dirty()
	_forward_overlay_hz(hz)


## 叠加层频率同步：overlay 与动画同档节流（hz<=0 关闭叠加）。
func _forward_overlay_hz(hz: float) -> void:
	if _overlay != null and is_instance_valid(_overlay) and _overlay.has_method("set_update_hz"):
		_overlay.set_update_hz(hz)


## 重估低帧率分桶数（每 STAGGER_REEVAL 秒；阈值/收益史在子域文件）。
func _reeval_stagger() -> void:
	_stagger.reeval(self)


## 叠加层分桶参数同步（转子域；overlay 的 _on_frame 与推进同桶错峰）。
func _forward_stagger() -> void:
	_stagger._set_k(self, _stagger_k)


## 拉弓瞄准俯仰（SWL Archer._currentAim 表亲）：转发 overlay（平滑追踪 +
## 仅弓族动画生效——腰枢俯仰见 procedural_overlay 的 aim_pitch 段）。
## overlay 未建（编辑器/极早期）时静默丢弃
func set_aim_pitch(rad: float) -> void:
	if _overlay != null and is_instance_valid(_overlay) and _overlay.has_method("set_aim_pitch_target"):
		_overlay.set_aim_pitch_target(rad)


## 设置动画播放速率（用于 walk 速度匹配，p_speed=1.0 为原始速率）。
## 只对**循环动画**（walk/run 等移动动画）生效：一次性动画（攻击/受击/死亡/列阵/
## 格挡）一律按原始速率播放。否则单位站着不动时速率被压到 MIN_ANIM_SCALE(0.6)，
## 挥剑动画被拖慢 40%，动画内嵌的 Hit 事件（Swordwrath-Attack1 Hit@1.0s）
## 要到 1.6s+ 才走到——命中帧对齐就失去了意义。
func set_anim_speed(p_speed: float) -> void:
	if _anim_player == null:
		return
	# 一次性动画一律按原始速率播放（否则站姿速率被压到 MIN_ANIM_SCALE 拖慢挥剑，
	# 命中帧对齐失准）；循环动画按移动速率缩放
	var target: float = 1.0 if _is_oneshot(_current_anim) else clampf(p_speed, 0.0, 3.0)
	# 同值跳过写：walk 稳态下移动代码每帧调本函数，重复写同值 speed_scale
	# 会打穿 AnimationMixer 的缓存失效链，是纯浪费（终值语义不变）
	if _anim_player.speed_scale != target:
		_anim_player.speed_scale = target


## 查询指定动画的播放进度（0~1）。仅当当前状态正在播放该动画时返回真实进度，
## 否则返回 1.0（未在播放 = 视为已结束）。供武器命中帧结算（Saga Strike 模式）。
func get_anim_progress(anim_name: String) -> float:
	if _state_machine == null:
		return 1.0
	var cur: String = _state_machine.get_current_node()
	if cur != anim_name:
		return 1.0
	var len: float = _state_machine.get_current_length()
	if len <= 0.0:
		return 1.0
	return clampf(_state_machine.get_current_play_position() / len, 0.0, 1.0)


## 查询指定动画的播放位置（秒）。仅当当前状态正在播放该动画时返回真实位置，
## 否则返回 -1（未在播放）。用于把命中帧对齐到动画内嵌事件的绝对时间
## （Spine Hit@1.0s 这类真值），而不是拍脑袋的进度比例。
func get_anim_time(anim_name: String) -> float:
	if _state_machine == null:
		return -1.0
	if _state_machine.get_current_node() != anim_name:
		return -1.0
	return _state_machine.get_current_play_position()


## 状态名 → 状态节点当前引用的动画资源名（变体换装感知）：攻击池/姿态
## 变体经 set_state_anim 换进状态后，事件表/时长应取变体真源——按状态名
## 直查动画库会拿到基础动画（Hit 时刻/长度偏差，池变体命中帧错拍）。
## 播放位置本身取自状态机（get_current_play_position），天然是变体的。
## 非换装节点（blend/oneShot 等）按原名返回。
func _resolve_state_anim(anim_name: String) -> String:
	if _anim_tree == null or not is_instance_valid(_anim_tree):
		return anim_name
	var root: AnimationNode = _anim_tree.tree_root
	if root == null or not (root is AnimationNodeStateMachine):
		return anim_name
	var sm := root as AnimationNodeStateMachine
	if not sm.has_node(anim_name):
		return anim_name
	var node: AnimationNode = sm.get_node(anim_name)
	if node is AnimationNodeAnimation and not (node as AnimationNodeAnimation).animation.is_empty():
		return (node as AnimationNodeAnimation).animation
	return anim_name


## 查询动画内嵌事件时间（秒）。返回首个匹配事件的绝对时间；无该事件/无元数据返回 -1。
## 供需要"提前知道命中时刻"的逻辑（如没有动画事件时的兜底、调试断言）使用；
## 常规命中帧结算应订阅 animation_event 信号而非轮询。
func get_anim_event_time(anim_name: String, event_name: String) -> float:
	if _anim_player == null:
		return -1.0
	var res_name := _resolve_state_anim(anim_name)
	if not _anim_player.has_animation(res_name):
		return -1.0
	var anim: Animation = _anim_player.get_animation(res_name)
	if anim == null or not anim.has_meta("anim_events"):
		return -1.0
	for e in anim.get_meta("anim_events"):
		if str(e["name"]) == event_name:
			return float(e["time"])
	return -1.0


## 查询动画时长（秒）；找不到返回 -1。与 get_anim_time 配合计算
## "命中后动画可打断点"（AnimationCancelFractionOfAnimationAfterAttackHit）。
func get_anim_length(anim_name: String) -> float:
	if _anim_player == null:
		return -1.0
	var res_name := _resolve_state_anim(anim_name)
	if not _anim_player.has_animation(res_name):
		return -1.0
	var anim: Animation = _anim_player.get_animation(res_name)
	return anim.length if anim != null else -1.0


## 采样动画轨道基值（秒时刻 t 对 bone_path 旋转 VALUE 轨道的插值）。
## 供叠加层做"轨道基值 + 程序偏移"的绝对写（SWL LateUpdate 式）——直接读骨
## 当前旋转再叠加会被后续动画应用覆盖/在暂停期累积，独立采样则次序无关。
## 无该动画/无该轨道返回 NAN（调用方跳过）。
func sample_bone_track_rotation(anim_name: String, bone_path: NodePath, t: float) -> float:
	if _anim_player == null or not _anim_player.has_animation(anim_name):
		return NAN
	var anim: Animation = _anim_player.get_animation(anim_name)
	if anim == null:
		return NAN
	# 旋转轨自 S1 直译管线起为 BEZIER 轨（Spine 段曲线），旧 VALUE 轨兼容
	var tid: int = anim.find_track(bone_path, Animation.TYPE_BEZIER)
	if tid >= 0:
		return anim.bezier_track_interpolate(tid, t)
	tid = anim.find_track(bone_path, Animation.TYPE_VALUE)
	if tid < 0:
		return NAN
	return anim.value_track_interpolate(tid, t)


## 受击插播（反编译参考实装 B）：打断任意动作插入受击动画，播完（计时器）
## 自动回切到受击前状态。变体池直译（SWL SelectHitAnimation：部位×方向×强度）——
## hit_front/hit_back 状态节点动画**动态替换**为池中变体（不增状态节点）。
## from_front=true 正面受击；big=true 强击（Mid Big 组）；head=true 部位在头；
## blocking=true 举盾中被击（Hit-Spearton-Block 池，招架配套反馈）。
func play_hit(from_front: bool, big: bool = false, head: bool = false, blocking: bool = false) -> void:
	if _dead:
		return
	# 小兵代理模式：播报选中变体（pick_hit_anim 与富管线同一选择逻辑）
	if _crowd_hook.is_valid():
		_crowd_hook.call(Anims.pick_hit_anim(from_front, big, head, blocking))
		return
	if _state_machine == null:
		if _anim_tree != null:
			_state_machine = _anim_tree.get("parameters/playback")
	if _state_machine == null:
		return
	# 连续受击时保留最初的返回状态（不因 hit 中途又被打而回切到 hit）
	if _current_anim != ANIM_HIT_FRONT and _current_anim != ANIM_HIT_BACK:
		_hit_return_to = _current_anim
	var hit_state: String = ANIM_HIT_FRONT if from_front else ANIM_HIT_BACK
	var chosen: String = Anims.pick_hit_anim(from_front, big, head, blocking)
	# 动态替换 hit 状态节点的动画为选中变体（set_idle_variant 同款机制）
	if _anim_tree != null:
		var sm: AnimationNodeStateMachine = _anim_tree.tree_root as AnimationNodeStateMachine
		Anims.set_state_animation(sm, hit_state, chosen)
	_state_machine.travel(hit_state)
	_current_anim = hit_state
	_hit_timer = _anim_length(chosen)


## 切换 idle 状态的待机变体动画（stand 变体池；进入待机时调用一次并保持）。
func set_idle_variant(anim_name: String) -> void:
	if _anim_tree == null:
		return
	var sm: AnimationNodeStateMachine = _anim_tree.tree_root as AnimationNodeStateMachine
	Anims.set_state_animation(sm, ANIM_IDLE, anim_name)


## 取动画时长（秒）；找不到返回 0.3 兜底（hit 动画设计时长）。
func _anim_length(anim_name: String) -> float:
	if _anim_player == null:
		return 0.3
	var anim: Animation = _anim_player.get_animation(anim_name)
	return anim.length if anim != null else 0.3


func get_current_anim() -> String:
	return _current_anim


func get_bone_by_id(id: int) -> Node2D:
	return _bones.get(id, null)


func get_bone_ids() -> Array:
	return _bones.keys()
