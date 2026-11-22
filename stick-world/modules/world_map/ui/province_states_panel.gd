extends PanelContainer
class_name ProvinceStatesPanel
## 战略图政权列表侧栏（需求 9）—— 当包各政权逐行「色块 + 政权名 + 都城名 +
## 账面实力（城数·人口·守军）」。
##
## 数据两源：①当前 L1 包的 states（state_id/name/color/capital_settlement_id）+
## tiles[].settlement（name/position），由控制器在 open / 切省后经 set_data 注入
## （包切换即整表刷新）；②政权账面聚合（WorldState.cities/factions 经
## WorldStateView 只读视图——城数/总人口/总守军，M2 观测与消费侧），账面未装载
## （世界未开局/旧档）时聚合为 0，行回退纯静态展示不崩。
##
## 排序：玩家政权置顶（若在列）→ 账面人口降序 → state_id 升序（确定性）。
## 行点击 = 打开该政权详情面板（走控制器注入的 detail_fn；入口缺失兜底回退
## 聚焦都城 focus_fn；本文件不认识相机/api，只出 id）。
##
## 停靠右侧中部（垂直居中、贴右安全边距）：避让右下图例（MapLegend）、
## 地图内的切省箭头环、顶部名牌与右上粒度指示器。
## 面板底 = 主题自带 SketchStyle 手绘贴图（与图例/指示器同一皮肤语言）；
## 行多时在面板内滚动（13~17 城邦一屏内可读）。
##
## 无政权数据（包为空）时隐藏——同 MapLegend 空态语义，set_shown 一律走本文件。
## 根 IGNORE 鼠标（不挡地图拖拽），行按钮照常收点击（mouse_filter 逐控件判定）。

## 面板停靠尺寸（贴右缘、竖直居中；高容标题 + 13 行，超出滚动；
## 宽度留足「色块+政权名+都城名」一行不裁）
const PANEL_SIZE := Vector2(248.0, 420.0)
## 行内色块边长（px）
const SWATCH_SIZE := 12.0
## 行内容左右内边距（按钮自绘底贴边，内容内缩一圈）
const ROW_PAD := 8.0
## 行高（两行内容：政权名+都城 / 账面实力；比单行按钮高，见 _add_row）
const ROW_H := 40.0

## 行激活回调（控制器注入；收 state_id → 打开政权详情面板）
var detail_fn: Callable = Callable()
## 行聚焦回调（控制器注入；收 settlement_id → 相机聚焦都城所在地块。
## 详情面板「定位都城」与 detail_fn 缺失时的兜底共用）
var focus_fn: Callable = Callable()

var _title_label: Label = null
var _scroll: ScrollContainer = null
var _rows_box: VBoxContainer = null
## 当前行按钮（重建时全清；测试/调试读取）
var _rows: Array[Button] = []
## 当前条目（state_id/name/color/capital/settlement_id + 账面聚合；与 _rows 同序，
## 测试断言排序与聚合用）
var _entries: Array[Dictionary] = []
## 世界账面只读视图（_ready 绑 /root/WorldState；未绑定 = 聚合全 0）
var _view: WorldStateView = null
## 空态：无政权数据时 set_shown 不再显示面板
var _empty := true


func _ready() -> void:
	theme = StickTheme.create()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 右侧中部：anchor = 右缘 + 垂直居中，再由 offset 收敛到固定尺寸矩形
	# （CanvasLayer 直下 Control 必须自设 anchors 与 offsets，只设 anchors 会保持旧矩形跑位）
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	offset_right = -StickTokens.SCREEN_MARGIN
	offset_left = offset_right - PANEL_SIZE.x
	offset_top = -PANEL_SIZE.y * 0.5
	offset_bottom = PANEL_SIZE.y * 0.5
	custom_minimum_size = PANEL_SIZE
	_build_widgets()
	_view = WorldStateView.from_node(self)
	visible = false


func _build_widgets() -> void:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vbox)
	_title_label = StickKit.label(vbox, "政权", StickKit.LabelKind.SECTION)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(_scroll)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 4)
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_rows_box)


## 喂当前包数据（控制器 open / 切省后调用）：整表重建政权行；null/无政权 = 空态隐藏。
## 行序 = 玩家置顶 → 账面人口降序 → state_id 升序（账面视图统一排序，见
## WorldStateView.faction_rows）；账面未装载时人口全 0，退化为 state_id 字典序。
func set_data(data: L1WorldData) -> void:
	if _rows_box == null:
		return
	for b in _rows:
		_rows_box.remove_child(b)
		b.queue_free()
	_rows.clear()
	_entries.clear()
	if data != null:
		# 账面聚合一次取全表（单遍扫城），行内只查表不重算
		var ledger := {}
		for row in _view.faction_rows():
			ledger[str(row.get("state_id", ""))] = row
		for state_id in data.states:
			_entries.append(_state_entry(data, str(state_id), ledger))
		# 账面有而包静态表无的政权补行（运行时新政权——玩家成政权后的首枚即此
		# 形态：城在包内、政权不在包 states 表）：名/色取账面与 PoliticalLut 图色，
		# 都城反查包内聚落名；补行后统一走玩家置顶排序
		var known := {}
		for e in _entries:
			known[str(e.get("state_id", ""))] = true
		for row in ledger.values():
			var sid := str(row.get("state_id", ""))
			if known.has(sid) or sid.is_empty():
				continue
			var capital_id := str(row.get("capital_settlement_id", ""))
			var capital_name := capital_id
			var sref: SettlementRef = data.get_settlement(capital_id)
			if sref != null and not sref.name.is_empty():
				capital_name = sref.name
			var fname := str(row.get("name", ""))
			_entries.append({
				"state_id": sid,
				"name": fname if not fname.is_empty() else sid,
				"color": WorldMapIntel.faction_color(sid),
				"capital": capital_name,
				"settlement_id": capital_id,
				"n_cities": int(row.get("n_cities", 0)),
				"population": int(row.get("population", 0)),
				"garrison": int(row.get("garrison", 0)),
				"is_player": bool(row.get("is_player", sid == WorldStateView.PLAYER_FACTION_ID)),
			})
		WorldStateView.sort_faction_rows(_entries)
		for e in _entries:
			_add_row(e)
	_empty = _rows.is_empty()
	if _empty:
		visible = false
		return
	if _title_label != null:
		_title_label.text = "政权 · %d" % _rows.size()
	_refresh_row_width()


