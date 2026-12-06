extends RefCounted
## hd2d_walls.gd —— HD-2D 城墙域组件（hd2d_world 职责拆分）。
##
## 构图：城市是沿主街切开的**半包围**——后墙在城市最远端横贯 ±墙线做整幅背景；
## 到左右城边拐 90°，侧墙沿纵深跑到城门为止；正面（镜头侧）敞开。
## 等于只看见靠城墙的那半座城。城门在侧墙尽头：朝镜头方向跑的墙，墙顶走道在
## 屏幕上会盖住它身后的一切——门洞开在墙里、近端再立塔，角色一进城门就消失在墙后。
## 所以侧墙到行走带远端为止，尽头立门塔，出城的土路从门塔前面走，角色沿街出城
## 全程不被遮挡；城门不再是摆在前排楼里的门楼卡。
##
## 为什么后墙在 bg3 之后另退 26 格：正交相机里"远"不靠透视缩小，靠三件事——
## 墙脚与楼群基线之间露出成片的空地（墙内后田）、细节尺度变细、按深度递增的
## 大气透视（cards/hd2d_far_cards 按落卡深度写）。参考
## `docs/images/gallery/03_city_town_top.png`：墙是城市最远处的背景，楼与墙之间
## 是一整片空地。后墙贴着 bg3（z=−16）时墙脚只比 bg3 基线高 1 格，读成"楼后面
## 横了一道墙"。
##
## 墙是**卡**，不是引擎里的几何（创始人 2026-12-05：城墙的建模水平不能低于城里
## 普通建筑）：墙段在 Blender 里用建筑管线建（tools/blender_buildings/city_wall.py
## ——和城里楼同一套 Builder 零件、材质库、日光），经 tests/dev/proto_hd2d/
## bake_outdoor.py 烘成卡；塔与门楼直接取卡库现成的 tower_w6 / belfry_w6 /
## gatehouse_w8。造型母题与城里塔楼同语言：砌石墙身 + 白石压顶 + 垛口。
##
## 正交无偏航的相机下，沿纵深走的侧墙只露顶面（走道 + 两条护墙顶）和外缘垛口
## 朝镜头的正面——这是相机几何决定的；内立面永远看不到，所以侧墙段卡里立面不占篇幅。
##
## 落卡与空气透视归 cards/hd2d_far_cards（城郊的树也从那里落）；塔/门楼归
## hd2d_walls_towers；墙脚收边归 hd2d_walls_dressing；攻城墙段归 hd2d_siege_walls。

const Hd2dWallsDressing := preload("res://modules/hd2d/scripts/walls/hd2d_walls_dressing.gd")
const Hd2dWallsTowers := preload("res://modules/hd2d/scripts/walls/hd2d_walls_towers.gd")
const Hd2dSiegeWalls := preload("res://modules/hd2d/scripts/walls/hd2d_siege_walls.gd")

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 后墙中线：城市最远端的大背景，落在 bg3 之后 26 格的空地尽头
const BACK_WALL_Z := -40.0
## 走道面高（格）：与 city_wall.WALL_H（384px）同源
const WALL_H := 12.0
## 墙内后田：bg3 楼根之后留 3.5 格石板后巷，再往后到墙脚是草甸
const BACK_LANE_Z := -17.2
## 城市地面远端：后墙之后留墙后远林带，再往后是山脊（hd2d_wild_backdrop.OUTSIDE_RIDGE，z=−58）——
## 地面要铺过山脊脚，山脊 matte 立在地面上收掉远端硬边
const GROUND_FAR_Z := -58.5
## 墙段卡的节拍（格）：后墙段宽 / 侧墙段深（与 city_wall.SEG_W / SEG_D 同源）
const SEG_BACK := 8.0
const SEG_SIDE := 4.0
const GATE_TOWER_D := 6.0          # 门塔进深（沿 z）
const GATE_PAD := 0.7              # 门塔前脸在行走带远端（GATE_Z0）之前 0.7 格
## 侧墙沿线塔的纵深位（塔心 z）：墙段在这里让位给塔（塔比墙厚，墙带不穿塔身）。
## 只立一座：正交无偏航下墙线上的东西在屏幕上竖着叠——门楼 + 两座塔叠成一根三层垛口的图腾柱
## （塔高 16 格会挡住身后 36 格纵深的墙带，第二座塔只露个顶）；一座塔的节奏是
## 门楼 → 墙带 → 塔 → 角塔。
const SIDE_TOWER_Z: Array[float] = [-21.0]

var _dressing := Hd2dWallsDressing.new()
var _towers := Hd2dWallsTowers.new()
var _siege := Hd2dSiegeWalls.new()


