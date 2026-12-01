extends Node2D
class_name L3MapController
## L3 大世界战略图控制器（M 键）—— 与 L1（Tab）独立
##
## 交互：
##   - M 键打开/关闭（由 SystemSetup 接线）
##   - ESC 关闭
##   - 单击地区 -> 下钻 L2 详细地图（打开 L2 视图并隐藏自身）
##   - 拖拽/滚轮缩放（MapCamera）
##   - hover 高亮地区（渲染器处理）

## L2 下钻视图（由 SystemSetup 装配时注入）
@export var l2_view: L2MapController = null

@export var map_renderer: L3MapRenderer
@export var map_camera: MapCamera

## 缩放指示条（CanvasLayer 直接子节点，open/close 同步显隐）
var _zoom_indicator: Control = null

## 粒度指示器（CanvasLayer 直接子节点，显隐由本控制器同步；open 时更新文案）
var _indicator: GranularityIndicator = null

## 视图名牌（CanvasLayer 直接子节点，同批显隐；open 时喂"大世界 · N 地区"）
var _title_bar: MapTitleBar = null

## 全屏海洋背景（CanvasLayer 首个子节点，z 最低）。显隐跟 M 会话而非 Content：
## 下钻 L2 时保留（L2 层号 102 更高，内容盖在其上，下钻仍在全屏海洋会话内）
var _ocean_background: Control = null

## 地图层开关管理器（Content 子节点，B4：政治层开关转发渲染器）
var _mode_manager: MapModeManager = null

## 战争标记层（渲染器子节点，M3「哪里在打」；自管战争登记 + 8192 锚点定位）
var _war_layer: WarMarkerLayer = null
## 城块归属覆染层（渲染器子节点，C4 易手城块按新主色重染）
var _overlay: L3TerritoryOverlay = null

## 全屏初始视角的上下海洋边距（屏幕像素）：地图数据贴陆地裁切（边缘即陆地），
## 初始视野须"向外放出海洋"——完整地图可见 + 上下各留本边距的海岸带（同色背景延伸）
const OCEAN_MARGIN := 64.0

## 首次打开时设置初始视角（之后保留用户位置/缩放状态）
var _view_initialized: bool = false

## Web 作品集切片：可下钻 L2 地区 id（空 = 全部可下钻，生产行为不变）
var supported_regions: PackedStringArray = []

## 当前是否在 L2 视图内（M 关闭/重开时保留）
var _l2_active: bool = false


func _ready() -> void:
	add_to_group(MapControllerUtil.GROUP_L3_VIEW)
	_auto_find_components()
	# 层号统一走 LayerOrder 常量（本节点是 CanvasLayer 的 Content 子节点）
	var canvas := get_parent() as CanvasLayer
	if canvas != null:
		canvas.layer = LayerOrder.STRATEGIC_L3
	# 并入统一模态栈（活层 STRATEGIC_MAP，三视图互斥同键；可见即入栈，
	# 隐藏经栈的可见性同步自动退栈）
	visibility_changed.connect(_on_modal_visibility_changed)
	# 渲染器悬停检测需要相机做屏幕->地图坐标换算
	if map_renderer != null and map_renderer.has_method("set_camera"):
		map_renderer.set_camera(map_camera)
	# 地图层开关（B4）：政治层开关 → 渲染器换层（其余层 L3 无内容，忽略）
	if _mode_manager != null and not _mode_manager.layer_toggled.is_connected(_on_layer_toggled):
		_mode_manager.layer_toggled.connect(_on_layer_toggled)
	# 视图互斥（L1 层号 100 低于 L3 的 101，L1 打开会整个被盖住）：Tab 打开 L1 时
	# （唯一发 strategic_map_opened 的路径）本视图若仍可见则一并收起，保证
	# "新打开的视图 = 玩家看到的视图"；L3 收起连带 L2（close 内已处理）
	if EventBus != null and not EventBus.strategic_map_opened.is_connected(_on_l1_opened):
		EventBus.strategic_map_opened.connect(_on_l1_opened)
	# 归属易手（C4）：大世界城块覆染层即时知情
	if EventBus != null and not EventBus.territory_owner_changed.is_connected(_on_territory_owner_changed):
		EventBus.territory_owner_changed.connect(_on_territory_owner_changed)
	_ensure_layers()


