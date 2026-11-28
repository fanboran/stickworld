extends Node
## 世界地图「反复操作」显存 / 节点探针（tests/dev 工装）：照生产装配把 L1 / L2 / L3 三个战略图
## 场景各实例化一次常驻（之后开合只切可见性），循环做同一种反复操作，每轮末采样进程常驻内存 /
## 渲染显存 / 纹理显存 / 节点数 / 孤儿节点数，末行给判定——回答「开合视图、切层、下钻返回、缩放
## 会不会每做一次漏一点」。定住相机不操作的稳态归 world_culture_memprobe.gd 管，本探针只管反复操作。
##
## 用法（须真实渲染——哑渲染没有显存可量；一律经启动器跑在不可见桌面上）：
##   PROBE_CYCLE=l3toggle bash tools/dev/shot.sh --timeout 900 res://tests/dev/world_map_cycle_probe.tscn
##   五场景连跑 + 出图：bash tools/dev/world_map_cycle_probe.sh
## 环境变量门控：
##   PROBE_CYCLE  = l3toggle | political | drill | l1 | zoom（默认 l3toggle），一轮 20 帧：
##       l3toggle  L3 open() → 10 帧 → close() → 10 帧
##       political L3 常开，每 10 帧切一次政治层（一轮切两次，采样落在同一开关态）
##       drill     L3 常开，open_region("region_001") → 10 帧 → show_l3() → open_region("region_002")
##                 → 10 帧 → show_l3()（两个地区交替，每轮都重新加载）
##       l1        L3 会话内开在 region_001；L1 open_l1(<该地区第一个地块的 L1 label>) → 10 帧 →
##                 ESC 语义返回（L1.handle_escape 发 back_requested，L2 回显）→ 10 帧
##       zoom      L3 常开，每 10 帧在相机最小 / 最大缩放之间来回（以地图中心为锚）
##     每轮操作做完先等在途的异步贴图解码落定（上限 600 帧，见 _drain）再采样：l1 每轮换包都重排
##     建成区贴图，不等的话读数随解码线程时序上下跳，首末样本各落一档就是假 GROWING。
##   PROBE_N      = 轮数（默认 40）
##   PROBE_WARMUP = 预热轮数：前几轮含一次性装载，不计入判定（默认 3）
##   PROBE_LEAK   = nodes | tree | tex：自检钩子——每轮故意泄漏 3 个孤儿节点 / 3 个挂在探针下的在树节点 /
##                  一张 1024² 贴图（4MB 显存）。三者分别只被 orphans / nodes / vram 抓到（nodes 计数器
##                  只数在树节点，孤儿节点不进它），判定必须翻成 GROWING——证明三条判据真的会报；
##                  默认空 = 不泄漏
##   PROBE_SHOT_DIR = 非空时首轮（预热轮）在各视图露面的节点各截一张整屏到该目录，
##                  文件 <场景>_<节点>.png——自证探针真在渲染地图、给旁证留现场；默认空 = 不截。
##                  截图读回留一次性约 3MB（显存与常驻内存各一点），落在预热轮，不进判定
## 判定（只看计入轮次）：预热后 vram 涨幅 < 4 MB 且 nodes 末轮与预热后相差 ≤ 5 且 orphans 最大值 = 0
##   → FLAT，否则 GROWING（另起 CYCLE_WHY 行点名超限的计数器与每轮涨幅）。
## 输出：CYCLE_RUN（起跑头）→ 每轮一行 CYCLE（i / static / vram / tex / nodes / orphans，MB 保留一位
##   小数；预热轮行尾带 warmup=1）→ 末行 CYCLE_SUMMARY。斜率 = 计入轮次的最小二乘拟合（每轮）。
## 退出码：0 = FLAT，1 = GROWING，2 = 场景名不合法 / 目标地块打不开。

const SM_BASE := "res://config/strategic_map"
const SCENARIOS: Array[String] = ["l3toggle", "political", "drill", "l1", "zoom"]

## 判定容差（只看计入轮次，即预热之后）
const VRAM_TOL_MB := 4.0
const NODES_TOL := 5

## 一轮里两段等待各几帧
const STEP_FRAMES := 10
## 风格化底图后台加载的等待上限（帧）
const STYLE_WAIT_FRAMES := 600
## 采样前等在途异步贴图解码落定的上限（帧）
const DRAIN_FRAMES := 600

## 自检钩子的泄漏量：每轮 3 个节点（孤儿 / 在树二选一）/ 一张 1024² RGBA8 贴图（4 MB 显存）
const LEAK_NODES := 3
const LEAK_TEX := 1024

const MB := 1048576.0

