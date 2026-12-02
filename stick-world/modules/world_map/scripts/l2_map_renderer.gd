extends Node2D
class_name L2MapRenderer
## L2 地区渲染器 —— 纯矢量渲染（ArrayMesh 静态几何缓存）+ 相邻地区上下文 + 恒城市模式
##
## L2 本身即"具体到城市"的视图：恒以该地区城市蒙版贴图（l2_city_preview.png）为底，
## 无显示模式切换（不提供 toggle_display_mode，MapHUD 因此不显示细分按钮）。
## hover/编号仍按老 L1（索引图不变）；交互不变。
## 线条语言（R8 层2 token 化 + feedback1 去抖动）：非政治模式界线维持现状语义
## （token 化，MapTokens 零字面量）；政治模式界线走三级——地区界 2px 长虚线 /
## 地块界 1px 短虚线（国界 3px 由底图 ID mask 像素色差表达，矢量国界在 L3 落地）；
## 线条平滑直绘（antialiased），交界处共享端点共点严丝合缝。
## 分层（context 坐标系，含相邻地区扩展区域）：
##   海洋背景 -> 湖泊(浅蓝) -> 相邻地区(灰色) -> 当前地区城市贴图
##   -> 相邻地区分界线(深色) -> hover 描边
## 性能：全部几何加载时一次性三角剖分合并为 ArrayMesh，每帧零 CPU 剖分。
## 底面 = 风格化世界底图按世界坐标裁切出本地区 context 窗口（WorldStyle，三视图同一张）；
## 政治层开时政权 fill 只管陆地，海 / 湖透出底图水面，其上叠浮雕叠层——底面层编排在
## map_style_base.gd，政治层的建 / 撤 / LUT 订阅 / 重烘在 l2_map_renderer_political.gd。
## 资源缺失时走本文件原有的海洋 / 旧底图 / 矢量回退链。

enum DisplayMode { MODE_L1, MODE_CITY }

var _data: L2WorldData = null
var _camera: MapCamera = null

## 底面层绘制件：风格化底图（按世界坐标裁切本地区 context 窗口）→ [政治层] 政权 fill →
## 浮雕叠层的次序编排，以及资源缺失时原有的底面链（map_style_base.gd）
const _StyleBase := preload("res://modules/world_map/scripts/style/map_style_base.gd")

## 政治层子域助手：建层 / 撤层 / LUT 订阅 / 重烘（static，第一参传宿主）
const _Political := preload("res://modules/world_map/scripts/l2_map_renderer_political.gd")

## 政治层开关（读 MapModeManager 静态表；控制器在 layer_toggled 时调 set_layer_on 刷新）。
## 政治层开 = 政权着色路线（矢量 fill 优先 / mask 回退）；政治层关 = 地形底图路线。
## L2 无城市/交通/资源层对应的渲染内容，这些层的开关被忽略（不报错）
func _political_on() -> bool:
	return MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL)

## 恒城市模式（L2 即"具体到城市"的视图）；不再提供 toggle_display_mode（无细分按钮）
var display_mode: int = DisplayMode.MODE_CITY

## hover 命中的地块（Dictionary，未命中为空）
var hovered_tile: Dictionary = {}

## ===== 线条/色彩 token（R8 层2）：真相源在 MapTokens，本文件零色值/线宽字面量 =====
## 非政治模式沿用现状线宽语义（原值迁移）；政治模式界线走三级规范（国/地区/地块）。

## hover 描边色（交互线槽 = StickTokens.BORDER_STRONG，R8 语义归位）
const EDGE_COLOR := MapTokens.L2_HOVER_COLOR
const EDGE_WIDTH := MapTokens.L2_HOVER_WIDTH     # hover 地图单位线宽（描边=地图绝对粗细）
const HOVER_SCREEN_CAP := MapTokens.L2_HOVER_SCREEN_CAP
const HOVER_MARGIN := MapTokens.L2_HOVER_MARGIN

## L1 地块编号（F3 调试模式显示，画在 L1 地块质心；调试域专色）
const LABEL_COLOR := MapTokens.DEBUG_INK
const LABEL_BG := MapTokens.DEBUG_BG
const LABEL_SIZE := 28.0          # 地图单位字号（放大跟随，缩小保持可见）
var _debug_was_visible: bool = false