## L1（Tab）打开：本视图（含下钻中的 L2）自动收起，避免被盖住的隐形视图
func _on_l1_opened() -> void:
	if visible or (l2_view != null and l2_view.visible):
		close()


## 可见即并入模态栈 STRATEGIC_MAP 层（三视图互斥同键：先隐藏者先经可见性同步退栈）
func _on_modal_visibility_changed() -> void:
	if not visible:
		return
	var stack := UIModalStack.find(self)
	if stack != null and not stack.is_open(UIModalStack.Layer.STRATEGIC_MAP):
		stack.push(self, UIModalStack.Layer.STRATEGIC_MAP)


## 注入 L2 下钻视图（由 SystemSetup 装配时调用，晚于 _ready）
func set_l2_view(view: L2MapController) -> void:
	l2_view = view
	if l2_view != null and not l2_view.back_requested.is_connected(_on_l2_back):
		l2_view.back_requested.connect(_on_l2_back)


## Web 切片：设置可下钻地区（空 = 全部可下钻，生产行为不变）
func set_supported_regions(ids: PackedStringArray) -> void:
	supported_regions = ids
	if map_renderer != null and map_renderer.has_method("set_supported_regions"):
		map_renderer.set_supported_regions(ids)


func _auto_find_components() -> void:
	if map_renderer == null:
		map_renderer = MapControllerUtil.find_child(self, func(c: Node) -> bool: return c is L3MapRenderer) as L3MapRenderer
	if map_camera == null:
		map_camera = MapControllerUtil.find_child(self, func(c: Node) -> bool: return c is MapCamera) as MapCamera
	# 缩放指示条 + 粒度指示器（CanvasLayer 直接子节点；Control 挂 Node2D 下 anchor 会跑位）
	if _zoom_indicator == null:
		_zoom_indicator = MapControllerUtil.find_sibling(self, "ZoomIndicator")
	if _indicator == null:
		_indicator = MapControllerUtil.find_sibling(self, "GranularityIndicator") as GranularityIndicator
	if _title_bar == null:
		_title_bar = MapControllerUtil.find_sibling(self, "MapTitleBar") as MapTitleBar
	if _ocean_background == null:
		_ocean_background = MapControllerUtil.find_sibling(self, "OceanBackground")
	if _mode_manager == null:
		_mode_manager = MapControllerUtil.find_child(self, func(c: Node) -> bool: return c is MapModeManager) as MapModeManager


## 战争标记层（自管战争登记，行解析见 _war_row_to_marker）+ 归属覆染层挂渲染器
func _ensure_layers() -> void:
	if map_renderer == null:
		return
	if _war_layer == null:
		_war_layer = WarMarkerLayer.new()
		_war_layer.name = "WarMarkerLayer"
		map_renderer.add_child(_war_layer)
		if map_camera != null:
			_war_layer.zoom_fn = map_camera.get_zoom
		_war_layer.row_resolver = _war_row_to_marker
		_war_layer.subscribe()
	if _overlay == null:
		_overlay = L3TerritoryOverlay.new()
		_overlay.name = "TerritoryOverlay"
		map_renderer.add_child(_overlay)


## 归属易手：覆染层按城块新主重染（C4；tile_key "city_%03d" 同键口径）
func _on_territory_owner_changed(tile_key: String, _from_owner: String, to_owner: String) -> void:
	if _overlay != null:
		_overlay.set_override(tile_key, to_owner)


