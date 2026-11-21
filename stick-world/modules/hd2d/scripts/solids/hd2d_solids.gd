extends RefCounted
## hd2d_solids.gd —— HD-2D solid 数据域组件（hd2d_world 职责拆分）。
##
## 职责：碰撞/占地/城门/墙线的**数据口径**——单栋建筑地基实心带（占位槽宽×
## 烘焙实测深度的混合口径 rect）、前排建筑+道具+城墙的实心区间表（宿主映射
## 成 2D 碰撞墙）、F3 建筑占地带表。纯数据域：读门面状态（卡库/布局/战场旗），
## 零节点持有、零场景改动。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）


## 单栋前排建筑的地基实心带（[x0,x1,y0,y1,基线y,卡可见高]：**x=格、y=px** 的
## 混合口径，与碰撞墙消费端一致）。
## 宽度=**占位槽宽**（cells，4 格整倍数）——创始人 2026-09-15 定案：紫占地带
## 起码与白包楼框同宽（墙脚实测宽常远小于槽位，house_w16 实测仅 3.9 格，
## "比白色框还窄"读作错误）；[6][7] 与 [0][1] 因此同为槽位宽。
## 深度=烘焙实测 footprint[1]（贴地顶点相对阈值，烘端 2026-09-15 修正扁片后
## 为真实基座深），下限 2 格防个别模型仍量出扁片；落位 dz 相对墙脚基线
## （`footprint_off`[1]，烘端实测，正=朝相机），带前后沿 y = 基线
## +(dz ± fd/2)×32。旧 JSON 无 footprint_off 时默认 dz=-fd/2（带=[基线-fd×32,
## 基线]），不重烘行为不变。旧口径 [688, 基线+44] 前端比楼脚多伸 1.4 格、
## 后端退到街心 z=0（创始人：显示的碰撞箱比楼低很多），已废。
## [4]=卡底基线 px（F3 直立包楼框的底）、[5]=卡可见高 px。get_solid_rects
## 与 get_building_rects 共用。
func _building_solid_rect(occ: Array) -> Array:
	var cx: float = (float(occ[0]) + float(occ[1])) * 0.5
	var card: String = str(occ[2])
	var meta: Dictionary = w._cards.get(card, {})
	var cells := float(meta.get("cells", 8.0))
	# 深度=**全模型占地深**（含屋顶出檐，footprint_full[1]；旧 JSON 回退贴地
	# 实测 footprint[1] 再回退 2.0），下限 2 格防扁片——创始人 2026-09-15：
	# 紫色不能是扁片，墙脚贴地实测对大屋顶建筑只是窄条
	var fp_full: Array = meta.get("footprint_full", Array())
	var fp: Array = meta.get("footprint", [cells, 2.0])
	var fd: float = 2.0
	if fp_full.size() > 1:
		fd = float(fp_full[1])
	elif fp.size() > 1:
		fd = float(fp[1])
	fd = maxf(fd, 2.0)
	var z: float = float(occ[3]) if occ.size() > 3 else 0.6
	var base_y: float = 516.0 + z * 24.0
	# 带后沿不越过深端行走界（黄线）——大屋顶卡的全深可能越过可行走边界
	var y0: float = maxf(base_y - fd * 24.0, w.DEEP_WALK_Y)
	# [0][1] 与 [6][7] 同为占位槽宽（宽度口径=白包楼框，创始人定案：
	# 紫带起码与白框同宽）
	return [cx - cells * 0.5, cx + cells * 0.5,
			y0, base_y,
			base_y, w.cards._card_visual_height(card),
			cx - cells * 0.5, cx + cells * 0.5]


## 前排建筑+道具的实心区间（格，[x0,x1]）——宿主映射成 2D 碰撞墙，
## 玩家在街上走不会被楼/摆件穿透（创始人 2026-09-14）。
## 建筑按**建筑格宽**对齐中心（画面宽含出檐，碰撞不该把出檐也堵死）；
## 道具按卡宽收窄 15%（视觉留余量）。细杆件（灯笼）不挡。
func get_solid_rects() -> Array:
	var out: Array = []
	for occ in w._front_occ:
		out.append(_building_solid_rect(occ))
	for r in w._prop_solids:
		out.append(r)
	if w.battlefield:
		return out   # 战场无城墙（开阔野地，四向可走）
	# 城墙碰撞带（±墙线，整带封死）：过墙只走门洞传送带（宿主 Area2D，
	# 到门口即跨墙同图瞬移——创始人口径"到门口就传送，门外也得传送过去"；
	# 整面直墙同时消除门缝夹角楔人问题）
	var wx: float = w._wall_x()
	for sx: float in [-1.0, 1.0]:
		out.append([sx * wx - w.WALL_T * 0.5, sx * wx + w.WALL_T * 0.5, w.DEEP_WALK_Y, w.WALK_FRONT_PX])
	return out


## 前排建筑占地带（px 四元组 [x0,x1,y0,y1]，不含道具/城墙）——宿主转发给
## F3 建筑宽度辅助线：左右边界竖线 + 整格浅网格（创始人 2026-09-15，
## 2D 图 F3 版式样原样搬入 HD-2D；宽度口径=建筑格宽，与碰撞同源）。
## 建筑间杂物占格带同列（创始人 2026-09-15：杂物按建筑算，F3 里同样
## 画出双黄线与紫占地带——4 元组 rect，无直立包楼框）
func get_building_rects() -> Array:
	var out: Array = []
	for occ in w._front_occ:
		out.append(_building_solid_rect(occ))
	for occ in w._clutter_occ:
		out.append(occ)
	return out
