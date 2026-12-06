extends RefCounted
## hd2d_wild_backdrop.gd —— 野外多层 matte 背景（战场/城外资源图/城市城外远景）。
##
## 旧卡片拼贴方案已整体删除；本文件按
## `docs/设计/参考/野外与街景/01_森林_雨.png` 的整幅绘制语言重做：
##
##   层名                   Stage          z       内容
##   WildRidgeFar           horizon       -16.0   远山脊（同一张图，错位/更淡）
##   WildRidgeNear          horizon       -13.73  近山脊 + 远树线
##   Layer_back_row_2       back_row_2    -10.23  远林（细桦/雾化）
##   Layer_back_row_1       back_row_1     -6.73  树线（白桦/大褐干/垂冠）
##   Layer_transition       transition     -3.5   花坡（锈金草花 + 两盏灯）
##
## 三条硬口径（与 docs/技术/架构/建筑管线/HD-2D纵深分层.md §七 对齐）：
##   1. 层根横移 = Hd2dStageModel.parallax_shift_x(cam_x, stage)，交互层不挂视差；
##   2. 每层基线 y = tan(俯角) × z，正好投到地平线（地面远端 z=0），树根/坡脚
##      被更近的地面平面盖住，不靠抬 y 造假；
##   3. 每层是整幅绘制 matte，不是单株卡拼贴；纹理横向按 128 格周期平铺，
##      quad 宽 560 格覆盖地图 + 最大视差偏移 + 最小缩放档视宽。
##
## 昼夜：hd2d_atmosphere 的 `wild` 剖面给雾/大气/夜压色，本文件只按层写材质参数；
## 暖雾幕挂在天幕 quad（相机子节点，全屏覆盖）上，不在这里建独立 quad，也不重开全局 fog。

const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")
const LAYER_SHADER := preload("res://modules/hd2d/shaders/wild_layer.gdshader")

const WILD_DIR := "res://modules/hd2d/assets/tex/proto_hd2d/wild/"
## 绘制纹理密度：24 px/格（与游戏内 24px/格 1:1，缩放到远处只吃 DOF/mip）
const TEX_PX_PER_UNIT := 24.0
## 一张纹理的世界宽（3072 / 24 = 128 格）；quad 按此周期平铺
const TILE_UNITS := 128.0
## quad 世界宽：覆盖地图 ±123 格 + 视差最大偏移 + 最小缩放档视宽（约 320 格）
const QUAD_W := 560.0

## 城外远景（仅城市模式）：树是城郊陈设域落的树卡（placer/hd2d_outskirts——孤树 /
## 中景树 / 墙后远林带），草甸是草地域的地面；本域只留最后一层**山脊** matte：
## 横贯全宽立在墙后远林之后（远林带到 z=−54.5、城市地面远端 z=−58）。城内从后墙
## 墙头与林梢之上露出雾化远山，把后墙再推远一层；城外收掉地面远端的硬边。
## 放大到 1.2 让墙头上方露出整段山脊与脊线细树的剪影。alpha 1、世界锚定不挂视差。
## atmos = 空气透视强度（蓝天下的远景，比野外漫射林光的压色低）；tint 预压灰蓝。
const OUTSIDE_RIDGE := {"file": "wild_ridge.png", "z": -58.0, "scale": 1.2,
	"atmos": 0.40, "tint": Color(0.80, 0.83, 0.90), "priority": 90}

## 层表（顺序 = 装配顺序，不决定深度；深度由 z 决定）。只服务战场/资源图；
## 城市场景走 OUTSIDE_SPECS / OUTSIDE_RIDGE（见上）。
const LAYER_SPECS := [
	{"name": "Layer_transition", "stage": "transition",
		"file": "wild_bank.png", "alpha": 1.0, "priority": 100},
	{"name": "Layer_back_row_1", "stage": "back_row_1",
		"file": "wild_tree_line.png", "alpha": 1.0, "priority": 90},
	{"name": "Layer_back_row_2", "stage": "back_row_2",
		"file": "wild_far_forest.png", "alpha": 1.0, "priority": 80},
	{"name": "WildRidgeNear", "stage": "horizon",
		"file": "wild_ridge.png", "alpha": 0.95, "tint_key": "ridge_tint",
		"priority": 70},
	{"name": "WildRidgeFar", "stage": "horizon",
		"file": "wild_ridge.png", "alpha": 0.55, "z": -16.0,
		"uv_offset": 0.37, "tint_key": "ridge_far_tint", "priority": 60},
]

