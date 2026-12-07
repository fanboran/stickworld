extends Node2D
class_name L3MapRenderer
## L3 大世界渲染器 —— 静态几何缓存（ArrayMesh）+ hover 老 L1 高亮 + 双显示模式
##
## 政治层开关（B4，MapModeManager 全局）：政治层开 = 政权 ID mask / 矢量 fill
## + LUT 查表上色（R7/R9，改 LUT 即全图换色零重烘）；政治层关 = 地形底图路线，
## 其余显示模式为政治着色层就绪前的回退层。L3 无城市/交通/资源层对应的渲染内容，
## 这些层的开关被忽略（不报错）。
## 显示模式（模式按钮切换，见 l3_zoom_indicator）：
##   MODE_L1   : 底 = 69 块老 L1 地块（鲜艳配色）
##   MODE_CITY : 底 = 1038 块城市（像 city_preview 花花绿绿）
## hover 恒命中老 L1 索引图（label 直编）；点击下钻仍按 L2（L3MapController 用 L2 索引图）。
## 线条语言（R8 层2 token 化 + feedback1 去抖动 + feedback2 统一几何源 +
## 第三批 C19 界线重设计）：政治模式界线三级——国界（深墨主线）+
## 地区界（墨色长虚线）+ 自由城邦界（灰短虚线），**都从 l3_city 城块共享边邻接提取**
## （同一几何源，同一条物理边界只有一条线；旧 region polygon 虚线双源错位退役）；
## 线条平滑直绘（antialiased），共享边端点共点严丝合缝；线宽/色全部走 MapTokens。
## 性能：两级 mesh 加载时一次性烘焙，每帧按模式 draw_mesh。

enum DisplayMode { MODE_L1, MODE_CITY }

## 底面层绘制件：风格化底图 → [政治层] 政权 fill → 浮雕叠层的次序编排，
## 以及资源缺失时各视图原有的底面链（map_style_base.gd）
const _StyleBase := preload("res://modules/world_map/scripts/style/map_style_base.gd")
## 异步底图加载助手（四路线程/主线程落地/退出 join）
const _AsyncLoaderScript := preload("res://modules/world_map/scripts/l3_map_async_loader.gd")
## 政治层子域（建层 / LUT 订阅 / 重烘 / 界线缓存构建）
const _Political := preload("res://modules/world_map/scripts/l3_map_renderer_political.gd")

var _data: L3WorldData = null
var _camera: MapCamera = null

## 政治层开关（读 MapModeManager 静态表；控制器在 layer_toggled 时调 set_layer_on 刷新）
func _political_on() -> bool:
	return MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL)

## 当前显示模式
var display_mode: int = DisplayMode.MODE_L1

## hover 命中的老 L1（Dictionary，未命中为空）
var hovered_l1: Dictionary = {}

## ===== 线条/色彩 token（R8 层2）：真相源在 MapTokens，本文件零色值/线宽字面量 =====
## 非政治模式沿用现状线宽语义（原值迁移）；政治模式界线走三级规范（国/地区）。

## hover 高亮色（交互线槽 = StickTokens.BORDER_STRONG；原黄色系琥珀残留已归位）
const HOVER_COLOR := MapTokens.L3_HOVER_COLOR
## 描边=地图单位绝对粗细（不随缩放；放大超屏幕像素上限时 clamp）
const HOVER_MAP_WIDTH := MapTokens.L3_HOVER_WIDTH
const HOVER_SCREEN_CAP := MapTokens.L3_HOVER_SCREEN_CAP
const L2_BORDER_MAP_WIDTH := MapTokens.L3_REGION_BORDER_WIDTH
const L2_BORDER_SCREEN_CAP := MapTokens.L3_REGION_BORDER_SCREEN_CAP

## 海洋背景色（B2 同源）
const OCEAN_COLOR := MapTokens.L3_OCEAN
## L2 地区常驻描边（非政治模式；政治模式下即"地区界"走界线三级样式）
const L2_BORDER_COLOR := MapTokens.L3_REGION_BORDER_COLOR
## L2 地区编号（F3 调试模式；调试域专色）
const L2_LABEL_COLOR := MapTokens.DEBUG_INK
const L2_LABEL_BG := MapTokens.DEBUG_BG
const L2_LABEL_SIZE := MapTokens.L3_LABEL_SIZE

