class_name MapLabelLayer
extends Node2D
## 地图标注层（观感返工 §R8 层3）—— 三级标注（国名/地区名/城市）+ 都城标记。
## ⚠️ 挂渲染器的**父级**（Content，无相机变换），本层自己换算屏幕坐标——
## 字形按真实屏幕像素光栅化（与 UI 同路径，清晰；旧方案 fs=fs_px/zoom 传
## 引擎被相机缩回，TextServer 在 155px 光栅化再缩 0.116 → AA 全糊，可读性
## 远逊 UI 文字的根因）。坐标链：绘制点 = 地图坐标 × zoom + offset。
##
## 规范来源（§7.3-3 标注两步法 / §7.3-6 规范表；第三批 C20/C24 重调）：
##   - 字号分级：国名 14px Bold（中文无大写，以字距/字重表达）> 地区名 11px
##     > 首都 11px Bold > 城市 10px；屏幕像素口径恒定
##   - **描边/halo 退役**（创始人 2026-09-11 裁决：白色毛边=描边产物，纯墨字，
##     可读性靠字重/字色/字号，不玩花活）
##   - 字距分级（C24）：国名 0.18em / 地区名 0.10em / 城名 0.06em（面要素拉字距做层级）
##   - 字体 = StickHand（SketchFonts，与游戏 UI 同源；禁止 fallback 字体）
##   - 缩放显隐阈值（r = zoom / 视图适配 zoom，OSM carto z3/z5/z6 思路按三级视图定标）：
##       L3 国名 r≤6 / 都城标记恒显；L2 地区名 r≤6 / 重镇名 r≥1.2 / 首都恒显；
##       L1 城市名 r≥0.55 / 首都恒显
##   - 防压盖：同屏候选按优先级（王国旗 / 名牌 > 首都 > 国名 > 地区 > 重镇/城市）贪心避让——
##     get_string_size 碰撞盒 + 锚点四向候选（右>上>下>左，Axis Maps 简化版），
##     全碰撞时首都兜底右锚强显、其余丢弃。王国层（L3 的 KingdomLayer）的旗 + 名牌矩形
##     由它自己的 screen_reserve_rects 交出，先占位（两个标注层都不可压盖，政权名降级）
##   - 都城标记（C20）：同心环 + 中心实点（浅底衬环 + 墨环 + 墨点），恒定屏幕
##     尺寸、恒显；取代原「金色五星」（小尺寸下糊成一团、彩色底上像贴纸）。
##     落在王国旗 / 名牌矩形内的不画（王国标注层级更高，实心墨底上只余一圈噪点）
##
## 数据源：L3 = l3_city.json（176 国 name/capital + 1036 城块 centroid/area）；
## L2 = l2_world.json（region_id + cities[level] + states.capital）；L1 = 包内
## settlement name（「城市N」占位照画）。L3/L2 标注是政治语义 → 仅政治层打开时
## 显示（国名/都城随政权走）；L1 城市名/星标是聚落语义 → 全模式显示。

## 视图适配 zoom 的竖向占比提示（层自算 fit zoom = 视口高 × hint / 地图跨度；
## 只影响显隐阈值的比例定标，粗对齐各控制器 open() 的适配口径即可）
const FIT_HINT_L3 := 0.88   # (视口高 − 上下海洋边距) / 地图高 ≈ 0.88
const FIT_HINT_L2 := 0.72   # l2 控制器 target_h = 视口高 × 0.72
const FIT_HINT_L1 := 0.85   # l1 控制器 target_h = 视口高 × 0.85

## 上层标注让位子域（王国旗 / 名牌的占位与都城标记剔除）
const _Reserve := preload("res://modules/world_map/scripts/map_label_reserve.gd")

enum Tier { COUNTRY, REGION, CAPITAL, TOWN, CITY }

var _camera: MapCamera = null
## 宿主渲染器（挂 Content 后不再随渲染器子树显隐——视图开关由本层自查宿主）
var _host: Node2D = null
var _items: Array[Dictionary] = []
var _stars: Array[Dictionary] = []
## true = 标注是政治语义（L3/L2），仅政治层打开时绘制；false = 全层开（L1）
var _political_only: bool = false
## 地图跨度（map 单位）+ 适配占比 hint → fit zoom
var _map_extent: float = 1.0
var _fit_hint: float = 0.85

## 相机状态缓存（zoom/offset/模式变化才重绘；拖拽/缩放由本层自轮询——
## MapCamera._notify_renderer 只通知注册的渲染器，不通知子层）
var _last_cam := Vector3.INF
var _last_political := false

