extends Node
## 作品集 WebGL 地图切片入口（L3 全大陆 + 核心 L2/L1 下钻）。
##
## 装配顺序与 tests/dev/world_map_drill_shots.gd 一致：L1 场景 + Api.initialize →
## L3 set_data → L2 → 视图互接。区别只在于导出环境：
##   - Web 单线程构建不跑 Thread，L1 底图/建成区由 map_renderer_tex_jobs 走
##     ResourceLoader 同步加载（导出包只有 .ctex，FileAccess 直读源 PNG 读不到）；
##   - L3 的索引图 / 城市栅格 / 政权 ID 图在装配阶段预载并塞进数据对象，
##     避开 L3MapRenderer 的 FileAccess 后台线程（同样读不到 pck 里的源 PNG）；
##   - 不依赖全局 4096 WorldStyle 底图：Web 包按 L3/L2/L1 各自烘焙贴图做 LOD，
##     省掉 22MB 共享底图；L3 用 l3_terrain，L2/L1 用各自包内 terrain。
##
## 只供 portfolio Web 导出使用，不接生产主场景。

const SM_BASE := "res://config/strategic_map"
const L1_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map.tscn")
const L3_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l3.tscn")
const L2_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l2.tscn")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")

const L3_TERRAIN := SM_BASE + "/l3_terrain.png"
## 导出包实际带 L2 数据的地区（与打包脚本 L2_PACKS 同步）
const SUPPORTED_REGIONS := ["region_002", "region_006", "region_013"]

@onready var _loading: CanvasLayer = $Loading
@onready var _status: Label = $Loading/Center/Status
@onready var _hint: Label = $HintLayer/Hint
@onready var _hint_layer: CanvasLayer = $HintLayer

var _t0: int = 0
var _step: String = "启动"
## 各检查点到达时刻（秒）；默认不进画面，只写页面侧 __stickMapSteps 供无头探测读
var _marks: Array[String] = []
## 调试构建或 ?debug=1 时加载页显示逐步耗时（排查 Web 慢加载用）
var _verbose_steps := false
## ?huddebug=1：输入观测开启（记录真实鼠标事件坐标，见 _input）
var _hud_debug_on := false


func _ready() -> void:
	# 兜底：即使某次返回时全屏海洋底没补上，引擎 clear color 也是海洋色而不是默认灰。
	RenderingServer.set_default_clear_color(MapTokens.L1_OCEAN)
	_hint_layer.visible = false
	var theme := StickTheme.create()
	_status.theme = theme
	_hint.theme = theme
	_verbose_steps = OS.is_debug_build() or _web_param("debug") == "1"
	_hud_debug_on = OS.has_feature("web") and _web_param("huddebug") == "1"
	_t0 = Time.get_ticks_msec()
	_watchdog()
	await _run()


## 输入观测（仅 ?huddebug=1）：把 Godot 真实收到的鼠标事件坐标写进 window.__stickInput，
## 与引擎算出的按钮窗口矩形对照，定位 DOM→视口的坐标换算问题。
func _input(event: InputEvent) -> void:
	if not _hud_debug_on or not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	var hover := get_viewport().gui_get_hovered_control()
	JavaScriptBridge.eval("window.__stickInput=%s;" % JSON.stringify({
		"pos": [mb.position.x, mb.position.y],
		"global": [mb.global_position.x, mb.global_position.y],
		"button": mb.button_index,
		"pressed": mb.pressed,
		"hover": str(hover.get_path()) if hover != null else "",
	}), true)


## 检查点：页面侧 __stickMapSteps 记录阶段与耗时；调试模式才写进加载页。
## Web 上脚本一旦运行时错误会静默中断协程（画面停在最后一步），
## 配合 _watchdog 的 __stickMapAlive 心跳即可区分"卡死"与"报错中断"。
func _mark(step: String) -> void:
	_step = step
	var elapsed := 0.0 if _t0 == 0 else (Time.get_ticks_msec() - _t0) / 1000.0
	_marks.append("%s %.1fs" % [step, elapsed])
	_refresh_status()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__stickMapSteps=%s;" % JSON.stringify(_marks), true)