## 玩家当前所在 L2 地区（全局 label；出生=13 即 region_013，含老 L1 #69）。
## **整个地区**陆地带蓝光流动描边（"你在这里"，粗粒度层级）。
## Phase C 接入玩家跨区移动后改由事件动态更新（现阶段恒出生区）
var player_region_label: int = 13
## 地区描边双色（亮青蓝 ↔ 深蓝，均不透明；色调流动替代透明度闪烁——A3 定标）
const PLAYER_GLOW_A := MapTokens.L3_PLAYER_GLOW_A
const PLAYER_GLOW_B := MapTokens.L3_PLAYER_GLOW_B
const PLAYER_GLOW_MAP_WIDTH := MapTokens.L3_PLAYER_GLOW_WIDTH  # 地图单位固定宽（地区轮廓比地块大一档）
const PLAYER_GLOW_SCREEN_CAP := MapTokens.L3_PLAYER_GLOW_SCREEN_CAP # 极端放大时屏幕像素上限

## 当前所在老 L1 轮廓的等弧长分段缓存（几何不变，重采样一次复用）
var _glow_outlines: Array[PackedVector2Array] = []
## 流动动画相位（秒）
var _glow_time := 0.0

var _l1_mesh: ArrayMesh = null
var _l1_holes_mesh: ArrayMesh = null
var _debug_was_visible: bool = false

## 异步后台加载（8192 PNG 解码不阻塞主线程）：l1_index（hover 查询）+ city_preview（城市模式底图）+ terrain（地形模式底图）
var _l1_index_thread: Thread = null
var _l1_index_result: Image = null
var _city_preview_thread: Thread = null
var _city_preview_result: Image = null
var _terrain_thread: Thread = null
var _terrain_result: Image = null
var _political_thread: Thread = null
var _political_result: Image = null
## 异步加载助手（线程/结果字段留本类，方法体所在）
var _async: RefCounted = null


func _init() -> void:
	_async = _AsyncLoaderScript.new(self)

## 政治模式着色层（R7/R9 mask 路线：政权 ID mask + PoliticalLut 查表 shader，z=-1
## 垫底，上层 L2 界线/玩家光流/hover 由本节点 _draw 照常画）。null = mask 未解码完
## （POLITICAL 模式回退现状着色）。边界超分 S3 起降级为回退路线
var _political_layer: Sprite2D = null

## 政治矢量 fill（边界超分 S3 主路线：共享弧拓扑 earcut 三角网，顶点色直烘
## PoliticalLut 最终色——解析边界任意缩放零马赛克，L2/L3 同一几何源）。
## ⚠️ 画进本渲染器 _draw（draw_mesh，fill 先画即垫底）——实测 d3d12 下
## ShaderMaterial canvas mesh 与各种 z/挂载组合在 L3 场景均不渲染（矩阵实验
## 十九轮），唯 draw_mesh/_draw 与无材质顶点色可靠。LUT 改色走信号重烘顶点色。
## 空数组 = mask 回退
var _political_fill_meshes: Array = []

## 政治模式界线缓存（R8 层2 建，feedback2 A/C 重构）：全部从城块共享边邻接提取
## （单一几何源）。国界 3px 实线（亮）= 两侧均政权且不同；地区界 2px 长虚线 =
## 两侧地区不同且非国界（与国界互斥 = 同一条物理边界只有一条线）；自由城邦界
## 1px 细灰短虚线 = 恰一侧政权（国 vs 无归属 253，feedback2 A 降级样式，防御类）。
## feedback1 去抖动：平滑直绘，虚线按构建时 zoom 固化成地图单位（烙在地图上），
## 线宽绘制时实时 ÷zoom 保持屏幕恒定
var _national_border_segs := PackedVector2Array()
var _political_region_segs := PackedVector2Array()
var _free_city_border_segs := PackedVector2Array()
var _political_borders_built := false

## 地图标注层（R8 层3）：国名 + 都城星标（§7.3-6 规范表 L3=只画首都星标+国名），
## 子节点随本渲染器被相机缩放；仅 POLITICAL 模式绘制（政治语义，层内自判门控）
var _label_layer: MapLabelLayer = null


func set_data(data: L3WorldData) -> void:
	_data = data
	_build_static_meshes()
	_build_glow_outlines()
	_ensure_l1_index()
	# 风格化底图（地表 + 海洋，按世界坐标采样）先于旧底图触发：资源在位时旧底图不再加载
	WorldStyle.ensure(_StyleBase.on_style_state.bind(self))
	_ensure_terrain()
	_ensure_label_layer()
	queue_redraw()


