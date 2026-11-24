class_name HealthBarIndicator
extends "res://modules/stick_rig/scripts/health_bar_draw.gd"
const StickProf := preload("res://core/services/stick_prof.gd")
## 头顶阵营指示 + 手绘风血条。
##
## 视觉设计（2026-08-31 观察场审计重做，2026-11-23 降噪修订）：
## - **显示门（降噪）**：默认只给"有信息量"的单位显示——显著受伤（≤90% 血，
##   回血到 97% 收起，滞回防抖）/ 被选中（SelectionSystem 推 meta `ui_selected`）/
##   被接管（user_controlled）/ 有军衔（指挥官标识）。满血未选中单位什么都不画
##   ——混战里成片满血圆点/横条是画面噪声主源（创始人 48v48 观感口径）。
## - 掉血形态：手绘动漫风横条（实心填充 + 粗黑描边，边缘带轻微弯曲扰动 =
##   "计算机手绘逐帧抖动"（boiling line）效果），填充色 = 阵营色。
## - 掉血段有白色"残影"缓动跟随（格斗游戏血条惯例）；受击左右抖动。
## - 条的**总长度与 max_hp 成正比**（巨物条更长），宽度有上下限。
## - 军衔单位未掉血时画**小旗**（阵营色三角旗 + 军衔点）：指挥官/班长在混战
##   里可辨，不占横条面积；掉血后回到横条 + 军衔点（旗让位）。
## - 尸体隐藏。
##
## 绘制参照 ActionProgressIndicator（自绘，无资源依赖）。

# ─────────────────────────────── 常量 ────────────────────────────────
# 头顶标记高度：贴头顶但不压头（2026-09-05 观察场像素测量三轮定标：
# -110 时距头顶 ~1/3 身高视觉"飘"；-92 过调（孤立间隙 13-15px）；
# -85 实测孤立间隙 7-11px 落在目标带内。2026-09-06 用户反馈再低一点 → -78。
# 密集阵型中标记与前排身体贴靠是纵深阵型的物理结果，不靠本值解决）
const OFFSET_Y: float = -78.0
## 视口裁剪外扩边距（px）：单位中心出屏这么远才藏血条，避免屏缘闪烁
const VIEW_MARGIN: float = 64.0
## 显著受伤门（降噪）：血量掉到 90% 以下才出横条——小伤害（箭矢擦伤/一格血）
## 不出条；回血到 97% 以上收起（滞回带防阈值附近抖动）
const DAMAGE_SHOW_RATIO: float = 0.90
const DAMAGE_HIDE_RATIO: float = 0.97

## 已连接的健康组件（_ready 后设置）
var _health: Node = null

# ─────────────────────────────── 状态 ────────────────────────────────

# ── 显示状态（2026-09-06 用户指示三改：跟头对齐/脱战渐隐/悬浮显示；
#    2026-11-23 降噪：在战不再全员显示，见显示门）──
## 鼠标悬浮半径（世界 px，实体原点起算）
const HOVER_RADIUS := 36.0
## 渐隐速度（每秒系数变化量；~0.33s 全程过渡）
const FADE_SPEED := 3.0
## 头部骨骼节点（跟头 x 对齐；找到前回退实体原点）
var _head_node: Node2D = null
var _head_find_tried: bool = false
## 头骨骼路径（颈根——头球中心与颈根 x 基本一致，水平对齐够用）
const HEAD_NODE_PATH := "hip/spine_root/lower_torso/chest_mid/upper_torso/neck/head"

# ── LOD 节流（战斗级，UnitLodDirector 经实体转发；未接入时零变化）──
## 更新频率（Hz）：>=60 每帧 _process（默认 = 现行全速行为）；<=0 不再刷新；
## 否则按频率节流（累积 delta，达到 1/hz 跑一次）
var _update_hz: float = 60.0
## 节流累积器
var _hz_accum: float = 0.0
## LOD 显示开关（与死亡隐藏/渐隐状态机正交；false = 强制隐藏并停更）
var _lod_display_visible: bool = true
## CrowdRenderer 数据模式：true 时本节点不绘制（visible 恒 false 停 _draw），
## _process 状态机照跑，CrowdRenderer 每刻经 get_bar_state() 拉快照写实例行
var _data_mode: bool = false
## 数据模式下的 LOD 显示落地（visible 被数据模式占用，改记此标志）
var _lod_visible: bool = true


## 设置刷新频率（LOD 分档：近景全速/中景 10Hz/远景隐藏）。
func set_update_hz(hz: float) -> void:
	_update_hz = hz
	_hz_accum = 0.0


