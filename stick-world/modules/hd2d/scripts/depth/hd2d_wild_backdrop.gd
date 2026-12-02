extends RefCounted
## hd2d_wild_backdrop.gd —— 野外多层背景 + 非匀速视差（hd2d_world 职责拆分）。
##
## 战场图 / 城外资源图的"后景"全部归本组件——这两类图没有城墙与楼群，现状是
## 一张全幅草地直接顶到天幕（创始人：一丁点后景都没有）。本组件用现有自然物卡
## 与地面贴图拼出四层野景，并按 Stage 契约的 parallax 系数做正交相机下的
## 非匀速横移：
##
##   Stage         内容                         factor   基线与落位
##   back_row_1    树线（阔叶/针叶/枯木/灌木）    0.70     基线与地平线齐（见下）
##   back_row_2    远林（针叶/高阔叶剪影，压暗）  0.40     同上，更小更淡
##   horizon       山脊程序化剪影 + 地平线微雾    0.20     同上，最远最淡
##   walk          近景草簇/花丛/碎石（纯景）      1.00     实地表，无碰撞
##
## 地平线对齐（关键）：战场地面远端在 z=0，而背景层位于 z<0 的天空区。若把树根
## 放在 y=0，它会浮在地平线上方 tanθ·|z| 格。故每层基线取 y = tan(TILT)·z——
## 基线正好投影到 z=0 的地平线，树根以下被更近的地面平面遮挡，"树从地平线后面
## 长出来"自然成立；层与层之间只靠 z/尺度/大气分层，不靠抬 y。
##
## 视差纪律：只动本组件自己的层根 x（root.position.x = cam_x × (1 − factor)），
## 不碰角色/建筑/地面/碰撞——它们仍是 factor 1.0 的世界同步层。
## 大气：材质空气透视参数来自 hd2d_stage_model（atmos_mix 按深度档），颜色来自
## hd2d_atmosphere 的时段剖面；horizon 微雾只在本组件最远层（山脊 + 雾带），
## 不重开全局 fog。夜色雾色用抬亮的夜蓝天（不是纯黑），远景不会变成黑块。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")
const HAZE_SHADER := preload("res://modules/hd2d/shaders/horizon_haze.gdshader")
const GROUND_HAZE_SHADER := preload("res://modules/hd2d/shaders/horizon_ground_haze.gdshader")
const Hd2dWildDressing := preload("res://modules/hd2d/scripts/depth/hd2d_wild_dressing.gd")

## 层根容器名（烘焙排除/诊断按名定位）
const ROOT_NAME := "WildBackdrop"

## 横向铺卡范围（格）：战场相机 x 界 ±128，最大缩放档半屏 ~120，远景层再叠
## 最多 0.8×128 的视差偏移 → 树线/远林取 ±300/±340 足以覆盖所有可见边界。
const SPAN_TREE := 300.0
const SPAN_FAR := 340.0
## 山脊/雾带比远林更宽（factor 0.2 → 偏移最大 ≈102 格）
const SPAN_RIDGE := 380.0

## 卡尺度：正交相机不按距离缩小，远景只能靠 scale 读出来——树线 0.45~0.70
## （大树 11~17 格，约 4~7 个火柴人高），远林 0.18~0.42（3~11 格，高度参差
## 才不会连成一条平顶墙）。
## 直接用 Stage 的 0.94/0.86 是建筑卡口径，树会高到半屏、读成近景。
const TREE_SCALE := Vector2(0.45, 0.70)
const FAR_SCALE := Vector2(0.18, 0.42)
## 续接步距（×卡宽）：树线密接成林缘；远林留缝，让山脊/雾从缝里透出来
const TREE_GAP := Vector2(0.55, 0.85)
const FAR_GAP := Vector2(1.30, 2.40)
## 卡池（自然物库现有卡；不新烘资产）
const TREE_CARDS: Array[String] = ["broadleaf", "broadleaf_tall", "conifer",
		"dead_tree", "bush", "boulder"]
const FAR_CARDS: Array[String] = ["conifer", "broadleaf_tall", "broadleaf"]

