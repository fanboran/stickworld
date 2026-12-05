extends RefCounted
## hd2d_outskirts.gd —— 城郊陈设域组件（hd2d_world 职责拆分）。
##
## 职责：城外的东西——树（出城路两旁的孤树 + 墙后的远林带）、石灯笼/路标、
## 出城的土路。远景山脊归 hd2d_wild_backdrop 的城市分支；地面归草地域。
## 城外只在城门机位附近被看到（镜头最远到墙线外 ~25 格），陈设按这个视窗排：
## 出城路沿城门行走带向外走，路两旁是草甸，草甸尽头是树。
##
## 树是卡，不是纸片（创始人 2026-12-05：树要 3D 建模的程序化树，拿通用插件做就行）：
## Blender 里 Sapling Tree Gen 长出真 3D 枝干骨架、沿枝梢摆叶簇卡，换上管线自己的
## 树皮 / 树冠叶卡材质（tools/blender_buildings/trees.py），经 bake_outdoor.py 按
## 功能卡线烘成卡——和城里的楼是同一台相机、同一组日光。落卡与空气透视走
## cards/hd2d_far_cards：每棵树按自己的深度退远，远林是一棵棵真树叠出来的层次。
##
## 母题（参考 docs/设计/参考/野外与街景 与创始人给的参考视频）：红枫 / 蓝紫叶 /
## 金叶三种彩树错落 + 绿阔叶 / 针叶打底的混交林；孤树近大远小、不成墙不贴墙，
## 石灯笼沿出城路一路点过去，木路标立在门口——城外是"有东西的原野"。

const WILD_DIR := "res://modules/hd2d/assets/tex/proto_hd2d/wild/"

var w: Node3D = null   # 门面回引（注入；禁循环 preload 故不标门面类型）

## 出城土路纵深带：与城门行走带（GATE_Z0..GATE_Z1）对齐；贴图 32x8 格横向平铺
const ROAD_Z0 := 7.6
const ROAD_Z1 := 14.4
const ROAD_LEN := 120.0

## 孤树：card = 树卡名，dx = 墙线外的距离（格），z = 纵深，k = 缩放。
## 两侧镜像各铺一份；由近到远错落，同侧不连排。
const TREES: Array = [
	{"card": "tree_maple_s0", "dx": 16.0, "z": -5.0, "k": 0.80},
	{"card": "tree_violet_s0", "dx": 28.5, "z": -13.0, "k": 0.86},
	{"card": "tree_gold_s0", "dx": 10.0, "z": -20.0, "k": 0.86},
	{"card": "tree_oak_s0", "dx": 41.0, "z": -8.0, "k": 0.84},
	{"card": "tree_maple_s1", "dx": 54.0, "z": -17.0, "k": 0.76},
	{"card": "tree_pine_s0", "dx": 34.0, "z": -28.0, "k": 0.86},
	{"card": "tree_gold_s1", "dx": 66.0, "z": -7.0, "k": 0.8},
]
## 墙外的中景树（两侧各一份，比孤树更靠纵深，接上墙后的远林）：
## dx0..dx1 = 墙线外的横向范围，z0..z1 = 纵深范围，n = 棵数
const MID_GROVE := {"dx0": 6.0, "dx1": 74.0, "z0": -37.0, "z1": -24.0, "n": 9}
## 墙后远林带：横贯全宽（城里从后墙墙头顶上露出），四排错落
const FAR_GROVE_ROWS: Array = [
	{"z": -44.0, "x0": -132.0, "x1": 132.0, "step": 8.6},
	{"z": -47.5, "x0": -136.0, "x1": 136.0, "step": 8.2},
	{"z": -51.0, "x0": -140.0, "x1": 140.0, "step": 8.0},
	{"z": -54.5, "x0": -144.0, "x1": 144.0, "step": 7.6},
]
## 远林树种配比（累加权重）：绿阔叶 / 针叶打底，彩树点缀
const GROVE_MIX: Array = [
	["tree_oak", 0.36], ["tree_pine", 0.24], ["tree_maple", 0.15],
	["tree_gold", 0.13], ["tree_violet", 0.12],
]

