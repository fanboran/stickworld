extends Node2D
## hd2d_clouds.gd —— HD-2D 漂移云牌组件（hd2d_world 职责拆分）。
##
## 职责：2D 手绘云（SketchCloud）逐朵烘贴图 → 云池（异步烘制，每朵独立 seed 多局一致）、
## 风驱漂移 + 出带回绕（自带 _process 逐帧驱动）、昼夜着色、与远景解碰（云底离云正下方
## 的天际线留净空，带位跟着屏幕顶沿走，见 screen_slot）。
##
## 云是**画布件，不是场景件**：挂在本节点（门面下的默认画布，不是 CanvasLayer）上的
## Sprite2D，逐帧把世界锚点投到屏幕。为什么不用 Sprite3D：远焦 DOF 按深度缓冲定模糊量，
## 不写深度的透明件吃的是身后那层（天幕，无穷远）的模糊档——云挂多近都会被糊成一团
## （实测把云挪到近焦深度照样糊）。画在画布上不吃 DOF，手绘云的边是实的；默认画布排在
## 整幅 3D 场景之上、所有 CanvasLayer（后处理 / HUD）之下——云永远盖在远景上、永远不进
## UI；小地图烘焙视口有自己的画布，云天然不进照片底图。
## **节点即容器**：本节点挂到门面后命名 CLOUD_ROOT_NAME（"Clouds"）。
##
## 约定：w = 宿主门面（hd2d_world）回引，place(world) 时注入；组件间经 w 互访
## 成员属模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

## 漂移云牌（创始人 2026-09-15：2D 地图的手绘云加进新天空）——sketch_cloud
## 程序化画风烘成贴图；风驱漂移+出带回绕（SkyDecor 云同语义）。
## 组件脚本经 UIAPI 契约取（不跨模块 preload ui_global 内部路径，audit_deps 口径）
const SKETCH_CLOUD: GDScript = preload("res://modules/ui_global/api.gd").SKETCH_CLOUD

## 宿主门面（hd2d_world）回引：place(world) 时注入。禁循环 preload（门面 preload
## 本文件），故不标类型。
var w: Node3D = null
const Hd2dFarField := preload("res://modules/hd2d/scripts/depth/hd2d_far_field.gd")

## 云贴图 1px 的世界尺寸（格）：云图源 = 旧 2D 画布 px（32px/格口径），换轨 ×0.75
const TEXEL := 0.75 / 32.0
## 云的世界锚点深度（z，格）：只用来把屏幕高换算成世界 y——云是画布件，深度不参与
## 排序，锚点钉在墙后远场的深度上即可
const ANCHOR_Z := -58.0

## 云在天空里的档位（0 = 贴着净空线，1 = 云顶贴屏幕顶沿）：天空 = [云底净空线, 屏幕顶沿]。
## 小云（scale 0.7，远档）高、大云（1.3）低，再 ±SLOT_JITTER 抖动。
## 天空不够高（正式默认缩放 1.0 下林梢离顶沿只剩两三格）时净空收到下限、云贴着净空线，
## 云顶自己从顶沿出屏；拉远后同一条规则把云送回天空上部——带位不写死成绝对屏幕高，
## 否则换一档缩放云带就整条出屏
const SLOT_SMALL := 0.82
const SLOT_LARGE := 0.38
const SLOT_JITTER := 0.10
## 一笔天际线账都没有时（没有远景件），假定天空有这段高（格），云带按档位落在顶沿之下
const SKY_FALLBACK := 10.0
## 云底离天际线的净空（格）：云是天上的东西，不许埋进墙后的林梢 / 山脊里
## （创始人 2026-12-05：树和云朵撞上了）。天空够高时留满 CLEAR；天空窄时按天空高的
## CLEAR_RATIO 收，但不低于 CLEAR_MIN
const CLEAR := 2.0
const CLEAR_MIN := 0.5
const CLEAR_RATIO := 0.3


