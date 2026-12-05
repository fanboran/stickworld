extends RefCounted
## hd2d_walls_towers.gd —— 城墙塔段子域（hd2d_walls 子域助手）。
##
## 塔不另建模：直接取卡库里现成的塔 / 门楼卡——tower_w6（瞭望塔）/ belfry_w6（钟楼）/
## gatehouse_w8（城门楼）。它们的建模水平就是"城里普通建筑"的水平（创始人
## 2026-12-05：城墙的建模不能低于这个），材质语言（砌石 + 白石 + 石板瓦）与墙段卡
## （tools/blender_buildings/city_wall.py）同源。
##
## 布点（正交无偏航视角：朝镜头的面是唯一看得全的立面）：
##   后墙——中央钟楼做远景地标（参考早期城镇图中央的门楼），三分位两座沿线塔，
##   两端角塔盖住后墙与侧墙的接缝；
##   侧墙——沿线一座（hd2d_walls.SIDE_TOWER_Z，墙段在那里让位）；
##   尽头门塔 = 城门。朝镜头方向跑的墙，墙顶走道在屏幕上会盖住它身后的一切：
##   门洞开在墙里、近端再立塔，角色一进城门就消失在墙后——所以侧墙到城门为止，
##   尽头立门塔，出城的土路从门塔**前面**走。
## 落卡走 cards/hd2d_far_cards（卡底贴地 + 按深度的大气透视）。
##
## 约定：w = 宿主门面（hd2d_world）回引；节点挂城墙根（随布局 relayout 整组释放）。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）

## 沿线塔的纵深占地（格）：侧墙段按这个让位
const FOOT_D := 5.0
## 后墙上的塔站在墙后几格：墙段卡在前面挡住塔基，只露出墙头以上的部分
const BEHIND := 1.2


## 装配（hd2d_walls._build_walls 调；root = CityWalls 根）。front_z = 门塔前脸 z。
func build(root: Node3D, wx: float, front_z: float) -> void:
	var back_z: float = float(w.walls.BACK_WALL_Z)
	var wz: float = back_z - BEHIND
	# 后墙：中央钟楼（缩 0.9 免得压过全城天际线）+ 三分位沿线塔 + 角塔
	_tower(root, 0.0, wz, "belfry_w6", w.PLAT_H, 0.9)
	var half: float = wx - w.WALL_T * 0.5
	for sx: float in [-1.0, 1.0]:
		_tower(root, sx * half / 3.0, wz, "tower_w6", w.PLAT_H, 1.0)
		_tower(root, sx * wx, back_z - 0.6, "tower_w6", w.PLAT_H, 1.0)
		# 侧墙沿线塔：卡底落在塔的近端面，与侧墙同一个落地标高
		for tz: float in w.walls.SIDE_TOWER_Z:
			_tower(root, sx * wx, tz + FOOT_D * 0.5, "tower_w6", 0.0, 1.0)
		# 门塔：前脸压在城门界线上，出城土路从它前面走
		_tower(root, sx * wx, front_z, "gatehouse_w8", 0.0, 1.0)


func _tower(root: Node3D, x: float, z: float, card: String, ground: float,
		k: float) -> void:
	w.far_cards.spawn(card, root, x, z, ground, k)