var _font_reg: Font = null
var _font_bold: Font = null


func _ready() -> void:
	_font_reg = SketchFonts.hand()
	_font_bold = SketchFonts.bold()


func set_camera(camera: MapCamera) -> void:
	_camera = camera


## 绑定宿主渲染器（视图显隐跟随；挂 Content 后必设）
func set_host(renderer: Node2D) -> void:
	_host = renderer


## ===== 数据装配（set_data 时由各渲染器调用；换数据重复调用即全量重建）=====

## L3 大世界：80 国国名（面积加权质心）+ 每国都城星标（l3_city 城块数据）
func setup_l3(data: L3WorldData) -> void:
	_clear()
	_political_only = true
	_fit_hint = FIT_HINT_L3
	if data == null:
		return
	_map_extent = float(maxi(data.size, 1))
	# 城块扫描：首都 id → 质心；政权 → 面积加权质心
	# （l3_city 的 centroid/anchor 实测为 [x,y] 序——与城块多边形 [y,x] 惯例相反，
	#  已按 bbox 对拍核实；勿与 L2 tile centroid 的 [y,x] 混淆）
	var acc: Dictionary = {}    # state_id -> {x, y, a}
	var cap_pos: Dictionary = {}  # settlement_city_XXX -> Vector2
	for t in data.city_tiles:
		var td: Dictionary = t
		var label: int = int(td.get("label", 0))
		if label <= 0:
			continue
		var c: Array = td.get("centroid", [])
		if c.size() < 2:
			continue
		var pos := Vector2(float(c[0]), float(c[1]))
		var city_id := "settlement_city_%03d" % label
		cap_pos[city_id] = pos
		var owner := str(td.get("state_id", ""))
		if owner.is_empty():
			continue
		var area: float = maxf(float(td.get("area_px", 1.0)), 1.0)
		var e: Dictionary = acc.get(owner, {"x": 0.0, "y": 0.0, "a": 0.0})
		e["x"] += pos.x * area
		e["y"] += pos.y * area
		e["a"] += area
		acc[owner] = e
	for st_id in data.states:
		var info: Dictionary = data.states[st_id]
		var sname := str(info.get("name", ""))
		var n_cities := int(info.get("n_cities", 0))
		if not sname.is_empty() and acc.has(st_id):
			var e: Dictionary = acc[st_id]
			if float(e["a"]) > 0.0:
				# 国名锚点 = 领土面积加权质心；国内排序按城数（大国有先占权）
				_items.append({
					"tier": Tier.COUNTRY, "text": sname,
					"pos": Vector2(float(e["x"]) / float(e["a"]), float(e["y"]) / float(e["a"])),
					"sort": 10.0 - float(n_cities) * 0.001, "style": "map",
				})
		var cap := str(info.get("capital", ""))
		if cap_pos.has(cap):
			_stars.append({"pos": cap_pos[cap], "id": cap})


## L2 地区视图：本区 + 邻区地区名 / 都城星标+名 / 重镇名（level 3）
func setup_l2(data: L2WorldData) -> void:
	_clear()
	_political_only = true
	_fit_hint = FIT_HINT_L2
	if data == null:
		return
	_map_extent = float(maxi(maxi(data.context_size.x, data.context_size.y), 1))
	# 当前地区名（region_XXX 无 name 数据 → 「地区 N」，与名牌/粒度指示同一口径）：
	# 锚点 = 本区各地块质心均值（L2 tile centroid 为 [y,x] 序，渲染惯例 c[1],c[0]）
	var region_title := data.region_id
	if region_title.begins_with("region_") and region_title.substr(7).is_valid_int():
		region_title = "地区 %d" % region_title.substr(7).to_int()
	if not data.tiles.is_empty():
		var sx := 0.0
		var sy := 0.0
		var n := 0
		for t in data.tiles:
			var c: Array = t.get("centroid", [])
			if c.size() < 2:
				continue
			sx += float(c[1])
			sy += float(c[0])
			n += 1
		if n > 0:
			_items.append({
				"tier": Tier.REGION, "text": region_title,
				"pos": Vector2(sx / float(n), sy / float(n)),
				"sort": 20.0, "style": "map",
			})
	# 邻区名（灰色扩展区方位标识，优先级低于本区）
	for nb in data.neighbors:
		var nd: Dictionary = nb
		var gl: int = int(nd.get("label", 0))
		if gl <= 0:
			continue
		var cpos := _polygons_bbox_center(nd.get("polygons", [nd.get("polygon", [])]))
		if cpos != Vector2.INF:
			_items.append({
				"tier": Tier.REGION, "text": "地区 %d" % gl,
				"pos": cpos, "sort": 21.0, "style": "map",
			})
	# 都城（星 + 名）与重镇（level 3 名）：本区 cities 已是区内城市
	# （城市名数据端还没有——settlement_city_XXX → 「城市 N」占位，照画）
	var caps: Dictionary = {}
	for s in data.states.values():
		var info: Dictionary = s
		caps[str(info.get("capital", ""))] = true
	for c in data.cities:
		var cd: Dictionary = c
		var city_id := str(cd.get("id", ""))
		var pos_v: Variant = cd.get("pos")
		if city_id.is_empty() or not (pos_v is Vector2):
			continue
		var pos := pos_v as Vector2
		if caps.has(city_id):
			_stars.append({"pos": pos, "id": city_id})
			_items.append({
				"tier": Tier.CAPITAL, "text": _city_display_name(city_id),
				"pos": pos, "sort": 0.0, "style": "map",
			})
		elif int(cd.get("level", 1)) >= 3:
			_items.append({
				"tier": Tier.TOWN, "text": _city_display_name(city_id),
				"pos": pos, "sort": 30.0, "style": "map",
			})


