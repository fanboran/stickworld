extends RefCounted
## hd2d_layout_scene.gd —— HD-2D 布局场景域组件（hd2d_world 职责拆分）。
##
## 职责：一切**由布局决定**的场景内容——前排楼卡与三层背景、布局道具 / 自然物、地面
## （草底层 / 远景石板带 / 台肩镶边 / 门前径 / 路面 / 脏旧层）、城墙。建世界时 build()
## 一次；宿主运行期重建（门面 relayout，主街按经济清单生长）时 clear() 与 build() 各一次
## （两者之间门面另调 interiors.reset_front）。地面分段铺什么铺哪（原门面 _build_world
## 的地面编排段）随之归本域；单块地皮的材质与 UV 仍归地面域 / 草地域。
##
## 清场的范围怎么划（relayout 的正确性全在这一条）：只清**上一次 build 搭出来的**东西，
## 逐项记账，不清整根——
##   · 节点：build 期间各容器根（Cards / BuildingShadows / Props / Ground）与世界根下新增的
##     子节点（CityWalls / Interiors）记进 _nodes。根本身与账外的节点不动：宿主落的野外
##     自然物卡（Props 根）、攻城 / 工装经 spawn_card_at 落的卡（Cards 根）、角色容器、
##     天幕、云牌都不在账上；
##   · 材质：卡材质账本（昼夜档逐材质写参数）里 build 期间追加的尾段记进 _mats，清时逐个
##     erase——整表清空会连带撤掉上述外部卡的昼夜驱动；
##   · 派生量：门前径 / 道具实心 / 杂物占地 / 地面条带四本账，同样只摘掉 build 期间追加的
##     那一段；前排占用与背景基线由摆街域每次整体重写。
## 角色与相机不归本域（它们不随布局变）。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属模块内部
## 自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

var w: Node3D = null   # 门面回引（_ready 注入；禁循环 preload 故不标门面类型）
const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dWildBackdrop := preload("res://modules/hd2d/scripts/depth/hd2d_wild_backdrop.gd")
## 野外多层背景（战场/资源图；城市 build 时内部空转）：树线/远林/山脊/雾 + 视差
var wild := Hd2dWildBackdrop.new()

## 上一次 build 搭出来的节点（清场对象）
var _nodes: Array = []
## 上一次 build 追加进尾段账本的记录：[持有者, 属性名, 起点, 终点]
var _tails: Array = []
## 上一次 build 追加进卡材质账本的材质：[持有者, 属性名, [材质…]]
var _mats: Array = []
## build 开始时各容器根的子节点数（键 = 根的 instance_id）
var _marks: Dictionary = {}
## build 开始时各材质账本的长度（键 = 持有者 instance_id + 属性名）
var _mat_starts: Dictionary = {}


func build() -> void:
	_begin_capture()
	if not w.battlefield:
		w.placer._place_rows()   # 前排吸附整格 + 两排背景留缝、后层插前层缝
	w.placer._place_props()  # 街面小零件（摊/桶/车/井…）；战场模式 = 战场遗物（BF_PROPS）
	# 远景卡域随布局重置（大气色名单 + 天际线账本）：必须在 wild.build 之前——城市山脊要在这之后
	# 记天际线；之后的城墙装配不再清账（否则抹掉山脊那笔）
	w.far_cards.reset()
	_ground()
	wild.w = w
	wild.build()             # 野外多层背景（仅战场/资源图；城市 = 城外山脊）
	_end_capture()


func clear() -> void:
	for rec: Array in _mats:
		var book: Array = rec[0].get(rec[1])
		for m: Variant in rec[2]:
			book.erase(m)
	# 尾段账本只摘 build 期间追加的那一段：之后外部落的条目原样保留
	for t: Array in _tails:
		var arr: Array = t[0].get(t[1])
		t[0].set(t[1], arr.slice(0, int(t[2])) + arr.slice(int(t[3])))
	# 立即释放：relayout 当帧就要重搭，queue_free 会让新旧楼卡同屏一帧
	for n: Variant in _nodes:
		if n != null and is_instance_valid(n):
			n.free()
	_nodes.clear()
	_tails.clear()
	_mats.clear()


## 本域上一次 build 搭出来的节点是否含 n（外部清场口辨认「谁的节点」用）
func owns(n: Node) -> bool:
	return n != null and _nodes.has(n)


## 野外多层背景的对外薄壳（门面 set_cam_x / 光照域 / 小地图烘焙经此访问）
func update_parallax(cam_x: float) -> void:
	wild.update_parallax(cam_x)


func apply_wild_light(mode: String) -> void:
	wild.apply_light(mode)


