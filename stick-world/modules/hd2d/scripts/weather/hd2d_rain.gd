extends CanvasLayer
## hd2d_rain.gd —— HD-2D 天气雨层组件（hd2d_world 职责拆分）。
##
## 程序化 2D 雨丝层（CanvasItem _draw 逐帧线段，无贴图、无粒子系统）：
##   · 远/近两档视差雨丝（近档粗快亮、远档细慢淡），相机横移时两档按不同系数
##     偏移出层次；风摆用慢正弦给整体斜角一个呼吸；
##   · 强度 0~1 连续可调（轻/中/重档由 EnvironmentSystem.INTENSITY_PRESETS 映射），
##     雨丝激活数/长度/透明度随强度插值；
##   · 阴天压暗底色随强度淡入，夜档自动收量（世界已暗，再压会糊成一团黑）；
##   · 状态源两路：树里有 "environment_system" 组节点时逐帧轮询其天气态
##     （正式链路：EnvironmentSystem 跨场景保持，主街/战场同一状态）；
##     无组节点（独立渲染/shots 工装/测试）时可经 set_weather 直驱。
##
## 摆放：layer = 0.45 —— 世界默认画布之上、后处理分级（0.5，雨吃到分级）之下、
## UIROOT（1）之下（同 post_process_layer 的摆放口径）。
##
## 开销预算：重档两池合计 ≈400 条 draw_line、每帧一次 queue_redraw，纯 2D 线段
## 无贴图采样，目标 <1ms（实测量级 0.2~0.3ms）。
##
## 约定：w = 宿主门面（hd2d_world）回引，_ready 时注入；组件间经 w 互访成员属
## 模块内部自由域，模块对外契约仍只有 modules/hd2d/api.gd 的 duck 面。

## 手动驱动补间速率（强度 0↔1 淡入淡出，每秒强度变化）：视觉雨比雨声（2s）略快，
## 转晴时先闻天光再收残雨，层次不脱节
const FADE_RATE := 0.9

## 雨丝池规模（重档激活上限；轻档只激活前若干条）：
## 近池粗快亮、远池细慢淡——两池独立固定 seed，多局一致
const NEAR_POOL := 240
const FAR_POOL := 160
## 强度 → 激活数下限（轻雨也有稀疏雨丝可读）
const NEAR_MIN := 30
const FAR_MIN := 20
## 斜角（dx/dy）：雨受风微斜；风摆幅度叠加在斜角上（慢正弦呼吸）
const SLANT := -0.20
const SLANT_SWAY := 0.06
## 相机横移视差系数（近档跟随感强、远档弱——屏幕空间雨的两档纵深线索）
const PARALLAX_NEAR := 0.55
const PARALLAX_FAR := 0.25
## 雨天天幕色（昼/夜两档，随强度与基础天幕色插值——雨来天转阴）
const RAIN_SKY_DAY := Color(0.28, 0.31, 0.37)
const RAIN_SKY_NIGHT := Color(0.07, 0.08, 0.11)
## 环境系统组轮询周期（s）：天气是慢变量，0.5s 轮询足够
const ENV_POLL_S := 0.5

## 宿主门面（hd2d_world）回引（_ready 注入；禁循环 preload 不标类型）
var w: Node3D = null

## 雨丝画布（本组件唯一子节点；_draw 全部在这里——CanvasLayer 不是 CanvasItem，
## 画不动，经内嵌类 RainCanvas 代理回 _paint）
var _canvas: Control = null
## 目标强度（轮询/手动驱动写入）与平滑值（FADE_RATE 补间）
var _target := 0.0
var _vis := 0.0
## 组轮询计时与环境系统引用缓存（引用失效时重查）
var _poll_acc := 0.0
var _env: Node = null
## 环境后处理层引用缓存（set_weather_factor 推送目标；失效重查）
var _post: Node = null
## 相机横移视差：上一帧相机 x（格）与两档累计偏移（px，画布内按视宽回绕）
var _prev_cam_x := 0.0
var _shift_near := 0.0
var _shift_far := 0.0
## 风摆相位
var _wind_t := 0.0

## 雨丝池：位置存归一化坐标（0~1，随视口尺寸换算，免 resize 重建），
## speed/len 为随机系数档（逐条固定，激活序即数组序——固定 seed 多局一致）
var _near: Array = []
var _far: Array = []