func _refresh_status() -> void:
	_status.text = "\n".join(_marks) if _verbose_steps else _step


## 每秒心跳：主线程若被同步解码/装配阻塞，心跳会停；协程中断则心跳继续。
## 正式画面不显示耗时（文字最少化），只保阶段词。
func _watchdog() -> void:
	while is_instance_valid(_status):
		await get_tree().create_timer(1.0).timeout
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.__stickMapAlive=Math.round(performance.now());", true)
		if _loading.visible and _verbose_steps:
			_status.text = "%s\n%s · %.1fs" % [
					"\n".join(_marks), _step,
					(Time.get_ticks_msec() - _t0) / 1000.0]


func _run() -> void:
	# 先让加载页落一帧，避免大图解析期间白屏
	await get_tree().process_frame
	_mark("读取大陆数据…")
	await get_tree().process_frame
	_mark("实例化 L1…")

	var l1: CanvasLayer = L1_SCENE.instantiate()
	_mark("加入 L1…")
	l1.name = "StrategicMap"
	add_child(l1)
	_mark("实例化 L3…")
	var l3: CanvasLayer = L3_SCENE.instantiate()
	_mark("加入 L3…")
	l3.name = "StrategicMapL3"
	add_child(l3)
	_mark("实例化 L2…")
	var l2: CanvasLayer = L2_SCENE.instantiate()
	_mark("加入 L2…")
	l2.name = "StrategicMapL2"
	add_child(l2)
	_mark("取视图节点…")
	var v1: Node = l1.get_node("Content")
	var v2: Node = l2.get_node("Content")
	var v3: Node = l3.get_node("Content")

	_mark("装配三级视图…")
	var l3_data = L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	if l3_data == null or l3_data.size <= 0:
		_fail("大陆数据读取失败")
		return
	_mark("预载 L3 贴图…")
	_preload_l3_textures(l3_data)
	_mark("装配 L1…")
	v1.api.initialize(SM_BASE + "/l1_world.json", SM_BASE)
	_mark("装配 L3…")
	v3.map_renderer.set_data(l3_data)
	# 切片没有玩家位置：清掉默认 region 13 的流动描边，否则渲染器每帧重绘整张图
	v3.map_renderer.set_player_region(0)
	v3.set_l2_view(v2)
	v2.set_l1_view(v1)
	v3.set_supported_regions(PackedStringArray(SUPPORTED_REGIONS))
	# 默认政治视图（政权色是作品集主画面）；?terrain=1 切地形视图。
	# 城市层在切片里没有栅格底图，恒关。
	var political := _web_param("terrain") != "1"
	MapModeManager.set_layer_on(MapModeManager.Layer.POLITICAL, political)
	MapModeManager.set_layer_on(MapModeManager.Layer.CITY, false)

	_mark("打开 L3…")
	v3.open()
	_mark("L3 已打开")
	# 等两帧让首帧绘制与 L1 同步贴图加载落位
	await get_tree().process_frame
	await get_tree().process_frame
	_loading.visible = false
	# HUD 诊断必须在加载遮罩隐藏之后：遮罩是全屏 Control，盖住时 GUI 拾取命不中底部按钮
	await _debug_hud(v3)
	_mark("就绪")
	# Web 首屏真实就绪时刻（页面侧可直接读 performance.now，用于作品集口径）
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.__stickMapReadyMs = Math.round(performance.now());", true)
	if OS.is_debug_build():
		print("MAP_WEB_DEMO_READY l3=%d l1=%d" % [l3_data.regions.size(), l3_data.l1_tiles.size()])
	_show_hint()
	await _maybe_drill(v1, v2, v3)
	await _maybe_capture()


