extends RefCounted
## hd2d_outskirts.gd —— 城郊陈设域组件（hd2d_world 职责拆分）。
##
## 职责：城外草甸上的近中景陈设——孤树、石灯笼/路标、出城的土路。远景层
## （花坡/树线/远林/山脊）归 hd2d_wild_backdrop 的城市分支；墙内后田的地面归
## 草地域。城外只在城门机位附近被看到（镜头最远到墙线外 ~25 格），陈设按这个
## 视窗排：出城路沿城门行走带向外走，路两旁是草甸花海。
##
## 母题（参考 docs/设计/参考/野外与街景 与创始人给的参考视频）：
##   红枫 / 紫藤 / 金叶三种孤树错落（近大远小、不成墙不贴墙），石灯笼沿出城路
##   一路点过去，木路标立在门口——城外是"有东西的原野"，不是空地也不是树墙。
##
## 孤树立面走 outskirt_sprite.gdshader（不透明裁切，视深正确）；道具卡走卡材质
## （有夜版/辉光贴图，夜里灯笼亮）。

const SPRITE_SHADER := preload("res://modules/hd2d/shaders/outskirt_sprite.gdshader")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")
const WILD_DIR := "res://modules/hd2d/assets/tex/proto_hd2d/wild/"

## 孤树成品尺寸（格）：12x15，底部 20px（0.31 格）是贴地留白
const TREE_W := 12.0
const TREE_H := 15.0
const TREE_PAD := 0.31
## 出城土路纵深带：与城门行走带（GATE_Z0..GATE_Z1）对齐；贴图 32x8 格横向平铺
const ROAD_Z0 := 7.6
const ROAD_Z1 := 14.4
const ROAD_LEN := 120.0
## 城外层与城墙共用的大气透视口径（深度 → haze 强度），与 hd2d_walls 同参；
## 孤树是近中景，压色封顶 0.14——再高就洗成水彩
const HAZE_FAR := 0.10
const HAZE_Z_NEAR := 30.0
const HAZE_Z_FAR := -40.0

## 孤树：dx = 墙线外的距离（格），z = 纵深，k = 缩放。由近到远错落，同侧不连排
const TREES: Array = [
	{"tex": "tree_maple.png", "dx": 17.5, "z": -7.0, "k": 1.0},
	{"tex": "tree_gold.png", "dx": 9.0, "z": -17.5, "k": 0.82},
	{"tex": "tree_violet.png", "dx": 33.0, "z": -13.0, "k": 0.94},
	{"tex": "tree_gold.png", "dx": 46.0, "z": -5.0, "k": 0.88},
	{"tex": "tree_maple.png", "dx": 57.0, "z": -16.0, "k": 0.80},
]
## 石灯笼 / 路标：沿出城土路里侧一路点过去（缩到 0.62 ≈ 4.5 格高，与人物同比例）
const PROPS: Array = [
	{"card": "lamp_post_stone", "dx": 6.5, "z": 5.4, "k": 0.62},
	{"card": "signpost", "dx": 11.0, "z": 16.4, "k": 0.7},
	{"card": "lamp_post_stone", "dx": 22.0, "z": 5.4, "k": 0.62},
	{"card": "lamp_post_stone", "dx": 38.0, "z": 5.4, "k": 0.62},
]

var w: Node3D = null   # 门面回引（注入；禁循环 preload 故不标门面类型）
var _mats: Array[ShaderMaterial] = []


## 装配（布局场景 build 调一次；战场无城无郊）。
func build() -> void:
	_mats.clear()
	if w.battlefield:
		return
	var wx: float = w._wall_x()
	for sx: float in [-1.0, 1.0]:
		_road(sx, wx)
		# 西墙外有孤风车（x≈−104.5）：西侧的树整体再往外挪 5 格，不和风车叠在一处
		var shift: float = 5.0 if sx < 0.0 else 0.0
		for t: Dictionary in TREES:
			_tree(sx * (wx + float(t["dx"]) + shift), float(t["z"]),
					str(t["tex"]), float(t["k"]))
		for p: Dictionary in PROPS:
			_prop(str(p["card"]), sx * (wx + float(p["dx"])), float(p["z"]), float(p["k"]))
	apply_light(str(w._last_light_mode))