## L1 地块视图：聚落名（包内「城市N」占位照画）+ 都城星标（capital_settlement_id）
func setup_l1(data: L1WorldData) -> void:
	_clear()
	_political_only = false  # 聚落语义，全模式可见
	_fit_hint = FIT_HINT_L1
	if data == null:
		return
	_map_extent = float(maxi(data.context_size.y if data.context_size.y > 0 else data.size, 1))
	var caps: Dictionary = {}
	for st_id in data.states:
		var info: Dictionary = data.states[st_id]
		caps[str(info.get("capital_settlement_id", ""))] = true
	for tile in data.tiles:
		if tile.settlement == null:
			continue
		var is_cap := caps.has(tile.settlement.settlement_id)
		var sname := tile.settlement.name
		if sname.is_empty():
			sname = _city_display_name(tile.settlement.settlement_id)
		if is_cap:
			_stars.append({"pos": tile.settlement.position, "id": tile.settlement.settlement_id})
		_items.append({
			"tier": Tier.CAPITAL if is_cap else Tier.CITY,
			"text": sname, "pos": tile.settlement.position,
			"sort": 0.0 if is_cap else 25.0, "style": "paper",
		})


func _clear() -> void:
	_items.clear()
	_stars.clear()
	_last_cam = Vector3.INF
	queue_redraw()


## settlement_city_057 → 「城市 57」（数据端城市名未定稿的占位显示，与 L1 包内
## 「城市N」占位同语言；正式名落地后此处换数据源即可）
func _city_display_name(city_id: String) -> String:
	var parts := city_id.split("_")
	if parts.size() >= 3 and parts[2].is_valid_int():
		return "城市 %d" % parts[2].to_int()
	return city_id


## ===== 相机轮询 =====

func _process(_delta: float) -> void:
	if not visible or (_items.is_empty() and _stars.is_empty()):
		return
	var political := not _political_only \
			or MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL)
	if political != _last_political:
		_last_political = political
		queue_redraw()
	if not political:
		return
	var z := 1.0
	var off := Vector2.ZERO
	if _camera != null:
		z = _camera.get_zoom()
		off = _camera.get_offset()
	var key := Vector3(z, off.x, off.y)
	if key != _last_cam:
		_last_cam = key
		queue_redraw()


## ===== 绘制 =====