func wild_visual_root() -> Node3D:
	return wild.visual_root()


# ─────────────────────────────── 记账 ────────────────────────────────

func _roots() -> Array:
	return [w._card_root, w._shadow_root, w._prop_root, w._ground_root, w]


## 只摘尾段的账本（[持有者, 属性名]）——元素是区间 / 数值，按位置摘
func _tail_books() -> Array:
	return [[w, "_door_path_xs"], [w, "_prop_solids"], [w, "_clutter_occ"],
		[w.ground, "_ground_strips"]]


## 卡材质账本（[持有者, 属性名]）——元素是 Resource，按值 erase（外部落的卡也在同一本账里）
func _mat_books() -> Array:
	return [[w.cards, "_card_mats"], [w.cards, "_bg_card_mats"], [w.cards, "_window_mats"],
		[w.cards, "_bg_window_mats"], [w.cards, "_interior_mats"],
		[w.cards, "_interior_fill_mats"]]


static func _book_key(book: Array) -> String:
	return "%d|%s" % [(book[0] as Object).get_instance_id(), book[1]]


## 开始记账：记下各根的子节点数、各账本的当前长度
func _begin_capture() -> void:
	_marks = {}
	for root: Node in _roots():
		if root != null:
			_marks[root.get_instance_id()] = root.get_child_count()
	_tails = []
	for book: Array in _tail_books():
		_tails.append([book[0], book[1], (book[0].get(book[1]) as Array).size(), 0])
	_mat_starts = {}
	_mats = []
	for book: Array in _mat_books():
		_mat_starts[_book_key(book)] = (book[0].get(book[1]) as Array).size()


## 结束记账：新增子节点与账本尾段入账；前排卡挪回 Cards 根队首——小地图烘焙按「Cards 根
## 前 front_n 个 = 前排卡」排除后景（hd2d_minimap_baker），重建时外部落的卡已排在前面，
## 不挪会让后排剪影被当前排烘进底图
func _end_capture() -> void:
	_nodes = []
	var front_left: int = w._front_occ.size()
	for root: Node in _roots():
		if root == null:
			continue
		for i in range(int(_marks[root.get_instance_id()]), root.get_child_count()):
			var n: Node = root.get_child(i)
			_nodes.append(n)
			if root == w._card_root and front_left > 0:
				w._card_root.move_child(n, w._front_occ.size() - front_left)
				front_left -= 1
	_marks = {}
	for t: Array in _tails:
		t[3] = (t[0].get(t[1]) as Array).size()
	_tails = _tails.filter(func(t: Array) -> bool: return int(t[3]) > int(t[2]))
	_mats = []
	for book: Array in _mat_books():
		var arr: Array = book[0].get(book[1])
		var start := int(_mat_starts.get(_book_key(book), 0))
		if arr.size() > start:
			_mats.append([book[0], book[1], arr.slice(start)])
	_mat_starts = {}


# ─────────────────────────────── 地面 / 城墙 ────────────────────────────────