## 相邻地区分界线（非政治模式；深灰墨）
const BORDER_COLOR := MapTokens.L2_BORDER_COLOR
## 地块常驻描边（非政治模式；灰墨、地图单位宽）
const TILE_BORDER_COLOR := MapTokens.L2_TILE_BORDER_COLOR
const TILE_BORDER_WIDTH := MapTokens.L2_TILE_BORDER_WIDTH

## 海洋背景色（B2 同源）/ 湖泊（B2 湖色同源，mesh 顶点色由 l2_bake 烘入）/
## 河流（B3：与底图预渲染河流同色；POLITICAL 模式矢量叠加）
const OCEAN_COLOR := MapTokens.L2_OCEAN
const LAKE_COLOR := MapTokens.L2_LAKE
const RIVER_COLOR := MapTokens.L2_RIVER
const RIVER_MIN_WIDTH := MapTokens.L2_RIVER_MIN_WIDTH
## 相邻地区（灰色，不上色）
const NEIGHBOR_COLOR := MapTokens.L2_NEIGHBOR

var _static_mesh: ArrayMesh = null       # 当前地区地块（彩色）
var _neighbors_mesh: ArrayMesh = null    # 相邻地区（灰色）
var _lakes_mesh: ArrayMesh = null        # 湖泊（浅蓝）
var _holes_mesh: ArrayMesh = null        # 当前地块洞（海洋色）
var _tiles_offset := Vector2.ZERO        # 当前地区 bbox 原点在 context 中的位置
var _context_size := Vector2.ONE
var _tile_border_segs: Array = []        # 地块描边段（烘焙，已合并共线段并滤除湖泊/边缘段）
var _neighbor_border_segs: Array = []    # 相邻地区分界线段（烘焙，同上）
## 端点对扁平缓存：逐段 draw_line 在 Web/软件 GL 上是几千次绘制命令，整图重绘会掉到个位数帧率；
## 摊平成 PackedVector2Array 后一次 draw_multiline。
var _tile_border_lines := PackedVector2Array()
var _neighbor_border_lines := PackedVector2Array()
## 地块描边烘成的四边形网格（Web/软件 GL 下 3.7 万段线命令每帧数百毫秒；
## 一次 draw_mesh 替代）。按线宽缓存，缩放变化超阈值才重烘。
var _tile_border_mesh: ArrayMesh = null
var _tile_border_mesh_w := -1.0

## 政治模式着色层（R7/R9 mask 路线：政权 ID mask + PoliticalLut 查表 shader；
## 边界超分 S3 起为**回退路线**。mask 含海洋/湖泊/邻区底色保留码，垫底后本节点
## 跳过 1/2/3 层，界线/河流/hover 照常画）。建层 / 撤层 / LUT 订阅 / 重烘在
## l2_map_renderer_political.gd，状态字段留在这里
var _political_layer: Sprite2D = null

## 政治矢量 fill（边界超分 S3 主路线：共享弧拓扑 earcut 三角网，顶点色直烘
## PoliticalLut 最终 RGB——解析边界任意缩放零马赛克）。画进本渲染器 _draw
## （draw_mesh，先画=垫底；渲染怪癖记录见 L3 渲染器与 MapMeshBuilder 注）。
## LUT 改色走信号重烘顶点色。空数组 = mask 回退
var _political_fill_meshes: Array = []

## 矢量 fill 订阅的 LUT：顶点色直烘的是它的 RGB，改色靠它的 state_color_changed 重烘。
## 持强引用（RefCounted 单例，随本渲染器存亡）
var _political_lut: PoliticalLut = null

## 政治模式界线三级缓存：矢量路线（S3，弧源同源）= 国界 casing/主线 + 地区界长虚线
## + 自由城邦界短虚线，与 L3 同一语言同一几何源；mask 回退路线维持旧两级
## （地块界 1px 短虚线 / 地区界 2px 长虚线）。虚线在构建时做一次
## （feedback1 去抖动：平滑直绘），虚线按构建时 zoom 固化成地图单位（烙在地图上），
## 线宽绘制时实时 ÷zoom 保持屏幕恒定
var _political_national := PackedVector2Array()
var _political_region_segs := PackedVector2Array()
var _political_free_segs := PackedVector2Array()
var _political_plot_segs := PackedVector2Array()
var _political_borders_built := false

