extends RefCounted
## L3 异步底图加载助手 —— 8192 级 PNG 后台解码与主线程落地。
##
## 四路：l1 索引（hover 查询）、城市预览（城市模式底图）、地形底图、政治 ID mask。
## Web 单线程构建不起线程（切片入口预载或静默降级）；节点退出前必须 join
## （Windows 上销毁未完成 Thread 会段错误）。
## 线程/结果状态留宿主（_l1_index_thread 等八字段），经 _host 读写；主线程落地
## 后由宿主 _poll 统一转成 ImageTexture / 触发政治层构建。

var _host: Node2D = null


func _init(host: Node2D) -> void:
	_host = host


func ensure_l1_index() -> void:
	if _host._data == null or _host._data.l1_index_image != null or _host._l1_index_thread != null:
		return
	# Web 单线程构建：Thread 不可用，且导出包只有 .ctex、FileAccess 读不到源 PNG。
	# 切片入口不预载索引图时 hover 静默降级（查询返回空），这里不起线程。
	if OS.has_feature("web"):
		return
	_host._l1_index_thread = Thread.new()
	_host._l1_index_thread.start(_load_l1_index_async)


func _load_l1_index_async() -> void:
	var f := FileAccess.open("res://config/strategic_map/l3_l1_index_8192.png", FileAccess.READ)
	if f == null:
		return
	var img := Image.new()
	if img.load_png_from_buffer(f.get_buffer(f.get_length())) == OK:
		_host._l1_index_result = img


## 异步加载：城市模式栅格贴图——切到城市模式首次需要时后台解码（省 ~143ms 阻塞），
## 完成前城市模式短暂无底图（下一帧自动补上）
func ensure_city_preview() -> void:
	if _host._data == null or _host._data.city_preview_texture != null or _host._city_preview_thread != null:
		return
	# Web 单线程构建：Thread 不可用且源 PNG 不在包里；切片入口不预载城市栅格时
	# 城市模式保持无底图（政治/地形模式不受影响），这里不起线程。
	if OS.has_feature("web"):
		return
	_host._city_preview_thread = Thread.new()
	_host._city_preview_thread.start(_load_city_preview_async)


func _load_city_preview_async() -> void:
	var f := FileAccess.open("res://config/strategic_map/l3_city_preview_8192.png", FileAccess.READ)
	if f == null:
		return
	var img := Image.new()
	if img.load_png_from_buffer(f.get_buffer(f.get_length())) == OK:
		_host._city_preview_result = img


## 异步加载：政治模式政权 ID mask（R7/R9：l3_political_id_8192.png，像素值 =
## 政权 lut_index；切到 POLITICAL 时按需触发， PoliticalLut 查表上色不烘焙）
func ensure_political() -> void:
	# 政治层优先用矢量 mesh（切片入口随包导出）；Web 单线程构建不能起线程，
	# mesh 缺失时宁可无着色层也不解码 8192² 大图。
	if _host._data == null or _host._political_layer != null or _host._political_thread != null \
			or _host._data.political_id_image != null:
		return
	if OS.has_feature("web"):
		return
	_host._political_thread = Thread.new()
	_host._political_thread.start(_load_political_async)


func _load_political_async() -> void:
	var f := FileAccess.open("res://config/strategic_map/l3_political_id_8192.png", FileAccess.READ)
	if f == null:
		return
	var img := Image.new()
	if img.load_png_from_buffer(f.get_buffer(f.get_length())) == OK:
		# 格式归一 RGBA8（feedback1 掉色修复）：PNG 是单通道 L8，d3d12 渲染后端
		# canvas shader 采样 L8 纹理异常（.r 恒 0 → idx 全 0 → 全图只剩海洋色）。
		# L8→RGBA8 灰度值原样复制进 RGB 通道，R 值逐位不变（保留码 254/255 不受影响）。
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		_host._political_result = img


## 异步加载：地形模式底图（B2 程序着色 l3_terrain.png，TERRAIN 为默认模式 → set_data 即触发）
func ensure_terrain() -> void:
	if _host._data == null or _host._data.terrain_texture != null or _host._terrain_thread != null:
		return
	# 风格化底图资源在位（加载中 / 就绪）= 地表由它提供，旧底图不加载；加载失败的回调会回到这里
	if WorldStyle.state() != WorldStyle.State.MISSING:
		return
	_host._terrain_thread = Thread.new()
	_host._terrain_thread.start(_load_terrain_async)


func _load_terrain_async() -> void:
	var f := FileAccess.open("res://config/strategic_map/l3_terrain.png", FileAccess.READ)
	if f == null:
		return
	var img := Image.new()
	if img.load_png_from_buffer(f.get_buffer(f.get_length())) == OK:
		_host._terrain_result = img


## 节点退出前 join 全部后台线程——未完成的 Thread 直接销毁在 Windows 上会段错误
func join_all() -> void:
	if _host._l1_index_thread != null:
		_host._l1_index_thread.wait_to_finish()
		_host._l1_index_thread = null
	if _host._city_preview_thread != null:
		_host._city_preview_thread.wait_to_finish()
		_host._city_preview_thread = null
	if _host._terrain_thread != null:
		_host._terrain_thread.wait_to_finish()
		_host._terrain_thread = null
	if _host._political_thread != null:
		_host._political_thread.wait_to_finish()
		_host._political_thread = null


## 每帧检查后台线程：解码完成 → wait_to_finish + 取结果（ImageTexture 需主线程创建）
func poll() -> void:
	if _host._data == null:
		return
	if _host._l1_index_thread != null and not _host._l1_index_thread.is_alive():
		_host._l1_index_thread.wait_to_finish()
		_host._l1_index_thread = null
		if _host._l1_index_result != null:
			_host._data.l1_index_image = _host._l1_index_result
			_host._l1_index_result = null
	if _host._city_preview_thread != null and not _host._city_preview_thread.is_alive():
		_host._city_preview_thread.wait_to_finish()
		_host._city_preview_thread = null
		if _host._city_preview_result != null:
			_host._data.city_preview_texture = ImageTexture.create_from_image(_host._city_preview_result)
			_host._city_preview_result = null
			_host.queue_redraw()
	if _host._terrain_thread != null and not _host._terrain_thread.is_alive():
		_host._terrain_thread.wait_to_finish()
		_host._terrain_thread = null
		if _host._terrain_result != null:
			_host._data.terrain_texture = ImageTexture.create_from_image(_host._terrain_result)
			_host._terrain_result = null
			_host.queue_redraw()
	if _host._political_thread != null and not _host._political_thread.is_alive():
		_host._political_thread.wait_to_finish()
		_host._political_thread = null
		if _host._political_result != null:
			_host._data.political_id_image = _host._political_result
			_host._political_result = null
			_host._build_political_layer()
			_host.queue_redraw()