## 昼夜档：孤树材质写 night_mix / 大气色（光照域换档时调）。
func apply_light(mode: String) -> void:
	var night: float = 1.0 if mode == "night" else 0.0
	for m in _mats:
		m.set_shader_parameter("night_mix", night)
		# 大气色给线性值（着色器内解码贴图后在线性空间里混）
		m.set_shader_parameter("atmos_color", Hd2dAtmosphere.far_haze(mode).srgb_to_linear())


## 出城土路：从墙外沿起沿行走带向外铺，压在草甸上（软边贴图，世界锚定三平面）。
func _road(sx: float, wx: float) -> void:
	var x0: float = wx + w.WALL_T * 0.5
	var gm := StandardMaterial3D.new()
	gm.albedo_texture = load(WILD_DIR + "road_dirt.png")
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	gm.roughness = 1.0
	gm.metallic_specular = 0.0
	gm.uv1_triplanar = true
	gm.uv1_world_triplanar = true
	gm.uv1_scale = Vector3(1.0 / 32.0, 1.0, 1.0 / 8.0)
	gm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	w.ground._add_ground_plane_at("road_dirt.png", sx * (x0 + ROAD_LEN * 0.5), ROAD_LEN,
			ROAD_Z0, ROAD_Z1, 0.03, 8.0, Color.WHITE, gm)


## 孤树立面：卡底贴地落位（与建筑卡同一套相机基），底部留白不落地。
func _tree(x: float, z: float, tex_name: String, k: float) -> void:
	var tex: Texture2D = load(WILD_DIR + tex_name)
	if tex == null:
		push_warning("[hd2d] 城郊孤树缺贴图: " + tex_name)
		return
	var q := QuadMesh.new()
	q.size = Vector2(TREE_W * k, TREE_H * k)
	var mi := MeshInstance3D.new()
	mi.name = "Tree_" + tex_name.get_basename().trim_prefix("tree_")
	mi.mesh = q
	var t: float = deg_to_rad(w.TILT_DEG)
	# quad 底边压到地面下 TREE_PAD（正好抵掉贴图底部的透明留白），可见树根才贴地
	var half: float = (TREE_H - TREE_PAD * 2.0) * k * 0.5
	mi.position = Vector3(x, cos(t) * half, z - sin(t) * half)
	mi.basis = w.cards._cam_basis()
	var m := ShaderMaterial.new()
	m.shader = SPRITE_SHADER
	m.set_shader_parameter("albedo_tex", tex)
	var a: float = HAZE_FAR * pow(clampf((HAZE_Z_NEAR - z) / (HAZE_Z_NEAR - HAZE_Z_FAR),
			0.0, 1.0), 0.8)
	m.set_shader_parameter("atmos_color", Hd2dAtmosphere.far_haze("day").srgb_to_linear())
	m.set_shader_parameter("atmos_mix", a)
	m.set_shader_parameter("atmos_desat", a * 0.5)
	m.set_shader_parameter("atmos_contrast", a * 0.12)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w._prop_root.add_child(mi)
	_mats.append(m)


## 道具卡（石灯笼/路标）：走摆街域同一套卡材质（夜版 + 辉光），再整体缩 k 倍；
## 缩放绕 quad 中心，所以把中心沿卡面竖轴回推，保持卡底仍贴地。
func _prop(card: String, x: float, z: float, k: float) -> void:
	var mi: MeshInstance3D = w.placer._spawn_prop(card, x, z, false)
	if mi == null:
		return
	var half: float = float(w._props[card]["units"][1]) * w.S * 0.5
	var t: float = deg_to_rad(w.TILT_DEG)
	mi.scale = Vector3(k, k, 1.0)
	mi.position -= Vector3(0.0, cos(t), -sin(t)) * half * (1.0 - k)
