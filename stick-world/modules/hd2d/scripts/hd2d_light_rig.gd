extends RefCounted
## hd2d_light_rig.gd —— HD-2D 光照后处理域组件（hd2d_world 职责拆分）。
##
## 职责：昼夜光照档（_apply_light：天幕/清屏色、环境光、主光/补光、卡着色器
## 昼夜参数、街灯能量）与屏幕后处理（_set_post 移轴/暗角/分级、_update_px_size
## 像素尺寸、_apply_stage 的 glow/DOF 档开关）。所有时段数值（天空/雾/光/灯/分级/
## DOF 常量）来自 hd2d_atmosphere（大气单一真相源）；门面的 SKY_BLUE/SKY_NIGHT 只是
## 该文件的兼容别名。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")


## 光照档公开逻辑（宿主 set_light_mode 调；本函数幂等可反复调用）。
## 每档的数值全部来自 hd2d_atmosphere.profile（大气单一真相源）；本函数只负责
## “按什么顺序写到哪些节点”，不在本文件写色彩/能量字面量。剖面缺键 = 不写
## （夜档不重置昼档的雾密度/补光色/Environment 辉光，与旧实现逐项等价）。
##
## 白天 = "阳光明媚 + 高调照明"（创始人最终口径）：
##   · 去雾（fog 关）—— 大气不再把画面洗灰；
##   · 冷天空环境 0.58 抬暗部，冷补光 0.12 压明暗比（卡是已带白天光照的烘焙图）；
##   · 白平衡略偏暖（主光暖 + gain 微暖 + lift 微抬）。
## 夜晚 = 月夜档（创始人 2026-09-15 三条口径）：
##   · 夜雾删掉（后景/远处地面“纯黑”的元凶；层次交后景分层染色 + 远焦 DOF）；
##   · 月光主要烘在卡里（Blender 夜版贴图），场景光只做中性冷色保底；
##   · 窗光去黄（CARD_GLOW_TINT）、街灯降能减饱和。
func _apply_light(mode: String) -> void:
	var p: Dictionary = Hd2dAtmosphere.profile(mode)
	w.sky._set_sky_look(p["sky"])
	w._env.ambient_light_color = p["ambient_color"]
	w._env.ambient_light_energy = float(p["ambient_energy"])
	var fog: Dictionary = p["fog"]
	w._env.fog_enabled = bool(fog["enabled"])
	if fog.has("density"):
		w._env.fog_density = float(fog["density"])
	if fog.has("light_color"):
		w._env.fog_light_color = fog["light_color"]
	if fog.has("depth_begin"):
		w._env.fog_depth_begin = float(fog["depth_begin"])
	if fog.has("depth_end"):
		w._env.fog_depth_end = float(fog["depth_end"])
	# 夜档的 Environment 辉光档只在夜剖面出现：旧实现昼档不重置这两个值，
	# 剖面用“缺键=不写”保持同一跨档残留行为（P2 再统一）
	if p.has("glow_intensity"):
		w._env.glow_intensity = float(p["glow_intensity"])
	if p.has("glow_bloom"):
		w._env.glow_bloom = float(p["glow_bloom"])
	var sun: Dictionary = p["sun"]
	w._sun.light_color = sun["color"]
	w._sun.light_energy = float(sun["energy"])
	w._sun.rotation = sun["rotation"]
	var fill: Dictionary = p["fill"]
	if fill.has("color"):
		w._fill.light_color = fill["color"]
	w._fill.light_energy = float(fill["energy"])
	if fill.has("rotation"):
		w._fill.rotation = fill["rotation"]
	var glow: float = float(p["glow"])
	var lamp: float = float(p["lamp"])
	var night_mix: float = float(p["night_mix"])
	var night_comp: float = float(p["night_comp"])
	var glow_tint: Color = p["glow_tint"]
	var bg_ratio: float = float(p["bg_glow_ratio"])
	var night_on := 1.0 if mode == "night" else 0.0
	for m in w.cards._card_mats:
		m.set_shader_parameter("glow_energy", glow)
		m.set_shader_parameter("night_mix", night_mix)
		m.set_shader_parameter("night_comp", night_comp)
		m.set_shader_parameter("glow_tint", glow_tint)
	for m in w.cards._bg_card_mats:
		m.set_shader_parameter("glow_energy", glow * bg_ratio)   # 后景窗火只做点缀
		m.set_shader_parameter("night_mix", night_mix)
		m.set_shader_parameter("night_comp", night_comp)
		m.set_shader_parameter("glow_tint", glow_tint)
	# 夜窗暖光只写进"真绑了窗掩码"的材质（道具/自然物共用 card.gdshader 但
	# 未绑掩码，写 window_lit 会在部分驱动上把整张卡点成灯笼）
	for m in w.cards._window_mats:
		m.set_shader_parameter("window_lit", night_on)
		# 白天窗格透光（看见内景）；夜里关窗格 discard → 玻璃按掩码发暖光
		# （"屋里点着灯"）。夜间内景点灯后，透窗只会读成黑洞，故只在日档开透。
		m.set_shader_parameter("window_reveal", 0.0 if night_on > 0.5 else 1.0)
	for m in w.cards._bg_window_mats:
		m.set_shader_parameter("window_lit", night_on * bg_ratio)
	# 内景 _back：无烘夜版贴图 → 夜档走 interior_night 就地分色（冷色环境 +
	# 暖亮像素提亮 + 暗部剪影），不吃 night_mix/night_comp 的整片压暗补亮。
	for m in w.cards._interior_mats:
		m.set_shader_parameter("interior_night", night_on)
		m.set_shader_parameter("interior_warm", 0.9)
		# 日档内景补光（卡后无直射光）；夜档交给 interior_night 的暖光分级
		m.set_shader_parameter("interior_comp", 0.0 if night_on > 0.5 else 0.16)
		m.set_shader_parameter("glow_energy", 0.0)
		m.set_shader_parameter("night_mix", 0.0)
		m.set_shader_parameter("night_comp", 0.0)
		# 注意：内景材质**不绑窗掩码**，绝不能写 window_lit（未绑采样器在部分
		# 驱动返回白 → 整间内景夜档被点成一片发白的板）
	for m in w.cards._interior_fill_mats:
		m.set_shader_parameter("interior_night", night_on)
	for l in w._lamps:
		l.visible = lamp > 0.0
		l.light_energy = lamp
	w._last_light_mode = mode
	if w._cloud_root != null:
		w._cloud_root._apply_cloud_light(mode)
	# 先写全局时段后处理，再让野外层按需覆盖（战场是漫射林光，曝光/饱和
	# 要压回参考图的低对比暖褐；城市不覆盖，保持原时段分级）
	_set_post(p["post"])
	# 野外多层背景：树线/远林/山脊/雾带的时段色与空气透视（战场/城外共用）
	w.layout_scene.apply_wild_light(mode)
	# 城墙族（砌石/瓦/窗）与城郊孤树不吃场景光，昼夜由各自域按档写材质参数
	w.walls.apply_light(mode)
	w.outskirts.apply_light(mode)
	# 光照档是生产路径运行期状态（昼夜换档即打）——收进 STICK_HD2D_VERBOSE 门控
	if OS.get_environment("STICK_HD2D_VERBOSE") != "":
		print("[hd2d] 光照档=%s glow=%.2f lamp=%.2f night_mix=%.1f comp=%.2f" % [mode, glow, lamp, night_mix, night_comp])


