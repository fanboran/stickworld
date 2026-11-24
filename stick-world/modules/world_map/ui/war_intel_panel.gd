extends PanelContainer
class_name WarIntelPanel
## 战争情报面板（M3 战争情报）—— 战略图侧栏「哪里在打」+ 最近易手摘要。
##
## 内容：
##   标题「战争情报 · N 处开战」
##   进行中战争行：攻方色块 +「攻方名 → 守方名 / 目标 城名」（WorldWarLedger
##     离屏账面对推的战场；玩家在场的真实战斗其易手进下方摘要）
##   「最近易手」区：最近占领摘要（EventBus.territory_captured 环形，经
##     WorldMapIntel.capture_rows）
##
## 数据：refresh_from(intel)（WorldMapIntel.war_intel_changed 驱动 + 打开时重刷，
## deferred 合帧——批量易手（读档对账）只刷一次）；空态（无战争无易手）隐藏
## 不占位（set_shown 语义同 ProvinceStatesPanel）。
##
## 停靠左侧中部（垂直居中、贴左安全边距）：与右侧政权列表对称，避让顶部名牌、
## 底部图例与地图内的切省箭头环。api 经 Content 反查（SettlementTooltip 同款），
## 面板自订阅 EventBus.territory_owner_changed 与 intel.war_intel_changed。

## 面板停靠尺寸（宽固定；高随内容自适应）
const PANEL_WIDTH := 238.0
## 行内色块边长（px）
const SWATCH_SIZE := 10.0

## 空态：无战争无易手时 set_shown 不再显示面板
var _empty := true
## 延迟刷新待办（合帧：同帧多次变更只刷一次）
var _refresh_pending := false

var _title_label: Label = null
var _war_box: VBoxContainer = null
var _capture_section: VBoxContainer = null
var _capture_box: VBoxContainer = null
## 情报中枢（api 经 Content 反查后取；未装配 = 面板保持空态）
var _intel: WorldMapIntel = null


func _ready() -> void:
	theme = StickTheme.create()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 左侧中部：CanvasLayer 直下 Control 用「显式 position + 内容高度回中」，
	# 不依赖 anchor 与自定义最小高的增长方向（审计实测 anchor 方案在
	# 行数变化后把面板甩到 y=-71，整块跑到屏幕上方不可见）。
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = StickTokens.SCREEN_MARGIN
	offset_top = 0.0
	offset_right = StickTokens.SCREEN_MARGIN + PANEL_WIDTH
	offset_bottom = 0.0
	custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	_build_widgets()
	_find_intel()
	visible = false
	resized.connect(_reposition)
	if get_viewport() != null:
		get_viewport().size_changed.connect(_reposition)
	call_deferred("_reposition")
	# 即时知情订阅（C4/M3）：归属易手与战争开收都触发 deferred 合帧刷新
	if EventBus != null and not EventBus.territory_owner_changed.is_connected(_on_intel_dirty):
		EventBus.territory_owner_changed.connect(_on_intel_dirty)
	if _intel != null and not _intel.war_intel_changed.is_connected(_on_intel_dirty):
		_intel.war_intel_changed.connect(_on_intel_dirty)


## 垂直居中到当前视口（内容变化/窗口缩放都回中；x 固定贴左安全边距）。
func _reposition() -> void:
	if not is_inside_tree():
		return
	# CanvasLayer 直下 PanelContainer 会被布局系统给到接近整屏的高度；先收回
	# 内容最小尺寸再回中，否则面板是一根 800px 高的空黑柱（审计实测）。
	reset_size()
	var vp_h: float = get_viewport_rect().size.y
	position = Vector2(StickTokens.SCREEN_MARGIN,
			maxf(24.0, (vp_h - size.y) * 0.5))