## 自动下钻验收：Web 读 URL 参数（?drill=region_XXX&l1=NN），原生读
## MAP_WEB_DRILL / MAP_WEB_L1 环境变量；都不设时零行为。
## 结果写 window.__stickMapDrill，供无头探测断言（不靠肉眼看截图）。
func _maybe_drill(v1: Node, v2: Node, v3: Node) -> void:
	var region := OS.get_environment("MAP_WEB_DRILL")
	if region.is_empty():
		region = _web_param("drill")
	if region.is_empty():
		return
	var label := int(OS.get_environment("MAP_WEB_L1"))
	if label <= 0:
		label = int(_web_param("l1"))
	await get_tree().create_timer(0.2).timeout
	var opened: bool = v3.open_region(region)
	await get_tree().process_frame
	var l2_ok: bool = v2.data != null and v2.data.size.x > 0
	var l1_ok := true
	if label > 0:
		await get_tree().create_timer(0.2).timeout
		# 走 L2 的公开下钻入口（会接好 back_requested 并隐藏 L2），
		# 直接调 L1.open_l1 会绕过接线，ESC 后留下空白
		l1_ok = v2.open_l1_label(label) if v2.has_method("open_l1_label") else false
		await get_tree().process_frame
	if OS.has_feature("web"):
		var l2tex: Texture2D = v2.data.terrain_texture if v2.data != null else null
		var l2img: Image = l2tex.get_image() if l2tex != null else null
		JavaScriptBridge.eval("window.__stickMapDrill=%s;" % JSON.stringify({
			"region": region, "opened": opened, "l2": l2_ok,
			"l1Label": label, "l1": l1_ok,
			"l1Base": v1.map_renderer._base_tex != null,
			"l2Tex": l2tex.get_width() if l2tex != null else 0,
			"l2Mips": l2img.has_mipmaps() if l2img != null else false,
			"l2Segs": v2.map_renderer._tile_border_segs.size(),
		}), true)
	if OS.is_debug_build():
		print("MAP_WEB_DRILL region=%s opened=%s l2=%s l1_label=%d l1=%s base=%s"
				% [region, str(opened), str(l2_ok), label, str(l1_ok),
				str(v1.map_renderer._base_tex != null)])


func _web_param(name: String) -> String:
	if not OS.has_feature("web"):
		return ""
	return str(JavaScriptBridge.eval(
			"new URLSearchParams(location.search).get(%s) ?? ''" % JSON.stringify(name), true))


## HUD 工装：在引擎内向政治按钮中心注入一次鼠标点击，验 GUI 拾取/按钮链路。
## 触发：原生 MAP_WEB_HUD_DEBUG=1；Web ?huddebug=1。结果写 window.__stickHud，
## 原生打印 HUD_DEBUG 后退出。
func _debug_hud(v3: Node) -> void:
	var native := OS.get_environment("MAP_WEB_HUD_DEBUG") == "1"
	var web := OS.has_feature("web") and _web_param("huddebug") == "1"
	if not native and not web:
		return
	_mark("HUD调试 入口")
	var zi: Control = v3.get_parent().get_node_or_null("ZoomIndicator")
	if zi == null:
		_mark("HUD调试 zi=null")
		return
	var b: Button = zi._layer_btns.get(MapModeManager.Layer.POLITICAL)
	if b == null:
		_mark("HUD调试 btn=null")
		return
	var vp := get_viewport()
	var rect := b.get_global_rect()
	var c := rect.get_center()
	var before := MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL)
	var motion := InputEventMouseMotion.new()
	motion.position = c
	motion.global_position = c
	# in_local_coords=true：按视口逻辑坐标注入；默认 false 会再经窗口→视口的拉伸变换，
	# Web 的 0.74 倍缩放会把点移到按钮外（原生 1:1 掩盖此问题）
	vp.push_input(motion, true)
	await get_tree().process_frame
	var hover_move := vp.gui_get_hovered_control()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = c
	press.global_position = c
	vp.push_input(press, true)
	await get_tree().process_frame
	var release := press.duplicate()
	release.pressed = false
	vp.push_input(release, true)
	await get_tree().process_frame
	await get_tree().process_frame
	var xf := vp.get_screen_transform()
	var win := DisplayServer.window_get_size()
	var payload := JSON.stringify({
		"before": before,
		"after": MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL),
		"zi": [zi.position.x, zi.position.y, zi.size.x, zi.size.y, zi.mouse_filter],
		"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"viewport": [vp.get_visible_rect().size.x, vp.get_visible_rect().size.y],
		"win": [win.x, win.y],
		"screen": [xf.get_scale().x, xf.get_scale().y, xf.origin.x, xf.origin.y],
		"hoverMove": str(hover_move.get_path()) if hover_move != null else "",
		"hoverEnd": str(vp.gui_get_hovered_control().get_path()) if vp.gui_get_hovered_control() != null else "",
	})
	_mark("HUD调试 完成")
	if web:
		# console.error 与全局双通道：探针能区分"eval 没跑"与"状态没变"
		JavaScriptBridge.eval("window.__stickHud=%s;console.error('HUD_DEBUG',%s);"
				% [payload, JSON.stringify(payload)], true)
	else:
		print("HUD_DEBUG ", payload)
		get_tree().quit()