## 石灯笼 / 路标：沿出城土路里侧一路点过去（缩到 0.62 ≈ 4.5 格高，与人物同比例）
const PROPS: Array = [
	{"card": "lamp_post_stone", "dx": 6.5, "z": 5.4, "k": 0.62},
	{"card": "signpost", "dx": 11.0, "z": 16.4, "k": 0.7},
	{"card": "lamp_post_stone", "dx": 22.0, "z": 5.4, "k": 0.62},
	{"card": "lamp_post_stone", "dx": 38.0, "z": 5.4, "k": 0.62},
]

## 远林的确定性随机（重建布局时同一片林子；不用全局 randf——那会串到别的系统）
var _seed: int = 1


func build() -> void:
	if w.battlefield:
		return
	var wx: float = w._wall_x()
	var root := Node3D.new()
	root.name = "Outskirts"
	w.add_child(root)
	_seed = 20261205
	for sx: float in [-1.0, 1.0]:
		_road(sx, wx)
		# 西墙外有孤风车（x≈−104.5）：西侧的树整体再往外挪 5 格，不和风车叠在一处
		var shift: float = 5.0 if sx < 0.0 else 0.0
		for t: Dictionary in TREES:
			var x: float = sx * (wx + float(t["dx"]) + shift)
			_tree(root, str(t["card"]), x, float(t["z"]), float(t["k"]))
		_mid_grove(root, sx, wx + shift)
		for p: Dictionary in PROPS:
			_prop(str(p["card"]), sx * (wx + float(p["dx"])), float(p["z"]), float(p["k"]))
	_far_grove(root)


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


## 落一棵树卡：街面标高 0；墙线外的草带抬在台面标高（草地域 build），z 在路肩前缘
## 之后的树落在台面上。
func _tree(root: Node3D, card: String, x: float, z: float, k: float) -> void:
	var ground: float = 0.0 if z > w.BAND_SIDEWALK.x else w.PLAT_H
	w.far_cards.spawn(card, root, x, z, ground, k)


func _mid_grove(root: Node3D, sx: float, wx: float) -> void:
	var n: int = int(MID_GROVE["n"])
	for i in n:
		var fx: float = (float(i) + _rand() * 0.8) / float(n)
		var x: float = sx * (wx + float(MID_GROVE["dx0"])
				+ float(MID_GROVE["dx1"] - MID_GROVE["dx0"]) * fx)
		var z: float = lerpf(float(MID_GROVE["z0"]), float(MID_GROVE["z1"]), _rand())
		_tree(root, _pick(), x, z, 0.78 + _rand() * 0.16)


## 墙后远林：一排排铺满全宽，树种按配比抽、种子两变种轮换、缩放微差。
func _far_grove(root: Node3D) -> void:
	for row: Dictionary in FAR_GROVE_ROWS:
		var z: float = float(row["z"])
		var step: float = float(row["step"])
		var x: float = float(row["x0"])
		while x <= float(row["x1"]):
			_tree(root, _pick(), x + (_rand() - 0.5) * step * 0.4,
					z + (_rand() - 0.5) * 0.9, 0.82 + _rand() * 0.22)
			x += step


func _pick() -> String:
	var r: float = _rand()
	var acc: float = 0.0
	for e: Array in GROVE_MIX:
		acc += float(e[1])
		if r <= acc:
			return str(e[0]) + ("_s0" if _rand() < 0.6 else "_s1")
	return "tree_oak_s0"


func _rand() -> float:
	# 线性同余（Numerical Recipes 常数）：确定性、够用、零依赖
	_seed = int((_seed * 1103515245 + 12345) & 0x7FFFFFFF)
	return float(_seed % 100003) / 100003.0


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