## 地面：远景石板带 + 台肩镶边 + 门前径 + 路面 + 脏旧层，连同城墙——跨度都随墙线
## （＝布局半宽）走，所以归布局场景域：街长变了整段重铺。
func _ground() -> void:
	# 地表中远景用**低对比**贴图（rammed_earth std=0.034），别用 cobble（std=0.107）：
	# 20° 掠射下 128px 贴图被压 3 倍以上，用高对比纹理时 mip 会在中景糊出一片
	# "碎石噪声"，读作脏。路面同理，tile 放大到 10 减少 minification。
	# 中远景地面（背景地面带，仅城内街景）：**与台面同材质同高**（创始人
	# 2026-09-15：建筑带身后的城内地面保持台面标高一直到地平线，不存在
	# "踩空"落差）——世界锚定 UV 下与台面窄带无缝续接成一整块台面；野地
	# 在墙外，由草底层接管（y=0）。
	# 战场/资源图无台面语义，远景带维持旧分幅 y=0 平铺。所有地皮走世界锚定 UV
	# （_add_ground_plane_at 内统一）——同材质跨带无缝续接、缩放全局一致。
	# 战场无背景楼群：兜底远端与主地皮远端对齐（z=0 即地平线，set_cam_zoom
	# 战场契约把这条线钉屏幕上 1/3 线）——若吃 SKYLINE_Z 系默认值，绿兜底会
	# 越过地平线多铺 ~10 格，地面占比冲到 76%（创始人 2/3 口径被顶掉）
	var wx: float = w._wall_x()
	var far_y: float = 0.0 if w.battlefield else w.PLAT_H
	# 城市地面铺到后墙之后的山脊脚下（后墙 z=−40、墙后远林带到 −54.5、山脊 z=−58）；石板只到后巷尽头
	# （bg3 楼根之后 3.5 格），再往后到墙脚是墙内后田草甸（草地域 build 铺）。
	# 后巷与后田之间压一条路缘石带收边。
	var grass_far: float = 0.0 if w.battlefield else w.walls.GROUND_FAR_Z
	var lane_z: float = 0.0 if w.battlefield else w.walls.BACK_LANE_Z
	# 草地（全幅底层 + 街景墙外远景草带 + 墙内后田；战场全幅单面）：材质合成与铺设归草地域
	w.grass.build(w.battlefield, grass_far, maxf(wx + 30.0, w._bg_span_x + 2.0), far_y, wx,
			lane_z)
	if not w.battlefield:
		w.ground._add_ground_plane_at("band_kerb_stone_128.png", 0.0, wx * 2.0,
			lane_z - 0.34, lane_z, far_y + 0.03, 4.0, Color(0.86, 0.86, 0.84))
		# 远景地面带（与台面同高 y=PLAT_H，**与台面同一块面、代码里同一段**）：
		# 城内段 flagstone 石板从第三层楼根拉通到台面外缘（创始人 2026-09-16：
		# 整个城内一个材质；2026-09-17：与台面合并成一块，不再分段）。材质用
		# flagstone 干净方板——band_shoulder_stone 是贴墙根条带图，顶缘墙根
		# 暗带在世界锚定平铺下每 tile 复现成横贯的"污渍带"（创始人
		# 2026-09-16 指认），平铺地皮一律不用条带图。
		w.ground._add_ground_plane_at("flagstone_128.png", 0.0, wx * 2.0,
			lane_z, w.BAND_SIDEWALK.y, far_y, 5.0, Color(1.04, 1.00, 0.93))
	w.ground._add_sky_backdrop()            # 原 2D 天空贴图（远山/树线）立于背景之后（已删空壳）
	if not w.battlefield:
		w.ground._add_platform()            # 石板台面（拉通城内到墙线）+ 台肩石坎镶边
		w.walls._build_walls()              # 半包围城墙（墙段卡 + 塔卡）；碰撞走 get_solid_rects
		w.outskirts.build()                # 城郊：出城土路 / 树卡（孤树 + 远林）/ 石灯笼
		# 战场野地不再有第二/第三材质（创始人 2026-09-16：整个大地一个材质，
		# 草灰绿夯土带与中轴夯土东路已删——地面只有全幅绿草）
	w.shots._add_width_guides()             # 建筑宽度辅助线（--debug 才显示）
	w.shots._add_horizon_guides()           # 1/3 线（橙）+ 第三排基线（绿）（--debug 才显示）
	for e_v: Variant in w._door_path_xs:
		# 门前短径：条目 = {x, w(路宽), road_to(路面段外端 z), curb(是否路缘开口),
		# z(楼脚基线)}——台面段从楼脚起始，退线深的楼门前径不会悬在台面半途
		var e: Dictionary = e_v if e_v is Dictionary else {"x": float(e_v)}
		w.ground._add_door_path(float(e["x"]), float(e.get("w", 1.6)),
				float(e.get("road_to", 3.4)), float(e.get("z", 1.0)))
	if not w.battlefield:
		# 地面两态（创始人 2026-09-16：城内全部中心城区石板、城外全是草地；
		# 城乡过渡材质与稀疏草土退役，口径详见 HD-2D街景系统.md §三点五）。
		# 草底层由草地域全幅先铺（y=0），城内石板分段压其上（路面 y 0.02 防
		# z-fight）
		w.ground._add_ground_plane_at("band_road_stone_128.png", 0.0, wx * 2.0,
			w.BAND_ROAD.x, 210.0, 0.02, 10.0, Color(0.86, 0.89, 0.96))
		w.ground._add_street_wear(wx * 2.0, lane_z, far_y)  # 脏旧叠加层（同材质内的大尺度明暗）
		w.ground._add_damp_patches(wx)                      # 街面湿痕/泥斑（局部贴花）
		# 中心广场铺装（plan.plaza：连续楼排前方的大块铺装；不是楼间空档）
		var plaza: Variant = w._layout.get("plaza", {})
		if plaza is Dictionary and not (plaza as Dictionary).is_empty():
			var pz: Dictionary = plaza
			w.ground._add_plaza(float(pz.get("x0", 0.0)), float(pz.get("x1", 0.0)),
				float(pz.get("front_z", 0.0)))