func _build_widgets() -> void:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(vbox)
	_title_label = StickKit.label(vbox, "战争情报", StickKit.LabelKind.SECTION)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_war_box = VBoxContainer.new()
	_war_box.add_theme_constant_override("separation", 3)
	_war_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_war_box)
	_capture_section = VBoxContainer.new()
	_capture_section.add_theme_constant_override("separation", 2)
	_capture_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_capture_section)
	_capture_section.add_child(HSeparator.new())
	var cap_title := StickKit.label(_capture_section, "最近易手", StickKit.LabelKind.HINT,
			StickTokens.TEXT_DIM)
	cap_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capture_box = VBoxContainer.new()
	_capture_box.add_theme_constant_override("separation", 2)
	_capture_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capture_section.add_child(_capture_box)


## api 反查（Content/Api，SettlementTooltip 同款路径）→ 情报中枢；
## 顺便补挂信号（api 可能晚于本面板 _ready 初始化，不能只信首帧）。
func _find_intel() -> void:
	var layer := get_parent()
	if layer == null:
		return
	var content: Node = layer.get_node_or_null("Content")
	var api: Node = content.get_node_or_null("Api") if content != null else null
	if api != null and api.has_method("get_intel"):
		_intel = api.get_intel()
	if _intel != null and not _intel.war_intel_changed.is_connected(_on_intel_dirty):
		_intel.war_intel_changed.connect(_on_intel_dirty)


## 情报变化（合帧 deferred：批量易手只刷一次）
func _on_intel_dirty(_a: Variant = null, _b: Variant = null, _c: Variant = null,
		_d: Variant = null, _e: Variant = null) -> void:
	if _refresh_pending:
		return
	_refresh_pending = true
	refresh_from_intel.call_deferred()


## 重刷（intel 数据现查现显）；intel 缺失 = 空态
func refresh_from_intel() -> void:
	_refresh_pending = false
	if _war_box == null:
		return
	var wars: Array = _intel.war_rows() if _intel != null else []
	var caps: Array = _intel.capture_rows() if _intel != null else []
	_clear_rows(_war_box)
	for w in wars:
		_war_box.add_child(_war_row(w))
	_clear_rows(_capture_box)
	for c in caps:
		# 面板是黑玻璃，INK（深墨）文字在黑底上等于隐形；正文走 TEXT_DIM。
		var line := StickKit.label(_capture_box, str(c.get("text", "")),
				StickKit.LabelKind.HINT, StickTokens.TEXT_DIM)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(PANEL_WIDTH - 32.0, 0.0)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_capture_section.visible = not caps.is_empty()
	_title_label.text = "战争情报 · %d 处开战" % wars.size() \
			if not wars.is_empty() else "战争情报"
	_empty = wars.is_empty() and caps.is_empty()
	call_deferred("_reposition")


## 单条战争行：攻方色块 +「攻方名 → 守方名 / 目标 城名」（autowrap 双行可读）
func _war_row(w: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var swatch := ColorRect.new()
	swatch.color = w.get("attacker_color", MapTokens.WAR_CROSS_COLOR)
	swatch.custom_minimum_size = Vector2(SWATCH_SIZE, SWATCH_SIZE)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(swatch)
	var label := StickKit.label(row, "%s → %s\n目标 %s" % [
		str(w.get("attacker_name", "")), str(w.get("defender_name", "")),
		str(w.get("target_name", ""))], StickKit.LabelKind.HINT, StickTokens.TEXT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 显式折行宽：autowrap 标签在 0 宽首轮布局里会逐字折行，把面板最小高度
	# 顶成数百像素；给出确定宽度后高度才是真实两行。
	label.custom_minimum_size = Vector2(PANEL_WIDTH - 32.0 - SWATCH_SIZE - 6.0, 0)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row


func _clear_rows(box: VBoxContainer) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


## 显隐（空态感知）：无战争无易手时无论传什么都保持隐藏。
## 控制器同步视图显隐用本方法，不要直接改 visible（会被空态覆盖语义）。
func set_shown(v: bool) -> void:
	if _intel == null:
		_find_intel()  # api/intel 晚装配补挂（否则面板永久空态）
	var rows_empty: bool = _war_box.get_child_count() == 0 \
			and _capture_box.get_child_count() == 0
	if v and (_refresh_pending or rows_empty):
		refresh_from_intel()  # 打开前先刷一次（情报可能早于开图变化、deferred 未跑）
	visible = v and not _empty
	if visible:
		call_deferred("_reposition")
