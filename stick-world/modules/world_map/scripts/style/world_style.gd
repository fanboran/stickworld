class_name WorldStyle
extends RefCounted
## 风格化地表（世界地图风格化与文化视觉线）——运行时资源单例与绘制原语。
##
## 数据真相源 = tools/worldgen/style/style_bake.py 的烘焙产物（modules/world_map/assets/style/）：
##   world_style_4096.png   彩色底图（地形模式的底；政治模式的海湖底）
##   world_relief_4096.png  浮雕叠层（政治模式叠在不透明政权色上：海岸墨线 / 河流 / 山地阴阳面）
##   style_meta.json        坐标口径（世界边长 / 外圈纹素数 / L2 各地区 context 的世界原点）
## 三视图按**世界坐标**裁切采样同一张底图——L1 / L2 / L3 同源同观感；面状信息在底图，
## 点状符号与屏幕恒定粗细的描边由各渲染器的矢量层负责（任意缩放不糊）。
## 两张贴图的世界域外各有 margin 纹素外圈（底图 = 海洋色、浮雕 = 透明）：地区 context 窗口
## 越出世界域的部分沿外圈采样，见 draw_world_tex。
##
## 加载：走 ResourceLoader 导入管线（导出包只带 .ctex，FileAccess 直读源 PNG 在导出包里读不到）。
## 后台线程请求 + 渲染器每帧 poll；未就绪 / 资源缺失期间渲染器走各自的旧底图路径
## （不阻塞、不黑屏、不报错）。
##
## 纪律：本类只管资源与坐标换算，不做观感决策；色值 / 线宽在 MapTokens，图标在 MapStyleIcons。

const DIR := "res://modules/world_map/assets/style"
const META_PATH := DIR + "/style_meta.json"
const PARAMS_PATH := DIR + "/style_params.json"
## 图例取哪个气候风格的群系色（图例是全图通用口径，取最"标准"的温带）
const LEGEND_STYLE := "temperate"
const BASE := "base"
const RELIEF := "relief"

## 资源状态
enum State { MISSING, PENDING, READY, FAILED }

## ── 静态持有（进程级资源单例）：只持 Texture2D / Image / Dictionary，不持场景节点。
## 全局唯一、内容与磁盘资源同源、无清理出口（清了只触发重读盘）。
static var _meta: Dictionary = {}
static var _paths: Dictionary = {}
## kind（BASE / RELIEF）→ Texture2D
static var _tex: Dictionary = {}
## 底图的 CPU 侧像素（L1 建成区降档擦除要按 context 裁出同口径的图；首次索取时解码一次）
static var _base_img: Image = null
## 烘焙参数表（style_params.json：色板与阈值）——群系图例的色源，首次索取时读一次
static var _params: Dictionary = {}
static var _state: int = State.MISSING
## 就绪 / 失败时回调的渲染器（就绪后清空；每项无参 Callable）
static var _callbacks: Array[Callable] = []


static func state() -> int:
	return _state


## 资源在位（导入缓存或源文件任一）——不触发加载
static func available() -> bool:
	return _state != State.MISSING or (_paths.is_empty() and _probe())


## 触发后台加载（幂等）。就绪或失败时调用 cb（已就绪则立即调）。
static func ensure(cb: Callable = Callable()) -> void:
	if cb.is_valid():
		if _state == State.READY or _state == State.FAILED:
			cb.call()
		else:
			_callbacks.append(cb)
	if _state != State.MISSING or not _probe():
		if _state == State.MISSING:
			_state = State.FAILED
			# 资源缺失也要回调：渲染器靠这个回调回头补走旧底图/本包 terrain 路线；
			# 不回调则 L1 永远等 supplying()，底图队列不入队（Web 切片曾整屏灰底）
			_flush_callbacks()
		return
	if OS.has_feature("web"):
		# Web 单线程构建：load_threaded_request 可能返回 OK 却永远停在 PENDING，
		# 渲染器一直等 WorldStyle。这里同步加载，失败即走 FAILED 回调。
		for kind in _paths:
			var tex := ResourceLoader.load(_paths[kind], "Texture2D") as Texture2D
			if tex == null:
				_fail("底图加载失败 " + _paths[kind])
				return
			_tex[kind] = tex
		_state = State.READY
		_flush_callbacks()
		return
	for kind in _paths:
		var err := ResourceLoader.load_threaded_request(_paths[kind], "Texture2D", true)
		if err != OK:
			_fail("线程加载请求失败 %s（%s）" % [_paths[kind], error_string(err)])
			return
	_state = State.PENDING


