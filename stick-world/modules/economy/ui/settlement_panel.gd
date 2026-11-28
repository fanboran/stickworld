class_name SettlementPanel
extends StickWindow
## 聚落管理面板 —— 组织与城建的控制中枢（组织 / 生产 / 建造 / 运输 / 情报 五页）。
##
## 设计草稿 = tools/org_sim_web（同一套机制），正片落点见
## docs/技术/架构/数据与契约/聚落经济内核.md。本面板只做展示与转发，规则/数值在
## modules/economy/scripts/sim/*；不直接改状态字典。
##
## 页签门控（模拟台裁决43）在 settlement_gate.gd，页签条 settlement_tab_strip.gd：
## 页签常驻、锁页压暗加锁标并悬停示因，解锁走渐变不闪跳。
##
## 刷新模型（控制台口径：节点稳定、数值活更新）：
##   - 结构指纹（settlement_model.structure_key）：组织/槽位人员/筹建单/施工单环节态/
##     建筑座等结构性事实变了才重建页面节点；
##   - 活绑定（bind）：进度/库存/速率等数值由注册的更新闭包逐拍回填，节点不重建——
##     悬停提示不中断、滚动位置不跳、读条连续。
## 入口：B 键（world/panel_settlement）；装配在 GameRoot.finish_setup。
## 布局：StickWindow FLOATING + 顶部操作区 + 门控页签条 + 滚动页面；各页渲染在
## settlement_view_*.gd / settlement_header.gd（宿主只编排）。

const Gate := preload("res://modules/economy/ui/settlement_gate.gd")
const Model := preload("res://modules/economy/ui/settlement_model.gd")
const Header := preload("res://modules/economy/ui/settlement_header.gd")
const TabStrip := preload("res://modules/economy/ui/settlement_tab_strip.gd")
const TypeFace := preload("res://modules/economy/ui/settlement_type.gd")
const Focus := preload("res://modules/economy/ui/settlement_focus.gd")
## 页签 id → 页面视图 {script, fill}。各页自带 build(panel, box)；fill = 页面自管滚动
## （整页撑满页面区，内部各栏各自滚动——控制台式分栏布局），否则走宿主的纵向滚动。
const VIEWS := {
	"org": {"script": preload("res://modules/economy/ui/settlement_view_org.gd"), "fill": true},
	"prod": {"script": preload("res://modules/economy/ui/settlement_view_production.gd"), "fill": true},
	"build": {"script": preload("res://modules/economy/ui/settlement_view_city.gd"), "fill": true},
	"haul": {"script": preload("res://modules/economy/ui/settlement_view_stock.gd"), "fill": false},
	"intel": {"script": preload("res://modules/economy/ui/settlement_view_overview.gd"), "fill": false},
}
## 活绑定回填节拍（秒）：settlement_changed 逐帧来，面板按节拍合并消费
const TICK := 0.1
## 行内提示停留（秒）
const NOTICE_HOLD := 3.5

var api: Node = null
## 跨页选中态（进结构指纹）：org / slot / building_type / building_idx
var selection := {"org": "", "slot": "", "building_type": "", "building_idx": -1}
## 顶部操作位首见登记（id → true）：跨重建存活，新出现的操作位才播淡入
var header_ops_seen := {}
## 两步确认布防表（{key: 到期毫秒}）：撤下作废筹建 / 解散组织，见 Model.two_step
var armed := {}
## 页面自有的轻状态（进结构指纹，跨重建存活）：扩建位点开在哪一翼 /
## 悬停中的待建型 / 加层步进条是否展开
var ui_state := {"city_menu": "", "placing_type": "", "floor_open": false}
## ESC 的页面优先消费权（如先收扩建位再关面板）；返回 true = 已消费
var escape_handler: Callable = Callable()
## 上次看情报页时的呈报时刻（情报页签「新N」的起算点；看情报页时逐拍跟上）
var _intel_seen_t := -INF

var _tab_index := 0
var _tab_strip: Control = null
var _header: VBoxContainer = null
var _scroll: ScrollContainer = null
var _page_host: Control = null
var _page: VBoxContainer = null
var _veil: Control = null
var _veil_title: Label = null
var _veil_reason: Label = null
var _notice: Label = null
var _bindings: Array = []
var _structure := ""
var _dirty := false
var _tick := 0.0
var _notice_left := 0.0
var _page_gen := 0