var _root: Node3D = null
## 视差层账：[{stage, root, factor}]（按构建顺序）
var _layers: Array = []
## 本组件创建的卡材质（昼夜切档时改写 tint / atmos_color；[材质, stage]）
var _diorama_mats: Array = []
## 山脊材质（unshaded；按昼夜档改色；[材质, 远/近档]）
var _ridge_mats: Array = []
## 地平线雾带材质（unshaded 世界 y 渐变；按昼夜档改写 haze_color）
var _haze_mats: Array[ShaderMaterial] = []
## 地平线地面雾材质（贴地世界 z 渐变；同一套时段雾色）
var _ground_haze_mats: Array[ShaderMaterial] = []
var _rng := RandomNumberGenerator.new()
var _built := false


## 建全部野外背景层（布局场景域 build() 在战场模式调一次）。
## 非战场模式（城市街景已有后景排）直接返回，不产生任何节点。
func build() -> void:
	if _built or not w.battlefield:
		return
	# 诊断口（STICK_WILD_OFF=1）：关野外背景层做 before/after 对照，生产路径不设
	if OS.get_environment("STICK_WILD_OFF") != "":
		return
	_built = true
	_rng.seed = 20261202
	_root = Node3D.new()
	_root.name = ROOT_NAME
	w.add_child(_root)
	var tile: float = tan(deg_to_rad(w.TILT_DEG))
	# 最远 → 最近：先建 horizon（含山脊/雾带），再远林、树线，保证同 z 区内的
	# 深度测试顺序不依赖创建顺序（z 本身已定序，这里只是读图方便）
	var hz: Dictionary = _make_layer("horizon")
	_build_ridge(hz["root"], tile)
	_build_horizon_haze(hz["root"], tile)
	_build_ground_haze()
	var far: Dictionary = _make_layer("back_row_2")
	_build_card_row(far["root"], "back_row_2", FAR_CARDS, SPAN_FAR, FAR_SCALE.x, FAR_SCALE.y,
			tile, FAR_GAP)
	var tree: Dictionary = _make_layer("back_row_1")
	_build_card_row(tree["root"], "back_row_1", TREE_CARDS, SPAN_TREE, TREE_SCALE.x, TREE_SCALE.y,
			tile, TREE_GAP)
	var dressing := Hd2dWildDressing.new()
	dressing.w = w
	dressing.build_road()
	var scat: Dictionary = _make_layer("walk")
	dressing.scatter(scat["root"])
	for c: Node in (scat["root"] as Node).get_children():
		if c is MeshInstance3D:
			_diorama_mats.append([(c as MeshInstance3D).material_override, ""])
	apply_light(w._last_light_mode)


## 相机横移 → 各背景层根 x 偏移（宿主 set_cam_x 每帧调；纯视觉，不改世界逻辑）
func update_parallax(cam_x: float) -> void:
	for e: Dictionary in _layers:
		var r: Node3D = e["root"]
		if r != null and is_instance_valid(r):
			r.position.x = Hd2dStageModel.parallax_shift_x(cam_x, str(e["stage"]))


## 本域视觉根（小地图烘焙排除/诊断按根整体归层用；未建返回 null）
func visual_root() -> Node3D:
	return _root if _built else null


## 昼夜/大气切档：背景层颜色与空气透视随 hd2d_atmosphere 更新。
## 夜档的雾/远景色用"抬亮的夜蓝"而不是纯黑——远景是剪影，不是黑板。
func apply_light(mode: String) -> void:
	if not _built:
		return
	var p: Dictionary = Hd2dAtmosphere.profile(mode)
	var night: bool = mode == "night"
	var sky: Color = p["sky"]
	# 地平线色：昼取剖面的雾色（已抬亮的蓝白）；夜取夜蓝向冷灰蓝抬一档，
	# 保证山脊/远林在夜里仍是可读剪影（纯天空色混合会压成黑块）。
	var haze: Color = Color(0.84, 0.89, 0.96)
	if night:
		haze = sky.lerp(Color(0.26, 0.33, 0.48), 0.32)
	for e: Array in _diorama_mats:
		var m: ShaderMaterial = e[0]
		var stage: String = str(e[1])
		if m == null or not is_instance_valid(m):
			continue
		m.set_shader_parameter("atmos_color", haze)
		if stage == "back_row_1":
			m.set_shader_parameter("tint", Color(0.62, 0.72, 0.80) if not night
					else Color(0.78, 0.85, 0.98))
		elif stage == "back_row_2":
			# 远林比树线更暗一档：空气透视会抬亮它，若再给白 tint 会糊成一条浅色带
			m.set_shader_parameter("tint", Color(0.55, 0.64, 0.74) if not night
					else Color(0.84, 0.90, 1.0))
		else:
			m.set_shader_parameter("tint", Color(1, 1, 1))
	for e: Array in _ridge_mats:
		var m: StandardMaterial3D = e[0]
		var is_far: bool = bool(e[1])
		if m == null or not is_instance_valid(m):
			continue
		if night:
			# 夜脊：抬亮的夜蓝向冷灰压一档，仍是可读剪影（不是纯黑块）
			m.albedo_color = Color(0.11, 0.15, 0.24) if is_far else Color(0.08, 0.11, 0.18)
		else:
			# 昼脊：比天空暗一档的青灰（远了发蓝、近了发绿），不要接近白
			m.albedo_color = Color(0.47, 0.55, 0.68) if is_far else Color(0.36, 0.45, 0.58)
	for m: ShaderMaterial in _haze_mats:
		if m == null or not is_instance_valid(m):
			continue
		# 微雾色比山脊更接近天空：只洗最远层上缘，不做"白墙"
		var c: Color = Color(0.72, 0.80, 0.92) if not night else Color(0.14, 0.19, 0.30)
		c.a = 0.10 if not night else 0.08
		m.set_shader_parameter("haze_color", c)
	for m: ShaderMaterial in _ground_haze_mats:
		if m == null or not is_instance_valid(m):
			continue
		var gc: Color = Color(0.74, 0.82, 0.93) if not night else Color(0.13, 0.18, 0.29)
		gc.a = 0.24 if not night else 0.14
		m.set_shader_parameter("haze_color", gc)


