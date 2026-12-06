extends RefCounted
## 三视图「底面层」绘制件（风格化地表接入点；全 static，第一参传宿主渲染器 h = Node2D 画布，
## 经宿主回引读写其状态——与 map_renderer_layers.gd 同款先例，不写 class_name 防全局类循环引用）。
##
## 职责：一帧里"底面怎么画"的全部编排，宿主 _draw 只调一次——
##   风格化底图就绪（WorldStyle）= 底图（地表 + 海洋）→ [政治层] 政权 fill（只管陆地，
##   海 / 湖透出底图水面）→ [政治层] 浮雕叠层（海岸墨线 / 河流 / 山地阴阳面压在政权色上）；
##   未就绪 / 资源缺失 = 各视图原有的底面链原样（旧底图、海洋矩形、矢量回退层），不阻塞不黑屏。
## 色值 / 线宽在宿主的 MapTokens 别名层；坐标口径在 WorldStyle。本文件零新增色值字面量。

const _Kingdoms := preload("res://modules/world_map/scripts/style/map_style_kingdoms.gd")


## WorldStyle 就绪 / 失败回调（宿主 set_data 经 WorldStyle.ensure 注册）：
## 就绪 → 重绘换上；失败 → fill 回到不透明旧口径（海 / 湖重新由矢量 fill 垫底）、
## 补加载旧底图。L2 / L3 共用（两渲染器的 fill 状态字段同名）。
static func on_style_state(h) -> void:
	if not WorldStyle.is_ready():
		h._political_fill_meshes = []
		# L3 走矢量 fill 重建；L2 的政治层由 l2_map_renderer_political.gd 自管，
		# 没有 _build_political_layer（底图缺失时保持既有矢量/mask 路线即可）。
		if h._political_on() and h.has_method("_build_political_layer"):
			h._build_political_layer()
		if h.has_method("_ensure_terrain"):
			h._ensure_terrain()
	h.queue_redraw()
	attach_kingdoms(h)


## 给 L3 宿主挂王国标注层（旗帜 + 名牌；幂等）。在风格化底图出结局的回调里挂——底图未就绪 /
## 缺失时回调同样会到，王国标注不依赖底图是否就绪；宿主文件行数在棘轮上，不在宿主里加行。
## L2 宿主的世界数据没有 regions 字段，跳过。
static func attach_kingdoms(h) -> void:
	var data: Variant = h.get("_data")
	if data == null or not ("regions" in data) or h.get_node_or_null(_Kingdoms.NODE_NAME) != null:
		return
	var layer: Node2D = _Kingdoms.new()
	layer.name = _Kingdoms.NODE_NAME
	h.add_child(layer)
	layer.setup(data)


## L1 底图装配：风格化世界底图按本包 context 窗口裁出 1:1 的像素图，落位宿主
## _base_tex / _terrain_img（建成区降档擦除要按 context 坐标回贴底图像素，二者必须同口径）。
## 未就绪返回 false，宿主保持旧底图路径。
static func apply_l1_base(h) -> bool:
	if not WorldStyle.is_ready():
		return false
	var size := Vector2i(h._data.context_size)
	var img := WorldStyle.context_image(Rect2i(Vector2i(h._data.world_origin), size), size)
	if img == null:
		return false
	h._base_tex = ImageTexture.create_from_image(img)
	h._terrain_img = img
	return true


## WorldStyle 就绪 / 失败回调（L1）：就绪 → 换上风格化底图并重绘；两种结局都回到贴图队列
## （失败时 queue_static 会补入队本包旧底图）
static func on_style_state_l1(h) -> void:
	if apply_l1_base(h):
		h.queue_redraw()
	h._tex().queue_static()
	h._tex().pump()