## 标注层挂载（R8 层3）：懒建子节点 + 喂 L3 国名/都城数据（换数据重复调用即重建）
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
	_label_layer.setup_l3(_data)


## 设置玩家当前所在 L2 地区（Phase C 动态跟踪入口；变化时重建描边缓存）
func set_player_region(label: int) -> void:
	if label == player_region_label:
		return
	player_region_label = label
	_build_glow_outlines()
	queue_redraw()


## 构建所在 L2 地区的流动描边分段缓存。
## **弧源优先**（边界超分 S3）：从 political_mesh 的 tiles 弧引用收集玩家地区
## 的边界弧（海岸单侧弧 + 相邻地区界弧），MapSketch.chain_polylines 串成闭合
## 环——与 fill 色块同一几何源，逐像素贴合；旧 land_polygons（2048 域）降级回退。
func _build_glow_outlines() -> void:
	_glow_outlines = []
	if _data == null or player_region_label <= 0:
		return
	var pm: Dictionary = _data.political_mesh
	var arcs: PackedFloat32Array = pm.get("arcs", PackedFloat32Array())
	var tiles_refs: Array = pm.get("tiles", [])
	if not arcs.is_empty() and not tiles_refs.is_empty():
		var region_of := {}
		for t in _data.city_tiles:
			region_of[int(t.get("label", 0))] = int(t.get("region", 0))
		# 弧 → 外环引用的地区集合与引用数（弧 id 从 1 起，引用编码 ±(aid+1)）。
		# ⚠️ holes（城块内湖）只计数不加 region——内湖不是地区边界
		var arc_regs: Array = []
		var arc_refs: Array = []
		for tr in tiles_refs:
			var td: Dictionary = tr
			var rg := int(region_of.get(int(td.get("label", 0)), 0))
			for v in (td.get("rings", []) as Array):
				for w in (v as Array):
					var aid0 := absi(int(w)) - 1
					while arc_regs.size() <= aid0:
						arc_regs.append({})
						arc_refs.append(0)
					arc_regs[aid0][rg] = true
					arc_refs[aid0] += 1
			for v in (td.get("holes", []) as Array):
				for w in (v as Array):
					var aid1 := absi(int(w)) - 1
					while arc_refs.size() <= aid1:
						arc_regs.append({})
						arc_refs.append(0)
					arc_refs[aid1] += 1
		var ptr: PackedInt32Array = pm.get("arc_ptr", PackedInt32Array())
		var lakeshore: PackedInt32Array = pm.get("arc_lakeshore", PackedInt32Array())
		for aid in arc_regs.size():
			var regs: Dictionary = arc_regs[aid]
			if not regs.has(player_region_label):
				continue
			var n_refs := int(arc_refs[aid])
			# 贴湖弧一律不画 glow（湖轮廓由湖色块表达；arc_lakeshore 膨胀采样
			# 已全覆盖——残留拉丝弧=漏判，见生成端 arc_topology）
			if aid < lakeshore.size() and lakeshore[aid] == 1:
				continue
			if n_refs >= 2 and regs.size() == 1:
				continue   # 内部弧（两侧同地区）不画
			# 海岸弧（单侧引用）+ 相邻地区界弧（两侧不同地区）——**逐弧独立流动**
			#（三岔交界处串链会产生方向歧义斜穿，放弃闭合串链）
			if ptr[aid + 1] - ptr[aid] < 4:
				continue
			var pts := PackedVector2Array()
			pts.resize((ptr[aid + 1] - ptr[aid]) / 2)
			for k in pts.size():
				pts[k] = Vector2(arcs[ptr[aid] + k * 2], arcs[ptr[aid] + k * 2 + 1])
			var resampled := FlowOutline.resample_open(pts)
			if resampled.size() >= 2:
				_glow_outlines.append(resampled)
		if not _glow_outlines.is_empty():
			return
	# 回退：老 land_polygons（2048 域，与弧拓扑不同源——弧缺失时兜底）
	for r in _data.regions:
		if int(r.get("label", 0)) != player_region_label:
			continue
		for poly in r.get("land_polygons", [r.get("land_polygon", [])]):
			var pts := PackedVector2Array()
			for pp in poly:
				pts.append(pp if pp is Vector2 else Vector2(pp[1], pp[0]))
			var resampled := FlowOutline.resample_closed(pts)
			if resampled.size() >= 3:
				_glow_outlines.append(resampled)


func get_data() -> L3WorldData:
	return _data


func set_camera(camera: MapCamera) -> void:
	_camera = camera


