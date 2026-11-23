extends Control
class_name TravelDialog
## 旅行弹窗（P6/E3，总体设计 §5.10 交互流）—— 两种模式：
##   旅行模式（open_for）：双击聚落后弹出 [走过去 | 快速旅行 | 取消]
##   传送模式（open_confirm）：单击聚落后弹出 [取消 | 传送]——TELEPORT 直达，
##   不查到访/路网（创始人 2026-09-16：单击聚落即可传送的常规交互）
##
## 挂 strategic_map.tscn 的 CanvasLayer 直下（战略图层号 100 高于 UIRoot 的 1，
## 不能走 UIModalStack/SystemOverlay——会被地图盖住），自管理遮罩与显隐；
## ESC 由战略图控制器 handle_escape 分流（弹窗开 → 先关弹窗）。
##
## 按状态（api.get_travel_status 的 code）适配：
##   OK          [走过去] [快速旅行✦] —— 快速旅行亮色可用
##   UNVISITED   [走过去✦] [快速旅行(置灰+原因)] —— 走过去解锁到访（连通性由
##               api.get_walk_status 复核，不连通同样置灰）
##   UNREACHABLE/BLOCKED/NO_SCENE [走过去(置灰+原因)] [快速旅行(置灰+原因)]
##   BATTLE      仅 [取消] + 警示行（战斗中禁止一切旅行）
## 走过去 = api.walk_to 步行道路场景流程（F6）；NO_SCENE / SELF 不开本弹窗
## （控制器前置分流）。

## 玩家确认旅行方式：mode = WorldAPI.TravelMode.WALK / FAST_TRAVEL / TELEPORT
signal travel_confirmed(settlement_id: String, mode: int)

## 玩家确认出征（征服外壳 C2）：settlement_id = 目标城聚落 id。
## 控制器转发：关战略图 + 发 EventBus.conquest_requested（出征主流程由
## combat 的 ConquestLauncher 接管，弹窗只出请求）
signal attack_confirmed(settlement_id: String)

## 全屏遮罩（压暗地图 + 消费鼠标防点穿）
var _dim: Control = null
## 居中窗口
var _window: PanelContainer = null
var _title_label: Label = null
var _status_label: Label = null
var _walk_btn: Button = null
var _fast_btn: Button = null
## 出征区（敌城才显示）：情报行 + 出征按钮
var _attack_row: HBoxContainer = null
var _attack_btn: Button = null
var _attack_label: Label = null
## 当前弹窗目标（空 = 关闭态）
var _settlement_id: String = ""
## 确认模式（open_confirm）：主按钮变「传送」并发 TELEPORT（直达，不查可达性）
var _teleport_mode: bool = false
## 步行状态复核钩子（装配注入：func(settlement_id) -> Dictionary {ok, reason}；
## 弹窗不直接依赖 api 实例——控制器连接时绑定）
var walk_status_fn: Callable = Callable()

## 出征情报钩子（装配注入：func(settlement_id) -> Dictionary
## {enemy: bool, garrison: int, faction_name: String}；enemy=true 时显示出征区）。
## 数据源 = 世界账面（WorldState.cities 经 world_map api 只读视图）——目标城入账
## 且非玩家所有才可出征；兵力/战斗互斥等完整校验由 ConquestLauncher.request
## 权威执行（拒绝经 ui_notification 反馈），弹窗只做敌情展示。
var attack_info_fn: Callable = Callable()


func _ready() -> void:
	theme = StickTheme.create()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_widgets()
	visible = false