## 城墙装配：后墙（最远背景）+ 两侧墙（从后墙跑到城门）+ 塔/门塔；墙脚收边交子域助手。
## 远景卡域的账（大气色名单 + 天际线账本）由唯一的调用方 layout_scene.build 在装配开头清，
## 清完才轮到远景层记山脊——这里不能再清（会把山脊那笔天际线账抹掉）。
func _build_walls() -> void:
	var wx: float = w._wall_x()
	var root := Node3D.new()
	root.name = "CityWalls"
	w.add_child(root)
	_back_wall(root, wx)
	for sx: float in [-1.0, 1.0]:
		_side_wall(root, sx, wx)
	_towers.w = w
	_towers.build(root, wx, gate_front_z())
	_dressing.w = w
	_dressing.build(root, wx, BACK_WALL_Z, gate_front_z())


## 门塔前脸的 z：侧墙、墙脚收边、出城土路都以它为城门的界线。
func gate_front_z() -> float:
	return w.GATE_Z0 - GATE_PAD


## 墙段卡的接地前伸（格）：卡底边不是墙脚，是烘进卡的接触影外沿——落位要把它
## 折算回来，墙脚才落在墙线上。kind 0 = 从墙体的近端面起算，1 = 从墙中线起算。
func card_reach(card: String, kind: int) -> float:
	var r: Variant = w._props.get(card, {}).get("reach")
	if r is Array and (r as Array).size() > kind:
		return float(r[kind])
	return 0.0


## 后墙：墙段卡沿 x 一段段接满两侧墙内缘之间，a/b 两种段交替（扶壁段 / 盲拱段）。
## 卡的 z = 墙中线 + 接地前伸（接触影朝镜头铺出的那一段）。
func _back_wall(root: Node3D, wx: float) -> void:
	var half: float = wx - w.WALL_T * 0.5
	var n: int = ceili(half * 2.0 / SEG_BACK)
	var x0: float = -n * SEG_BACK * 0.5
	for i in n:
		var card: String = "wall_back_a" if i % 2 == 0 else "wall_back_b"
		var reach: float = card_reach(card, 1)
		w.far_cards.spawn(card, root, x0 + (float(i) + 0.5) * SEG_BACK,
				BACK_WALL_Z + reach, w.PLAT_H)


## 侧墙：门塔背后到远场起点是平地段——墙段卡沿纵深一段段接过来，整段同一个落地
## 标高（街面）：卡底落在哪个标高，墙顶走道就在哪个高度，半路换标高墙顶会错一截。
## 沿线塔所占的纵深段不铺（塔比墙厚，墙带从塔身里穿过会读成贴在塔上的贴纸）。
## 远场起点到后墙那一段地面按远场剖面下倾（depth/hd2d_far_field）：墙顶要跟着地面走，
## 平地烘的段卡接不上——那一段是一张按同一剖面剪切的**坡道卡**（city_wall.py
## assemble_wall_ramp），近端与平地段同标高、远端落到后墙墙脚。
func _side_wall(root: Node3D, sx: float, wx: float) -> void:
	var x: float = sx * wx
	var ramp: String = "wall_ramp_r" if sx > 0.0 else "wall_ramp_l"
	w.far_cards.spawn(ramp, root, x, w.far_field.START_Z + card_reach(ramp, 0), 0.0)
	var card: String = "wall_side_r" if sx > 0.0 else "wall_side_l"
	var reach: float = card_reach(card, 0)
	var z0: float = w.far_field.START_Z
	var z1: float = gate_front_z() - GATE_TOWER_D
	var n: int = ceili((z1 - z0) / SEG_SIDE)
	for i in n:
		var far: float = z0 + float(i) * SEG_SIDE
		var near: float = far + SEG_SIDE
		if _in_tower(far, near):
			continue
		w.far_cards.spawn(card, root, x, near + reach, 0.0)


func _in_tower(z_far: float, z_near: float) -> bool:
	for tz: float in SIDE_TOWER_Z:
		if z_near > tz - _towers.FOOT_D * 0.5 and z_far < tz + _towers.FOOT_D * 0.5:
			return true
	return false


# ─────────────────────────────── 外部城墙段（攻城 duck 面）────────────────────────────────

## 攻城城墙段（Hd2dAPI duck 契约 spawn_wall_run）：本体在 hd2d_siege_walls。
func spawn_wall_run(x_px: float, z0_px: float, z1_px: float, tier: int) -> Node3D:
	_siege.w = w
	return _siege.spawn_wall_run(x_px, z0_px, z1_px, tier)