# ─────────────────────────────── 层构建 ────────────────────────────────

## 建一个视差层根（挂在 WildBackdrop 下，x=0；相机横移时只改根 x）
func _make_layer(stage: String) -> Dictionary:
	var r := Node3D.new()
	r.name = "Layer_" + stage
	_root.add_child(r)
	var e := {"stage": stage, "root": r, "factor": Hd2dStageModel.parallax_factor(stage)}
	_layers.append(e)
	return e


## 一排自然物剪影卡：从 -span 铺到 +span，按卡宽重叠续接（树线不断档），
## z 在 Stage 锚点附近抖动、基线按 y = tanθ·z 对齐地平线。
func _build_card_row(parent: Node3D, stage: String, pool: Array[String],
		span: float, scale_min: float, scale_max: float, tile: float,
		gap: Vector2) -> void:
	var z0: float = Hd2dStageModel.anchor_z(stage)
	var x: float = -span
	while x < span:
		var card: String = pool[_rng.randi_range(0, pool.size() - 1)]
		var meta: Dictionary = w._nature.get(card, {})
		if meta.is_empty():
			x += 8.0
			continue
		var sc: float = _rng.randf_range(scale_min, scale_max) \
				* Hd2dStageModel.scale(stage)
		var z: float = z0 + _rng.randf_range(-0.9, 0.9)
		var ground: float = tile * z
		var mi: MeshInstance3D = w.cards.spawn_decor_card(card, x, z, ground, sc,
				stage, parent)
		if mi != null:
			_diorama_mats.append([mi.material_override, stage])
		# 下一棵的步距：树线按卡宽重叠续接；远林按 gap 留缝（缝里透山脊）
		var cw: float = float(meta["units"][0]) * w.S * sc
		x += maxf(cw * _rng.randf_range(gap.x, gap.y), 1.6)


## 地平线地面雾：横铺在草地远端（z 0~16）的一条雾带，靠地平线最浓、向镜头
## 渐隐——专治"亮绿草直接撞上蓝天/山脊"的硬直边。归 horizon 层（远景视觉），
## 不写深度；夜档用低亮度夜蓝，草面不会被洗成灰白。
func _build_ground_haze() -> void:
	var z0: float = 0.0
	var z1: float = 18.0
	var qm := PlaneMesh.new()
	qm.size = Vector2(SPAN_TREE * 2.0, z1 - z0)
	var mi := MeshInstance3D.new()
	mi.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = GROUND_HAZE_SHADER
	m.set_shader_parameter("far_z", z0)
	m.set_shader_parameter("fade_len", z1 - z0)
	m.set_shader_parameter("haze_color", Color(0.72, 0.80, 0.92, 0.22))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, 0.035, (z0 + z1) * 0.5)
	mi.rotation = Vector3(deg_to_rad(-90.0), 0, 0)
	mi.name = "WildGroundHaze"
	w._ground_root.add_child(mi)
	_ground_haze_mats.append(m)