const _L1_SCENE := preload("res://modules/world_map/scenes/strategic_map.tscn")
const _L3_SCENE := preload("res://modules/world_map/scenes/strategic_map_l3.tscn")
const _L2_SCENE := preload("res://modules/world_map/scenes/strategic_map_l2.tscn")

var _l1_content: StrategicMapController = null
var _l3_content: L3MapController = null
var _l2_content: L2MapController = null

## l1 场景下钻的目标：region_001 第一个地块的 L1 全局 label
var _l1_label: int = 0
## 自检钩子（PROBE_LEAK）：空串 = 不泄漏
var _leak: String = ""
## 故意泄漏的东西放这里持住不放（随探针节点销毁；只为让判定翻成 GROWING）
var _leaked: Array = []
## 目标地块打不开：本轮作废、不出判定行，退出码 2
var _failed: bool = false
## 当前场景名（截图文件名用）
var _scenario: String = ""
## 截图目录（PROBE_SHOT_DIR）：空 = 不截
var _shot_dir: String = ""


func _ready() -> void:
	var scenario := _env("PROBE_CYCLE", "l3toggle")
	if not SCENARIOS.has(scenario):
		push_error("[cycle_probe] 未知 PROBE_CYCLE=%s（可选：%s）" % [
				scenario, ", ".join(PackedStringArray(SCENARIOS))])
		get_tree().quit(2)
		return
	_scenario = scenario
	_shot_dir = _env("PROBE_SHOT_DIR", "")
	if not _shot_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(_shot_dir)
	var n := maxi(2, _env_int("PROBE_N", 40))
	var warmup := clampi(_env_int("PROBE_WARMUP", 3), 0, n - 1)
	_leak = _env("PROBE_LEAK", "")
	var vp := get_viewport().get_visible_rect().size
	print("CYCLE_RUN cycle=%s n=%d warmup=%d leak=%s driver=%s size=%dx%d" % [
			scenario, n, warmup, _leak if not _leak.is_empty() else "none",
			RenderingServer.get_current_rendering_driver_name(), int(vp.x), int(vp.y)])
	_assemble()
	await _settle()
	await _enter(scenario)
	var samples: Array[Dictionary] = []
	for i in n:
		await _round(scenario, i)
		if _failed:
			get_tree().quit(2)
			return
		await _drain()
		_leak_now()
		var s := _sample()
		samples.append(s)
		print("CYCLE %s i=%d static=%.1f vram=%.1f tex=%.1f nodes=%d orphans=%d%s" % [
				scenario, i, s.static / MB, s.vram / MB, s.tex / MB, s.nodes, s.orphans,
				" warmup=1" if i < warmup else ""])
	_summary(scenario, samples, warmup)


## 照生产装配（modules/world/scripts/setup/system_setup_strategic_map.gd 的 _setup_l1_strategic_map /
## _setup_l3_strategic_map，顺序一致）：L1 + Api.initialize → L3 set_data → L2 → L3.set_l2_view /
## L2.set_l1_view。不经过 world 宿主：没有场景图，也没有装配方对视图互斥 / 场景图输入暂停的记账。
func _assemble() -> void:
	var l1: CanvasLayer = _L1_SCENE.instantiate()
	l1.name = "StrategicMap"
	add_child(l1)
	_l1_content = l1.get_node("Content") as StrategicMapController
	_l1_content.api.initialize(SM_BASE + "/l1_world.json", SM_BASE)
	var l3: CanvasLayer = _L3_SCENE.instantiate()
	l3.name = "StrategicMapL3"
	add_child(l3)
	_l3_content = l3.get_node("Content") as L3MapController
	_l3_content.map_renderer.set_data(L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE))
	var l2: CanvasLayer = _L2_SCENE.instantiate()
	l2.name = "StrategicMapL2"
	add_child(l2)
	_l2_content = l2.get_node("Content") as L2MapController
	_l3_content.set_l2_view(_l2_content)
	_l2_content.set_l1_view(_l1_content)


## 等风格化底图出结局（后台线程加载，三视图共用）再等几帧让就绪回调落位
func _settle() -> void:
	for i in STYLE_WAIT_FRAMES:
		WorldStyle.poll()
		if WorldStyle.state() == WorldStyle.State.READY or WorldStyle.state() == WorldStyle.State.FAILED:
			break
		await get_tree().process_frame
	await _frames(STEP_FRAMES)
	print("CYCLE_STYLE state=%s" % WorldStyle.state())