## 战争行 → 标记（WarMarkerLayer.row_resolver）：目标城 → l3_city 锚点
##（centroid [x,y] 8192 世界网格）+ 攻方图色；目标不在图内返回空（静默跳过）
func _war_row_to_marker(row: Dictionary) -> Dictionary:
	var data: L3WorldData = map_renderer.get_data() if map_renderer != null else null
	var label := int(str(row.get("target", "")).trim_prefix("settlement_city_"))
	var cen: Array = data.get_city_tile(label).get("centroid", []) \
			if data != null and label > 0 else []
	if cen.size() < 2:
		return {}
	return {"pos": Vector2(float(cen[0]), float(cen[1])),
			"color": WorldMapIntel.faction_color(str(row.get("attacker", ""))),
			"target": str(row.get("target", ""))}


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# echo 过滤覆盖 ESC 入口（按住键盘重复会连发退栈）；N 走动作查询本就过滤 echo
	if event is InputEventKey and event.pressed and not event.is_echo():
		var key: InputEventKey = event as InputEventKey
		if key.keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("strategy/toggle_detail"):
			# N：细分开关（L1 <-> 城市预览效果）
			if map_renderer != null and map_renderer.has_method("toggle_display_mode"):
				map_renderer.toggle_display_mode()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.is_action_pressed("strategy/select"):
		# GUI 先决（同 L1 控制器）：悬停控件（HUD 模式条/细分按钮）时点击归 UI，防穿透下钻
		if get_viewport().gui_get_hovered_control() != null:
			return
		if _try_open_l2_at_screen(event.position):
			get_viewport().set_input_as_handled()


## 旧的 389 细胞 L1 蒙版叠加（V 键）已废弃移除——1986 由 city_split_v2 在老 L1 下重建城市层，
## L1 蒙版展示待接老 L1（legacy_l1_labels）后恢复


## 单击：屏幕坐标 -> 地图坐标 -> 命中地区 -> 下钻 L2
func _try_open_l2_at_screen(screen_pos: Vector2) -> bool:
	if map_camera == null or not map_camera.has_method("screen_to_map") \
			or map_renderer == null or map_renderer.get_data() == null:
		return false
	var map_pos: Vector2 = map_camera.screen_to_map(screen_pos)
	var data: L3WorldData = map_renderer.get_data()
	# 渲染坐标（8192 级网格）-> 索引图坐标（2048 级查询）
	if data.mask_image != null and data.size > 0:
		map_pos *= float(data.mask_image.get_width()) / float(data.size)
	var query: Dictionary = data.query_at_map_pos(map_pos)
	var region: Dictionary = query.get("region", {})
	var label: int = int(region.get("label", 0))
	if label <= 0:
		return false
	return _open_l2(label)


## 下钻 L2：隐藏自身（状态保留）与 L3 HUD，打开 L2 视图。
## 返回是否真正进入（Web 切片未打包的地区会拒绝，L3 保持可见）。
func _open_l2(label: int) -> bool:
	if l2_view == null:
		return false
	var rid := "region_%03d" % label
	if not supported_regions.is_empty() and not supported_regions.has(rid):
		return false
	_l2_active = true
	visible = false
	if _zoom_indicator != null:
		_zoom_indicator.visible = false
	if _indicator != null:
		_indicator.visible = false  # L2 有自己的指示器
	if _title_bar != null:
		_title_bar.visible = false  # L2 有自己的名牌
	l2_view.open(rid)
	return true


## 按地区 id 直接下钻（region_%03d；HUD「地区 L2」层级按钮经装配方调用）。
## 复用 _open_l2 的完整下钻路径（隐藏自身/HUD + L2 视图 open），返回是否成功。
func open_region(region_id: String) -> bool:
	if l2_view == null or not region_id.begins_with("region_"):
		return false
	var num := region_id.substr("region_".length())
	if not num.is_valid_int():
		return false
	var label := num.to_int()
	if label <= 0:
		return false
	return _open_l2(label)