var w: Node3D = null   # 宿主门面回引（_ready 注入；禁循环 preload 不标类型）
var _root: Node3D = null
## 层记录：{root, mat, stage, tint_key}
var _layers: Array = []
## 城市场景标记：城市不铺野外五层，改铺城外层叠原野（OUTSIDE_SPECS / OUTSIDE_RIDGE）
var _city := false


## 装配（layout_scene.build 调）：战场/资源图 = 全五层；城市 = 城郊原野层。
func build() -> void:
	clear()
	if w == null:
		return
	_city = not bool(w.get("battlefield"))
	_root = Node3D.new()
	_root.name = "WildBackdrop"
	w.add_child(_root)
	if _city:
		_build_outskirts()
		return
	for spec: Dictionary in LAYER_SPECS:
		_build_layer(spec)
	apply_light(str(w.get("_last_light_mode")) if str(w.get("_last_light_mode")) != "" else "day")


## 清掉上一轮装配（relayout 同帧重搭；free 不用 queue_free，避免新旧同屏）。
func clear() -> void:
	if _root != null and is_instance_valid(_root):
		_root.free()
	_root = null
	_layers.clear()


func visual_root() -> Node3D:
	return _root


## 视差：只移纯视觉层根，碰撞/角色/地面不读本函数。
## 城外层叠原野（fixed）世界锚定，不挂视差，避免横移时滑进城里。
func update_parallax(cam_x: float) -> void:
	if _root == null:
		return
	for rec: Dictionary in _layers:
		if bool(rec.get("fixed", false)):
			continue
		var node: Node3D = rec["root"]
		if node != null and is_instance_valid(node):
			node.position.x = Hd2dStageModel.parallax_shift_x(cam_x, str(rec["stage"]))


## 昼夜档：色值全部来自 hd2d_atmosphere 的 wild 剖面；本函数只写材质参数。
func apply_light(mode: String) -> void:
	var p: Dictionary = Hd2dAtmosphere.profile(mode)
	var wild: Dictionary = p.get("wild", {})
	var night := 1.0 if mode == "night" else 0.0
	# 空气透视色：野外是漫射林光的暖褐雾；城市是蓝天下的淡蓝灰天际色（与城墙族同色）
	var haze: Color = Hd2dAtmosphere.far_haze(mode) if _city 			else wild.get("atmos", Color(0.88, 0.73, 0.56))
	# 暖雾幕只属于野外漫射林光；城市场景保持原有蓝天/夜幕，不吃野外暖雾
	if not _city and w != null and w.get("sky") != null and w.sky.has_method("apply_wild_haze"):
		w.sky.apply_wild_haze(wild, night)
	for rec: Dictionary in _layers:
		var mat: ShaderMaterial = rec["mat"]
		if mat == null:
			continue
		var stage := str(rec["stage"])
		# 城外山脊在层表里自带 atmos（见 OUTSIDE_RIDGE）；野外层按 Stage 档取
		var mix: float = float(rec["atmos"]) if rec.has("atmos") \
				else Hd2dStageModel.atmos_mix(stage)
		mat.set_shader_parameter("atmos_color", haze)
		mat.set_shader_parameter("atmos_mix", mix)
		mat.set_shader_parameter("atmos_desat", mix * 0.18)
		mat.set_shader_parameter("atmos_contrast", mix * 0.32)
		mat.set_shader_parameter("night_mix", night)
		mat.set_shader_parameter("night_tint", wild.get("night_tint", Color(0.30, 0.38, 0.60)))
		# 野外层的灯笼/透光叶靠 warm_glow 夜里提亮；城外层是彩色树冠与花海，暖色像素
		# 多，整档提亮会读成一林子灯笼——只留三成
		var wg: float = float(wild.get("warm_glow", 0.0))
		mat.set_shader_parameter("warm_glow", wg * 0.3 if _city else wg)
		var tint_key := str(rec.get("tint_key", ""))
		if tint_key != "":
			mat.set_shader_parameter("tint", wild.get(tint_key, Color.WHITE))
	# 野外后处理覆盖：战场/资源图是漫射林光，压掉全局暖调/顶光/太阳炫光，
	# 曝光与饱和也回落到参考图的低对比暖褐；城市场景恢复全局档。
	var is_wild := w != null and bool(w.get("battlefield"))
	var pm: ShaderMaterial = w.get("_post_mat") if w != null else null
	if pm != null and is_wild:
		var post_over: Dictionary = wild.get("post", {})
		for k: Variant in post_over.keys():
			pm.set_shader_parameter(str(k), post_over[k])
	var layer: Node = w.get_tree().get_first_node_in_group("post_process_layer") if w != null else null
	if layer != null and layer.has_method("set_wild_tone"):
		layer.set_wild_tone(is_wild)