## 地图标注层（R8 层3）：地区名 + 都城星标/名 + 重镇名（§7.3-6 规范表 L2 档），
## 子节点随本渲染器被相机缩放；仅 POLITICAL 模式绘制（政治语义，层内自判门控）
var _label_layer: MapLabelLayer = null


## 喂数据。换地区：先撤掉旧地区的政治层再按新地区重建——政治层跟着包走，否则进过
## region_001 再进 region_002，画面上的政权色块还是 region_001 的（建层见旧层非空会早退）。
## 同一地区再喂数据（同 region_id 的新数据对象）：静态几何与政治层不变，不重建；
## 政治层不在位时才补建
func set_data(data: L2WorldData) -> void:
	var same_region: bool = _data != null and data != null \
			and not data.region_id.is_empty() and _data.region_id == data.region_id
	_data = data
	if not same_region:
		_Political.teardown(self)
		_build_static_mesh()
	_political_borders_built = false
	_Political.ensure(self)
	_ensure_label_layer()
	WorldStyle.ensure(_StyleBase.on_style_state.bind(self))
	queue_redraw()


## 标注层挂载（R8 层3）：懒建子节点 + 喂 L2 地区/重镇数据（换地区重复调用即重建）
func _ensure_label_layer() -> void:
	if _label_layer == null:
		_label_layer = MapLabelLayer.new()
		_label_layer.set_camera(_camera)
		# ⚠️ 挂渲染器父级（Content，无相机变换）：标注层按屏幕像素口径自绘
		# （字形与 UI 同路径清晰；挂渲染器下会被 scale 把字形光栅化-缩回弄糊）
		var host := get_parent()
		if host != null:
			host.add_child(_label_layer)
		else:
			add_child(_label_layer)
		_label_layer.set_host(self)
	_label_layer.setup_l2(_data)


func set_camera(camera: MapCamera) -> void:
	_camera = camera


## LUT 改色的信号落点（连接须挂在对象方法上）：重烘在 l2_map_renderer_political.gd
func _on_lut_color_changed(_sid: String, _col: Color) -> void:
	_Political.rebake(self)


## 层开关变更（控制器在 layer_toggled / open() 时调用）：本渲染器只认政治层，
## 其余层的开关忽略（L2 无对应渲染内容）
func set_layer_on(layer: int, on: bool) -> void:
	if layer != MapModeManager.Layer.POLITICAL:
		return
	_Political.ensure(self)
	if _political_layer != null:
		_political_layer.visible = on
	queue_redraw()


func refresh() -> void:
	queue_redraw()


## 一次性构建静态网格：直接读烘焙几何（素材阶段已三角剖分），运行时零几何计算。
func _build_static_mesh() -> void:
	_static_mesh = null
	_neighbors_mesh = null
	_lakes_mesh = null
	_holes_mesh = null
	if _data == null:
		return
	_tiles_offset = Vector2(_data.tiles_offset[0], _data.tiles_offset[1])
	_context_size = Vector2(_data.context_size[0], _data.context_size[1])
	# 烘焙 mesh 顺序：[tiles, holes, lakes, neighbors]
	var meshes: Array = _data.baked_meshes
	if meshes.size() >= 1:
		_static_mesh = _make_mesh_from_baked(meshes[0])
	if meshes.size() >= 2:
		_holes_mesh = _make_mesh_from_baked(meshes[1])
	if meshes.size() >= 3:
		_lakes_mesh = _make_mesh_from_baked(meshes[2])
	if meshes.size() >= 4:
		_neighbors_mesh = _make_mesh_from_baked(meshes[3])
	# 描边段（烘焙时已合并共线段并滤除边缘段）
	_tile_border_segs = _data.tile_border_segs
	_neighbor_border_segs = _data.neighbor_border_segs
	_tile_border_lines = _seg_pairs(_tile_border_segs)
	_neighbor_border_lines = _seg_pairs(_neighbor_border_segs)
	_tile_border_mesh = null
	_tile_border_mesh_w = -1.0