func _set_post(d: Dictionary) -> void:
	for k in d.keys():
		w._post_mat.set_shader_parameter(k, d[k])


## 屏幕像素尺寸（移轴模糊半径以 px 计）。canvas_item shader 在 4.7 没有
## SCREEN_PIXEL_SIZE 内建，只能由脚本灌；窗口 resize / 性能档改分辨率后必须重灌。
func _update_px_size() -> void:
	var sz := w.get_viewport().get_visible_rect().size
	if sz.x > 0.0 and sz.y > 0.0:
		w._post_mat.set_shader_parameter("px_size", Vector2(1.0 / sz.x, 1.0 / sz.y))


## A/B/C 三张递进图的开关
##   a: 无角色 + 无后处理（glow/DOF/后处理层全关 → 只有 3D 场景 + 建筑卡）
##   b: 加角色（SubViewport -> billboard），仍无任何后处理
##   c: 再加 HD-2D 后处理（glow + DOF + 移轴 + 暗角 + 分级）
func _apply_stage(stage: String) -> void:
	w._post_rect.visible = stage == "c" or stage == "d" or stage == "e"
	_update_px_size()
	var hd := stage == "c" or stage == "d" or stage == "e"
	w._env.glow_enabled = hd
	# 景深（CameraAttributesPractical；Godot 4 的 DOF 挂在相机属性上，不在 Environment）
	# **业界口径**：八方旅人初代的强移轴被广泛批评（"让玩家想关掉"），三角战略已把它
	# 改成可关设置。故本档口径 = 近焦**关**、主场景（临街一排 + 火柴人）**零模糊**，
	# 只让远背景层吃远焦模糊。
	# 深度坐标（相机本地距离，沿视轴量）：远焦起点 = 天际线基线点的真实视深 + DOF_FAR_SLACK
	# （门面 dof_far_start，与 set_cam_zoom 同一个出口）——临街一排、火柴人与街面都在起点
	# 之前，零模糊；第二排从起点之后吃过渡，越远越糊（创始人：第二排景深要明显；景深不应受镜头缩放影响）。
	w._cam_attrs.dof_blur_near_enabled = Hd2dAtmosphere.DOF_NEAR_ENABLED
	w._cam_attrs.dof_blur_far_enabled = hd and not bool(w.shots._opts["flat"]) and not w.battlefield
	# 战场广角视关远焦（深带中景全落模糊带，绿草地糊成白幕、单位熔进背景——
	# DOF 电影感是主街近景语言，RTS 观战视不适用）
	w._cam_attrs.dof_blur_near_distance = Hd2dAtmosphere.DOF_NEAR_DISTANCE
	w._cam_attrs.dof_blur_near_transition = Hd2dAtmosphere.DOF_NEAR_TRANSITION
	# far 不写死：正式链路有逐帧 set_cam_zoom 兜底重算，静默/shots 路径 stage 覆盖后
	# 没人再算——写死会停在某个倍率下的背景楼深度以内，后排零模糊（与正式观感
	# 脱节，创始人 2026-09-16 指出测试图没有正式场景一直有的模糊）
	w._cam_attrs.dof_blur_far_distance = w.dof_far_start(w._cam)
	w._cam_attrs.dof_blur_far_transition = Hd2dAtmosphere.DOF_FAR_TRANSITION
	# amount 0.20：回到初始渐变（第二排半档、远景满档）——0.26+9 过渡把两层
	# 糊成一档，渐变读不出来（创始人 2026-09-15）。
	w._cam_attrs.dof_blur_amount = Hd2dAtmosphere.DOF_BLUR_AMOUNT