# ─────────────────────────────── 装配 ────────────────────────────────

func _build_layer(spec: Dictionary) -> void:
	var tex: Texture2D = load(WILD_DIR + str(spec["file"]))
	if tex == null:
		push_warning("[hd2d] 野外层缺贴图: " + str(spec["file"]))
		return
	var stage := str(spec["stage"])
	var z: float = float(spec.get("z", Hd2dStageModel.anchor_z(stage)))
	var h: float = float(tex.get_height()) / TEX_PX_PER_UNIT
	var alpha_mul: float = float(spec.get("alpha", 1.0))
	var mat := ShaderMaterial.new()
	mat.shader = LAYER_SHADER
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("uv_repeat", QUAD_W / TILE_UNITS)
	mat.set_shader_parameter("uv_offset", float(spec.get("uv_offset", 0.0)))
	mat.set_shader_parameter("alpha_mul", alpha_mul)
	mat.render_priority = int(spec.get("priority", 0))
	var mesh := QuadMesh.new()
	mesh.size = Vector2(QUAD_W, h)
	var mi := MeshInstance3D.new()
	mi.name = "Quad"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var root := Node3D.new()
	root.name = str(spec["name"])
	root.position = _layer_center(z, h)
	root.add_child(mi)
	_root.add_child(root)
	_layers.append({
		"root": root, "mat": mat, "stage": stage,
		"tint_key": str(spec.get("tint_key", "")),
	})
	_note_skyline(-QUAD_W * 0.5, QUAD_W * 0.5, z, root.position.y, h, tex, str(spec["file"]))
	if OS.get_environment("STICK_WILD_DEBUG") != "":
		var img: Image = tex.get_image()
		var a_mid := 0.0
		if img != null:
			a_mid = img.get_pixel(img.get_width() / 2, img.get_height() - 8).a
		print("[wild] %s stage=%s z=%.2f pos=%s h=%.2f tex=%dx%d alpha_bottom=%.2f" % [
			spec["name"], stage, z, str(root.position), h,
			tex.get_width(), tex.get_height(), a_mid])


## 城外远景（仅城市模式）：山脊 matte **立在远景地面上**（quad 底边贴台面标高），
## 不透明、不挂视差，一张横贯全宽。
func _build_outskirts() -> void:
	_standing(OUTSIDE_RIDGE, 0.0, QUAD_W)


## 立在地面上的 matte 层：quad 中心在 (cx, 半层高, z)，底边贴 y=0。
func _standing(spec: Dictionary, cx: float, width: float) -> void:
	var file := str(spec["file"])
	var tex: Texture2D = load(WILD_DIR + file)
	if tex == null:
		push_warning("[hd2d] 城外远景层缺贴图: " + file)
		return
	var z: float = float(spec["z"])
	var h: float = float(tex.get_height()) / TEX_PX_PER_UNIT * float(spec.get("scale", 1.0))
	var mat := ShaderMaterial.new()
	mat.shader = LAYER_SHADER
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("uv_repeat", width / TILE_UNITS)
	mat.set_shader_parameter("uv_offset", float(spec.get("uv_offset", 0.0)))
	mat.set_shader_parameter("alpha_mul", 1.0)
	mat.set_shader_parameter("tint", spec.get("tint", Color.WHITE))
	mat.render_priority = int(spec.get("priority", 90))
	var mesh := QuadMesh.new()
	mesh.size = Vector2(width, h)
	var mi := MeshInstance3D.new()
	mi.name = "Quad"
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var root := Node3D.new()
	root.name = "Outskirt_%s_%d" % [file.get_basename(), int(cx)]
	# 墙线内外的远景地面在 z<路肩前缘段抬到台面标高，层底边跟着落在台面上；
	# 山脚落在远场下倾的地面上（depth/hd2d_far_field）——和墙后远林同一个地面
	var base_y: float = float(w.get("PLAT_H")) if _city else 0.0
	if _city:
		base_y = w.far_field.ground_at(z, base_y)
	root.position = Vector3(cx, base_y + h * 0.5 - 0.02, z)
	root.add_child(mi)
	_root.add_child(root)
	_layers.append({
		"root": root, "mat": mat, "stage": "horizon", "atmos": float(spec.get("atmos", 0.3)),
		"tint_key": str(spec.get("tint_key", "")), "fixed": true,
	})
	_note_skyline(cx - width * 0.5, cx + width * 0.5, z, root.position.y, h, tex, file)