## 层开关变更（控制器在 layer_toggled / open() 时调用）：本渲染器只认政治层，
## 其余层的开关忽略（L3 无对应渲染内容）
func set_layer_on(layer: int, on: bool) -> void:
	if layer != MapModeManager.Layer.POLITICAL:
		return
	if on:
		# 矢量 mesh 同步就绪即建（边界超分 S3）；数据缺失时启动 mask 异步解码兜底
		_build_political_layer()
		if _political_layer == null and _political_fill_meshes.is_empty():
			_ensure_political()
	if _political_layer != null:
		_political_layer.visible = on
	queue_redraw()


func refresh() -> void:
	queue_redraw()


## 切换显示模式（L1 <-> 城市），返回新模式
func toggle_display_mode() -> int:
	display_mode = DisplayMode.MODE_CITY if display_mode == DisplayMode.MODE_L1 else DisplayMode.MODE_L1
	queue_redraw()
	return display_mode


func set_display_mode(mode: int) -> void:
	display_mode = mode
	queue_redraw()


func get_mode_name() -> String:
	return "城市" if display_mode == DisplayMode.MODE_CITY else "L1"


## 一次性构建静态网格：老 L1 矢量 mesh（城市模式用栅格贴图，见 _draw）
func _build_static_meshes() -> void:
	_l1_mesh = null
	_l1_holes_mesh = null
	if _data == null:
		return
	var built: Array = _build_layer_mesh(_data.l1_tiles)
	if built[0] != null:
		_l1_mesh = built[0]
	if built[1] != null:
		_l1_holes_mesh = built[1]


## 顶点 2D 数组 → ArrayMesh


func _build_layer_mesh(tiles: Array) -> Array:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var hverts := PackedVector3Array()
	var hcols := PackedColorArray()
	var hindices := PackedInt32Array()
	for t in tiles:
		var col: Array = t.get("color", [])
		var fill := Color(0.6, 0.7, 0.8)
		if col.size() >= 3:
			fill = Color(col[0] / 255.0, col[1] / 255.0, col[2] / 255.0)
		for poly in t.get("polygons", []):
			if poly.size() < 3:
				continue
			var pts2 := PackedVector2Array()
			for p in poly:
				pts2.append(p if p is Vector2 else Vector2(p[1], p[0]))
			var tri := Geometry2D.triangulate_polygon(pts2)
			if tri.is_empty():
				continue
			var base := verts.size()
			for v in pts2:
				verts.append(Vector3(v.x, v.y, 0.0))
				colors.append(fill)
			for idx in tri:
				indices.append(base + idx)
		# 洞
		for hole in t.get("holes", []):
			if hole.size() < 3:
				continue
			var hpts := PackedVector2Array()
			for p in hole:
				hpts.append(p if p is Vector2 else Vector2(p[1], p[0]))
			var htri := Geometry2D.triangulate_polygon(hpts)
			if htri.is_empty():
				continue
			var hb := hverts.size()
			for v in hpts:
				hverts.append(Vector3(v.x, v.y, 0.0))
				hcols.append(OCEAN_COLOR)
			for idx in htri:
				hindices.append(hb + idx)
	var fill_mesh: ArrayMesh = null
	var holes_mesh: ArrayMesh = null
	if not verts.is_empty():
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = verts
		arr[Mesh.ARRAY_COLOR] = colors
		arr[Mesh.ARRAY_INDEX] = indices
		fill_mesh = ArrayMesh.new()
		fill_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if not hverts.is_empty():
		var harr := []
		harr.resize(Mesh.ARRAY_MAX)
		harr[Mesh.ARRAY_VERTEX] = hverts
		harr[Mesh.ARRAY_COLOR] = hcols
		harr[Mesh.ARRAY_INDEX] = hindices
		holes_mesh = ArrayMesh.new()
		holes_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, harr)
	return [fill_mesh, holes_mesh]