## 单条政权行数据（state_id/name/color/capital 都城名/settlement_id 都城聚落
## + 账面聚合 n_cities/population/garrison/is_player，取自 faction_rows 全表）
func _state_entry(data: L1WorldData, state_id: String, ledger: Dictionary) -> Dictionary:
	var info: Dictionary = data.states.get(state_id, {})
	var capital_id := str(info.get("capital_settlement_id", ""))
	var capital_name := ""
	for tile in data.tiles:
		if tile.settlement != null and tile.settlement.settlement_id == capital_id:
			capital_name = tile.settlement.name
			break
	if capital_name.is_empty():
		capital_name = capital_id
	var row: Dictionary = ledger.get(state_id, {})
	return {
		"state_id": state_id,
		"name": str(info.get("name", state_id)),
		"color": data.get_state_color(state_id),
		"capital": capital_name,
		"settlement_id": capital_id,
		# 账面聚合（未装载 = 全 0，行回退纯静态展示）
		"n_cities": int(row.get("n_cities", 0)),
		"population": int(row.get("population", 0)),
		"garrison": int(row.get("garrison", 0)),
		"is_player": bool(row.get("is_player", state_id == WorldStateView.PLAYER_FACTION_ID)),
	}


## 单行：手绘按钮底 + 两行内容「色块 + 政权名 + 都城名 / 账面实力」
## （内容挂按钮的子控件，点击整行 = 打开政权详情；子控件 IGNORE 鼠标，不抢按钮点击）
func _add_row(e: Dictionary) -> void:
	var row := StickKit.sketch_button(_rows_box, "", _on_row_pressed.bind(e),
			StickKit.ButtonKind.PAPER, ROW_H)
	row.custom_minimum_size = Vector2(0.0, ROW_H)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.tooltip_text = "打开 %s 政权详情 · %s" % [str(e.get("name", "")),
			WorldStateView.faction_stats_line(e)]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Button 非容器：子控件不进自动布局，用 FULL_RECT 锚点铺满按钮矩形再内缩
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.offset_left = ROW_PAD
	box.offset_right = -ROW_PAD
	box.offset_top = 3.0
	box.offset_bottom = -3.0
	row.add_child(box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var swatch := ColorRect.new()
	swatch.color = e.get("color", Color.GRAY)
	swatch.custom_minimum_size = Vector2(SWATCH_SIZE, SWATCH_SIZE)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(swatch)
	# PAPER 纸底是亮面：行内文字用深墨（TEXT_DIM/TEXT_FAINT 是暗底近白，纸底上隐形）
	var name_label := StickKit.label(top, str(e.get("name", "")), StickKit.LabelKind.HINT,
			StickTokens.INK)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cap_label := StickKit.label(top, str(e.get("capital", "")),
			StickKit.LabelKind.TINY, Color(StickTokens.INK, 0.62))
	cap_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 第二行：账面实力（城数·人口·守军；小字浅墨）
	var stats_label := StickKit.label(box, WorldStateView.faction_stats_line(e),
			StickKit.LabelKind.TINY, Color(StickTokens.INK, 0.55))
	stats_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.append(row)


func _on_row_pressed(e: Dictionary) -> void:
	# 行点击 = 打开政权详情（详情面板内再有「定位都城」）；详情入口缺失兜底
	# 退回旧行为：相机聚焦都城所在地块
	var state_id := str(e.get("state_id", ""))
	if not state_id.is_empty() and detail_fn.is_valid():
		detail_fn.call(state_id)
		return
	var sid := str(e.get("settlement_id", ""))
	if not sid.is_empty() and focus_fn.is_valid():
		focus_fn.call(sid)


## 行宽 = 面板固定可视宽（面板宽 - 行内边距圈；再预留竖滚动条位，滚动条出现时
## 不裁行右缘）。⚠️ 不挂 _scroll.resized 动态对齐：行高增为两行后内容溢出滚动区，
## 首帧滚动条出现即发 resized，布局途中再改行 min size 会触发引擎布局重入
## 段崩（实测探针 6/6 复现「Object was deleted while awaiting a callback」风暴 +
## signal 11；面板宽为常量，本无动态对齐的必要）。set_data 重建行后调用一次。
func _refresh_row_width() -> void:
	var w := PANEL_SIZE.x - ROW_PAD * 2.0 - 14.0
	for b in _rows:
		b.custom_minimum_size = Vector2(w, ROW_H)


## 当前行条目（测试/调试读取；与 _rows 同序）
func entries() -> Array[Dictionary]:
	return _entries


## 显隐（空态感知）：无政权时无论传什么都保持隐藏。
## 控制器同步视图显隐用本方法，不要直接改 visible（会被空态覆盖语义）。
func set_shown(v: bool) -> void:
	visible = v and not _empty


## 当前政权行数（测试/调试读取）
func row_count() -> int:
	return _rows.size()