## LOD 显示开关：false 强制隐藏并停更（远景/离屏单位血条不参与每帧重绘）；
## true 恢复显示（死亡单位的隐藏语义优先：_ratio<=0 保持不可见）。
func set_display_visible(v: bool) -> void:
	_lod_display_visible = v
	if _data_mode:
		_lod_visible = v
		set_process(v)
		return
	if v:
		if _ratio > 0.0:
			visible = true
		set_process(true)
	else:
		visible = false
		set_process(false)


## 进入/退出 CrowdRenderer 数据模式。退出时按 LOD/存活状态恢复原绘制。
func set_crowd_data_mode(on: bool) -> void:
	if _data_mode == on:
		return
	_data_mode = on
	if on:
		visible = false
	else:
		visible = _lod_visible and _ratio > 0.0
		set_process(true)


## 数据模式状态快照：绘制终点在 CrowdRenderer 血条桶，本类只产数据。
## color 已含低血明度闪烁；渐隐/展开/残影/抖动系数原样给出。
## 快照（性能批：**返回内部复用字典**——每实体每次同步都会拉一次，原实现
## 一次建 15 键字典（含 Color 构造/sin）是同步链最大单项；改为原地填值，
## 只有 flash 相位变化时才 darkened）。调用方只能立即读，禁持有引用跨帧比较。
var _state := {
	"active": false, "faction": 0, "rank": 0, "marker": 0, "shown": 1.0,
	"expand": 0.0, "ratio": 1.0, "trail": 1.0, "shake": 0.0, "anim_time": 0.0,
	"color": Color.WHITE, "max_hp": 1.0, "width": 0.0, "scale": 1.0,
	"lod_hz": 60.0, "wobble": 0,
}

func get_bar_state() -> Dictionary:
	var color: Color = FACTION_COLORS.get(_faction, COLOR_NEUTRAL)
	if _ratio <= LOW_THRESHOLD:
		var flicker: float = 0.72 + 0.28 * sin(_anim_time * 10.0)
		color = color.darkened(1.0 - flicker)
	_state["active"] = _lod_visible and _ratio > 0.0 and _shown > 0.01
	_state["faction"] = _faction
	# 军衔随快照透传：批量桶与 billboard 镜像同源拿点数
	_state["rank"] = _rank
	# 指挥旗形态（有军衔但未到横条显示门）：镜像画小旗不画横条
	_state["marker"] = _marker
	_state["shown"] = _shown
	_state["expand"] = _expand
	_state["ratio"] = _ratio
	_state["trail"] = _trail_ratio
	_state["shake"] = _shake_energy
	_state["anim_time"] = _anim_time
	_state["color"] = color
	_state["max_hp"] = _max_hp
	_state["width"] = clampf(WIDTH_BASE + _max_hp * WIDTH_PER_HP, WIDTH_MIN, WIDTH_MAX)
	_state["scale"] = scale.x
	# LOD 频率（实体侧 lod_anim_hz）：批量面片据此再收一档尺寸（远景条更小）
	_state["lod_hz"] = _resolve_lod_hz()
	# boiling 相位（CrowdRenderer 据此选预烘相位组：seed % WOBBLE_VARIANTS；
	# 满血未掉血恒 0 = 静止，与原版 _ever_damaged 门一致）
	_state["wobble"] = _wobble_seed
	return _state


func _ready() -> void:
	# 绝对顶层：单位按 y 排序 z_index（0~140+）后，血条作为子节点若用相对 z
	# 会被更靠前的单位盖住——z_as_relative=false 挂全局顶层
	z_as_relative = false
	z_index = 1000
	position.y = OFFSET_Y
	visible = true


# ── 驱动模式（HD-2D billboard 血条镜像）─────────────────────────────
## true = 本节点停用自驱状态机（不 _process、不画），只当绘制模板：宿主从
## 实体侧自驱实例拉 get_bar_state() 喂 apply_bar_state，billboard 里的镜像
## 画出同一套手绘血条（同 _draw 实现，零分歧）。血条随骨架进 billboard，
## 2D 画布侧不再画（2D 画布坐标与 3D 投影对不上）。
var _driven: bool = false
var _active: bool = false

func set_driven(v: bool) -> void:
	_driven = v
	set_process(not v)
	visible = false