## 确保本视图（L3）自身在前台：若正下钻 L2 则先退掉 L2（等价 L2 的 ESC 返回）。
## 供装配方处理 HUD「世界 L3」按钮——从 L2 点它 = 上跳一层，而不是恢复下钻态。
func show_l3() -> void:
	# 从 L2/L1 返回时 close() 可能已收起海洋底（L1 open 发 strategic_map_opened
	# 会触发 L3 close）；回到 L3 必须把全屏海洋底补回来，否则露出引擎灰底。
	_set_ocean_background_visible(true)
	if l2_view != null and l2_view.visible:
		if l2_view.has_method("set_view_visible"):
			l2_view.call("set_view_visible", false)
		else:
			l2_view.visible = false
	_l2_active = false
	visible = true
	if _zoom_indicator != null:
		_zoom_indicator.visible = true
	if _indicator != null:
		_indicator.set_view("L3")
		_indicator.visible = true
	if _title_bar != null:
		_update_title_bar()
		_title_bar.visible = true
	_sync_hud_levels()


## HUD 层级按钮状态（进入本视图时调用）：L3 = 当前；L1 可达 = 地块视图已装配；
## L2 在本视图内不可直接点（下钻入口是点击地图中的地区，故置灰带提示）。
func _sync_hud_levels() -> void:
	if _zoom_indicator == null or not _zoom_indicator.has_method("set_level_state"):
		return
	# 层级按钮常启用（跳转入口语义）：L1 = 玩家当前省（分派端 ensure），
	# L2 = 玩家当前省所属地区（分派端反查）；政治层恢复可点（L1 锁定态退出）
	_zoom_indicator.set_level_state("L3", {"L1": true, "L2": true, "L3": true}, {
		"L1": "回到本省地块视图",
		"L2": "查看本省所属地区",
	})
	if _zoom_indicator.has_method("set_layer_enabled"):
		_zoom_indicator.set_layer_enabled(MapModeManager.Layer.POLITICAL, true)


## L2 返回（ESC）：恢复 L3 显示
func _on_l2_back() -> void:
	_l2_active = false
	# 同 show_l3：下钻链返回时 close() 可能已收起海洋底，这里补回全屏海洋
	_set_ocean_background_visible(true)
	visible = true
	if _zoom_indicator != null:
		_zoom_indicator.visible = true
	if _indicator != null:
		_indicator.set_view("L3")
		_indicator.visible = true
	if _title_bar != null:
		_update_title_bar()
		_title_bar.visible = true
	_sync_hud_levels()