## 一朵云的屏幕高（格；视平面竖轴，见 depth/hd2d_far_field.screen_y）。floor_s = 天际线
## （云正下方，−INF = 没有天际线账）、top_s = 屏幕顶沿的屏幕高；bot / top_off = 可见云身
## 底 / 顶到 sprite 中心的距离（格，贴图留白不算）。云心落在 [净空线 + bot, top_s − top_off]
## 这段天空的 slot 处（下限 = 云底贴净空线，上限 = 整朵在屏内）；下限够不到上限（天空太窄、
## 或塔尖顶到顶沿）时取下限——云顶自然出屏，云底永远不压远景
static func screen_slot(floor_s: float, top_s: float, bot: float, top_off: float, slot: float) -> float:
	var base: float = top_s - SKY_FALLBACK if is_inf(floor_s) else floor_s
	var clear: float = clampf((top_s - base) * CLEAR_RATIO, CLEAR_MIN, CLEAR)
	var lo: float = base + clear + bot
	var hi: float = top_s - top_off
	if lo >= hi:
		return lo
	return lerpf(lo, hi, clampf(slot, 0.0, 1.0))


## 云池 [{node, pos, scale_f, bot, top, slot, p}]（pos = 世界锚点 Vector3，只用 x；bot / top =
## 可见云身底 / 顶到 sprite 中心的距离，格；slot = 天空档位；p = 风驱系数）
var _clouds: Array = []
var _wind_t := 0.0
var _wind := 0.0


## 云池搭建（门面 _build_world 调）：逐朵 await 烘贴图——headless 下 frame_post_draw
## 永不发射，协程悬置于首朵，渲染环境才出云
func place(world: Node3D) -> void:
	w = world
	var rng := RandomNumberGenerator.new()
	rng.seed = 20260915
	for i in w.CLOUD_POOL:
		var scale_f: float = rng.randf_range(0.7, 1.3)
		var tex: Texture2D = await _bake_cloud_texture([5, 5, 5, 4][i % 4], scale_f, i)
		if tex == null:
			continue
		var sp := Sprite2D.new()
		sp.name = "Cloud%d" % i
		sp.texture = tex
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(sp)
		var x: float = rng.randf_range(-60.0, 60.0)
		var jitter: float = rng.randf_range(-1.5, 1.5)
		# 天空档位：小云（远档）高、大云低（竖向位置每帧在 _layout 里按当前取景算）
		var slot: float = lerpf(SLOT_LARGE, SLOT_SMALL, (1.3 - scale_f) / 0.6) + jitter * SLOT_JITTER / 1.5
		# 可见云身到 sprite 中心的距离：云图源高 box_h（px），在烘制视口里比中心高 0.18·box_h、
		# 上下各留 24px 透明边（见 _bake_cloud_texture）——云底在下 0.68·box_h、云顶在上 0.32·box_h
		var box_h: float = 83.0 * scale_f * 1.35
		_clouds.append({"node": sp, "scale_f": scale_f,
				"pos": Vector3(x, 0.0, ANCHOR_Z),
				"bot": box_h * 0.68 * TEXEL, "top": box_h * 0.32 * TEXEL, "slot": slot,
				"p": lerpf(0.05, 0.22, (scale_f - 0.7) / 0.6)})
	_apply_cloud_light(w._last_light_mode)
	_layout()


func _process(delta: float) -> void:
	_drift_clouds(delta)
	_layout()


## 单朵云烘贴图：透明底 SubViewport + 冻结的 SketchCloud 渲一帧
func _bake_cloud_texture(style_i: int, scale_f: float, seed_i: int) -> Texture2D:
	var size := Vector2(200.0, 83.0) * scale_f * 1.35   # 2D 云同款尺寸档
	var vp := SubViewport.new()
	vp.size = Vector2i(int(size.x) + 48, int(size.y) + 48)
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	w.add_child(vp)
	var cloud: Node2D = SKETCH_CLOUD.new()
	cloud.set("style", style_i)
	cloud.set("cloud_size", size)
	vp.add_child(cloud)
	cloud.position = Vector2(vp.size) * 0.5 + Vector2(0.0, size.y * 0.18)
	cloud.set("_seed", 1000 + seed_i * 7)
	cloud.set("_base_seed", 1000 + seed_i * 7)
	cloud.set("_edge_seed", 2000 + seed_i * 7)
	cloud.process_mode = Node.PROCESS_MODE_DISABLED   # 冻结重掷节拍，烘静态一帧
	for j in 2:
		await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	var tex := ImageTexture.create_from_image(img)
	vp.queue_free()
	return tex