## 喂入自驱实例的状态快照（get_bar_state 产物）。
func apply_bar_state(s: Dictionary) -> void:
	_faction = int(s.get("faction", 0))
	_rank = clampi(int(s.get("rank", 0)), 0, 3)
	_ratio = float(s.get("ratio", 1.0))
	_shown = float(s.get("shown", 0.0))
	_expand = float(s.get("expand", 0.0))
	_trail_ratio = float(s.get("trail", 1.0))
	_shake_energy = float(s.get("shake", 0.0))
	_anim_time = float(s.get("anim_time", 0.0))
	_wobble_seed = int(s.get("wobble", 0))
	_max_hp = float(s.get("max_hp", 1.0))
	_active = bool(s.get("active", false))
	_marker = bool(s.get("marker", false))
	visible = _active
	queue_redraw()


## 设置体型缩放（minidon 等小体型单位）：血条高度/大小同步缩小。
## 由实体 _apply_scale 转发调用。
func set_body_scale(bs: float) -> void:
	position.y = OFFSET_Y * bs
	scale = Vector2(maxf(0.1, bs), maxf(0.1, bs))


## 绑定 HealthComponent（由实体装配时调用），自动监听受伤/恢复。
func setup(health: Node) -> void:
	_health = health
	if _health == null:
		return
	if _health.has_signal("damaged"):
		_health.damaged.connect(_on_damaged)
	if _health.has_signal("healed"):
		_health.healed.connect(_on_healed)
	if _health.has_signal("died"):
		_health.died.connect(_on_died)
	_refresh()


## 设置阵营（由 StickmanEntity.set_faction 转发；切阵营换点/条颜色）
func set_faction(fid: int) -> void:
	_faction = fid
	queue_redraw()


## 设置军衔（由 StickmanEntity.set_rank 转发；班长轮转/任命即时重绘点数）。
## 与 _process 的拉取兜底互为双通道：推送管即时性，拉取管装配时序漏推。
func set_rank(r: int) -> void:
	r = clampi(r, 0, 3)
	if r == _rank:
		return
	_rank = r
	queue_redraw()


func _process(delta: float) -> void:
	var _pt := StickProf.t0()
	_process_tick(delta)
	StickProf.t1("血条镜像", _pt)


func _process_tick(delta: float) -> void:
	# LOD 频率闸门：节流档累积到 1/hz 才跑一次（delta 换成累计值，速率语义不变）
	if _update_hz <= 0.0:
		return
	if _update_hz < 60.0:
		_hz_accum += delta
		if _hz_accum < 1.0 / _update_hz:
			return
		delta = _hz_accum
		_hz_accum = 0.0
	_anim_time += delta
	# 跟头 x 对齐：头球中心水平跟随（动画摆头时标记贴着头走）
	_follow_head()
	# 军衔拉取：变了就重绘（班长轮转/任命时点数实时跟走；数据模式下
	# _rank 经 get_bar_state 写进快照喂批量桶，billboard 镜像经 apply 喂）
	var rk: int = _resolve_rank()
	if rk != _rank:
		_rank = rk
		queue_redraw()
	# 显示状态机（降噪显示门）：显著受伤 / 被选中 / 被接管 / 悬浮 → 横条；
	# 仅有军衔 → 指挥小旗；都不满足 → 完全隐藏（混战里不再全员挂条/挂点）
	var hover: bool = _is_hovered()
	var show_bar: bool = hover or _ever_damaged or _is_selected() or _is_controlled()
	_marker = (not show_bar) and _rank > 0
	var show: bool = show_bar or _marker
	var prev_shown: float = _shown
	_shown = move_toward(_shown, 1.0 if show else 0.0, FADE_SPEED * delta)
	modulate.a = _shown
	# 满血圆点无其他重绘来源（wobble/残影/展开都要求 _ever_damaged），而
	# modulate.a 变化不触发重绘：跨过 _draw 的 _shown<=0.01 早退门时补一次
	# 重绘（渐显=画出圆点；渐隐=清空画布），否则入战圆点永不出现
	if (prev_shown <= 0.01) != (_shown <= 0.01):
		queue_redraw()
	# boiling line：定期重掷扰动相位（手绘逐帧抖动感）。
	# 战斗性能优化：仅掉过血（横条形态）才抖——满血圆点无抖动细节，
	# 混战时 ~200 根满血条每 0.12s 的无条件重画（多边形重建+三角化）是纯浪费
	_wobble_timer += delta
	if _wobble_timer >= WOBBLE_INTERVAL and _ever_damaged:
		_wobble_timer = 0.0
		_wobble_seed = randi()
		queue_redraw()
	# 白色残影缓动（只在掉血方向追，回血直接跟）
	if _trail_ratio > _ratio:
		_trail_ratio = maxf(_ratio, lerpf(_trail_ratio, _ratio, TRAIL_LERP * delta))
		queue_redraw()
	else:
		_trail_ratio = _ratio
	# 受击抖动衰减
	if _shake_energy > 0.0:
		_shake_energy = maxf(0.0, _shake_energy - delta * (3.0 + _shake_energy * 5.0))
		queue_redraw()
	# 圆点 ↔ 横条展开动画
	var expand_target: float = 1.0 if _ever_damaged else 0.0
	if not is_equal_approx(_expand, expand_target):
		_expand = move_toward(_expand, expand_target, EXPAND_SPEED * delta)
		queue_redraw()


