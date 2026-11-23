class_name FxLibrary
extends RefCounted
## 粒子特效配置库 —— 效果 ID → GPUParticles2D 参数（纯代码构建，零外部资产）。
##
## 持续命中反馈不产粒子（打击火花/法术爆炸在混战里糊住火柴人剪影、且与俯角
## 投影域互相错位，战斗观感口径见 docs/技术/架构/建筑管线/HD-2D街景系统.md）：
## 逐击反馈由命中帧动画/红闪/血条/伤害飘字承担。**死亡瞬间**是低频高价值节点，
## 补一层克制的血雾 + 落地尘土（池化 + 每效果硬上限 16；96v96 也只在阵亡拍
## 发射，靠"低频 + 短命 + 淡出"同时保住反馈层次与混战剪影可读性）。
##
## ⚠️ PLACEHOLDER 素材（2026-08-22）：全部视觉参数为程序化占位实现，
## 替换清单见 docs/项目/待办事项.md「PLACEHOLDER 素材替换」——
## 后续替换方向：手绘粒子贴图（当前为运行时生成的软圆点）、逐效果调参、
## 必要时换成 .tscn 预制粒子场景。

## 一次性爆发生效 ID
const BUILD_DUST := "build_dust"      ## 建造完工尘土
const GATHER_DEBRIS := "gather_debris" ## 采集/收割飘屑
const DEATH_BLOOD := "death_blood"    ## 阵亡血雾（低频；不逐击发射）
const DEATH_DUST := "death_dust"      ## 阵亡落地尘土（脚点，贴地扩散）
## 环境闪光源 ID（AmbientSparkleSpawner 用，非 burst 语义）
const AMBIENT_SPARKLE := "ambient_sparkle"

## 软圆点贴图缓存：{直径: ImageTexture}
## 生命周期：纯派生缓存（键=直径，值=运行时生成贴图），不持场景节点——
## 进程级常驻、无清理出口（清了只徒增重建成本，无泄漏语义）。
static var _dot_cache: Dictionary = {}


## 创建一次性爆发粒子节点（不进树；调用方负责 add_child + global_position）
static func create_burst(effect_id: String) -> GPUParticles2D:
	var p := GPUParticles2D.new()
	p.one_shot = true
	p.emitting = false
	p.local_coords = false
	p.z_index = WorldZ.OVERLAY_HINT
	match effect_id:
		BUILD_DUST:
			_config_dust(p)
		GATHER_DEBRIS:
			_config_debris(p)
		DEATH_BLOOD:
			_config_death_blood(p)
		DEATH_DUST:
			_config_death_dust(p)
		AMBIENT_SPARKLE:
			_config_sparkle(p)
		_:
			push_warning("[Fx] 未知特效 ID: %s" % effect_id)
			# 未知 ID 不返回节点：刚 new 出的粒子未入树也无引用，不释放会成为孤儿
			p.free()
			return null
	return p


## ── 配置：建造尘土（灰褐蓬松，向外低抛后沉降）──
static func _config_dust(p: GPUParticles2D) -> void:
	p.amount = 24
	p.lifetime = 0.8
	p.explosiveness = 1.0
	p.texture = _dot(36)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, -1, 0)
	m.spread = 85.0
	m.initial_velocity_min = 50.0
	m.initial_velocity_max = 110.0
	m.gravity = Vector3(0, 150, 0)
	m.scale_min = 0.8
	m.scale_max = 1.9
	m.color = Color(0.58, 0.52, 0.43, 0.9)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.9))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## ── 配置：采集飘屑（绿屑上抛散落，带旋转）──
static func _config_debris(p: GPUParticles2D) -> void:
	p.amount = 18
	p.lifetime = 0.9
	p.explosiveness = 1.0
	p.texture = _dot(14)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, -1, 0)
	m.spread = 55.0
	m.initial_velocity_min = 70.0
	m.initial_velocity_max = 140.0
	m.gravity = Vector3(0, 300, 0)
	m.angular_velocity_min = -360.0
	m.angular_velocity_max = 360.0
	m.scale_min = 0.9
	m.scale_max = 1.6
	m.color = Color(0.45, 0.68, 0.32, 0.95)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1.0))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## ── 配置：阵亡血雾（暗红细点，短命下坠；只在死亡瞬间爆一次）──
static func _config_death_blood(p: GPUParticles2D) -> void:
	p.amount = 10
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.texture = _dot(10)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, -1, 0)
	m.spread = 62.0
	m.initial_velocity_min = 36.0
	m.initial_velocity_max = 86.0
	m.gravity = Vector3(0, 420, 0)
	m.scale_min = 0.7
	m.scale_max = 1.5
	m.color = Color(0.42, 0.07, 0.07, 0.9)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.95))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## ── 配置：阵亡落地尘土（脚点向两侧低抛，压在地面上不遮挡剪影）──
