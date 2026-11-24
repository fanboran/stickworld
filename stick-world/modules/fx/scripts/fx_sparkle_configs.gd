extends RefCounted
## fx_sparkle_configs.gd —— 环境闪光（四角星芒 twinkle）配置子域。
##
## 从 fx_library.gd 拆出（行数棘轮口径）：配置参数 + 星芒贴图缓存。
## 视觉口径对齐《药剂工艺》CrystalSparks：中心亮点 + 横竖光臂，按直径缓存
## 共享。生命周期同 FxLibrary._dot_cache——纯派生缓存，进程级常驻无清理出口。

## ── 配置：环境闪光（四角星芒 twinkle，对齐《药剂工艺》CrystalSparks 视觉）──
static func config(p: GPUParticles2D) -> void:
	p.amount = 2
	p.lifetime = 0.55
	p.explosiveness = 0.9
	p.texture = star4(24)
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

static func star4(diameter: int) -> Texture2D:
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




## Gradient → GradientTexture1D（本文件配置专用）
static func _ramp_tex(grad: Gradient) -> Texture2D:
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex
