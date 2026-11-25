extends Node2D
class_name WarMarkerLayer
## 战争标记层 ——「哪里在打」地图叠加（M3 战争情报，三视图共用）。
##
## 数据：set_markers(markers) 注入 [{pos: Vector2(宿主地图坐标),
## color: Color(攻方图色), target: settlement_id}]；坐标语义随宿主（L1 = context
## 局部 / L2 = 地区 context / L3 = 8192 世界网格），本层只画不解析——位置/颜色
## 由各视图控制器（或 L1 经 WorldMapIntel.war_markers）解析后注入。
##
## 视觉（尺寸 token 全在 MapTokens.WAR_*，屏幕像素口径 ÷zoom 换算）：
## 交叉双线（交战叉）+ 攻方色实心点 + 常驻攻方色外环 + 周期脉冲扩散环。
## 有标记时逐帧重绘推进脉冲相位；无标记零成本。
##
## 挂载：由各视图控制器 add_child 到该视图渲染器（地图空间子节点，随相机变换，
## 画在渲染器内容之上、CanvasLayer UI 之下）；不做 hover/点击（战争详情看
## 战争情报面板 WarIntelPanel）。zoom 取值经 zoom_fn 钩子注入（缺省 1.0）。
##
## 数据两条路：
##   - 直接喂：set_markers(markers)（L1 路线——位置由 WorldMapIntel 解析）；
##   - 自管登记：subscribe() + row_resolver（L2/L3 路线——层自订阅
##     EventBus.war_started/war_ended 维护战争表，逐行经 resolver 换标记，
##     目标不在本视图时 resolver 返回空 Dictionary 静默跳过）。

## 标记列表（set_markers 整体替换；空 = 无战争/目标不在本视图）
var _markers: Array = []
## 战争登记（subscribe 路线）：{war_id: {target, attacker}}，与账本 pair_key 同键
var _wars: Dictionary = {}
## 战争行 → 标记解析钩子（func(row: Dictionary) -> Dictionary；subscribe 路线必注入）
var row_resolver: Callable = Callable()
## 脉冲相位（秒，_process 推进；WarMarkerLayer.WAR_PULSE_PERIOD 周期循环）
var _pulse_time := 0.0
## 缩放提供钩子（func() -> float；控制器注入 map_camera.get_zoom，缺失 = 1.0）
var zoom_fn: Callable = Callable()


## 整体替换标记并重绘（幂等：同集不重置相位，防脉冲闪跳）
func set_markers(markers: Array) -> void:
	if markers == _markers:
		return
	_markers = markers
	queue_redraw()


## 自管战争登记（L2/L3 控制器调用；幂等连接，随本节点释放自动断开）
func subscribe() -> void:
	if EventBus == null or EventBus.war_started.is_connected(_on_war_started):
		return
	EventBus.war_started.connect(_on_war_started)
	EventBus.war_ended.connect(_on_war_ended)


func _on_war_started(war_id: String, target: String, attacker: String, _defender: String) -> void:
	_wars[war_id] = {"target": target, "attacker": attacker}
	refresh()


func _on_war_ended(war_id: String, _target: String, _attacker: String,
		_defender: String, _outcome: String) -> void:
	_wars.erase(war_id)
	refresh()


## 按当前战争表重解析标记（resolver 未注入 = 只清空；open 换包后控制器调用）
func refresh() -> void:
	if not row_resolver.is_valid():
		set_markers([])
		return
	var out: Array = []
	for war_id in _wars:
		var marker: Dictionary = row_resolver.call(_wars[war_id])
		if not marker.is_empty():
			out.append(marker)
	set_markers(out)


func _process(delta: float) -> void:
	if _markers.is_empty() or not is_visible_in_tree():
		return
	_pulse_time += delta
	queue_redraw()


func _draw() -> void:
	var zz := 1.0
	if zoom_fn.is_valid():
		zz = maxf(float(zoom_fn.call()), 0.0001)
	# 屏幕像素 → 地图单位（宿主地图坐标系下各视图 zoom 量级不同，逐标记统一换算）
	var cross_r := MapTokens.WAR_CROSS_RADIUS / zz
	var cross_w := MapTokens.WAR_CROSS_WIDTH / zz
	var dot_r := MapTokens.WAR_DOT_RADIUS / zz
	var ring_r := MapTokens.WAR_RING_RADIUS / zz
	var ring_w := MapTokens.WAR_RING_WIDTH / zz
	# 脉冲环相位进度（0→1 循环）
	var t := fmod(_pulse_time, MapTokens.WAR_PULSE_PERIOD) / MapTokens.WAR_PULSE_PERIOD
	var pulse_r: float = lerpf(MapTokens.WAR_PULSE_FROM, MapTokens.WAR_PULSE_TO, t) / zz
	var pulse_a: float = MapTokens.WAR_PULSE_ALPHA * (1.0 - t)
	for m in _markers:
		var pos: Vector2 = m.get("pos", Vector2.ZERO)
		var col: Color = m.get("color", MapTokens.WAR_CROSS_COLOR)
		if col.a <= 0.0:
			col = MapTokens.WAR_CROSS_COLOR
		# 交叉双线（45° 交战叉，告警语义不随攻方色——色只上点与环）
		draw_line(pos + Vector2(-cross_r, -cross_r), pos + Vector2(cross_r, cross_r),
				MapTokens.WAR_CROSS_COLOR, cross_w, true)
		draw_line(pos + Vector2(-cross_r, cross_r), pos + Vector2(cross_r, -cross_r),
				MapTokens.WAR_CROSS_COLOR, cross_w, true)
		# 攻方色点 + 常驻环（谁在打）
		draw_circle(pos, dot_r, col)
		draw_arc(pos, ring_r, 0.0, TAU, 40, col, ring_w, true)
		# 脉冲扩散环（告警韵律）
		draw_arc(pos, pulse_r, 0.0, TAU, 40,
				Color(MapTokens.WAR_CROSS_COLOR.r, MapTokens.WAR_CROSS_COLOR.g,
						MapTokens.WAR_CROSS_COLOR.b, pulse_a), ring_w, true)