static func _config_death_dust(p: GPUParticles2D) -> void:
	p.amount = 12
	p.lifetime = 0.7
	p.explosiveness = 1.0
	p.texture = _dot(28)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, -1, 0)
	m.spread = 88.0
	m.initial_velocity_min = 28.0
	m.initial_velocity_max = 66.0
	m.gravity = Vector3(0, 90, 0)
	m.scale_min = 0.9
	m.scale_max = 2.0
	m.color = Color(0.56, 0.51, 0.42, 0.55)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.7))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## ── 配置：环境闪光（四角星芒 twinkle，对齐《药剂工艺》CrystalSparks 视觉）──
static func _config_sparkle(p: GPUParticles2D) -> void:
	p.amount = 2
	p.lifetime = 0.55
	p.explosiveness = 0.9
	p.texture = _star4(24)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0, -1, 0)
	m.spread = 30.0
	m.initial_velocity_min = 8.0
	m.initial_velocity_max = 20.0
	m.gravity = Vector3(0, -6, 0)
	m.scale_min = 0.8
	m.scale_max = 1.4
	m.color = Color(1.0, 0.97, 0.88, 1.0)
	var grad := Gradient.new()
	# 星芒节奏：快速亮起 → 峰值 → 缓慢消隐到琥珀
	grad.set_color(0, Color(1, 1, 1, 0.0))
	grad.set_color(0.18, Color(1, 1, 1, 1.0))
	grad.set_color(0.55, Color(1, 0.95, 0.8, 0.85))
	grad.set_color(1, Color(1, 0.72, 0.3, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## 四角星芒贴图：中心亮点 + 横竖光臂（原版药剂工艺水晶闪光的核心视觉）
## ⚠️ PLACEHOLDER：程序化近似；替换项 P1 换手绘十字光斑（可加衍射芒线）
## 按直径缓存（同尺寸消费方共享一张：池多次扩容/多特效同径重复生成纯浪费）
## 生命周期：同 _dot_cache——纯派生缓存，进程级常驻无清理出口。
static var _star4_cache: Dictionary = {}

static func _star4(diameter: int) -> Texture2D:
	if _star4_cache.has(diameter):
		return _star4_cache[diameter]
	var img := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var c := float(diameter) * 0.5
	for y in diameter:
		for x in diameter:
			var dx := x - c + 0.5
			var dy := y - c + 0.5
			var r := sqrt(dx * dx + dy * dy) / c
			# 中心亮点（软核）
			var core: float = clampf(1.0 - r, 0.0, 1.0)
			# 横竖光臂：靠近轴的像素亮度随距离衰减
			var arm_x: float = clampf(1.0 - absf(dy) / maxf(c * 0.22, 1.0), 0.0, 1.0) * clampf(1.0 - r, 0.0, 1.0)
			var arm_y: float = clampf(1.0 - absf(dx) / maxf(c * 0.22, 1.0), 0.0, 1.0) * clampf(1.0 - r, 0.0, 1.0)
			var base: float = pow(core, 1.5) + pow(arm_x + arm_y, 1.8) * 1.4
			var a: float = clampf(base, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	var tex := ImageTexture.create_from_image(img)
	_star4_cache[diameter] = tex
	return tex


# ─────────────────────────────── 演员特效配置（原版药剂工艺 IngredientVisualEffect 数据等价）────────────────────────────────

## 星芒帧集合缓存（多方向变体，对应原版 sprites List）
## 生命周期：_ensure_ingredient_effects 懒构建 → clear_ingredient_effects 随
## ambient_sparkle_effect 一并清空（两者同源同命，重建走同一路径）。
static var _star_frames: Array[Texture2D] = []

## 环境闪光数据脚本（原版 IngredientVisualEffect：帧集合+物理参数+淡出）
## 生命周期：_ensure_ingredient_effects 懒构建（幂等）→ GameRoot._exit_tree 经
## clear_ingredient_effects() 置空。纯数据 Resource（不持场景节点），置空后下次
## spawn_ingredient 按原路径重建；不清则静态 Resource 进程内常驻、退出不归零。
static var ambient_sparkle_effect: IngredientVisualEffect = null


## 初始化演员特效数据（内部，幂等）
static func _ensure_ingredient_effects() -> void:
	if ambient_sparkle_effect != null:
		return
	# 多方向星芒帧（水平/垂直/对角），4 帧
	_star_frames = [_star4(24), _star4(26), _star4(22), _star4(24)]
	ambient_sparkle_effect = IngredientVisualEffect.new()
	ambient_sparkle_effect.sprites = _star_frames
	ambient_sparkle_effect.color = Color(0.95, 0.93, 0.75, 0.95)
	ambient_sparkle_effect.fade_out_after_min = 0.0
	ambient_sparkle_effect.fade_out_after_max = 0.1
	ambient_sparkle_effect.fade_out_time_min = 0.35
	ambient_sparkle_effect.fade_out_time_max = 0.6
	ambient_sparkle_effect.can_be_mirrored = true
	ambient_sparkle_effect.random_spawn_rotation = false
	ambient_sparkle_effect.random_rotation_direction = false
	ambient_sparkle_effect.rotation_speed_min = 0.0
	ambient_sparkle_effect.rotation_speed_max = 0.0
	ambient_sparkle_effect.rotation_acceleration = 0.0
	ambient_sparkle_effect.gravity_acceleration = 0.0
	ambient_sparkle_effect.speed_slowdown = 2.0
	ambient_sparkle_effect.spawn_area_radius_common = 0.0


## 生命周期出口：置空演员特效静态数据（GameRoot._exit_tree 调用）。幂等——
## 置空后下次 spawn_ingredient 经 _ensure_ingredient_effects 原路径整体重建
## （_star_frames 同步重建，两静态同源不落单）。
static func clear_ingredient_effects() -> void:
	ambient_sparkle_effect = null
	_star_frames.clear()


## 演员特效静态入口：FxLibrary.spawn_ingredient(burst_effect_id, pool_node, pos)
## 对应原版 IngredientVisualEffectController.Spawn(effect, appearType, position, velocity, layer)
static func spawn_ingredient(pool: Node, effect_id: String, position: Vector2, velocity: Vector2 = Vector2.ZERO) -> void:
	_ensure_ingredient_effects()
	if pool == null or not pool.has_method("spawn_ingredient_effect"):
		push_warning("[Fx] 池节点缺少 spawn_ingredient_effect: %s" % (str(pool.name) if pool else "null"))
		return
	match effect_id:
		AMBIENT_SPARKLE:
			pool.call("spawn_ingredient_effect", ambient_sparkle_effect, 0, position, velocity)
		_:
			push_warning("[Fx] 无演员特效配置: %s" % effect_id)


## 运行时生成软圆点贴图（径向 alpha 衰减），按直径缓存
static func _dot(diameter: int) -> Texture2D:
	if _dot_cache.has(diameter):
		return _dot_cache[diameter]
	var img := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var c := float(diameter) * 0.5
	for y in diameter:
		for x in diameter:
			var d := Vector2(x - c + 0.5, y - c + 0.5).length() / c
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	var tex := ImageTexture.create_from_image(img)
	_dot_cache[diameter] = tex
	return tex


## Gradient → GradientTexture1D（Godot4 的 color_ramp 属性要求 Texture 而非 Gradient）
static func _ramp_tex(grad: Gradient) -> Texture2D:
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex


# ─────────────────────────────── 2D 特效坐标重映射协议（飘字/挥砍弧/箭矢共用）────────────────────────────────

## 2D 特效坐标重映射（HD-2D 图专用钩子）：地面在 3D 视图里受俯角前缩，
## 2D 画布直绘的粒子/飘字会与 3D 世界错开 (1-压缩率) 倍。场景中有
## fx_pos_remapper 组节点（HD-2D 宿主图注册）时把坐标压到 3D 投影的同一
## 地面线上；普通 2D 图无此节点，原样返回零扰动。
static func remap_pos(tree: SceneTree, pos: Vector2) -> Vector2:
	if tree == null:
		return pos
	var m := tree.get_first_node_in_group("fx_pos_remapper")
	if m != null and m.has_method("remap_fx_pos"):
		return m.remap_fx_pos(pos)
	return pos


## 实体随身特效的锚点抬升（px，视觉域原值）：HD-2D 图实体原点=视觉脚线，
## 而随身特效（飘字/挥砍弧）按 2D 口径挂在髋上——差值由地图协议给出
## （billboard 髋高）。**不参与纵深压缩**（MapBase 视觉域协议铁律 2：只有
## 地面锚点压缩、身体纵向尺寸不压缩）；2D 图原点即髋，恒 0 = 零回归。
static func body_lift(tree: SceneTree) -> float:
	if tree == null:
		return 0.0
	var m := tree.get_first_node_in_group("fx_pos_remapper")
	if m != null and m.has_method("fx_anchor_lift"):
		return float(m.call("fx_anchor_lift"))
	return 0.0


## 实体随身特效锚点：地面锚点过投影重映射 + 身体抬升（视觉域原值）
static func remap_body_pos(tree: SceneTree, pos: Vector2) -> Vector2:
	return remap_pos(tree, pos) - Vector2(0.0, body_lift(tree))


## ── 伤害飘字薄转发（域已拆至 fx_damage_text_pool.gd，保外部签名）──
## combat/DamagePipeline.apply 结算后调用；池状态/出池回池/清理全在
## FxDamageTextPool（生命周期出口 clear 经 clear_runtime_pools 聚合调用）。
static func spawn_damage_text(tree: SceneTree, pos: Vector2, amount: float, crit: bool,
		target: Node2D = null) -> void:
	FxDamageTextPool.spawn(tree, pos, amount, crit, target)


## 退出/重建聚合清理出口（GameRoot._exit_tree 调用）：飘字池 + 演员特效静态数据。
static func clear_runtime_pools() -> void:
	FxDamageTextPool.clear()
	clear_ingredient_effects()


## 挥砍剑光弧 —— 命中帧在攻击者朝向画一道渐隐弧光（白/金），0.16s 消散。
## pos: 攻击者原点（HD-2D 图 = 视觉脚线）+ 身高内偏移；弧光随身体抬升（同飘字，
## 见 remap_body_pos）。angle_rad: 弧光朝向（世界角）
static func spawn_slash_arc(tree: SceneTree, pos: Vector2, angle_rad: float, crit: bool = false) -> void:
	if tree == null or tree.current_scene == null:
		return
	pos = remap_body_pos(tree, pos)
	var arc := Polygon2D.new()
	var seg: int = 20
	var r0: float = 14.0
	var r1: float = 44.0
	var spread: float = 2.2  # 弧张角（rad，约 126°）
	var pts := PackedVector2Array()
	var colors := PackedColorArray()
	var base := Color(1.0, 0.97, 0.85, 0.85) if crit else Color(0.95, 0.97, 1.0, 0.7)
	for i in seg + 1:
		var t: float = float(i) / float(seg)
		var a: float = angle_rad - spread * 0.5 + spread * t
		var dir := Vector2(cos(a), sin(a))
		pts.append(dir * r1)
		pts.append(dir * r0)
		# 外缘亮、内缘淡（顶点色渐变，成对推入：外/内）
		colors.append(Color(base.r, base.g, base.b, base.a))
		colors.append(Color(base.r, base.g, base.b, base.a * 0.15))
	arc.polygon = pts
	arc.vertex_colors = colors
	arc.position = pos
	arc.rotation = 0.0
	arc.z_index = 85
	tree.current_scene.add_child(arc)
	var tw := arc.create_tween()
	tw.set_parallel(true)
	tw.tween_property(arc, "scale", Vector2(1.25, 1.25), 0.16)
	tw.tween_property(arc, "modulate:a", 0.0, 0.16)
	tw.chain().tween_callback(arc.queue_free)


## 胜利彩带 —— 全屏顶部撒落彩色纸屑（胜利画面专用，3s 自然落尽后自毁）。
static func spawn_confetti(tree: SceneTree) -> void:
	if tree == null or tree.current_scene == null:
		return
	var host := Node2D.new()
	host.name = "Confetti"
	host.z_index = 95
	tree.current_scene.add_child(host)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(Time.get_ticks_msec())
	var palette: Array[Color] = [
		Color(1.0, 0.84, 0.4), Color(0.95, 0.5, 0.4), Color(0.5, 0.85, 0.6),
		Color(0.5, 0.75, 0.95), Color(0.85, 0.6, 0.95),
	]
	for i in 80:
		var rect := ColorRect.new()
		rect.color = palette[i % palette.size()]
		rect.size = Vector2(rng.randf_range(4, 8), rng.randf_range(8, 14))
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.position = Vector2(rng.randf_range(0, 1920), rng.randf_range(-560, -16))
		rect.rotation = rng.randf_range(0, TAU)
		host.add_child(rect)
		var fall: float = rng.randf_range(2.2, 3.4)
		var sway: float = rng.randf_range(30, 90)
		var spin: float = rng.randf_range(-3.0, 3.0)
		var tw := rect.create_tween()
		tw.set_parallel(true)
		tw.tween_property(rect, "position:y", 1120.0, fall).set_ease(Tween.EASE_IN)
		tw.tween_property(rect, "position:x", rect.position.x + sway, fall)
		tw.tween_property(rect, "rotation", rect.rotation + spin, fall)
	var sweep := host.create_tween()
	sweep.tween_interval(3.8)
	sweep.tween_callback(host.queue_free)
