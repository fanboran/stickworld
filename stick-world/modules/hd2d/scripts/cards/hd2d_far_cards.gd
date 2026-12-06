extends RefCounted
## hd2d_far_cards.gd —— 远景卡落位域组件（hd2d_world 职责拆分）。
##
## 职责：把远景的卡按建筑卡同一套"卡底贴地"落位摆进场景，并按所在深度写材质级
## 空气透视。卡的来源两种：烘焙线出的城郊卡（城墙段 / 树，道具库条目）与卡库现成
## 的塔 / 门楼（建筑卡条目）。城墙（hd2d_walls / hd2d_walls_towers）与城郊陈设
## （hd2d_outskirts）都从这里落卡——墙与树共用同一条"深度 → 大气"曲线，远处的
## 东西是一起退远的。
##
## 为什么不直接用摆街域的 _spawn_prop：道具落位会给角色加实心障碍、只认路面/台面
## 两个标高、不写空气透视——远景卡三样都不要。落位公式与 cards._spawn_card 同源
## （卡底贴地：可视底边落在 (x, ground, z)，quad 取相机基）。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入。节点挂调用方给的根
## （随布局重建一起清）；材质登记进 cards._bg_card_mats——昼夜换档由光照域统一写
## night_mix / night_comp / glow，本域只管大气色。

const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")
const Hd2dFarField := preload("res://modules/hd2d/scripts/depth/hd2d_far_field.gd")

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 空气透视曲线：近端 HAZE_NEAR_Z 处 0，后墙深度 HAZE_FAR_Z 处 HAZE_FAR，再远缓涨到
## HAZE_MAX（墙后林带）。指数 < 1 = 前段涨得快，近处的树就开始退远。
const HAZE_NEAR_Z := -2.0
const HAZE_FAR_Z := -40.0
const HAZE_FAR := 0.15
const HAZE_MAX := 0.36
## 降饱和 / 抬暗部跟主混合比例走（card.gdshader 的 atmos_desat / atmos_contrast）
const DESAT_K := 0.45
const CONTRAST_K := 0.30

## 本域落出来的卡材质（apply_light 遍历写大气色）
var _mats: Array[ShaderMaterial] = []
## 卡底透明留白占比缓存（键 = 卡名；每张卡只扫一次 alpha）
var _cut_cache: Dictionary = {}
## 本轮落出的远景卡里最高的可视顶（屏幕高，格；见 skyline_top）
var _top_max: float = -INF
## 本轮天际线账本：每张落出的卡 / 每层远景 matte 记一笔 (x0, x1, 可视顶屏幕高)
var _tops: Array[Vector3] = []
## 天际线随水平距离的下降率（格 / 格）：塔尖只顶高自己周围的一片天——云飘近塔时
## 净空线平滑抬升，而不是跨过塔沿时跳变
const SKYLINE_FALL := 0.35


## 本轮远景的天际线（屏幕高，格）：所有远景可视顶的最大值——墙头、塔尖、墙后远林、
## 山脊都在内（落卡时记账，远景层 matte 经 note_skyline 记账）。一轮都没落时是
## −INF（不约束）。
func skyline_top() -> float:
	return _top_max


## 世界 x 处上方的天际线（屏幕高，格）：横跨该处的远景件取可视顶最大值；不跨任何件时
## 取最近一件的可视顶按水平距离每格降 SKYLINE_FALL。云的净空按它算（clouds/hd2d_clouds）
## ——全线取最大值会把云一律顶到最高的塔尖之上，默认缩放下整条云带出屏。
func skyline_top_at(x: float) -> float:
	var best: float = -INF
	for t: Vector3 in _tops:
		var dx: float = maxf(maxf(t.x - x, x - t.y), 0.0)   # 到该件横向跨度的距离
		best = maxf(best, t.z - dx * SKYLINE_FALL)
	return best


## 天际线记账：横跨世界 [x0, x1] 的远景件，可视顶在屏幕高 top_s（格）
func note_skyline(x0: float, x1: float, top_s: float) -> void:
	_tops.append(Vector3(x0, x1, top_s))
	_top_max = maxf(_top_max, top_s)


## 重新装配前清本域的账（大气色的遍历名单 + 天际线账本）：上一轮的卡节点由布局场景随根
## 清掉，昼夜参数挂在后景账本的尾段也由它摘。调用点唯一——layout_scene.build 开头，必须早于
## 远景层记山脊（hd2d_wild_backdrop._note_skyline）；之后的城墙 / 城郊装配只记账、不再清。
func reset() -> void:
	_mats.clear()
	_tops.clear()
	_top_max = -INF


## 昼夜档：大气色换成该档的天际色（光照域换档时调）。
func apply_light(mode: String) -> void:
	# card.gdshader 的大气色是 source_color 统一量：给 sRGB 值，引擎自己转线性——
	# 与本管线"贴图不解码、输出才转 sRGB"的口径合起来，满档混合正好落在该色上。
	var haze: Color = Hd2dAtmosphere.far_haze(mode)
	for m in _mats:
		m.set_shader_parameter("atmos_color", haze)


func haze_at(z: float) -> float:
	var t: float = clampf((HAZE_NEAR_Z - z) / (HAZE_NEAR_Z - HAZE_FAR_Z), 0.0, 1.0)
	var h: float = HAZE_FAR * pow(t, 0.85)
	if z < HAZE_FAR_Z:
		h = minf(HAZE_MAX, h + (HAZE_FAR_Z - z) * 0.0045)
	return h