func _draw() -> void:
	if _items.is_empty() and _stars.is_empty():
		return
	if _host != null and not _host.visible:   # 视图关闭跟随（headless 安全：直读 visible）
		return
	if _political_only and not MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL):
		return
	var z := 1.0
	var off := Vector2.ZERO
	if _camera != null:
		z = _camera.get_zoom()
		off = _camera.get_offset()
	if z <= 0.0001:
		z = 0.0001
	var vp := get_viewport()
	var vp_size := Vector2(1920, 1080)
	if vp != null:
		vp_size = vp.get_visible_rect().size
	# 可视域（地图坐标）：S = offset + M×zoom → M = (S − offset)/zoom
	var view := Rect2(-off / z, vp_size / z).grow(_map_extent * 0.05)
	var occupied: Array[Rect2] = []
	# 0. 更上一层的标注先占位：王国旗帜 / 名牌（几何与让位规则见 map_label_reserve.gd）。
	# L1/L2 宿主没有这一层，返回空表 = 老行为。
	var reserved: Array[Rect2] = _Reserve.collect(self, z, off)
	occupied.append_array(reserved)
	# 1. 都城标记占位进碰撞集（屏幕域）；压在上层标注上的不画
	var star_r := float(MapTokens.LABEL_CAPITAL_RADIUS)
	var drawn_stars := _Reserve.stars_visible(_stars, reserved, view, z, off, star_r, occupied)
	# 2. 标注候选：阈值过滤 + 视口裁剪 + 优先级排序（sort 小者先落位）
	var cands: Array[Dictionary] = []
	var ratio := _zoom_ratio(z, vp_size)
	for item in _items:
		if not _tier_visible(item["tier"], ratio):
			continue
		if not view.has_point(item["pos"]):
			continue
		cands.append(item)
	cands.sort_custom(func(a, b): return float(a["sort"]) < float(b["sort"]))
	for item in cands:
		_draw_label(item, z, off, occupied)
	# 3. 都城标记最后画（压在文字之上，任何情况下都是清晰完整的符号）
	for st in drawn_stars:
		_draw_capital_marker(st["pos"] * z + off, star_r)


## 显隐阈值表（r = zoom / 视图适配 zoom；MapTokens.LABEL_ZOOM_*）：
## 首都恒显；国名/地区名上限；重镇/城市下限
func _tier_visible(tier: int, r: float) -> bool:
	match tier:
		Tier.COUNTRY:
			return r <= MapTokens.LABEL_ZOOM_COUNTRY_MAX
		Tier.REGION:
			return r <= MapTokens.LABEL_ZOOM_REGION_MAX
		Tier.TOWN:
			return r >= MapTokens.LABEL_ZOOM_TOWN_MIN
		Tier.CITY:
			return r >= MapTokens.LABEL_ZOOM_CITY_MIN
		_:
			return true  # CAPITAL


## 视图适配 zoom = 视口高 × hint / 地图跨度（与各控制器 open() 的整图适配口径粗对齐）
func _zoom_ratio(z: float, vp_size: Vector2) -> float:
	var fit := _fit_hint * vp_size.y / maxf(_map_extent, 1.0)
	return z / fit if fit > 0.0001 else 1.0


## 单条标注（屏幕口径）：绘制点 = 地图坐标 × zoom + offset，fs 直接屏幕像素——
## TextServer 按真实显示字号光栅化（与 UI 同路径，缩放恒清晰）。按锚点候选序
##（面标注居中单候选 / 点标注 右>上>下>左）贪心避让，全碰撞时首都兜底右锚强显、
## 其余丢弃。纯墨字直绘（描边/halo 已退役——毛边来源）。
func _draw_label(item: Dictionary, z: float, off: Vector2, occupied: Array[Rect2]) -> void:
	var tier: int = item["tier"]
	var bold := tier == Tier.COUNTRY or tier == Tier.CAPITAL
	var font := _font_bold if bold else _font_reg
	if font == null:
		return
	var fs := float(_tier_font_size(tier))   # 屏幕像素
	var text: String = item["text"]
	var pos: Vector2 = item["pos"] * z + off   # 地图 → 屏幕
	var tracking := fs * _tier_tracking(tier)
	var text_w := _spaced_width(font, text, fs, tracking)
	var line_h := font.get_height(fs)
	var ascent := font.get_ascent(fs)
	var ink: Color = MapTokens.LABEL_INK_MAP if item["style"] == "map" else MapTokens.LABEL_INK_CITY
	var gap := float(MapTokens.LABEL_ANCHOR_GAP)
	# 锚点候选（文字盒左上角相对锚点）；面标注（国名/地区名）按制图惯例居中单候选。
	# 点标注首候选「右」：都城须让出标记半径（标记最后画，但文字盒先让位不与之重叠）
	var anchors: Array[Vector2] = [Vector2(-text_w * 0.5, -line_h * 0.5)]
	if tier != Tier.COUNTRY and tier != Tier.REGION:
		var lead := gap
		if tier == Tier.CAPITAL:
			lead = float(MapTokens.LABEL_CAPITAL_RADIUS) + gap
		anchors = [
			Vector2(lead, -line_h * 0.5),           # 右（都城：标记缘之外）
			Vector2(-text_w * 0.5, -line_h - gap),  # 上
			Vector2(-text_w * 0.5, gap),            # 下
			Vector2(-text_w - gap, -line_h * 0.5),  # 左
		]
	var pad := float(MapTokens.LABEL_COLLIDE_PAD)
	var chosen := -1
	var chosen_rect := Rect2()
	for i in anchors.size():
		var rect := Rect2(pos + anchors[i], Vector2(text_w, line_h)).grow(pad)
		var hit := false
		for o in occupied:
			if rect.intersects(o):
				hit = true
				break
		if not hit:
			chosen = i
			chosen_rect = rect
			break
	if chosen < 0:
		if tier != Tier.CAPITAL:
			return  # 让位：非首都标注全碰撞即丢弃（贪心避让）
		chosen = 0  # 首都兜底右锚强显（永不静默）
		chosen_rect = Rect2(pos + anchors[0], Vector2(text_w, line_h)).grow(pad)
	occupied.append(chosen_rect)
	# 绘制原点 = 文字盒左上 + 基线偏移；国名走逐字距绘制
	var origin := chosen_rect.position + Vector2(-pad, -pad) + Vector2(0.0, ascent)
	if tracking > 0.0:
		_draw_spaced(font, text, origin, fs, tracking, ink)
	else:
		draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)