## 打开 L3 地图（M 键触发）—— 全屏海洋底（场景图不再透出）
## 保留上次状态：相机位置/缩放不变；若上次关闭时在 L2 视图内，恢复 L2 显示
func open() -> void:
	_set_ocean_background_visible(true)
	# 战争标记按当前数据重解析（数据装配晚于 _ready；重开亦取最新战争表）
	if _war_layer != null:
		_war_layer.refresh()
	# 地图层开关（B4）：本视图关闭期间他视图可能切过政治层（全局静态），打开时同步渲染器
	if map_renderer != null and map_renderer.has_method("set_layer_on"):
		map_renderer.set_layer_on(MapModeManager.Layer.POLITICAL,
				MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL))
	if not _view_initialized:
		_view_initialized = true
		var map_size := 2048.0
		if map_renderer != null and map_renderer.get_data() != null:
			map_size = float(map_renderer.get_data().size)
		if map_camera != null and map_camera.has_method("set_zoom"):
			var vp := get_viewport()
			if vp != null:
				var vp_size: Vector2 = vp.get_visible_rect().size
				# 全屏适配缩放：完整地图高度 = 视口高 − 2×海洋边距（打开即整图可见，
				# 上下各露 OCEAN_MARGIN 海洋带，不向内裁切地图）。同时锁定 min_zoom——
				# 再缩小则地图+海洋带撑不满视口，视野将越出限位矩形
				var fit_zoom: float = maxf((vp_size.y - OCEAN_MARGIN * 2.0) / map_size, 0.001)
				map_camera.min_zoom = fit_zoom
				map_camera.set_zoom(fit_zoom)
				# 全屏适配 = 100%（HUD 百分比按此归一化显示）
				if _zoom_indicator != null and _zoom_indicator.has_method("set_default_zoom"):
					_zoom_indicator.set_default_zoom(fit_zoom)
				# 相机限位（创始人语义：视野不越出"地图 + 外扩海洋带"矩形，即含缓冲的
				# 边界不许进屏——平移最多露出一条海洋带，不许把地图移出到空背景）：
				# 上下严格（bounds 上下外扩海洋带）/ 左右宽松（仅防完全移出屏幕）
				if map_camera.has_method("set_viewport_clamp"):
					var margin_map: float = OCEAN_MARGIN / fit_zoom
					map_camera.set_viewport_clamp(MapCamera.ClampMode.CLAMP_LOOSE,
							MapCamera.ClampMode.CLAMP_STRICT,
							Rect2(0.0, -margin_map, map_size, map_size + margin_map * 2.0),
							0.0)
				if map_camera.has_method("set_offset"):
					# 初始地图居中（上下各留海洋边距，左右居中对称）
					map_camera.set_offset(vp_size * 0.5 - Vector2(map_size, map_size) * fit_zoom * 0.5)
	if _l2_active and l2_view != null:
		# 恢复 L2 视图（相机状态保留），L3 保持隐藏（指示条隐藏）
		visible = false
		if _zoom_indicator != null:
			_zoom_indicator.visible = false
		if _indicator != null:
			_indicator.visible = false
		if _title_bar != null:
			_title_bar.visible = false
		if l2_view.has_method("set_view_visible"):
			l2_view.call("set_view_visible", true)  # 含 L2 的 HUD/指示器
		else:
			l2_view.visible = true
	else:
		visible = true
		if _zoom_indicator != null:
			_zoom_indicator.visible = true
		if _indicator != null:
			_indicator.set_view("L3")
			_indicator.visible = true
		if _title_bar != null:
			_update_title_bar()
			_title_bar.visible = true
		_sync_hud_levels()


## 关闭 L3 地图（ESC / M 键）—— 收起海洋背景，回场景图
func close() -> void:
	_set_ocean_background_visible(false)
	if _zoom_indicator != null:
		_zoom_indicator.visible = false
	if _indicator != null:
		_indicator.visible = false
	if _title_bar != null:
		_title_bar.visible = false
	# 若在 L2 视图内，一起隐藏（保留状态，重开时恢复）
	if l2_view != null and l2_view.visible:
		if l2_view.has_method("set_view_visible"):
			l2_view.call("set_view_visible", false)  # 含 L2 的 HUD/指示器
		else:
			l2_view.visible = false
	visible = false
	# 通知 system_setup 恢复场景图输入
	if EventBus != null:
		EventBus.strategic_map_closed.emit()


## 名牌内容：大世界 + 地区数概览（数据未加载时降级只显名称）
func _update_title_bar() -> void:
	if _title_bar == null:
		return
	var n_regions: int = 0
	if map_renderer != null and map_renderer.get_data() != null:
		n_regions = map_renderer.get_data().regions.size()
	var subtitle := "%d 地区" % n_regions if n_regions > 0 else ""
	_title_bar.set_content("L3", "大世界", subtitle)


## 海洋背景显隐（open/close 调用；下钻 L2 / L2 返回不调用 = 会话内常显）
func _set_ocean_background_visible(v: bool) -> void:
	if _ocean_background != null:
		_ocean_background.visible = v


## 层开关变更（B4 广播）：转发渲染器（L3 只消费政治层）；覆染层随政治层显隐重绘
func _on_layer_toggled(layer: int, on: bool) -> void:
	if map_renderer != null and map_renderer.has_method("set_layer_on"):
		map_renderer.set_layer_on(layer, on)
	if _overlay != null and layer == MapModeManager.Layer.POLITICAL:
		_overlay.queue_redraw()