## 落一张卡：卡可视底边落在 (x, ground, z)，k = 整体缩放（绕卡底，不绕中心）。
## 返回卡 MeshInstance3D（null = 道具库无此卡 / 贴图缺失）。
func spawn(card: String, root: Node3D, x: float, z: float, ground: float,
		k: float = 1.0) -> MeshInstance3D:
	var meta: Dictionary = w._cards.get(card, w._props.get(card, {}))
	if meta.is_empty():
		push_warning("[hd2d] 两库均无此卡: " + card)
		return null
	# 贴图检索：建筑卡走卡域的目录串（镜像按卡名分流）；道具卡的镜像不显式传——
	# 交给 _tex_abs 按 "temp/" 映射自动推导。之前这里把裸卡名当 mirror 传入，
	# 非空值会盖掉自动推导，墙段 / 树等道具卡全部报「纹理缺失」。
	var alb: Texture2D
	var ngt: Texture2D
	var glo: Texture2D
	if w._cards.has(card):
		var dirs: Dictionary = w.cards._card_tex_dirs(card)
		var base: String = str(dirs["ws"])
		var mirror: String = str(dirs["mirror"])
		alb = w._tex_abs(base + card + ".png", mirror + card + ".png")
		ngt = w._tex_abs_soft(base + card + "_night.png", mirror + card + "_night.png")
		glo = w._tex_abs_soft(base + card + "_glow.png", mirror + card + "_glow.png")
	else:
		var prop_base: String = w._temp + w.PROP_DIR
		alb = w._tex_abs(prop_base + card + ".png")
		ngt = w._tex_abs_soft(prop_base + card + "_night.png")
		glo = w._tex_abs_soft(prop_base + card + "_glow.png")
	if alb == null:
		push_warning("[hd2d] 卡贴图缺失（跳过）: " + card)
		return null
	var units: Array = meta["units"]
	var q := QuadMesh.new()
	q.size = Vector2(float(units[0]) * w.S * k, float(units[1]) * w.S * k)
	var mi := MeshInstance3D.new()
	mi.name = "Far_" + card
	mi.mesh = q
	var t: float = deg_to_rad(w.TILT_DEG)
	var cut: float = _bottom_cut(card, alb)
	var half: float = q.size.y * (0.5 - cut)
	# 远场：后田以远的地面下倾（depth/hd2d_far_field），卡底落在该深度的实际地面上——
	# 墙 / 塔 / 林随地面一起压低，这就是远景"高度透视"的压缩
	var gy: float = ground - w.far_field.drop_at(z)
	mi.position = Vector3(x, gy + cos(t) * half, z - sin(t) * half)
	# 天际线记账：卡面竖轴就是视平面竖轴，可视顶 = 卡底屏幕高 + 可视高
	note_skyline(x - q.size.x * 0.5, x + q.size.x * 0.5,
			Hd2dFarField.screen_y(z, gy, float(w.TILT_DEG)) + q.size.y * (1.0 - cut))
	mi.basis = w.cards._cam_basis()
	var m := ShaderMaterial.new()
	m.shader = w.CARD_SHADER
	m.set_shader_parameter("albedo_tex", alb)
	m.set_shader_parameter("albedo_night_tex", ngt if ngt != null else alb)
	m.set_shader_parameter("glow_tex", glo if glo != null else w._black_mask())
	m.set_shader_parameter("window_mask", w._black_mask())
	var px: Array = meta.get("px", [512, 512])
	m.set_shader_parameter("tex_px", Vector2(float(px[0]), float(px[1])))
	m.set_shader_parameter("relief", 4.5)
	m.set_shader_parameter("alpha_cut", 0.4)
	m.set_shader_parameter("glow_energy", 0.0)
	m.set_shader_parameter("tint", Color.WHITE)
	var hz: float = haze_at(z)
	m.set_shader_parameter("atmos_mix", hz)
	m.set_shader_parameter("atmos_desat", hz * DESAT_K)
	m.set_shader_parameter("atmos_contrast", hz * CONTRAST_K)
	mi.material_override = m
	# 远景卡不投真影：接地影已烘进卡里；卡片按 alpha 剪影投真影会在远处草地上拖斜影
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	_mats.append(m)
	w.cards._bg_card_mats.append(m)
	apply_light(str(w._last_light_mode))
	return mi


## 卡底透明留白占比（自底向上扫 alpha，第一行内容以下都是留白）。
## 与 cards._card_base_cut 同口径，只是贴图来源走 _tex_abs（镜像优先，不依赖烘焙工作区在不在）。
func _bottom_cut(card: String, tex: Texture2D) -> float:
	if _cut_cache.has(card):
		return float(_cut_cache[card])
	var cut := 0.0
	var img: Image = tex.get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var iw := img.get_width()
		var ih := img.get_height()
		var data := img.get_data()
		var stride: int = maxi(4, iw / 48) * 4     # 抽列扫：每行最多看 48 个点
		var y := ih - 1
		while y >= 0:
			var row0 := y * iw * 4
			var hit := false
			for i in range(3, iw * 4, stride):
				if data[row0 + i] > 16:
					hit = true
					break
			if hit:
				break
			y -= 1
		cut = clampf(float(ih - 1 - y) / float(ih), 0.0, 0.3)
	_cut_cache[card] = cut
	return cut