## [a,b] 段数组 → draw_multiline 端点对扁平数组（一次绘制命令）
static func _seg_pairs(segs: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(segs.size() * 2)
	var i := 0
	for seg: Variant in segs:
		var pair: Array = seg
		out[i] = pair[0]
		out[i + 1] = pair[1]
		i += 2
	return out


## 地块描边 → 四边形网格（线宽变化超 10% 才重烘；一次 draw_mesh 替代数万条线命令）
func _tile_border_baked(width: float) -> ArrayMesh:
	if _tile_border_mesh != null and absf(width - _tile_border_mesh_w) <= _tile_border_mesh_w * 0.1:
		return _tile_border_mesh
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var hw := maxf(width, 0.5) * 0.5
	var col := TILE_BORDER_COLOR
	var base := 0
	for seg: Variant in _tile_border_segs:
		var pair: Array = seg
		var a: Vector2 = pair[0]
		var b: Vector2 = pair[1]
		var d := b - a
		if d.length_squared() < 0.000001:
			continue
		var dir := d.normalized()
		var n := Vector2(-dir.y, dir.x) * hw
		# 两端各外扩半宽，短段拼接处不留缺口
		a -= dir * hw
		b += dir * hw
		verts.append(a - n)
		verts.append(a + n)
		verts.append(b + n)
		verts.append(b - n)
		colors.append(col)
		colors.append(col)
		colors.append(col)
		colors.append(col)
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 3)
		base += 4
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	_tile_border_mesh = ArrayMesh.new()
	_tile_border_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_tile_border_mesh_w = width
	return _tile_border_mesh


func _make_mesh_from_baked(baked: Dictionary) -> ArrayMesh:
	var verts: PackedVector3Array = baked.get("verts", PackedVector3Array())
	var colors: PackedColorArray = baked.get("colors", PackedColorArray())
	var indices: PackedInt32Array = baked.get("indices", PackedInt32Array())
	if verts.is_empty() or indices.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _process(_delta: float) -> void:
	WorldStyle.poll()
	if not visible or _data == null:
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var mouse_pos: Vector2 = viewport.get_mouse_position()
	if _camera != null and _camera.has_method("screen_to_map"):
		mouse_pos = _camera.screen_to_map(mouse_pos)
	# context 坐标 -> 当前地区索引图坐标（-tiles_offset）
	mouse_pos -= _tiles_offset
	# 正方形特写：tiles 区域已平移到正方形中心，hover 查询用 tiles 区域坐标
	var query: Dictionary = _data.query_at_map_pos(mouse_pos)
	var tile: Dictionary = query.get("tile", {})
	var label: int = int(tile.get("label", -1))
	if label != int(hovered_tile.get("label", -1)):
		hovered_tile = tile
		queue_redraw()
	# F3 调试模式变化时刷新（L1 编号显隐）
	var debug_now: bool = DebugApi != null and DebugApi.is_visible()
	if debug_now != _debug_was_visible:
		_debug_was_visible = debug_now
		queue_redraw()