func setup(_game_root: Node) -> void:
	add_to_group("settlement_panel")
	api = get_tree().get_first_node_in_group("economy_api")
	# 宽 1560：组织页五列（列宽下限 216 × 5 + 列间 18 × 4 = 1172）加右栏 336 刚好不横向滚动；
	# 高 880：安全矩形（扣掉顶部 HUD 104 / 底部 88）上限 888，留 4 余量。
	window_size = Vector2(1560, 880)
	window_title = "聚落管理"
	behavior = StickWindow.Behavior.FLOATING
	_build_window()
	# 面板标题走全局 FONT_TITLE（窗口骨架的默认口径）；排印口径见 settlement_type.gd
	_title_label.name = "Title"
	var bold: Font = SketchFonts.bold()
	if bold != null:
		_title_label.add_theme_font_override("font", bold)
	if api != null and api.has_signal("settlement_changed"):
		api.settlement_changed.connect(_on_changed)
		if api.has_signal("feed_posted"):
			api.feed_posted.connect(_on_feed)
		if api.is_initialized():
			_sync(true)


## 打开时补刷：面板可能在 API 初始化前就已装配（隐藏态不接收刷新），
## 首次按 B 打开必须重渲染，否则停在「经济内核未初始化」。
func open() -> void:
	super.open()
	if api != null and api.is_initialized():
		_sync(true)
	elif _page != null and _page.get_child_count() == 0:
		_clear_now(_header)
		_clear_now(_page)
		TypeFace.label(_page, "经济内核未初始化（新开局或读档后出现）", TypeFace.Kind.AUX)


# ───────────────────────── 页面契约（视图 / 工装共用） ─────────────────────────

func current_tab_id() -> String:
	return String(Gate.TABS[_tab_index]["id"])


## 切页（页签条、页间跳转、工装共用）。锁页不切，改出行内提示。
func set_tab(tab_id: String) -> void:
	var state := Gate.tab_state(api, tab_id)
	if not bool(state["unlocked"]):
		notify("「%s」页未解锁：%s" % [String(Gate.tab_def(tab_id).get("label", tab_id)),
				String(state["reason"])], "warn")
		return
	_tab_index = Gate.tab_index(tab_id)
	_tab_strip.set_current(tab_id)
	_rebuild(tab_id, true)


## 注册活绑定：每次回填（节拍）调用，页面重建时整体作废。
func bind(updater: Callable) -> void:
	_bindings.append(updater)
	updater.call()   # 先填一次，首帧不留空位


## 玩家操作后立即刷新（不等节拍）。
func request_refresh() -> void:
	if api != null and api.is_initialized():
		_sync(false)


## 行内提示（页签条右端）：拒因 / 警示与成功结果的面板内落点，自动淡去。
## kind = "ok" 写做成的事（正文色），其余按红字（拒因 = 缺人 / 缺料 / 未解锁）。
func notify(text: String, kind: String = "warn") -> void:
	if _notice == null:
		return
	_notice.text = text
	_notice.modulate = StickTokens.DANGER if kind != "ok" else StickTokens.TEXT
	_notice_left = NOTICE_HOLD


## 选中组织（组织页右栏控制面板）；slot 非空 = 展开该槽位操作。
func select_org(org_id: String, slot_name: String = "") -> void:
	selection = {"org": org_id, "slot": slot_name, "building_type": "", "building_idx": -1}
	_rebuild("org", false)


## 跳到建造页的某座建筑（生产页工序列 → 内部结构/软装）。
func focus_building(building_type: String, idx: int) -> void:
	selection = {"org": "", "slot": "", "building_type": building_type, "building_idx": idx}
	_tab_index = Gate.tab_index("build")
	_tab_strip.set_current("build")
	_rebuild("build", true)


## 剖视图点设备 → 右栏产线配置滚到该工序行并短促高亮（选中 / 滚动 / 高亮的规则在 settlement_focus.gd）。
func focus_step(org_id: String, step_id: String) -> void:
	Focus.focus_step(self, org_id, step_id)


# ───────────────────────── 刷新编排 ─────────────────────────

## ESC 先给页面消费（扩建位点开着＝先收它），没消费才关面板。
func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	var esc := key != null and key.pressed and not key.is_echo() and key.keycode == KEY_ESCAPE
	if visible and esc and escape_handler.is_valid():
		if bool(escape_handler.call()):
			get_viewport().set_input_as_handled()
			return
	super._unhandled_input(event)


func _process(delta: float) -> void:
	if _notice_left > 0.0:
		_notice_left -= delta
		if _notice_left <= 0.0 and _notice != null:
			_notice.text = ""
	if not visible or api == null or not api.is_initialized() or not _dirty:
		return
	_tick += delta
	if _tick < TICK:
		return
	_tick = 0.0
	_dirty = false
	_sync(false)


func _on_changed() -> void:
	if visible:
		_dirty = true


func _on_feed(text: String, level: String) -> void:
	if visible and (level == "bad" or level == "warn"):
		notify(text, level)


func _sync(instant: bool) -> void:
	if api == null or not api.is_initialized() or _page == null:
		return
	var tab_id := current_tab_id()
	if tab_id == "intel":
		_intel_seen_t = _feed_head_t()
	var states := Gate.all_tab_states(api)
	var tags: Dictionary = Gate.tab_badges(api, _intel_seen_t)
	_tab_strip.set_states(states, tags["badges"], tags["notes"])
	var key := _key(tab_id)
	if instant or key != _structure:
		_rebuild(tab_id, instant)
	else:
		for updater in _bindings:
			updater.call()
	_update_veil(states)


func _key(tab_id: String) -> String:
	return Model.structure_key(api, "%s|%s|%s" % [tab_id, str(selection), str(ui_state)])


## 呈报流最新一条的时刻（没有呈报＝当前时钟）：情报页签「新N」以它为已读线。
func _feed_head_t() -> float:
	var feed: Array = api.state.feed
	return float((feed[feed.size() - 1] as Dictionary).get("t", 0.0)) if not feed.is_empty() else api.get_hours()


## 重建当前页：旧节点同帧摘除释放（不走 queue_free——新旧并存一帧会顶出双倍布局
## 即闪跳）；跨页切换拍旧页快照淡出、新页淡入；同页结构变化保留滚动位置。
func _rebuild(tab_id: String, cross_fade: bool) -> void:
	var snapshot := _snapshot_page() if cross_fade else null
	var keep_scroll := not cross_fade and _page.get_child_count() > 0
	var scroll_y := _scroll.scroll_vertical if keep_scroll else 0
	_page_gen += 1
	var gen := _page_gen
	_structure = _key(tab_id)
	_bindings.clear()
	_clear_now(_header)
	_clear_now(_page)
	Header.build(self, _header)
	var view: Dictionary = VIEWS[tab_id]
	# 自管滚动的页：禁滚轴
	if bool(view.get("fill", false)):
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	else:
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL   # 自管滚动的页：禁滚轴向上撑满页面区
	(view["script"] as GDScript).build(self, _page)
	_scroll.scroll_vertical = scroll_y
	if keep_scroll:
		_restore_scroll(scroll_y, gen)
	if snapshot != null:
		_fade_over(snapshot)
	_page.modulate.a = 0.0
	var tw := _page.create_tween()
	tw.tween_property(_page, "modulate:a", 1.0, StickTokens.T_PANEL * 1.5)


