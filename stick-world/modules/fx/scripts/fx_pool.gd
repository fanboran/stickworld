class_name FxPool
extends Node
## 全局粒子特效池 —— 一次性爆发特效的复用与发射。
##
## 由 SystemSetup 挂到 GameRoot（group "fx_pool"）。业务方不持有本节点引用，
## 经 Fx.burst(tree, id, pos) 静态入口按组查找，保持模块解耦。
##
## 2026-08-22 增补：完全按《药剂工艺》IngredientVisualEffect 的实现方式复刻了
## 演员特效（Sprite2D 手写物理 + 池化），入口为 spawn_ingredient_effect。区别于
## GPUParticles2D 爆发，这才是原版"布灵布灵"的等效路径。
## ⚠️ PLACEHOLDER：效果配置见 fx_library.gd 头注释。

const POOL_PER_EFFECT := 6
## 超出上限后丢弃最旧（防止极端情况下无限增长）
const HARD_CAP_PER_EFFECT := 16
## 命中反馈节流预算（2026-11-24 可读性批）：逐击三件在 96v96 满编下会成百
## 次/秒请求——按 100ms 窗口限流（超预算的请求直接丢弃，不排队），既保住
## "命中点一闪"的反馈层次，又把粒子开销钉死在常量级。死亡特效不参与预算。
const BUDGET_WINDOW_MS := 100
const BUDGET_PER_WINDOW: Dictionary = {
	"hit_spark": 7,
	"hit_dust": 4,
	"weapon_glint": 5,
}

var _pools: Dictionary = {}  # effect_id -> Array[GPUParticles2D]
## effect_id -> [窗口起始 ms, 本窗已发数]
var _budget: Dictionary = {}

## 演员特效空闲池（对应原版 effectsPool：Queue<IngredientVisualEffectController>）
var _free_pool: Array[IngredientVisualEffectController] = []


func _ready() -> void:
	add_to_group("fx_pool")
	# 环境闪光生成器（《药剂工艺》式随机闪烁，2026-08-22）
	var spawner := AmbientSparkleSpawner.new()
	spawner.name = "AmbientSparkleSpawner"
	add_child(spawner)


## 演员特效入口（《药剂工艺》IngredientVisualEffect 的 spawn 路径）
## pool_owner 即本节点；effect 为配置资源；appear_type 0=Common 1=Explosion；
## z_index 按原版 sortingLayer 语义传入。
func spawn_ingredient_effect(effect: IngredientVisualEffect, appear_type: int,
		position: Vector2, velocity: Vector2, z_index: int = WorldZ.OVERLAY_HINT) -> void:
	IngredientVisualEffectController.spawn(self, effect, appear_type, position, velocity, z_index)


## 回池（由控制器调用）
func _release_to_pool(c: IngredientVisualEffectController) -> void:
	if c != null and is_instance_valid(c):
		c.get_parent().remove_child(c)
		c.visible = false
		_free_pool.append(c)


## 池取用（由控制器 spawn 流程调用）：弹出空闲实例，无则 null
func take_from_pool() -> IngredientVisualEffectController:
	if _free_pool.is_empty():
		return null
	return _free_pool.pop_back()


## 发射一次爆发特效（从池中取空闲实例；无空闲且未达硬上限时扩池）。
## angle_deg 可选：节点旋转（方向性特效——火花/兵器光按伤害方向定向）。
func burst(effect_id: String, global_pos: Vector2, angle_deg: float = 0.0) -> void:
	if not _budget_ok(effect_id):
		return
	var nodes: Array = _pools.get(effect_id, [])
	var chosen: GPUParticles2D = null
	for p in nodes:
		if is_instance_valid(p) and not p.emitting:
			chosen = p
			break
	if chosen == null:
		if nodes.size() >= HARD_CAP_PER_EFFECT:
			chosen = nodes[0]  # 偷最旧的顶上
		else:
			chosen = FxLibrary.create_burst(effect_id)
			if chosen == null:
				return
			add_child(chosen)
			nodes.append(chosen)
			_pools[effect_id] = nodes
	chosen.global_position = global_pos
	chosen.rotation = angle_deg
	chosen.restart()
	chosen.emitting = true


## 节流预算检查（只在 BUDGET_PER_WINDOW 里的效果受限；其余恒放行）
func _budget_ok(effect_id: String) -> bool:
	var cap: int = int(BUDGET_PER_WINDOW.get(effect_id, -1))
	if cap < 0:
		return true
	var now := Time.get_ticks_msec()
	var slot: Array = _budget.get(effect_id, [now, 0])
	if now - int(slot[0]) >= BUDGET_WINDOW_MS:
		slot = [now, 0]
	if int(slot[1]) >= cap:
		_budget[effect_id] = slot
		return false
	slot[1] = int(slot[1]) + 1
	_budget[effect_id] = slot
	return true


# ─────────────────────────────── 静态便捷入口 ────────────────────────────────

## 业务侧统一入口：FxPool.spawn_burst(get_tree(), FxLibrary.BUILD_DUST, global_position)。
## 场景中无 FxPool（如纯逻辑测试）时静默忽略；
## 但游戏内若 FxPool 缺席（主菜单/GameRoot 未装配）是异常路径——debug 构建下第一次
## 缺失时 push_warning + toast，帮助玩家/开发者快速定位"没效果"根因。
static func spawn_burst(tree: SceneTree, effect_id: String, global_pos: Vector2) -> void:
	if tree == null:
		return
	global_pos = FxLibrary.remap_pos(tree, global_pos)
	var pool := tree.get_first_node_in_group("fx_pool") as FxPool
	if pool == null:
		if OS.is_debug_build():
			push_warning("[FxPool] 场景中无 fx_pool 组节点（GameRoot 未装配？），特效未发射: %s" % effect_id)
		return
	pool.burst(effect_id, global_pos)


## 方向性命中特效入口（2026-11-24）：pos 为受伤点（body=true 时按身体域抬升，
## 自动吃 HD-2D 投影重映射）；dir 为伤害方向（世界域 2D 向量）——重映射两端
## 点求屏幕角，火花/兵器光沿投影后的实际方向溅出。
static func spawn_burst_dir(tree: SceneTree, effect_id: String, global_pos: Vector2,
		dir: Vector2, body: bool = false) -> void:
	if tree == null:
		return
	var p: Vector2 = FxLibrary.remap_body_pos(tree, global_pos) if body \
			else FxLibrary.remap_pos(tree, global_pos)
	var p2: Vector2 = FxLibrary.remap_body_pos(tree, global_pos + dir * 20.0) if body \
			else FxLibrary.remap_pos(tree, global_pos + dir * 20.0)
	var ang: float = (p2 - p).angle()
	var pool := tree.get_first_node_in_group("fx_pool") as FxPool
	if pool == null:
		return
	pool.burst(effect_id, p, ang)
