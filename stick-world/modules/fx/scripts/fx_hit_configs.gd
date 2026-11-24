extends RefCounted
## fx_hit_configs.gd —— 命中反馈三件的粒子参数子域（2026-11-24 可读性批）。
##
## 从 fx_library.gd 拆出（行数棘轮口径）：命中火花 / 脚点尘土 / 兵器光
## 三套 GPUParticles2D 参数 + 光条贴图缓存。统一口径 = 方向性、量小短命、
## 池化 + 全局预算节流（FxPool）——只做"命中点一闪"而非爆炸，混战剪影
## 可读性优先。软圆点贴图由调用方传入（与其它效果共享 FxLibrary._dot 缓存）。

## 横向光条贴图缓存（兵器光专用）：{w*1000+h: ImageTexture}
## 生命周期：纯派生缓存，进程级常驻无清理出口（同 FxLibrary._dot_cache）
static var _streak_cache: Dictionary = {}


## 命中火花：受击点小簇方向性火星（发射朝 +x，由 FxPool 按伤害方向旋转）
static func spark(p: GPUParticles2D, dot_tex: Texture2D) -> void:
	p.amount = 6
	p.lifetime = 0.22
	p.explosiveness = 1.0
	p.texture = dot_tex
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(1, 0, 0)
	m.spread = 38.0
	m.initial_velocity_min = 110.0
	m.initial_velocity_max = 210.0
	m.gravity = Vector3(0, 420, 0)
	m.scale_min = 0.55
	m.scale_max = 1.15
	m.color = Color(1.0, 0.94, 0.74, 0.95)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1.0))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## 命中脚点尘土：受击者脚下低量扩散（压住脚部穿插的视觉）
static func dust(p: GPUParticles2D, dot_tex: Texture2D) -> void:
	p.amount = 5
	p.lifetime = 0.34
	p.explosiveness = 1.0
	p.texture = dot_tex
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(1, -0.35, 0)
	m.spread = 70.0
	m.initial_velocity_min = 26.0
	m.initial_velocity_max = 66.0
	m.gravity = Vector3(0, 130, 0)
	m.scale_min = 0.8
	m.scale_max = 1.7
	m.color = Color(0.70, 0.63, 0.50, 0.42)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.75))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## 兵器光：命中瞬间沿兵刃方向的一道短光（单粒子 + 横向渐隐光条纹理，
## 节点按伤害方向旋转）
static func glint(p: GPUParticles2D) -> void:
	p.amount = 1
	p.lifetime = 0.13
	p.explosiveness = 1.0
	p.texture = _streak(34, 9)
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(1, 0, 0)
	m.spread = 0.0
	m.initial_velocity_min = 0.0
	m.initial_velocity_max = 0.0
	m.gravity = Vector3.ZERO
	m.scale_min = 1.0
	m.scale_max = 1.0
	m.color = Color(1.0, 0.99, 0.92, 0.9)
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 0.0))
	grad.set_color(0.25, Color(1, 1, 1, 1.0))
	grad.set_color(1, Color(1, 1, 1, 0.0))
	m.color_ramp = _ramp_tex(grad)
	p.process_material = m


## 横向光条贴图（中间亮、两端收尖、上下软边）
static func _streak(w: int, h: int) -> Texture2D:
	var key: int = w * 1000 + h
	if _streak_cache.has(key):
		return _streak_cache[key]
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var cw := float(w) * 0.5
	var ch := float(h) * 0.5
	for y in h:
		for x in w:
			# 横向：两端收尖（1-|t|），纵向：软边（1-|t|²）
			var tx: float = absf((float(x) - cw + 0.5) / cw)
			var ty: float = absf((float(y) - ch + 0.5) / ch)
			var a: float = clampf(1.0 - tx, 0.0, 1.0) * clampf(1.0 - ty * ty, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	var tex := ImageTexture.create_from_image(img)
	_streak_cache[key] = tex
	return tex


## Gradient → GradientTexture1D（与 FxLibrary 同实现；配置参数只在本文件用）
static func _ramp_tex(grad: Gradient) -> Texture2D:
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex
