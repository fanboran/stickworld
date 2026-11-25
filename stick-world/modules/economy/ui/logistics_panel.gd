class_name LogisticsNetworkPanel
extends StickScreen
## 物流网络（L · world/panel_logistics）—— 拉动制储运的只读总览 + 收货政策开关。
##
## 数据源 = economy API（同模块）：
##   - intake 收货政策（三类基础原料，逐个可开关；关=产地堆积、开=回运入库）
##   - 仓库分类容量 vs 当前库存（每类容量 = 收货仓库座数 × 单座容量）
##   - 产地场地堆（buffers，terrain|goods_id → 数量）
##   - 厂内半成品（wip）+ 各组织停摆原因（stall_info）
## 面板每 1s 自刷新（只重写动态文本/进度条，不重建开关控件）。

const DB := preload("res://modules/economy/scripts/economy_db.gd")

const CATEGORY_LABELS: Dictionary = {
	"basic": "基础", "mat": "材料", "prod": "制品", "wip": "半成品",
}
const INTAKE_NOTES: Dictionary = {
	"log": "原木：关=留在林地堆，开=运回仓库",
	"iron_ore": "铁矿石：关=留在矿洞堆，开=运回仓库",
	"crops": "作物：关=留在田头堆，开=运回仓库",
}

var _api: Node = null
var _bars: Dictionary = {}       # category -> SketchProgress
var _bar_labels: Dictionary = {} # category -> Label
var _buffer_box: VBoxContainer = null
var _wip_box: VBoxContainer = null
var _stall_box: VBoxContainer = null
var _wear_label: Label = null
var _refresh_cd: float = 0.0


func setup(api: Node) -> void:
	_api = api
	panel_size = Vector2(820, 612)
	panel_title = "物流网络"
	bg_alpha = 0.62
	# 构建由 present_empire_screen 统一调用（与占位/成就墙同一路径，避免重复建窗）
	set_process(true)


func _process(delta: float) -> void:
	_refresh_cd -= delta
	if _refresh_cd > 0.0 or not visible:
		return
	_refresh_cd = 1.0
	_refresh_dynamic()


func _build_content() -> void:
	StickKit.label(_body, "拉动制：产地先堆、仓库按需回运；半成品在厂内等待下一道工序。", StickKit.LabelKind.HINT)
	if _api == null or not _api.has_method("is_initialized") or not _api.is_initialized():
		StickKit.label(_body, "聚落经济尚未初始化——建立聚落后再来。", StickKit.LabelKind.HINT, StickTokens.WARN)
		StickKit.auto_button(_footer, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)
		return
	_add_intake_section()
	_add_capacity_section()
	_buffer_box = _add_dynamic_section("产地场地堆")
	_wip_box = _add_dynamic_section("厂内半成品")
	_stall_box = _add_dynamic_section("停摆组织")
	_wear_label = StickKit.label(_body, "", StickKit.LabelKind.HINT)
	StickKit.auto_button(_footer, "关闭（ESC）", close, StickKit.ButtonKind.NORMAL, 26.0)
	_refresh_dynamic()


## 收货政策：三类基础原料独立开关
func _add_intake_section() -> void:
	StickKit.label(_body, "收货政策", StickKit.LabelKind.SECTION)
	var intake: Dictionary = _api.get_intake()
	for goods_id in ["log", "iron_ore", "crops"]:
		var row := StickKit.row(_body, 10)
		var cb := SketchCheckButton.new()
		cb.button_pressed = bool(intake.get(goods_id, false))
		cb.toggled.connect(func(on: bool) -> void:
			_api.set_intake(goods_id, on)
			StickKit.toast(self, "%s %s" % [DB.goods_name(goods_id), "开始回运" if on else "改为产地堆积"], "info"))
		row.add_child(cb)
		var name_l := Label.new()
		name_l.text = DB.goods_name(goods_id)
		name_l.custom_minimum_size = Vector2(96, 0)
		name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name_l)
		StickKit.label(row, String(INTAKE_NOTES.get(goods_id, "")), StickKit.LabelKind.HINT)


## 仓库分类容量
func _add_capacity_section() -> void:
	StickKit.label(_body, "仓库容量", StickKit.LabelKind.SECTION)
	for category in ["basic", "mat", "prod", "wip"]:
		var cap: float = _api.get_category_cap(category)
		if cap <= 0.0:
			continue
		var row := StickKit.row(_body, 10)
		var name_l := Label.new()
		name_l.text = String(CATEGORY_LABELS.get(category, category))
		name_l.custom_minimum_size = Vector2(72, 0)
		name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name_l)
		var bar := SketchProgress.new()
		bar.max_value = maxf(cap, 1.0)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(260, 12)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(bar)
		_bars[category] = bar
		var value_l := Label.new()
		value_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(value_l)
		_bar_labels[category] = value_l


func _add_dynamic_section(title: String) -> VBoxContainer:
	StickKit.label(_body, title, StickKit.LabelKind.SECTION)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	_body.add_child(box)
	return box


func _refresh_dynamic() -> void:
	if _api == null or _buffer_box == null:
		return
	for category in _bars:
		var total: float = _api.get_category_total(category)
		var cap: float = _api.get_category_cap(category)
		(_bars[category] as SketchProgress).max_value = maxf(cap, 1.0)
		(_bars[category] as SketchProgress).value = total
		(_bar_labels[category] as Label).text = "%d / %d" % [int(total), int(cap)]
	_fill_buffers()
	_fill_wip()
	_fill_stalls()
	var wear: Dictionary = _api.state.wear if _api.get("state") != null else {}
	_wear_label.text = "手推车累计磨损 %.1f · 军械累计磨损 %.1f（磨损到限即报废，需木器坊/锻造坊补产）" % [
			float(wear.get("cart", 0.0)), float(wear.get("sword", 0.0))]


func _fill_buffers() -> void:
	_clear(_buffer_box)
	var buffers: Dictionary = _api.get_buffers()
	var shown := 0
	for key in buffers:
		var amount := float(buffers[key])
		if amount <= 0.0:
			continue
		var parts := String(key).split("|")
		var terrain := String(parts[0]) if parts.size() > 0 else ""
		var goods_id := String(parts[1]) if parts.size() > 1 else ""
		StickKit.label(_buffer_box, "%s堆 · %s：%d" % [
				_terrain_name(terrain), DB.goods_name(goods_id), int(amount)], StickKit.LabelKind.BODY)
		shown += 1
	if shown == 0:
		StickKit.label(_buffer_box, "产地无堆积——收货政策打开时原料会及时回运。", StickKit.LabelKind.HINT)


func _fill_wip() -> void:
	_clear(_wip_box)
	var wip: Dictionary = _api.get_wip()
	var totals: Dictionary = {}
	for org_id in wip:
		var rows: Dictionary = wip[org_id]
		for wip_id in rows:
			totals[wip_id] = float(totals.get(wip_id, 0.0)) + float(rows[wip_id])
	if totals.is_empty():
		StickKit.label(_wip_box, "厂内无半成品。", StickKit.LabelKind.HINT)
		return
	var keys := totals.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return float(totals[a]) > float(totals[b]))
	for i in mini(keys.size(), 6):
		var wip_id: String = keys[i]
		StickKit.label(_wip_box, "%s：%.1f" % [DB.goods_name(wip_id), float(totals[wip_id])],
				StickKit.LabelKind.BODY)


func _fill_stalls() -> void:
	_clear(_stall_box)
	var shown := 0
	for org_id_v in _api.get_order():
		var org_id := String(org_id_v)
		var info: String = _api.get_stall_info(org_id)
		if info.is_empty():
			continue
		var org: Dictionary = _api.get_org(org_id)
		StickKit.label(_stall_box, "%s：%s" % [String(org.get("name", org_id)), info],
				StickKit.LabelKind.BODY, StickTokens.WARN)
		shown += 1
		if shown >= 6:
			break
	if shown == 0:
		StickKit.label(_stall_box, "所有组织运转正常。", StickKit.LabelKind.HINT)


func _clear(box: VBoxContainer) -> void:
	for c in box.get_children():
		c.queue_free()


func _terrain_name(terrain: String) -> String:
	match terrain:
		"树林": return "林地"
		"矿洞": return "矿洞"
		"耕地": return "田头"
	return terrain

## 覆盖 StickScreen：帝国面板为瞬态（每次打开新建），关闭即销毁，不残留隐藏实例
func close() -> void:
	super.close()
	queue_free()