func _process(delta: float) -> void:
	_poll_async_loads()
	WorldStyle.poll()
	# 当前位置流动光动画：相位推进 + 每帧重绘（mesh 均为缓存一次性 draw 命令，成本低）
	if visible and not _glow_outlines.is_empty():
		_glow_time += delta
		queue_redraw()
	# feedback1 去抖动：hover/玩家区笔触已回平滑直绘，无 boiling 重掷重绘需求
	if not visible or _data == null:
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	var mouse_pos: Vector2 = viewport.get_mouse_position()
	if _camera != null and _camera.has_method("screen_to_map"):
		mouse_pos = _camera.screen_to_map(mouse_pos)
	# 渲染坐标（8192 级网格）-> 索引图坐标（2048 级查询）；hover 恒老 L1 索引图
	if _data.l1_index_image != null and _data.size > 0:
		mouse_pos *= float(_data.l1_index_image.get_width()) / float(_data.size)
	var query: Dictionary = _data.query_l1_at_map_pos(mouse_pos)
	var l1: Dictionary = query.get("l1", {})
	if int(l1.get("label", -1)) != int(hovered_l1.get("label", -1)):
		hovered_l1 = l1
		queue_redraw()
	# F3 调试模式变化时刷新（L2 编号显隐）
	var debug_now: bool = DebugApi != null and DebugApi.is_visible()
	if debug_now != _debug_was_visible:
		_debug_was_visible = debug_now
		queue_redraw()


## 异步加载：老 L1 索引图（hover 查询用）——8192 PNG 后台线程解码（纯 CPU、线程安全），
## 主线程零阻塞；完成前 query_l1_at_map_pos 因 l1_index_image 为 null 自然返回空（hover 静默）
func _ensure_l1_index() -> void:
	_async.ensure_l1_index()



## 异步加载：城市模式栅格贴图——切到城市模式首次需要时后台解码（省 ~143ms 阻塞），
## 完成前城市模式短暂无底图（下一帧自动补上）
func _ensure_city_preview() -> void:
	_async.ensure_city_preview()



## 异步加载：政治模式政权 ID mask（R7/R9：l3_political_id_8192.png，像素值 =
## 政权 lut_index；切到 POLITICAL 时按需触发， PoliticalLut 查表上色不烘焙）
func _ensure_political() -> void:
	_async.ensure_political()



## 异步加载：地形模式底图（B2 程序着色 l3_terrain.png，TERRAIN 为默认模式 → set_data 即触发）
func _ensure_terrain() -> void:
	_async.ensure_terrain()



## 节点退出前 join 全部后台线程——未完成的 Thread 直接销毁在 Windows 上会段错误
func _exit_tree() -> void:
	_async.join_all()


## 每帧检查后台线程：解码完成 → wait_to_finish + 取结果（ImageTexture 需主线程创建）
func _poll_async_loads() -> void:
	_async.poll()


## 构建政治模式着色层（POLITICAL 首次切换时一次）：建层 / LUT 订阅 / 重烘在
## l3_map_renderer_political.gd，状态字段留在这里
func _build_political_layer() -> void:
	_Political.ensure(self)


## LUT 改色的信号落点（连接须挂在对象方法上）：重烘在 l3_map_renderer_political.gd
func _on_lut_color_changed(_sid: String, _col: Color) -> void:
	_Political.rebake(self)


func _draw() -> void:
	if _data == null:
		return
	# 政治层两条路线（边界超分 S3）：矢量 fill 优先；mask（Sprite2D 垫底）回退。
	# 两者都未就绪时底面层照常出图 + 回退现状着色
	var political_on := _political_on()
	var political_vector := political_on 			and not _political_fill_meshes.is_empty()
	var political_ready := political_vector 			or (political_on and _political_layer != null)
	# 1./2. 底面层：风格化底图（地表 + 海洋，整图一张、渲染坐标 = 世界坐标）→
	#    [政治层] 政权 fill（只管陆地，海 / 湖透出底图水面）→ 浮雕叠层；资源缺失时为原底面链
	_StyleBase.draw_l3(self, political_on, political_ready, political_vector,
			display_mode == DisplayMode.MODE_CITY)
	# 3. 界线（R8 层2 分级 + feedback2 统一几何源）：政治模式 = 国界 3px 实线（亮）
	#    + 地区界 2px 长虚线 + 自由城邦界 1px 细灰短虚线（§7.3-6 规范表，城块邻接
	#    同源提取）；其他模式 = L2 地区常驻描边（现状语义）
	if political_ready:
		_draw_political_borders()
	else:
		_draw_l2_borders()
	# 3.5 玩家当前所在 L2 地区：整区蓝光流动描边（"你在这里"）。
	#     FlowOutline 流动语义保留（feedback1 去抖动：平滑轮廓直绘）
	if not _glow_outlines.is_empty():
		var gw := PLAYER_GLOW_MAP_WIDTH
		if _camera != null and _camera.has_method("get_zoom"):
			var gz: float = _camera.get_zoom()
			if gz > 0.0001:
				gw = minf(PLAYER_GLOW_MAP_WIDTH, PLAYER_GLOW_SCREEN_CAP / gz)
		for outline in _glow_outlines:
			FlowOutline.draw_flow_open(self, outline, PLAYER_GLOW_A, PLAYER_GLOW_B, _glow_time, gw)
	# 4. hover 老 L1 高亮（黄线轮廓）
	_draw_hover_l1()
	# 5. L2 地区编号（F3 调试模式）
	if DebugApi != null and DebugApi.is_visible():
		_draw_l2_labels()