func _build_widgets() -> void:
	# 根铺满视口：必须 anchors+offsets 一起设——父是 CanvasLayer（顶层 Control）时
	# 只设锚点不重算矩形，根恒为 0 尺寸，遮罩塌缩、居中算出负坐标（验收实测 bug）
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	_dim = ColorRect.new()
	_dim.name = "Dim"
	_dim.color = Color(0, 0, 0, 0.45)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP  # 消费点击，防穿透点到地图
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	# 面板底 = 主题自带 SketchStyle 手绘贴图（R8 层1 换肤：删玻璃 override）
	_window = PanelContainer.new()
	_window.custom_minimum_size = Vector2(400, 0)
	_dim.add_child(_window)
	# 居中：锚点方案（全部锚 0.5 + 偏移 0 + 双向 grow = 内容尺寸窗口恒居中），
	# 不依赖 resized 时序、不用 position setter（配 anchor 会失效）
	_window.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_window.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_window.grow_vertical = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_window.add_child(box)
	_title_label = StickKit.label(box, "", StickKit.LabelKind.SECTION)
	_status_label = StickKit.label(box, "", StickKit.LabelKind.BODY)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var btn_row := StickKit.row(box, 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	_cancel_button(btn_row)
	_walk_btn = StickKit.button(btn_row, "走过去", _on_walk_pressed)
	_fast_btn = StickKit.button(btn_row, "快速旅行", _on_fast_pressed, StickKit.ButtonKind.ACCENT)
	# 出征区（敌城才显示，见 _refresh_attack_area）：情报行 + 出征按钮
	box.add_child(HSeparator.new())
	_attack_row = HBoxContainer.new()
	_attack_row.add_theme_constant_override("separation", 8)
	_attack_row.visible = false
	box.add_child(_attack_row)
	_attack_btn = StickKit.button(_attack_row, "出征", _on_attack_pressed)
	_attack_btn.tooltip_text = "带当前部队进攻该城：抵达后守军列阵接敌，打赢即易手"
	_attack_label = StickKit.label(_attack_row, "", StickKit.LabelKind.TINY, StickTokens.WARN)
	_attack_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_attack_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _cancel_button(parent: Control) -> void:
	StickKit.button(parent, "取消", close)


## 打开弹窗（status = api.get_travel_status 结果；只对有 map_id 的聚落调用）
func open_for(settlement_id: String, settlement_name: String, status: Dictionary) -> void:
	_settlement_id = settlement_id
	_teleport_mode = false
	var code: String = str(status.get("code", ""))
	_title_label.text = "%s · 旅行" % (settlement_name if not settlement_name.is_empty() else settlement_id)
	_walk_btn.visible = true
	_walk_btn.text = "走过去"
	_fast_btn.text = "快速旅行"
	# 走过去：路网连通即可（不要求已到访）；连通性走 walk_status_fn 复核
	var walk := {"ok": code == "OK", "reason": ""}
	if code != "OK" and walk_status_fn.is_valid():
		walk = walk_status_fn.call(settlement_id)
	_walk_btn.disabled = not bool(walk.get("ok", false))
	_walk_btn.tooltip_text = "" if bool(walk.get("ok", false)) else str(walk.get("reason", "不可步行到达"))
	if code == "OK":
		var hops: int = int(status.get("hops", 0))
		var length_px: float = float(status.get("length_px", 0.0))
		var via := "直达（相邻）" if hops <= 0 else "途经 %d 站" % hops
		_status_label.text = "快速旅行可用 · 路网距离 %.0f · %s\n（调试期免费即时）" % [length_px, via]
		_status_label.modulate = StickTokens.SUCCESS
		_fast_btn.disabled = false
		_fast_btn.tooltip_text = ""
	else:
		var reason: String = str(status.get("reason", "不可用"))
		var hint := "（可先「走过去」亲自到达，解锁此城）" if code == "UNVISITED" else "（步行亦不可达：%s）" % _walk_btn.tooltip_text
		_status_label.text = "快速旅行不可用：%s\n%s" % [reason, hint]
		_status_label.modulate = StickTokens.WARN
		_fast_btn.disabled = true
		_fast_btn.tooltip_text = reason
	_refresh_attack_area()
	visible = true


## 直达传送确认模式（常规单击交互，创始人 2026-09-16）：单击聚落弹本窗，
## [取消 | 传送✦]——不查到访/路网（传送即到访）；步行按钮隐藏
func open_confirm(settlement_id: String, settlement_name: String) -> void:
	_settlement_id = settlement_id
	_teleport_mode = true
	_title_label.text = "%s · 传送" % (settlement_name if not settlement_name.is_empty() else settlement_id)
	_status_label.text = "直接传送到该城（无需到访与路网连通）"
	_status_label.modulate = StickTokens.SUCCESS
	_walk_btn.visible = false
	_fast_btn.visible = true
	_fast_btn.text = "传送"
	_fast_btn.disabled = false
	_fast_btn.tooltip_text = ""
	_refresh_attack_area()
	visible = true


func close() -> void:
	_settlement_id = ""
	_teleport_mode = false
	visible = false


func is_open() -> bool:
	return visible and not _settlement_id.is_empty()


## 当前弹窗目标聚落
func get_target_settlement() -> String:
	return _settlement_id


func _on_walk_pressed() -> void:
	var sid := _settlement_id
	close()
	if not sid.is_empty():
		travel_confirmed.emit(sid, WorldAPI.TravelMode.WALK)


func _on_fast_pressed() -> void:
	var sid := _settlement_id
	var mode: int = WorldAPI.TravelMode.TELEPORT if _teleport_mode else WorldAPI.TravelMode.FAST_TRAVEL
	close()
	if not sid.is_empty():
		travel_confirmed.emit(sid, mode)


## 按目标城账面刷新出征区（open_confirm/open_for 共用）：
## 情报钩子缺失/未命中敌城 → 隐藏；敌城 → 显示守军情报（含人口/档位/距离——
## WorldMapIntel.attack_info 供给），按钮恒可点
##（兵力/战斗互斥等完整校验在 ConquestLauncher.request，拒绝经通知反馈）
func _refresh_attack_area() -> void:
	if _attack_row == null:
		return
	if _settlement_id.is_empty() or not attack_info_fn.is_valid():
		_attack_row.visible = false
		return
	var info: Variant = attack_info_fn.call(_settlement_id)
	var data: Dictionary = info if info is Dictionary else {}
	if not bool(data.get("enemy", false)):
		_attack_row.visible = false
		return
	var intel_line := "守军 %d · %s · 归 %s" % [
		int(data.get("garrison", 0)), str(data.get("shape_label", "野战")),
		str(data.get("faction_name", "无主政权"))]
	var pop := int(data.get("population", 0))
	if pop > 0:
		intel_line += "\n人口 %d · T%d %s" % [pop, int(data.get("level", 0)),
				WorldStateView.level_name(int(data.get("level", 0)))]
	var dist_px := float(data.get("dist_px", -1.0))
	if dist_px > 0.0:
		intel_line += " · 相距 %.0f" % dist_px
	_attack_label.text = "%s\n预计战利：%s" % [intel_line, str(data.get("loot", "战利品"))]
	_attack_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_attack_row.visible = true


## 出征确认：关窗 + 发 attack_confirmed（控制器转发为 EventBus.conquest_requested）
func _on_attack_pressed() -> void:
	var sid := _settlement_id
	close()
	if not sid.is_empty():
		attack_confirmed.emit(sid)