## 山脊：程序化折线剪影（两条带 → 远山更亮更淡、近山略深），unshaded。
## 底边压到地平线以下，接地部分被地面平面遮挡；只留山脊线以上可见。
func _build_ridge(parent: Node3D, tile: float) -> void:
	# 远脊：z 更远（-20.0），高 8~14 格——要能从远林缝里露出山峰；
	# 波长按屏幕尺度取（f≈0.1 → 一屏 80 格里能看到数个山头，不是一条平顶）
	_add_ridge_band(parent, -20.0, tile, 8.0, 14.0, 0.095, 0.037, true)
	# 近脊：z=-15.5（horizon 带内），高 4~9 格，色略深，压住远脊底
	_add_ridge_band(parent, -15.5, tile, 4.0, 9.0, 0.130, 0.055, false)


func _add_ridge_band(parent: Node3D, z: float, tile: float, h_min: float, h_max: float,
		f1: float, f2: float, is_far: bool) -> void:
	var step := 5.0
	var x := -SPAN_RIDGE
	var tops: Array[Vector2] = []
	var phase: float = _rng.randf_range(0.0, TAU)
	var phase2: float = _rng.randf_range(0.0, TAU)
	var phase3: float = _rng.randf_range(0.0, TAU)
	while x <= SPAN_RIDGE + 0.01:
		var h: float = h_min + (h_max - h_min) * (0.55 + 0.45 * sin(x * f1 + phase)) \
				* (0.70 + 0.30 * sin(x * f2 + phase2))
		# 高频小起伏：山头不要圆得像云；幅度压在总高的 8%
		h += (h_max - h_min) * 0.08 * sin(x * 0.42 + phase3)
		h += _rng.randf_range(-0.03, 0.03) * (h_max - h_min)
		tops.append(Vector2(x, h))
		x += step
	var base_y: float = tile * z
	if w._verbose():
		var lo: float = 9999.0
		var hi: float = -9999.0
		for v: Vector2 in tops:
			lo = minf(lo, v.y)
			hi = maxf(hi, v.y)
		print("[wild] ridge z=%.1f h=%.2f..%.2f 顶点=%d" % [z, lo, hi, tops.size()])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var i := 0
	while i < tops.size() - 1:
		var a: Vector2 = tops[i]
		var b: Vector2 = tops[i + 1]
		# 每个条带两个三角形（底边压到地平线下 10 格，确保没有缝）
		var p0 := Vector3(a.x, base_y + a.y, z)
		var p1 := Vector3(b.x, base_y + b.y, z)
		var p2 := Vector3(b.x, base_y - 10.0, z)
		var p3 := Vector3(a.x, base_y - 10.0, z)
		# 顶点色：山顶亮、山脚暗——纯 unshaded 色块靠这一层读出体积
		var ct := Color(1.0, 1.0, 1.0, 1.0)
		var cb := Color(0.72, 0.72, 0.72, 1.0)
		for vert: Array in [[p0, ct], [p3, cb], [p2, cb], [p0, ct], [p2, cb], [p1, ct]]:
			st.set_normal(Vector3(0, 0, 1))
			st.set_color(vert[1])
			st.add_vertex(vert[0])
		i += 1
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.disable_fog = true
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.65, 0.72, 0.82) if is_far else Color(0.54, 0.62, 0.74)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "WildRidgeFar" if is_far else "WildRidgeNear"
	parent.add_child(mi)
	_ridge_mats.append([m, is_far])


## 地平线微雾：竖 quad（横向拉满），alpha 按世界 y 自地平线向上渐隐；位于山脊
## 之后，只洗最远层，不碰树线/远林/地面。夜档用低亮度夜蓝，仍是"雾"不是"黑幕"。
func _build_horizon_haze(parent: Node3D, tile: float) -> void:
	var z: float = -19.5
	var base_y: float = tile * z
	var h := 13.0
	var qm := QuadMesh.new()
	qm.size = Vector2(SPAN_RIDGE * 2.0, h)
	var mi := MeshInstance3D.new()
	mi.mesh = qm
	var m := ShaderMaterial.new()
	m.shader = HAZE_SHADER
	m.set_shader_parameter("base_y", base_y)
	m.set_shader_parameter("fade_height", h)
	m.set_shader_parameter("haze_color", Color(0.72, 0.80, 0.92, 0.10))
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, base_y + h * 0.5 - 2.0, z)
	mi.name = "WildHaze"
	parent.add_child(mi)
	_haze_mats.append(m)