## 每帧检查后台加载（渲染器 _process 调用；幂等，未加载 / 已结束时零开销）
static func poll() -> void:
	if _state != State.PENDING:
		return
	for kind in _paths:
		if _tex.has(kind):
			continue
		match ResourceLoader.load_threaded_get_status(_paths[kind]):
			ResourceLoader.THREAD_LOAD_LOADED:
				_tex[kind] = ResourceLoader.load_threaded_get(_paths[kind])
			ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				_fail("底图加载失败 " + _paths[kind])
				return
	if _tex.size() < _paths.size():
		return
	_state = State.READY
	_flush_callbacks()


static func is_ready() -> bool:
	return _state == State.READY


## 资源在位（加载中或已就绪）但尚未失败：调用方据此**先不**走旧底图路径，等就绪回调。
## 加载失败后变 false——回调里回头补走旧路径
static func supplying() -> bool:
	return _state == State.PENDING or _state == State.READY


static func base_texture() -> Texture2D:
	return _tex.get(BASE)


static func relief_texture() -> Texture2D:
	return _tex.get(RELIEF)


## 世界边长（世界域 = Rect2(0, 0, world_size, world_size)）
static func world_size() -> float:
	_ensure_meta()
	return float(_meta.get("world_size", 8192))


## 底图外圈纹素数：世界域之外再各向外加一圈海洋色（世界 texel (i, j) = 贴图 texel (i + margin, j + margin)）。
## 地区 context 窗口越出世界域的部分沿外圈采样——外圈只有海洋色，贴边的岛不会被拉成色条。
static func margin() -> int:
	_ensure_meta()
	return int(_meta.get("margin", 0))


## 每世界像素对应的世界域纹素数（= 世界域纹素边长 / 世界边长）
static func texel_per_world() -> float:
	var tex := base_texture()
	if tex == null:
		return 0.0
	return float(tex.get_width() - 2 * margin()) / world_size()


## 群系图例条目（色 = 风格化底图色板，与地表同一参数表——图例色与地图上的色不会两套）。
## 顺序与文案沿用 MapTokens.BIOME_LEGEND；参数表读不到返回空数组，调用方回退到该常量
static func biome_legend() -> Array[Dictionary]:
	if _params.is_empty() and not _load_params():
		return []
	var st: Dictionary = (_params.get("styles", {}) as Dictionary).get(LEGEND_STYLE, {})
	return [
		{"color": Color.html(str(st.get("plains", "#808080"))), "text": "平原"},
		{"color": Color.html(str(st.get("forest", "#808080"))), "text": "森林"},
		{"color": Color.html(str(st.get("desert", "#808080"))), "text": "荒漠"},
		{"color": Color.html(str(st.get("ice", "#808080"))), "text": "冰原"},
		{"color": Color.html(str((_params.get("source_band", {}) as Dictionary).get("color", "#808080"))),
			"text": "水源带"},
		{"color": Color.html(str((_params.get("volcanic", {}) as Dictionary).get("rim", "#808080"))),
			"text": "火山"},
	]


## 参数表某节某键的色（图例取水色用："sea"/"mid" = 海洋主色调，"lake"/"far" = 湖泊深水色）；
## 参数表或该项读不到返回 fallback（调用方传 MapTokens / MapRenderer 的旧常量）
static func legend_color(section: String, key: String, fallback: Color) -> Color:
	if _params.is_empty() and not _load_params():
		return fallback
	var raw: Variant = ((_params.get(section, {}) as Dictionary).get(key))
	return Color.html(str(raw)) if raw is String else fallback