# ─────────────────────────────── 信号回调 ────────────────────────────────

## 受伤回调（damaged 信号带 amount, source 两参）：显著掉血才展开横条 + 抖动。
## 小伤害（未跌破 DAMAGE_SHOW_RATIO）不展开不显示——混战里擦伤不产噪声条。
func _on_damaged(amount: float, _source: Node) -> void:
	var ratio_before: float = _ratio
	_refresh()
	if _ratio <= DAMAGE_SHOW_RATIO:
		_ever_damaged = true
	# 抖动幅度 ∝ 受伤占上限比例（clamp 到有感知的范围）
	if _max_hp > 0.0 and amount > 0.0:
		_shake_energy = clampf(_shake_energy + (amount / _max_hp) * 2.6, 0.22, 1.0)
	if ratio_before <= 0.0 or _ratio < ratio_before:
		queue_redraw()


## 治疗回调（healed 信号带 amount 一参）：回满退回圆点。
func _on_healed(_amount: float) -> void:
	_refresh()


func _on_died() -> void:
	_ratio = 0.0
	visible = false
	set_process(false)  # 战斗性能优化：死单位血条不再每帧跑 _process
	queue_redraw()


## 从 HealthComponent 读取当前比例并刷新
func _refresh() -> void:
	if _health == null or not is_instance_valid(_health):
		return
	_max_hp = float(_health.get("max_hp")) if "max_hp" in _health else 1.0
	var hp: float = float(_health.get("hp")) if "hp" in _health else 0.0
	if _max_hp <= 0.0:
		return
	var new_ratio: float = clampf(hp / _max_hp, 0.0, 1.0)
	# 回血到收起线以上：退回"无显示"（残留残影清零）；滞回带防阈值抖动
	if new_ratio >= DAMAGE_HIDE_RATIO:
		_ever_damaged = false
		_trail_ratio = 1.0
	_ratio = new_ratio
	if not _data_mode:
		visible = hp > 0.0
	queue_redraw()

# ────────────────── 显示状态辅助（跟头/选中/接管/悬浮）──────────────────

## 标记 x 对齐角色头部圆球中心（颈根骨骼世界 x；动画摆头时贴着头走）
func _follow_head() -> void:
	if _head_node == null and not _head_find_tried:
		_head_find_tried = true
		var entity := get_parent()
		if entity != null:
			var rig: Node = entity.get_node_or_null("RigHost/OutlineGroup/StickmanRig")
			if rig != null:
				_head_node = rig.get_node_or_null(HEAD_NODE_PATH) as Node2D
	if _head_node != null and is_instance_valid(_head_node):
		var entity := get_parent() as Node2D
		if entity != null:
			# 头骨骼世界 x → 实体局部坐标（除实体缩放；y 恒 OFFSET_Y 不跟）
			position.x = (_head_node.global_position.x - entity.global_position.x) \
					/ maxf(absf(entity.scale.x), 0.01)


## 选中判定：SelectionSystem 在选中变化时给单位打 meta `ui_selected`（推式，
## 血条不反向依赖 combat 模块，也不逐帧查系统）。选中单位满血也显示横条。
func _is_selected() -> bool:
	var entity := get_parent()
	return entity != null and entity.has_meta("ui_selected")


## 接管判定：玩家操控单位恒显示横条（自己的血是最高优先级信息）。
func _is_controlled() -> bool:
	var entity := get_parent()
	return entity != null and entity.has_method("is_user_controlled") \
			and entity.is_user_controlled()


## 实体当前动画推进频率（LOD 下发；-1/无字段 = 全速）。批量面片据此收条尺寸。
func _resolve_lod_hz() -> float:
	var entity := get_parent()
	if entity != null and "lod_anim_hz" in entity:
		var hz: float = float(entity.get("lod_anim_hz"))
		if hz > 0.0:
			return hz
	return 60.0


## 鼠标悬浮：指针距实体原点 HOVER_RADIUS 内且血量不满 → 强制显示横条
func _is_hovered() -> bool:
	if _ratio >= 1.0:
		return false
	var entity := get_parent() as Node2D
	if entity == null:
		return false
	return get_global_mouse_position().distance_squared_to(entity.global_position) \
			< HOVER_RADIUS * HOVER_RADIUS