## 国名逐字绘制（字距分级——中文无大写，以字距/字重表达层级）；纯墨字直绘
func _draw_spaced(font: Font, text: String, pos: Vector2, fs: float, tracking: float,
		ink: Color) -> void:
	var cursor := pos
	for ch in text:
		draw_string(font, cursor, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
		cursor.x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + tracking


## 含字距的文本总宽（碰撞盒口径，与 _draw_spaced 推进一致）
func _spaced_width(font: Font, text: String, fs: float, tracking: float) -> float:
	if tracking <= 0.0:
		return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := 0.0
	for i in text.length():
		w += font.get_string_size(text[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if i < text.length() - 1:
			w += tracking
	return w


## 分级字距（第三批 C24）：面要素（国名/地区名）拉字距做层级，点要素几乎不拉
func _tier_tracking(tier: int) -> float:
	match tier:
		Tier.COUNTRY:
			return MapTokens.LABEL_COUNTRY_TRACKING
		Tier.REGION:
			return MapTokens.LABEL_REGION_TRACKING
		Tier.CAPITAL:
			return MapTokens.LABEL_CITY_TRACKING
		_:
			return MapTokens.LABEL_CITY_TRACKING


func _tier_font_size(tier: int) -> float:
	match tier:
		Tier.COUNTRY:
			return MapTokens.LABEL_SIZE_COUNTRY
		Tier.REGION:
			return MapTokens.LABEL_SIZE_REGION
		Tier.CAPITAL:
			return MapTokens.LABEL_SIZE_CAPITAL
		_:
			return MapTokens.LABEL_SIZE_CITY


## 都城标记（第三批 C20 重设计）：同心环 + 中心实点（经典制图学首都符号）。
## 三层自下而上：浅色底衬环（读得出）→ 墨色外环（形状）→ 墨色中心点（锚位）。
## 全部尺寸屏幕像素固定（÷zoom），静态符号不做动画。
func _draw_capital_marker(center: Vector2, outer_r: float) -> void:
	if outer_r <= 0.0001:
		return
	var casing_w := float(MapTokens.LABEL_CAPITAL_RING_W
			+ MapTokens.LABEL_CAPITAL_CASING_EXTRA)
	draw_arc(center, outer_r, 0.0, TAU, 48,
		MapTokens.LABEL_CAPITAL_CASING, casing_w, true)
	draw_arc(center, outer_r, 0.0, TAU, 48,
		MapTokens.LABEL_CAPITAL_COLOR, float(MapTokens.LABEL_CAPITAL_RING_W), true)
	draw_circle(center, float(MapTokens.LABEL_CAPITAL_DOT_RADIUS),
		MapTokens.LABEL_CAPITAL_COLOR)


## 多边形组（Vector2 / [y,x] 数组两态兼容）的包围盒中心；空/无效返回 Vector2.INF
func _polygons_bbox_center(polys: Variant) -> Vector2:
	var mn := Vector2.INF
	var mx := -Vector2.INF
	if not (polys is Array):
		return Vector2.INF
	for poly in polys:
		if not (poly is Array or poly is PackedVector2Array):
			continue
		for pp in poly:
			var p: Vector2 = pp if pp is Vector2 else Vector2(float(pp[1]), float(pp[0]))
			mn = mn.min(p)
			mx = mx.max(p)
	if mn == Vector2.INF or mx == Vector2.INF:
		return Vector2.INF
	return (mn + mx) * 0.5