func _draw() -> void:
	if _data == null:
		return
	var political_on := _political_on()
	var political_vector := political_on 			and not _political_fill_meshes.is_empty()
	var political_mask := political_on 			and _political_layer != null
	var political := political_vector or political_mask
	# 1.~4. 底面层：风格化底图（本地区 context 窗口，按世界坐标从整图裁切）→ [政治层] 政权 fill
	#    → 浮雕叠层；资源缺失时为原底面链（海洋 / 旧底图 / 湖 / 邻区 / 城市贴图 / 地块）
	var styled := _StyleBase.draw_l2(self, political, political_vector, true)
	var terrain := not political and not styled and _data.terrain_texture != null
	# 5.5 界线（R8 层2 分级 + 边界超分 S3 同源化）：
	#     矢量路线 = 界线三级与 L3 同语言同几何源——国界（casing+墨线实线）/
	#     地区界（2px 长虚线）/ 自由城邦界（灰短虚线），全部从共享弧两侧政权判定；
	#     mask 回退路线 = 旧两级（地区界 2px 长虚线 / 地块界 1px 短虚线，
	#     国界由 mask 像素色差表达）
	#     非政治模式 = 现状语义（地块常驻描边，地图绝对粗细，放大超屏幕上限时 clamp）
	if political:
		if not _political_borders_built:
			_build_political_borders()
		var zz := 1.0
		if _camera != null and _camera.has_method("get_zoom"):
			zz = _camera.get_zoom()
		if zz <= 0.0001:
			zz = 1.0
		if political_vector:
			# 矢量路线：绘制次序 = 语义层级倒序（低级先画、国界压顶）
			if _political_region_segs.size() >= 2:
				draw_multiline(_political_region_segs, MapTokens.LINE_REGION_COLOR,
					MapTokens.LINE_REGION / zz, true)
			if _political_free_segs.size() >= 2:
				draw_multiline(_political_free_segs, MapTokens.LINE_FREE_COLOR,
					MapTokens.LINE_FREE / zz, true)
			if _political_national.size() >= 2:
				draw_multiline(_political_national, MapTokens.LINE_NATIONAL_COLOR,
					MapTokens.LINE_NATIONAL / zz, true)
		else:
			var regw := MapTokens.LINE_REGION
			var plw := MapTokens.LINE_PLOT
			if _camera != null and _camera.has_method("get_zoom"):
				var pz: float = _camera.get_zoom()
				if pz > 0.0001:
					regw = MapTokens.LINE_REGION / pz
					plw = MapTokens.LINE_PLOT / pz
			if _political_plot_segs.size() >= 2:
				draw_multiline(_political_plot_segs, MapTokens.LINE_PLOT_COLOR, plw, true)
			if _political_region_segs.size() >= 2:
				draw_multiline(_political_region_segs, MapTokens.LINE_REGION_COLOR, regw, true)
	else:
		var twidth := TILE_BORDER_WIDTH
		if _camera != null and _camera.has_method("get_zoom"):
			var zz: float = _camera.get_zoom()
			if zz > 0.0001:
				twidth = minf(TILE_BORDER_WIDTH, 7.8 / zz)
		if OS.has_feature("web"):
			# 3.7 万段线命令在软件 GL 下每帧数百毫秒：烘成四边形网格一次 draw_mesh
			if not _tile_border_segs.is_empty():
				draw_mesh(_tile_border_baked(twidth), null)
		elif _tile_border_lines.size() >= 2:
			draw_multiline(_tile_border_lines, TILE_BORDER_COLOR, twidth, true)
		# 6. 相邻地区分界线（深色，抗锯齿矢量线；已烘焙合并共线段）
		if _neighbor_border_lines.size() >= 2:
			draw_multiline(_neighbor_border_lines, BORDER_COLOR, _border_width(),
					not OS.has_feature("web"))
	# 6.5 湖泊绘制到最上层：覆盖灰色相邻地区/非地块区（湖是水域，不应被灰影盖住）。
	# 地块内湖泊已作洞（5 步洞网格同色），此处再绘一次湖泊多边形，确保非地块区的湖也显现。
	# 地形模式纹理 / 风格化底图已含湖色跳过；矢量政治层 fill 已含湖（code 254）也跳过。
	if _lakes_mesh != null and not terrain and not styled and not political_vector:
		draw_mesh(_lakes_mesh, null)
	# 6.6 河流矢量（B3）：POLITICAL 模式叠加锐利主线（TERRAIN 底图 / 风格化底图已含河流，
	# 不重复画）。河折线止于湖岸/海岸（生成端 mask 同源），画湖后即可。
	if not terrain and (political or not styled):
		for rv in _data.rivers:
			var rpts: PackedVector2Array = rv.get("pts", PackedVector2Array())
			if rpts.size() >= 2:
				draw_polyline(rpts, RIVER_COLOR, maxf(float(rv.get("w", 2.0)), RIVER_MIN_WIDTH), true)
	# 7. hover 地块轮廓描边（交互线槽，最上层；固定屏幕像素粗细，不随缩放；
	#    feedback1 去抖动：平滑闭合直绘）
	var hpolys: Array = hovered_tile.get("polygons", [hovered_tile.get("polygon", [])])
	for hp in hpolys:
		if hp.size() < 3:
			continue
		var hpts := PackedVector2Array()
		for pp in hp:
			hpts.append(pp if pp is Vector2 else Vector2(pp[1], pp[0]))
		var hw := TILE_BORDER_WIDTH + HOVER_MARGIN
		if _camera != null and _camera.has_method("get_zoom"):
			var z: float = _camera.get_zoom()
			if z > 0.0001:
				# hover 比地块常驻描边粗一个裕量（地图绝对），放大超屏幕上限 clamp
				hw = minf(TILE_BORDER_WIDTH + HOVER_MARGIN, HOVER_SCREEN_CAP / z)
		hpts.append(hpts[0])
		draw_polyline(hpts, EDGE_COLOR, hw, true)
	# 8. L1 地块编号（F3 调试模式）：标在各地块质心，指认地块用
	if DebugApi != null and DebugApi.is_visible() and _data != null:
		_draw_l1_labels()