## 层顶记进天际线账本（云的净空按它算，见 cards/hd2d_far_cards.skyline_top_at）：记的是
## **可视顶**——quad 中心在 (cx, center_y, z)、全高 h，减掉贴图顶部的透明留白。
func _note_skyline(x0: float, x1: float, z: float, center_y: float, h: float,
		tex: Texture2D, file: String) -> void:
	if w == null or w.far_cards == null:
		return
	var top_s: float = w.far_field.screen_y(z, center_y, float(w.TILT_DEG)) \
			+ h * (0.5 - _top_cut(tex, file))
	w.far_cards.note_skyline(x0, x1, top_s)


## 贴图顶部透明留白占比缓存（键 = 贴图文件名；每张只扫一次）
var _top_cut_cache: Dictionary = {}


## 贴图顶部透明留白占比：自顶向下逐行扫 alpha，第一行有内容之前都是留白（野外 matte
## 的天空区是透明的——山脊贴图上半截全空，按 quad 顶记天际线会把云顶出屏幕）。
## 抽列扫与 cards 域的底部留白扫描同口径（每行最多看 48 个点）。
func _top_cut(tex: Texture2D, file: String) -> float:
	if _top_cut_cache.has(file):
		return float(_top_cut_cache[file])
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
		var stride: int = maxi(4, iw / 48) * 4
		var y := 0
		while y < ih:
			var row0 := y * iw * 4
			var hit := false
			for i in range(3, iw * 4, stride):
				if data[row0 + i] > 16:
					hit = true
					break
			if hit:
				break
			y += 1
		cut = clampf(float(y) / float(ih), 0.0, 0.9)
	_top_cut_cache[file] = cut
	return cut


## 层中心：基线 y = tan(俯角) × z（投到地平线），再抬半层高。
## 基线再往下压 0.02 格，和地面远端留一丝重叠，防浮点缝。
func _layer_center(z: float, h: float) -> Vector3:
	var tilt: float = deg_to_rad(float(w.TILT_DEG) if w != null else 26.0)
	return Vector3(0.0, tan(tilt) * z - 0.02 + h * 0.5, z)


# ─────────────────────────────── 自检 ────────────────────────────────

## 层表自检（单测入口）：Stage 合法、文件存在、z/优先级严格递减、alpha 合法。
static func validate_specs() -> Array[String]:
	var errs: Array[String] = []
	var ridge_path := WILD_DIR + str(OUTSIDE_RIDGE.get("file", ""))
	if not FileAccess.file_exists(ridge_path):
		errs.append("城外山脊缺贴图: " + ridge_path)
	var last_z: float = 9999.0
	var last_prio: int = 9999
	for spec: Dictionary in LAYER_SPECS:
		var stage := str(spec.get("stage", ""))
		if not Hd2dStageModel.STAGES.has(stage):
			errs.append("未知 Stage: " + stage)
			continue
		var path := WILD_DIR + str(spec.get("file", ""))
		# 用文件存在性而不是 ResourceLoader.exists：单测在无导入缓存的检出里也要能跑
		if not FileAccess.file_exists(path):
			errs.append("缺贴图: " + path)
		var z: float = float(spec.get("z", Hd2dStageModel.anchor_z(stage)))
		if z >= last_z:
			errs.append("%s z=%.2f 未严格递减（上一层 %.2f）" % [spec.get("name"), z, last_z])
		last_z = z
		var prio: int = int(spec.get("priority", 0))
		if prio >= last_prio:
			errs.append("%s render_priority=%d 未按近→远递减（上一层 %d）"
					% [spec.get("name"), prio, last_prio])
		last_prio = prio
		var a: float = float(spec.get("alpha", 1.0))
		if a <= 0.0 or a > 1.0:
			errs.append("%s alpha 越界: %.2f" % [spec.get("name"), a])
	return errs