func _restore_scroll(y: int, gen: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if is_instance_valid(_scroll) and gen == _page_gen:
		_scroll.scroll_vertical = y


## 拍页面区快照（上次出帧）：切页时叠在新页上淡出，做成交叉过渡。
func _snapshot_page() -> Texture2D:
	if DisplayServer.get_name() == "headless" or _page_host == null or not is_inside_tree():
		return null
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return null
	var scale := Vector2(img.get_width(), img.get_height()) / get_viewport().get_visible_rect().size
	var r := _page_host.get_global_rect()
	var src := Rect2i(Vector2i((r.position * scale).floor()), Vector2i((r.size * scale).floor()))
	src = src.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
	if src.size.x < 4 or src.size.y < 4:
		return null
	return ImageTexture.create_from_image(img.get_region(src))


func _fade_over(snapshot: Texture2D) -> void:
	var overlay := TextureRect.new()
	overlay.texture = snapshot
	overlay.stretch_mode = TextureRect.STRETCH_SCALE
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page_host.add_child(overlay)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page_host.move_child(overlay, _page_host.get_child_count() - 2)   # 蒙版之下、页面之上
	var tw := overlay.create_tween()
	tw.tween_property(overlay, "modulate:a", 0.0, StickTokens.T_PANEL * 1.5)
	tw.tween_callback(overlay.queue_free)


func _update_veil(states: Array) -> void:
	var idx := Gate.tab_index(current_tab_id())
	var locked := not bool(states[idx].get("unlocked", true))
	if locked:
		var label := String(Gate.TABS[idx]["label"])
		_veil_title.text = "「%s」页已上锁" % label
		_veil_reason.text = "%s\n在编即解锁：去组织页点该空槽（自动任命）。" % String(states[idx].get("reason", ""))
	if locked == _veil.visible:
		return
	if locked:
		_veil.visible = true
		_veil.modulate.a = 0.0
		var tw := _veil.create_tween()
		tw.tween_property(_veil, "modulate:a", 1.0, StickTokens.T_PANEL * 3.0)
	else:
		var tw2 := _veil.create_tween()
		tw2.tween_property(_veil, "modulate:a", 0.0, StickTokens.T_PANEL)
		tw2.tween_callback(func() -> void: _veil.visible = false)


## 旧节点立即摘离（当帧起不再参与布局），释放延到帧末——信号回调里触发的重建不会
## 释放正在派发事件的节点（accept_event / 悬停回调踩空壳）。
static func _clear_now(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


# ───────────────────────── 骨架 ─────────────────────────

## 内容装配（StickWindow 已建无遮罩骨架）：顶部操作区 → 页签条 → 页面 → 页脚。
## 骨架节点点名（Window / Body / Header / TabRow / PageHost / Page），合规单测的失败信息靠它们读得懂。
func _build_content() -> void:
	_panel.name = "Window"
	_body.name = "Body"
	_header = VBoxContainer.new()
	_header.name = "Header"
	_header.add_theme_constant_override("separation", 4)
	_body.add_child(_header)
	var strip_row := HBoxContainer.new()
	strip_row.name = "TabRow"
	strip_row.add_theme_constant_override("separation", 10)
	_body.add_child(strip_row)
	_tab_strip = UIKit.widget(TabStrip, "TabStrip")
	_tab_strip.tab_selected.connect(set_tab)
	_tab_strip.locked_pressed.connect(func(tab_id: String) -> void:
		var state := Gate.tab_state(api, tab_id)
		notify("「%s」页未解锁：%s" % [String(Gate.tab_def(tab_id).get("label", tab_id)),
				String(state["reason"])], "warn"))
	strip_row.add_child(_tab_strip)
	_notice = TypeFace.label(strip_row, "", TypeFace.Kind.AUX, StickTokens.DANGER, "Notice")
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# 页面区：裁剪容器 + 滚动页；蒙版（锁页卡）盖其上
	_page_host = MarginContainer.new()
	_page_host.name = "PageHost"
	_page_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page_host.clip_contents = true
	_body.add_child(_page_host)
	_scroll = ScrollContainer.new()
	_scroll.name = "PageScroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page_host.add_child(_scroll)
	_page = VBoxContainer.new()
	_page.name = "Page"
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 12)
	_scroll.add_child(_page)
	_veil = _build_veil()
	_page_host.add_child(_veil)
	TypeFace.label(_body, "B / ESC 关闭 · 点空槽＝自动任命 · 悬停看详情 · 锁页页签悬停示因",
			TypeFace.Kind.AUX, Color.TRANSPARENT, "Footer")


## 锁页蒙版：当前页被上锁（在编被撤走）时不强行跳页，盖一张锁卡说明缺谁，页面压暗留在原位。
func _build_veil() -> Control:
	var veil := ColorRect.new()
	veil.name = "Veil"
	veil.color = Color(StickTokens.WINDOW_BG, 0.9)
	veil.visible = false
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(center)
	var card := StickKit.panel(center, SketchPanel.Tone.DARK)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	_veil_title = TypeFace.label(box, "", TypeFace.Kind.CARD, StickTokens.DANGER, "Title")
	_veil_reason = TypeFace.label(box, "", TypeFace.Kind.BODY, Color.TRANSPARENT, "Reason")
	_veil_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_veil_reason.custom_minimum_size = Vector2(440, 0)
	var btn := TypeFace.button(box, "回到组织页", func() -> void: set_tab("org"),
			StickKit.ButtonKind.ACCENT, TypeFace.BTN_H)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	return veil