## 进场景：l3toggle 每轮自己开合，其余场景开一次 L3（l1 再下钻到 region_001，停在 L2）
func _enter(scenario: String) -> void:
	if scenario != "l3toggle":
		_l3_content.open()
	if scenario == "l1":
		_l3_content.open_region("region_001")
		# 生产里 L2 → L1 只经点击路径（L2._handle_l1_click），那条路径里把 L1 的 back_requested
		# 接到 L2._on_l1_back；探针直接调 open_l1，照它接同一条，否则 ESC 返回后 L2 不回显
		if not _l1_content.back_requested.is_connected(_l2_content._on_l1_back):
			_l1_content.back_requested.connect(_l2_content._on_l1_back)
		_l1_label = int((_l2_content.data.tiles[0] as Dictionary).get("global_l1_label", 0))
	await _frames(STEP_FRAMES)


## 一轮反复操作（两段各等 STEP_FRAMES 帧）；首轮在视图露面处各截一张（PROBE_SHOT_DIR 非空时）
func _round(scenario: String, i: int) -> void:
	match scenario:
		"l3toggle":
			_l3_content.open()
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("open")
			_l3_content.close()
			await _frames(STEP_FRAMES)
		"political":
			MapModeManager.toggle_layer(MapModeManager.Layer.POLITICAL)
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("political_off")
			MapModeManager.toggle_layer(MapModeManager.Layer.POLITICAL)
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("political_on")
		"drill":
			_l3_content.open_region("region_001")
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("region_001")
			var fill_a := _fill_ids()
			_l3_content.show_l3()
			_l3_content.open_region("region_002")
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("region_002")
				# 换地区后政权 fill 网格有没有整套重建——没重建的话 drill 量不到「重建 fill」这条路径
				print("CYCLE_NOTE drill 换到 region_002 后政权 fill 网格：%s" % (
						"仍是 region_001 的那套（未重建）" if _fill_ids() == fill_a else "已换成 region_002 的"))
			_l3_content.show_l3()
		"l1":
			if not _l1_content.open_l1(_l1_label):
				push_error("[cycle_probe] open_l1(%d) 失败" % _l1_label)
				_failed = true
				return
			_l2_content.set_view_visible(false)   # 生产点击路径开 L1 后同帧隐藏 L2
			if i == 0:
				print("CYCLE_NOTE l1 请求地块=%d 打开后当前L1=%d" % [
						_l1_label, _l1_content.api.get_current_l1_label()])
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("open")
			_l1_content.handle_escape()
			await _frames(STEP_FRAMES)
		"zoom":
			_zoom_to(_l3_content.map_camera.max_zoom)
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("zoom_max")
			_zoom_to(_l3_content.map_camera.min_zoom)
			await _frames(STEP_FRAMES)
			if i == 0:
				await _shot("zoom_min")


## 首轮截图点：等本帧画完再整屏读回，存 <PROBE_SHOT_DIR>/<场景>_<节点>.png 并打一行路径
## （读回要走 GPU → CPU，只在首轮做，不进计入轮次的时序）
func _shot(tag: String) -> void:
	if _shot_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var path := "%s/%s_%s.png" % [_shot_dir, _scenario, tag]
	var err := get_viewport().get_texture().get_image().save_png(path)
	print("CYCLE_SHOT %s %s" % [ProjectSettings.globalize_path(path), error_string(err)])


## 缩放到 z 并以地图中心为锚（玩家在图中央滚轮放大看到的画面；只改缩放不改偏移会被限位推到
## 左上角海面）。缩回 min_zoom 时的偏移与 L3.open() 的初始视角同式，每轮末回到同一视角。
func _zoom_to(z: float) -> void:
	var cam: MapCamera = _l3_content.map_camera
	var center := Vector2.ONE * (float(_l3_content.map_renderer.get_data().size) * 0.5)
	cam.set_zoom(z)
	cam.set_offset(get_viewport().get_visible_rect().size * 0.5 - center * z)


## 采样前等在途的异步贴图解码落定：L1 每次换包都把三档建成区贴图（本包 + 邻包）重新排队解码，
## 不等的话读数取决于采样那一刻解码线程走到哪——实测显存在 551~561MB 之间跳、常驻内存偶发高
## 8.7MB，首末样本各落一档就是假 GROWING。等到线程空闲且队列清空再采样（之后逐轮逐位相同）；
## 上限 DRAIN_FRAMES 帧，到点照采（邻包只在视图可见时分帧装载，视图隐藏后队列不再增长，等得完）。
func _drain() -> void:
	var r: MapRenderer = _l1_content.map_renderer
	for i in DRAIN_FRAMES:
		if r._tex_thread == null and r._load_queue.is_empty():
			break
		await get_tree().process_frame
	await _frames(2)