## 操作提示只留"必须说明的操作后果"，播完自动收起，不长期占画面。
func _show_hint() -> void:
	_hint_layer.visible = true
	await get_tree().create_timer(6.0).timeout
	if is_instance_valid(_hint_layer):
		_hint_layer.visible = false


## L3 预载：导出包只有 .ctex，L3MapRenderer 的 FileAccess 线程读不到源 PNG。
## 这里统一走 ResourceLoader，把结果塞进数据对象，渲染器的 _ensure_* 见到字段
## 已就绪就直接跳过线程。
func _preload_l3_textures(data) -> void:
	var tex := _load_texture(L3_TERRAIN)
	# 软件 WebGL 下 2048² 无 mipmap 也会拖帧：预载时生成一份带 mipmap 的副本。
	if tex != null and OS.has_feature("web"):
		var img := tex.get_image()
		if img != null:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	data.terrain_texture = tex
	# 8192² 的 hover 索引图 / 城市预览图 / 政治 ID mask 一律不预载：
	# 每张 268MB 级 CPU 图，Web 软件 GL 上传一张就要几分钟；政治层改走
	# l3_political_mesh.bin 矢量填充（gzip 4MB），渲染器见 image 为 null 也不起线程。
	data.city_preview_texture = null
	data.l1_index_image = null
	data.political_id_image = null


func _load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		push_warning("[MapWebDemo] 贴图缺失: " + path)
		return null
	return ResourceLoader.load(path, "Texture2D") as Texture2D


## 带窗出图工装：设 MAP_WEB_SHOT=<绝对 png 路径> 时等两秒抓一张后退出
## （经 tools/dev/shot.sh 跑在不可见桌面上；Web 构建本身不设此环境变量）。
## MAP_WEB_SHOT_CLEAN=1 时先藏掉操作类 UI，只留地图本体（作品集启动页海报用）。
func _maybe_capture() -> void:
	var path := OS.get_environment("MAP_WEB_SHOT")
	if path.is_empty():
		return
	if OS.get_environment("MAP_WEB_SHOT_CLEAN") == "1":
		_hint_layer.visible = false
		var l3: Node = get_node_or_null("StrategicMapL3")
		if l3 != null:
			for child in l3.get_children():
				if child is CanvasItem and String(child.name) in [
						"ZoomIndicator", "GranularityIndicator", "MapTitleBar"]:
					(child as CanvasItem).visible = false
	await get_tree().create_timer(2.0).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var err := img.save_png(path)
	print("MAP_WEB_SHOT_SAVED err=%d path=%s" % [err, path])
	get_tree().quit()


func _fail(reason: String) -> void:
	_loading.visible = true
	_mark(reason)
	push_error("[MapWebDemo] " + reason)