## L2 地区 context 原点的世界坐标 [x, y]（世界 = context + 原点）；元数据缺该项返回 ZERO。
## 轴序由烘焙器从数据推出并两道闸门校验（tools/worldgen/style/style_bake.py l2_world_origins）：
## l3_city 的 anchor 是世界 [x, y]，L2 包的 cities[].pos 是 context [y, x]，二者轴序相反。
static func l2_world_origin(region_id: String) -> Vector2:
	_ensure_meta()
	var o: Variant = (_meta.get("l2_world_origin", {}) as Dictionary).get(region_id)
	if o is Array and (o as Array).size() >= 2:
		return Vector2(float(o[0]), float(o[1]))
	return Vector2.ZERO


## 世界坐标矩形 → 纹素矩形（含外圈偏移）
static func src_rect(world_rect: Rect2) -> Rect2:
	var s := texel_per_world()
	return Rect2(world_rect.position * s + Vector2.ONE * float(margin()), world_rect.size * s)


## 把世界坐标 world_rect 对应的底图片段画到渲染坐标 rect。
## dst 与 world_rect 等尺寸（渲染坐标系与世界坐标系 1:1，只差一个原点平移）。
## world_rect 可越出世界域（地区 context 窗口含外扩带）：见 draw_world_tex。
static func draw_base(canvas: CanvasItem, dst: Rect2, world_rect: Rect2) -> void:
	draw_world_tex(canvas, base_texture(), dst, world_rect)


## 同 draw_base，画浮雕叠层（政治模式：政权色块之上）
static func draw_relief(canvas: CanvasItem, dst: Rect2, world_rect: Rect2) -> void:
	draw_world_tex(canvas, relief_texture(), dst, world_rect)


## 把 world_rect（世界坐标）对应的贴图域画到渲染坐标 dst（二者等尺寸）。
## 窗口越出贴图的部分（地区 context 窗口的外扩带，如 region_004 东缘 / region_009 北缘）
## 不依赖采样器的钳位行为——显式按「贴图内主体 + 越界条带」分块，条带取贴图外圈纹素沿该轴拉伸
## （外圈 = 世界外海洋色 / 透明浮雕，见烘焙器 ocean_ring）。
static func draw_world_tex(canvas: CanvasItem, tex: Texture2D, dst: Rect2, world_rect: Rect2) -> void:
	if tex == null:
		return
	var src_all := src_rect(world_rect)   # 纹素域整窗（可越出贴图）
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	var s := texel_per_world()
	if s <= 0.0:
		return
	var k := dst.size / world_rect.size * (1.0 / s)   # 渲染像素 / 纹素
	for xb in _bands(src_all.position.x, src_all.end.x, tw):
		for yb in _bands(src_all.position.y, src_all.end.y, th):
			var part := Rect2(xb.x, yb.x, xb.y - xb.x, yb.y - yb.x)
			var part_dst := Rect2(dst.position + (part.position - src_all.position) * k, part.size * k)
			var inside_x := part.position.x >= 0.0 and part.end.x <= tw
			var inside_y := part.position.y >= 0.0 and part.end.y <= th
			var src := Rect2(
					clampf(part.position.x, 0.0, tw - 1.0), clampf(part.position.y, 0.0, th - 1.0),
					part.size.x if inside_x else 1.0, part.size.y if inside_y else 1.0)
			canvas.draw_texture_rect_region(tex, part_dst, src)


## [lo, hi] 切成 ≤3 段（贴图外左侧 / 贴图内 [0, lim] / 贴图外右侧），Vector2 = (起, 止)
static func _bands(lo: float, hi: float, lim: float) -> Array:
	var out: Array = []
	if lo < 0.0:
		out.append(Vector2(lo, minf(hi, 0.0)))
	var a := maxf(lo, 0.0)
	var b := minf(hi, lim)
	if a < b:
		out.append(Vector2(a, b))
	if hi > lim:
		out.append(Vector2(maxf(lo, lim), hi))
	return out