## F3 调试：给当前地区内的每个 L1 地块打编号。
## 字体归正（R8 层3）：StickHand 与全游戏 UI 同源，不用 fallback 字体
func _draw_l1_labels() -> void:
	var font := SketchFonts.hand()
	if font == null:
		return
	for tile in _data.tiles:
		var label: int = int(tile.get("label", 0))
		if label <= 0:
			continue
		var c: Array = tile.get("centroid", [0, 0])
		if c.size() < 2:
			continue
		var pos := Vector2(float(c[1]), float(c[0]))   # centroid 存 (y, x) -> 渲染 (x, y)
		var txt := "L1#%d" % label
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, 2, LABEL_BG)
		draw_string(font, pos + Vector2(2.0, -LABEL_SIZE * 0.4), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE, LABEL_COLOR)


## 构建政治模式界线三级缓存（首次政治绘制时一次）。
## 矢量路线（边界超分 S3）：生成端已从共享弧按两侧政权判定界类型并裁好窗口折线
## （political_mesh.borders_*，与 fill 色块逐像素同源）——这里只做国界段对展开
## 与虚线切段（feedback1 去抖动：平滑直绘，虚线按构建时 zoom 固化成地图单位）。
## mask 回退路线：旧两级——地块界/地区界逐段虚线切段。
func _build_political_borders() -> void:
	_political_national = PackedVector2Array()
	_political_region_segs = PackedVector2Array()
	_political_free_segs = PackedVector2Array()
	_political_plot_segs = PackedVector2Array()
	_political_borders_built = true
	var zz := 1.0
	if _camera != null and _camera.has_method("get_zoom"):
		zz = _camera.get_zoom()
	if zz <= 0.0001:
		zz = 1.0
	var pm: Dictionary = _data.political_mesh
	if pm.get("verts", PackedVector2Array()).size() > 0:
		# 国界实线：折线 → 线段对展开（⚠️ draw_multiline 消费段对，直接 append
		# 折线点列会把相邻顶点错误连线出「飞线」）
		for ln in (pm.get("borders_national", []) as Array):
			var pts: PackedVector2Array = ln
			for k in pts.size() - 1:
				_political_national.append(pts[k])
				_political_national.append(pts[k + 1])
		# 地区界/自由城邦界虚线：同组弧先串成长链再切虚线——相位连续、长短统一
		for ln in MapSketch.chain_polylines(pm.get("borders_region", [])):
			MapSketch.dash_segments(_political_region_segs, ln,
				MapTokens.DASH_LONG / zz, MapTokens.DASH_LONG_GAP / zz)
		for ln in MapSketch.chain_polylines(pm.get("borders_free", [])):
			MapSketch.dash_segments(_political_free_segs, ln,
				MapTokens.DASH_SHORT / zz, MapTokens.DASH_SHORT_GAP / zz)
		return
	# mask 回退：旧两级（地块界 1px 短虚线 / 地区界 2px 长虚线）
	for seg in _tile_border_segs:
		MapSketch.dash_segments(_political_plot_segs,
			PackedVector2Array([seg[0], seg[1]]),
			MapTokens.DASH_SHORT / zz, MapTokens.DASH_SHORT_GAP / zz)
	for seg in _neighbor_border_segs:
		MapSketch.dash_segments(_political_region_segs,
			PackedVector2Array([seg[0], seg[1]]),
			MapTokens.DASH_LONG / zz, MapTokens.DASH_LONG_GAP / zz)


func _border_width() -> float:
	# 相邻地区分界：地图绝对宽，放大超屏幕像素 clamp
	if _camera != null and _camera.has_method("get_zoom"):
		var z: float = _camera.get_zoom()
		if z > 0.0001:
			return minf(MapTokens.L2_BORDER_WIDTH, MapTokens.L2_BORDER_SCREEN_CAP / z)
	return MapTokens.L2_BORDER_WIDTH