## 雨丝画布内嵌类：_draw 读组件（outer）的落雨状态画帧——CanvasLayer 不是
## CanvasItem 画不动，draw_line/draw_rect 必须落在这个 Control 上
class RainCanvas extends Control:
	var outer: CanvasLayer = null

	func _draw() -> void:
		if outer == null or outer._vis <= 0.005:
			return
		var vp := get_viewport_rect().size
		var night: bool = outer.w._last_light_mode == "night"
		# 阴天压暗底色：白天随强度淡入；夜档收 3 成（世界已暗，防糊黑）
		var mood_a: float = (0.06 if night else 0.18) * outer._vis
		if mood_a > 0.003:
			draw_rect(Rect2(Vector2.ZERO, vp), Color(0.32, 0.38, 0.50, mood_a), true)
		var slant: float = outer.SLANT + sin(outer._wind_t * 0.55) * outer.SLANT_SWAY
		# 夜档雨丝降透明度保可读（暗底上细白丝反而更亮，压量即可）
		var global_a: float = outer._vis * (0.62 if night else 1.0)
		_draw_pool(outer._far, outer.FAR_MIN, outer.FAR_POOL, outer._shift_far, slant,
				vp, global_a * 0.55, Color(0.74, 0.82, 0.96), 1.0, 16.0)
		_draw_pool(outer._near, outer.NEAR_MIN, outer.NEAR_POOL, outer._shift_near, slant,
				vp, global_a, Color(0.80, 0.88, 1.0), 1.6, 30.0)

	## 画一档雨丝：只画激活数内的条目（激活数随强度在 min~pool 间插值）；
	## 长度随强度微涨（重雨更急更长），抗锯齿开细丝顺滑
	func _draw_pool(pool: Array, n_min: int, n_max: int, shift: float, slant: float,
			vp: Vector2, alpha: float, col: Color, width: float, base_len: float) -> void:
		if alpha <= 0.01:
			return
		var active := int(lerpf(float(n_min), float(n_max), outer._vis))
		var len_k: float = 0.8 + 0.5 * outer._vis
		for i in active:
			var s: Dictionary = pool[i]
			var p: Vector2 = s["pos"]
			var x: float = fposmod(p.x * vp.x + shift, vp.x)
			var y: float = p.y * vp.y - 0.03 * vp.y
			var ln: float = base_len * s["len"] * len_k
			draw_line(Vector2(x, y), Vector2(x + slant * ln, y + ln),
					Color(col.r, col.g, col.b, alpha), width, true)


func _ready() -> void:
	layer = 0.45
	_seed_pool(_near, NEAR_POOL, 20261121)
	_seed_pool(_far, FAR_POOL, 20261122)
	_canvas = RainCanvas.new()
	_canvas.name = "RainCanvas"
	_canvas.outer = self
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	if w != null and w._cam != null:
		_prev_cam_x = w._cam.position.x


## 手动驱动（无 EnvironmentSystem 的独立渲染/shots 工装用；签名与
## EnvironmentSystem.set_weather 对齐，档名/数值均可）。
## 有组节点时轮询会覆盖手动值——正式链路里环境系统是唯一真相源。
func set_weather(name: String, intensity: Variant = "normal") -> void:
	_target = _resolve_intensity_if(name, intensity)


func get_weather() -> String:
	return "rain" if _target > 0.001 else "clear"