## 从底图裁出 world_rect（世界坐标）范围并缩放到 target 尺寸的 Image（调用方独占）。
## L1 用它生成与本包 context 1:1 的底图——建成区降档擦除要按 context 坐标回贴像素。
## 窗口越出贴图时与 draw_world_tex 同口径：越出部分取最外 1 行 / 列纹素拉伸（外圈 = 世界外海洋色）。
## 未就绪返回 null。生成 mipmap：Tab 缩略窗把整张 L1 缩到很小，无 mipmap 会摩尔纹。
static func context_image(world_rect: Rect2i, target: Vector2i) -> Image:
	if not is_ready():
		return null
	if _base_img == null:
		_base_img = base_texture().get_image()
		if _base_img.is_compressed():
			_base_img.decompress()
	var src := Rect2i(src_rect(Rect2(world_rect)))   # 纹素域整窗（可越出贴图）
	var tex := Rect2i(Vector2i.ZERO, _base_img.get_size())
	if src.size.x <= 0 or src.size.y <= 0:
		return null
	var out := Image.create(src.size.x, src.size.y, false, _base_img.get_format())
	# 两轴各切成「贴图外 / 贴图内 / 贴图外」，逐格取贴图对应段；越出贴图的格取最外 1 行 / 列纹素
	# 拉伸铺满（= 采样器的钳位行为，与 draw_world_tex 同口径；外圈即世界外海洋色）
	for sx: Vector4i in _spans(src.position.x, src.end.x, tex.size.x):
		for sy: Vector4i in _spans(src.position.y, src.end.y, tex.size.y):
			var cell := _base_img.get_region(Rect2i(sx.z, sy.z, sx.w, sy.w))
			if cell.get_size() != Vector2i(sx.y, sy.y):
				cell.resize(sx.y, sy.y, Image.INTERPOLATE_BILINEAR)
			out.blit_rect(cell, Rect2i(Vector2i.ZERO, cell.get_size()), Vector2i(sx.x, sy.x))
	if out.get_size() != target:
		out.resize(target.x, target.y, Image.INTERPOLATE_BILINEAR)
	out.generate_mipmaps()
	return out


## [lo, hi) 相对贴图 [0, lim) 切成 ≤3 段，每段 Vector4i = (窗口内起点, 长度, 贴图内起点, 贴图内长度)。
## 越出贴图的段：窗口内长度照旧，贴图侧退化为最外 1 纹素
static func _spans(lo: int, hi: int, lim: int) -> Array:
	var out: Array = []
	if mini(hi, 0) > lo:
		out.append(Vector4i(0, mini(hi, 0) - lo, 0, 1))
	var a := maxi(lo, 0)
	var b := mini(hi, lim)
	if b > a:
		out.append(Vector4i(a - lo, b - a, a, b - a))
	var c := maxi(lo, lim)
	if hi > c:
		out.append(Vector4i(c - lo, hi - c, lim - 1, 1))
	return out


static func _probe() -> bool:
	if not _ensure_meta():
		return false
	_paths = {BASE: DIR + "/" + str(_meta.get("base_file", "")),
		RELIEF: DIR + "/" + str(_meta.get("relief_file", ""))}
	for kind in _paths:
		if not ResourceLoader.exists(_paths[kind]):
			_paths.clear()
			return false
	return true


## 读元数据（幂等）：缺失或不是对象返回 false。访问器（world_size / margin / l2_world_origin）
## 都先过这里——元数据的读取不依赖调用方是否先调过 available / ensure
static func _ensure_meta() -> bool:
	if _meta.is_empty():
		if not FileAccess.file_exists(META_PATH):
			return false
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(META_PATH))
		if not parsed is Dictionary:
			return false
		_meta = parsed
	return true


static func _load_params() -> bool:
	if not FileAccess.file_exists(PARAMS_PATH):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PARAMS_PATH))
	if not parsed is Dictionary:
		return false
	_params = parsed
	return true


static func _fail(reason: String) -> void:
	_state = State.FAILED
	push_warning("WorldStyle " + reason + "，渲染器走旧底图路径")
	_flush_callbacks()


static func _flush_callbacks() -> void:
	var pending := _callbacks.duplicate()
	_callbacks.clear()
	for cb in pending:
		if cb.is_valid():
			cb.call()