func _draw_l2_borders() -> void:
	var bw := _border_width()
	for r in _data.regions:
		for poly in r.get("land_polygons", [r.get("land_polygon", [])]):
			if poly.size() < 3:
				continue
			var bpts := PackedVector2Array()
			for pp in poly:
				bpts.append(pp if pp is Vector2 else Vector2(pp[1], pp[0]))
			bpts.append(bpts[0])
			draw_polyline(bpts, L2_BORDER_COLOR, bw, true)


## 政治模式界线三级绘制：**国界 = 深墨主线**，地区界 = 墨色长虚线，
## 自由城邦界 = 灰色短虚线（全部屏幕像素口径恒定粗细）。
## 三类都由城块邻接/共享弧提取（单一几何源，feedback2 A/C）；平滑直绘（feedback1 去抖动）。
## 绘制次序 = 语义层级倒序（低级先画、国界最后压顶）：地区界 → 自由城邦界 → 国界。
func _draw_political_borders() -> void:
	if not _political_borders_built:
		_Political.build_borders(self)
	var zz := 1.0
	if _camera != null and _camera.has_method("get_zoom"):
		zz = _camera.get_zoom()
	if zz <= 0.0001:
		zz = 1.0
	if _political_region_segs.size() >= 2:
		draw_multiline(_political_region_segs, MapTokens.LINE_REGION_COLOR,
			MapTokens.LINE_REGION / zz, true)
	if _free_city_border_segs.size() >= 2:
		draw_multiline(_free_city_border_segs, MapTokens.LINE_FREE_COLOR,
			MapTokens.LINE_FREE / zz, true)
	if _national_border_segs.size() >= 2:
		draw_multiline(_national_border_segs, MapTokens.LINE_NATIONAL_COLOR,
			MapTokens.LINE_NATIONAL / zz, true)


func _border_width() -> float:
	# 地图固定宽 9；放大超 16 屏像素时 clamp（极端放大防糊屏）
	if _camera != null and _camera.has_method("get_zoom"):
		var z: float = _camera.get_zoom()
		if z > 0.0001:
			return minf(L2_BORDER_MAP_WIDTH, L2_BORDER_SCREEN_CAP / z)
	return L2_BORDER_MAP_WIDTH


func _draw_hover_l1() -> void:
	if hovered_l1.is_empty():
		return
	var hpolys: Array = hovered_l1.get("polygons", [])
	var hw := HOVER_MAP_WIDTH
	if _camera != null and _camera.has_method("get_zoom"):
		var z: float = _camera.get_zoom()
		if z > 0.0001:
			hw = minf(HOVER_MAP_WIDTH, HOVER_SCREEN_CAP / z)
	# feedback1 去抖动：hover 平滑闭合直绘
	for hp in hpolys:
		if hp.size() < 3:
			continue
		var hpts := PackedVector2Array()
		for pp in hp:
			hpts.append(pp if pp is Vector2 else Vector2(pp[1], pp[0]))
		hpts.append(hpts[0])
		draw_polyline(hpts, HOVER_COLOR, hw, true)


## F3 调试：给每个 L2 地区打编号（地区质心；centroid 2048 级 × size/mask 比例）。
## 字体归正（R8 层3）：StickHand 与全游戏 UI 同源，不用 fallback 字体
func _draw_l2_labels() -> void:
	var font := SketchFonts.hand()
	if font == null:
		return
	var scale := 1.0
	if _data.size > 0 and _data.mask_image != null:
		scale = float(_data.size) / float(_data.mask_image.get_width())
	for r in _data.regions:
		var label: int = int(r.get("label", 0))
		if label <= 0:
			continue
		var c: Array = r.get("centroid", [0, 0])
		if c.size() < 2:
			continue
		var pos := Vector2(float(c[0]), float(c[1])) * scale
		var txt := "L2#%d" % label
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, L2_LABEL_SIZE, 2, L2_LABEL_BG)
		draw_string(font, pos + Vector2(4.0, -L2_LABEL_SIZE * 0.3), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, L2_LABEL_SIZE, L2_LABEL_COLOR)