## 池播种：pos 归一化随机、speed/len 系数档随机（固定 seed 多局一致）
func _seed_pool(pool: Array, n: int, seed_v: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	for i in n:
		pool.append({
			"pos": Vector2(rng.randf(), rng.randf()),
			"speed": rng.randf_range(0.85, 1.25),
			"len": rng.randf_range(0.8, 1.2),
		})


## 强度入参归一（档名查表 / 数值钳制；未登记天气当 clear=0）
func _resolve_intensity_if(name: String, intensity: Variant) -> float:
	if name != "rain":
		return 0.0
	if intensity is String:
		var presets: Dictionary = {
			"light": 0.35, "normal": 0.65, "heavy": 1.0,
		}
		return float(presets.get(intensity, 0.65))
	return clampf(float(intensity), 0.0, 1.0)


func _process(delta: float) -> void:
	if w == null or _canvas == null:
		return
	_poll_acc += delta
	if _poll_acc >= ENV_POLL_S:
		_poll_acc = 0.0
		_poll_env()
	# 强度平滑补间（淡入淡出）；完全收干后停止重绘（晴天零绘制开销）
	var prev := _vis
	_vis = move_toward(_vis, _target, FADE_RATE * delta)
	if _vis <= 0.005 and _target <= 0.005:
		# 收干补一次还原（天幕/后处理压光回晴态），随后零开销
		if prev > 0.005:
			_restore_clear_look()
		return
	_wind_t += delta
	_update_shift(delta)
	_fall(delta)
	_push_look()
	_canvas.queue_redraw()


## 把视觉雨强推给联动面：后处理炫光压暗（环境后处理层）+ 天幕转阴。
## 每帧推送（量级一次 set 参数，可忽略）；雨层是雨强的唯一视觉真相源
func _push_look() -> void:
	var layer: Node = _post_layer()
	if layer != null and layer.has_method("set_weather_factor"):
		layer.set_weather_factor(_vis)
	if w.sky != null and w._last_light_mode != "":
		var base: Color = w.SKY_NIGHT if w._last_light_mode == "night" else w.SKY_BLUE
		var rain_sky: Color = RAIN_SKY_NIGHT if w._last_light_mode == "night" else RAIN_SKY_DAY
		w.sky._set_sky_look(base.lerp(rain_sky, 0.72 * _vis))
	# 云牌转铅灰：雨天最刺眼的穿帮是"亮白云 + 太阳"，后处理压光管不到云贴图
	if w._cloud_root != null and is_instance_valid(w._cloud_root) \
			and w._cloud_root.has_method("set_weather_factor"):
		w._cloud_root.set_weather_factor(_vis)


## 转晴还原：压光因子归零 + 天幕回当前光照档基础色
func _restore_clear_look() -> void:
	var layer: Node = _post_layer()
	if layer != null and layer.has_method("set_weather_factor"):
		layer.set_weather_factor(0.0)
	if w.sky != null:
		w.sky._set_sky_look(w.SKY_NIGHT if w._last_light_mode == "night" else w.SKY_BLUE)
	if w._cloud_root != null and is_instance_valid(w._cloud_root) \
			and w._cloud_root.has_method("set_weather_factor"):
		w._cloud_root.set_weather_factor(0.0)


## 后处理层引用缓存（失效重查；与 _env 同款纪律）
func _post_layer() -> Node:
	if _post == null or not is_instance_valid(_post):
		var tree := _canvas.get_tree()
		_post = tree.get_first_node_in_group("post_process_layer") if tree != null else null
	return _post


## 轮询环境系统组：有 EnvironmentSystem 时其天气态是唯一真相源（覆盖手动值），
## 没有（独立渲染/工装/测试）时保持手动驱动值
func _poll_env() -> void:
	var tree := _canvas.get_tree()
	if tree == null:
		return
	if _env == null or not is_instance_valid(_env):
		_env = tree.get_first_node_in_group("environment_system")
		if _env == null:
			return
	if not _env.has_method("get_weather"):
		_env = null
		return
	_target = 0.0
	if str(_env.call("get_weather")) == "rain":
		_target = clampf(float(_env.call("get_weather_intensity")), 0.0, 1.0)


## 相机横移视差：按"视宽 px/格"把相机位移换算成屏幕像素，两档按各自系数
## 累计偏移（正交相机平移不改变 px/格，直接线性换算即可）
func _update_shift(delta: float) -> void:
	var cam: Camera3D = w._cam
	if cam == null:
		return
	var dx: float = cam.position.x - _prev_cam_x
	_prev_cam_x = cam.position.x
	var vp := _canvas.get_viewport_rect().size
	var px_per_unit: float = vp.x / maxf(cam.size, 1.0)
	_shift_near = fposmod(_shift_near - dx * px_per_unit * PARALLAX_NEAR, vp.x)
	_shift_far = fposmod(_shift_far - dx * px_per_unit * PARALLAX_FAR, vp.x)


## 落雨推进：pos.y 按速度下落、出底回顶（归一化回绕，上沿留 3% 缓冲带让雨丝
## 从画面外进场）；横向只受视差与风摆，不自发横漂
func _fall(delta: float) -> void:
	var vp := _canvas.get_viewport_rect().size
	var fall_near := vp.y * 1.35   # 近档满速（px/s）
	var fall_far := vp.y * 0.95    # 远档更慢（纵深线索）
	for i in _near.size():
		var s: Dictionary = _near[i]
		s["pos"] = Vector2(s["pos"].x, fposmod(s["pos"].y + fall_near * s["speed"] * delta, 1.06))
	for i in _far.size():
		var s: Dictionary = _far[i]
		s["pos"] = Vector2(s["pos"].x, fposmod(s["pos"].y + fall_far * s["speed"] * delta, 1.06))