## L2 渲染器当前政权 fill 网格的实例 id 列表（drill 场景换地区前后比对用）
func _fill_ids() -> Array:
	var out: Array = []
	for m in _l2_content.map_renderer._political_fill_meshes:
		out.append((m as Resource).get_instance_id())
	return out


## 自检钩子（PROBE_LEAK）：每轮故意泄漏，判定必须翻成 GROWING。
## nodes = 无父无主的孤儿节点（只有 orphans 涨）；tree = 挂在探针下的在树节点（只有 nodes 涨）；
## tex = 一张 4MB 贴图（只有 vram / tex 涨）
func _leak_now() -> void:
	match _leak:
		"nodes":
			for i in LEAK_NODES:
				_leaked.append(Node.new())
		"tree":
			for i in LEAK_NODES:
				var n := Node.new()
				add_child(n)
				_leaked.append(n)
		"tex":
			var img := Image.create(LEAK_TEX, LEAK_TEX, false, Image.FORMAT_RGBA8)
			_leaked.append(ImageTexture.create_from_image(img))


## 一轮末采样（MB 换算在打印处；nodes / orphans 为个数）
func _sample() -> Dictionary:
	return {
		"static": Performance.get_monitor(Performance.MEMORY_STATIC),
		"vram": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED),
		"tex": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
	}


## 末行判定（只看计入轮次）：vram 预热后→末轮涨幅 < VRAM_TOL_MB、nodes 末轮 − 预热后的绝对值
## ≤ NODES_TOL、orphans 最大值 = 0，三条全过才是 FLAT
func _summary(scenario: String, samples: Array[Dictionary], warmup: int) -> void:
	var counted := samples.slice(warmup)
	var first: Dictionary = counted[0]
	var last: Dictionary = counted[counted.size() - 1]
	var dv := (float(last.vram) - float(first.vram)) / MB
	var ds := (float(last.static) - float(first.static)) / MB
	var dn := int(last.nodes) - int(first.nodes)
	var orphans_max := 0
	for s in counted:
		orphans_max = maxi(orphans_max, int(s.orphans))
	var kv := _slope(counted, "vram") / MB
	var ks := _slope(counted, "static") / MB
	var kt := _slope(counted, "tex") / MB
	var kn := _slope(counted, "nodes")
	var verdict := "FLAT"
	if dv >= VRAM_TOL_MB or absi(dn) > NODES_TOL or orphans_max != 0:
		verdict = "GROWING"
	print("CYCLE_SUMMARY %s vram %.1f→%.1f (%+.1fMB, %+.3fMB/轮) static %.1f→%.1f (%+.1fMB, %+.3fMB/轮) "
			% [scenario, float(first.vram) / MB, float(last.vram) / MB, dv, kv,
			float(first.static) / MB, float(last.static) / MB, ds, ks]
			+ "nodes %d→%d orphans %d 判定=%s" % [
			int(first.nodes), int(last.nodes), orphans_max, verdict])
	if verdict == "GROWING":
		var why: Array[String] = []
		if dv >= VRAM_TOL_MB:
			why.append("vram 预热后→末轮 %+.1fMB（容差 %.0fMB）斜率 %+.3fMB/轮，其中 tex 斜率 %+.3fMB/轮"
					% [dv, VRAM_TOL_MB, kv, kt])
		if absi(dn) > NODES_TOL:
			why.append("nodes 末轮−预热后 %+d（容差 %d）斜率 %+.2f/轮" % [dn, NODES_TOL, kn])
		if orphans_max != 0:
			why.append("orphans 最大值 %d（容差 0）" % orphans_max)
		print("CYCLE_WHY %s 判定=GROWING 超限计数器：%s；static 斜率 %+.3fMB/轮" % [
				scenario, "；".join(why), ks])
	get_tree().quit(0 if verdict == "FLAT" else 1)


## 最小二乘斜率（每轮）：samples 等距（一轮一点），key 列的拟合增量
static func _slope(samples: Array, key: String) -> float:
	var n := samples.size()
	if n < 2:
		return 0.0
	var mx := (n - 1) * 0.5
	var my := 0.0
	for s in samples:
		my += float(s[key])
	my /= n
	var num := 0.0
	var den := 0.0
	for i in n:
		num += (i - mx) * (float(samples[i][key]) - my)
		den += (i - mx) * (i - mx)
	return num / den


func _frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _env(key: String, def: String) -> String:
	var v := OS.get_environment(key)
	return v if not v.is_empty() else def


func _env_int(key: String, def: int) -> int:
	var v := _env(key, "")
	return int(v) if v.is_valid_int() else def
