class_name AchievementWallPanel
extends StickScreen
## 图章墙 —— 成就的一页式陈列（07-成就系统 §一/§三）。
##
## 平权清单按类目分组；已获得 = 全彩图标 + 获得时刻，未获得 = 灰暗剪影（看得见
## 轮廓，知道自己缺什么）+ 条件说明；点选一枚在页脚详情行展示全量信息。
## 数据源 = AchievementAPI（定义表 + 解锁记录），悬停 tooltip 与点选详情并行。
## 挂 EMPIRE_PANEL 模态层（顶栏「成就」/K 键经接管工厂路由到本面板）。

const ICON_SIZE := 44.0
const GRID_COLS := 5
## 图章卡最小体量（等宽铺满网格：旧实现只报内容自然宽，5 列挤在左侧一半，
## 右侧整片空黑，读作没排完）
const STAMP_MIN := Vector2(96.0, 96.0)
## 未获得剪影的调制色（灰暗但留轮廓可辨）
const SILHOUETTE := Color(0.28, 0.3, 0.36, 0.62)


func _init() -> void:
	# 大界面体量：15 枚图章分组陈列需要竖向滚动余量
	panel_size = Vector2(780, 660)
	panel_title = "成就"

var _detail: Label = null
var _count_label: Label = null


func _build_content() -> void:
	StickKit.label(_body, "每一枚都是亲手做成的一件事——收集即为记录。", StickKit.LabelKind.HINT)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	_build_wall(scroll)
	# 详情行（点选一枚展示全量信息）
	StickKit.separator(_body)
	_detail = StickKit.label(_body, "点选一枚图章查看详情", StickKit.LabelKind.HINT)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(0, 44)
	# 底栏：计数 + 关闭
	_count_label = StickKit.label(_footer, _count_text(), StickKit.LabelKind.BODY,
			StickTokens.ACCENT)
	_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	StickKit.auto_button(_footer, "关闭（ESC）", close)


## 按类目分组的图章墙（组内平权逐枚直列，无稀有度排布差异）
func _build_wall(scroll: ScrollContainer) -> void:
	var defs := AchievementAPI.get_achievement_defs()
	var groups: Dictionary = {}   # 类目 → 行数组（保清单顺序）
	var order: Array = []
	for def: Dictionary in defs:
		var cat := String(def.get("category", "其他"))
		if not groups.has(cat):
			groups[cat] = []
			order.append(cat)
		(groups[cat] as Array).append(def)
	var flow := VBoxContainer.new()
	flow.add_theme_constant_override("separation", 10)
	# ScrollContainer 的子节点默认按内容自然宽，不铺满会只剩左半列（网格再设
	# EXPAND 也分不到额外宽）；两者都吃满，图章才会按 5 列铺开。
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(flow)
	for cat: String in order:
		StickKit.section(flow, cat)
		var grid := GridContainer.new()
		grid.columns = GRID_COLS
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		flow.add_child(grid)
		for def: Dictionary in (groups[cat] as Array):
			grid.add_child(_make_stamp(def))


func _make_stamp(def: Dictionary) -> PanelContainer:
	var def_id := String(def.get("id", ""))
	var unlocked := AchievementAPI.is_unlocked(def_id)
	var card := SketchPanel.new()
	card.tone = SketchPanel.Tone.LIGHT if unlocked else SketchPanel.Tone.DARK
	card.custom_minimum_size = STAMP_MIN
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(box)
	var icon := TextureRect.new()
	var tex := StickIcons.tex(StringName(String(def.get("icon", ""))))
	if tex != null:
		icon.texture = tex
	icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.modulate = Color.WHITE if unlocked else SILHOUETTE
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(icon)
	var name_l := Label.new()
	name_l.text = String(def.get("name_zh", def_id))
	name_l.add_theme_font_size_override("font_size", StickTokens.FONT_HINT)
	# 未获得不再是 TEXT_FAINT（32% 在黑底上只剩影子，看不清缺什么）；
	# 与剪影图标同档，保持"可辨"但不与已获得抢。
	name_l.add_theme_color_override("font_color",
			StickTokens.TEXT if unlocked else StickTokens.TEXT_DIM)
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(name_l)
	# 悬停 + 点选详情（07 §三：悬停显示名称与获得条件）
	var cond := String(def.get("condition_desc", ""))
	if unlocked:
		card.tooltip_text = "已获得 · %s\n条件：%s" % [_unlock_day_text(def_id), cond]
	else:
		card.tooltip_text = "未获得\n条件：%s" % cond
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed \
				and event.button_index == MOUSE_BUTTON_LEFT:
			_show_detail(def, unlocked))
	return card


func _show_detail(def: Dictionary, unlocked: bool) -> void:
	var cond := String(def.get("condition_desc", ""))
	if unlocked:
		_detail.text = "%s（已获得 · %s）——%s" % [
			String(def.get("name_zh", "")), _unlock_day_text(String(def.get("id", ""))), cond]
	else:
		_detail.text = "%s（未获得）——%s" % [String(def.get("name_zh", "")), cond]


func _unlock_day_text(def_id: String) -> String:
	for record: AchievementRecord in AchievementAPI.get_records():
		if record != null and record.def_id == def_id:
			return "第 %d 天" % (int(record.unlocked_at / 24.0) + 1)
	return ""


func _count_text() -> String:
	var defs := AchievementAPI.get_achievement_defs()
	var owned := 0
	for def: Dictionary in defs:
		if AchievementAPI.is_unlocked(String(def.get("id", ""))):
			owned += 1
	return "已收集 %d / %d" % [owned, defs.size()]