## 天气压云因子（0 晴~1 重雨）：雨天云牌不能还是亮白，向铅灰蓝收
var _weather_factor: float = 0.0


## 雨层（hd2d_rain.gd）按视觉雨强逐帧推送；无雨层时不调（恒 0 = 晴天）
func set_weather_factor(f: float) -> void:
	var clamped := clampf(f, 0.0, 1.0)
	if is_equal_approx(clamped, _weather_factor):
		return
	_weather_factor = clamped
	_apply_cloud_light(w._last_light_mode if w != null else "day")


## 云牌昼夜着色（昼白 / 夜暗蓝——2D SkyDecor 云同语义；门面 _apply_light 调）。
## 再叠天气因子：白→铅灰、暗蓝→更暗的灰蓝，alpha 略收（阴雨云压得低而浊）。
func _apply_cloud_light(mode: String) -> void:
	var base := Color(1.0, 1.0, 1.0, 0.92) if mode == "day" else Color(0.40, 0.48, 0.72, 0.55)
	var rain_col := Color(0.56, 0.60, 0.67, 0.90) if mode == "day" else Color(0.27, 0.31, 0.38, 0.50)
	var m := base.lerp(rain_col, _weather_factor * 0.9)
	for c: Dictionary in _clouds:
		var n: Sprite2D = c["node"]
		if n != null and is_instance_valid(n):
			n.modulate = m


## 云漂移（SkyDecor 云池同机制简化版）：风驱世界 x + 出带回绕（绕相机 ±70 格）
func _drift_clouds(delta: float) -> void:
	if _clouds.is_empty():
		return
	_wind_t += delta
	_wind = sin(_wind_t * 0.05) * 0.6
	var cam_x: float = w._cam.position.x if w._cam != null else 0.0
	for c: Dictionary in _clouds:
		var p: Vector3 = c["pos"]
		p.x += _wind * 9.0 * float(c["p"]) * delta * 60.0 / 32.0
		if p.x > cam_x + 70.0:
			p.x -= 140.0
		elif p.x < cam_x - 70.0:
			p.x += 140.0
		c["pos"] = p


## 把云摆到画布上：云跟着镜头平移 / 缩放钉在世界里（正交 KEEP_WIDTH，可视宽 = cam.size 格
## → 每格画布像素 = 视宽 / cam.size；云贴图的格尺寸走 TEXEL）。竖向每帧按当前取景算：
## 屏幕高 ↔ 画布 y 是线性换算，在云锚点深度上探两个屏幕高即得；顶沿（y = 0）对应的
## 屏幕高就是 top_s，天际线取云正下方的（cards/hd2d_far_cards.skyline_top_at）
func _layout() -> void:
	if _clouds.is_empty() or w._cam == null:
		return
	var cam: Camera3D = w._cam
	var vp: Vector2 = w.get_viewport().get_visible_rect().size
	var k: float = vp.x / maxf(cam.size, 0.001) * TEXEL
	var tilt: float = float(w.TILT_DEG)
	var y0: float = cam.unproject_position(
			Vector3(0.0, Hd2dFarField.world_y(ANCHOR_Z, 0.0, tilt), ANCHOR_Z)).y
	var y10: float = cam.unproject_position(
			Vector3(0.0, Hd2dFarField.world_y(ANCHOR_Z, 10.0, tilt), ANCHOR_Z)).y
	var px_per_s: float = (y0 - y10) / 10.0
	if absf(px_per_s) < 0.0001:
		return
	var top_s: float = y0 / px_per_s
	var fc: RefCounted = w.far_cards
	for c: Dictionary in _clouds:
		var n: Sprite2D = c["node"]
		var x: float = (c["pos"] as Vector3).x
		var floor_s: float = fc.skyline_top_at(x) if fc != null else -INF
		var s: float = screen_slot(floor_s, top_s, float(c["bot"]), float(c["top"]), float(c["slot"]))
		n.position = Vector2(cam.unproject_position(Vector3(x, 0.0, ANCHOR_Z)).x, y0 - s * px_per_s)
		n.scale = Vector2(k, k)