## L2 底面层（渲染坐标 = 地区 context 坐标；世界 = context + 该地区原点，见 WorldStyle）。
## 返回 styled（风格化底图就绪）——宿主据此跳过其后的矢量湖 / 矢量河层（底图已含水系）。
## political_vector：矢量 fill 是否就绪；city_mode：恒城市模式（L2 无细分切换，宿主传 true）
static func draw_l2(h, political: bool, political_vector: bool, city_mode: bool) -> bool:
	var ctx_rect := Rect2(Vector2.ZERO, h._context_size)
	var styled := WorldStyle.is_ready()
	if styled:
		var world_rect := Rect2(WorldStyle.l2_world_origin(h._data.region_id), h._context_size)
		WorldStyle.draw_base(h, ctx_rect, world_rect)
		if political:
			if political_vector:
				for fm in h._political_fill_meshes:
					h.draw_mesh(fm, null)
			WorldStyle.draw_relief(h, ctx_rect, world_rect)
		return true
	# ── 以下 = 风格化底图缺失时的原底面链 ──
	var terrain := not political and h._data.terrain_texture != null
	if not political:
		# 海洋背景（context 尺寸；地形纹理的虚空透明区透出此色）。政治模式两条路线的垫底层
		# 都自带海洋色（mask 含海洋保留码空区 / 矢量 fill 首排 code 0 海洋底矩形），
		# 父绘海洋 rect 在 z=0 会盖住 z=-1 的 fill，跳过
		h.draw_rect(ctx_rect, h.OCEAN_COLOR)
	if terrain:
		h.draw_texture_rect(h._data.terrain_texture, ctx_rect, false)
	elif political:
		if political_vector:
			for fm in h._political_fill_meshes:
				h.draw_mesh(fm, null)
	else:
		# 湖泊（浅蓝）→ 相邻地区（灰色）→ 当前地区城市贴图 / 地块
		if h._lakes_mesh != null:
			h.draw_mesh(h._lakes_mesh, null)
		if h._neighbors_mesh != null:
			h.draw_mesh(h._neighbors_mesh, null)
		if city_mode:
			# 城市模式：铺该地区城市蒙版贴图（tiles 区域填城市色，其余透明露底层）
			if h._data.city_preview_texture != null:
				h.draw_texture_rect(h._data.city_preview_texture, ctx_rect, false)
		else:
			if h._static_mesh != null:
				h.draw_mesh(h._static_mesh, null)
			if h._holes_mesh != null:
				h.draw_mesh(h._holes_mesh, null)
	return false


## L3 底面层（渲染坐标 = 世界坐标，整图一张）。
## political_* 由宿主算好传入（_draw 后续的界线层同样要用，不在这里重复求值）。
static func draw_l3(h, political_on: bool, political_ready: bool,
		political_vector: bool, city_mode: bool) -> void:
	var full_rect := Rect2(Vector2.ZERO, Vector2(float(h._data.size), float(h._data.size)))
	if WorldStyle.is_ready():
		WorldStyle.draw_base(h, full_rect, full_rect)
		if political_ready:
			if political_vector:
				for fm in h._political_fill_meshes:
					h.draw_mesh(fm, null)
			WorldStyle.draw_relief(h, full_rect, full_rect)
		return
	# ── 以下 = 风格化底图缺失时的原底面链 ──
	if not political_ready or political_vector:
		# 海洋背景（mask 路线自带海洋色空区，矢量路线必须画）
		h.draw_rect(full_rect, h.OCEAN_COLOR)
	if not political_on and h._data.terrain_texture != null:
		# 政治层关 = 旧地形底图路线（B2）：程序着色底图铺满全图（2048 纹理拉伸到 8192 网格）
		h.draw_texture_rect(h._data.terrain_texture, full_rect, false)
	elif political_ready:
		# 政治模式：矢量路线 draw_mesh fill（自带不透明海洋 / 湖泊底，先画 = 垫底）；
		# mask 路线层已垫底
		if political_vector:
			for fm in h._political_fill_meshes:
				h.draw_mesh(fm, null)
	elif political_on:
		# 政治数据未就绪：回退现状着色
		h._ensure_political()
		if city_mode:
			h._ensure_city_preview()
			if h._data.city_preview_texture != null:
				h.draw_texture_rect(h._data.city_preview_texture, full_rect, false)
		else:
			if h._l1_mesh != null:
				h.draw_mesh(h._l1_mesh, null)
			if h._l1_holes_mesh != null:
				h.draw_mesh(h._l1_holes_mesh, null)
	elif city_mode:
		# 城市模式：直接贴 city_preview 栅格图（城市贴图像素 2048 级，拉伸到 8192 自带对齐）
		h._ensure_city_preview()
		if h._data.city_preview_texture != null:
			h.draw_texture_rect(h._data.city_preview_texture, full_rect, false)
	else:
		# 老 L1 模式：矢量 mesh
		if h._l1_mesh != null:
			h.draw_mesh(h._l1_mesh, null)
		if h._l1_holes_mesh != null:
			h.draw_mesh(h._l1_holes_mesh, null)
