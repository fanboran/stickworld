extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：背包·角色屏的字号与皮肤合规（设计语言 §一/§三 落到可跑断言）。
##
## 对一个开着真实数据（FakeService + 播种背包）的 InventoryScreen 遍历可见控件：
##   1 字号下限——可见 Label 一律 ≥ FONT_HINT（不许再出现个位数小字）
##   2 正文类字号——末段 Name/Desc/Count/Value/Stats/Before/After/Delta 的可见
##     Label ≥ FONT_BODY；窗口标题（路径以 TitleBar/Title 结尾）≥ FONT_TITLE。
##     注意 character_card 的 Title 是栏内小标题，不在上面两组，只受第 1 条约束
##   3 皮肤——可见 Button ∈ SketchButton、可见 PanelContainer/Panel ∈ SketchPanel、
##     可见 ProgressBar ∈ SketchProgress（手绘控件族是全局唯一皮肤）
##   4 行高——可见 ItemRow size.y ≥ 36
##   5 强调色预算——可见 SketchButton PRIMARY ≤ 1（全屏唯一琥珀实底钮）
##   6 装备格说明——九格的说明文字（部位名 + 物品名）整体居中在格子正下方（±1px），且没有被截断的字
##   7 容器窗口（与背包屏同一规格）——对开着真实数据的 ContainerScreen 把 1~4 原样再跑一遍；
##     另断言 PRIMARY 钮 0 个（本窗没有主行动钮）、两栏栏名可见且是「容器」「背包」、
##     两个栏头件数可见且非空
## 夹具照 tests/dev/equip_items_shot.gd：播种背包 → 开屏 → 悬停长矛行（右栏出详情卡）
## 再遍历，与玩家实看状态一致。每条断言把违例的节点路径列进失败信息。
## 类引用一律显式 preload（tests/README 禁区：不依赖 class_name 全局注册）。

const TestRunner := preload("res://tests/core/test_runner.gd")
const Tokens := preload("res://modules/ui_global/scripts/theme/stick_tokens.gd")
const SketchBtn := preload("res://modules/ui_global/scripts/sketch/sketch_button.gd")
const SketchPane := preload("res://modules/ui_global/scripts/sketch/sketch_panel.gd")
const SketchBar := preload("res://modules/ui_global/scripts/sketch/sketch_progress.gd")
const InvScreen := preload("res://modules/inventory/ui/inventory_screen.gd")
const ContainerScreen := preload("res://modules/inventory/ui/container_screen.gd")
const PlayerInventory := preload("res://modules/inventory/scripts/player_inventory.gd")
const ItemContainer := preload("res://modules/items/core/item_container.gd")
const ItemRowScript := preload("res://modules/inventory/ui/item_row.gd")

## 正文类 Label 的节点名末段（这些是"读得最多的字"，字号不得低于正文档）
const BODY_NAME_ENDS: Array[String] = [
	"Name", "Desc", "Count", "Value", "Stats", "Before", "After", "Delta",
]


var _runner: TestRunner


## 背包窗口服务桩（InventoryScreen 只消费 service.inventory，同出图自检台）
class FakeService extends Node:
	var inventory: RefCounted = null


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("字号下限: 可见 Label ≥ FONT_HINT", _test_font_floor, true)
	_runner.add_test("正文类字号: Name/Desc/… ≥ FONT_BODY，窗口标题 ≥ FONT_TITLE", _test_body_fonts, true)
	_runner.add_test("皮肤: 按钮/面板/进度条全是手绘控件族", _test_sketch_skin, true)
	_runner.add_test("行高: 可见 ItemRow ≥ 36", _test_row_height, true)
	_runner.add_test("强调色预算: PRIMARY 实底钮 ≤ 1", _test_accent_budget, true)
	_runner.add_test("装备格说明: 文字整体居中在格子正下方且未被截断", _test_slot_captions, true)
	_runner.add_test("容器窗口: 字号 / 皮肤 / 行高 / 栏头", _test_container_window, true)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── 夹具 ────────────────────────────────

## 播种一包数据（同出图自检台：三大件混档 + 部位化小件 + 背包 + 快捷栏预指派）。
## 装备件 = [def_id, 品质]（每件一件）；可堆叠 = [def_id, 件数]
func _seed_inventory(inv) -> void:
	for pair: Array in [
		[&"wpn_sword_001", 3], [&"wpn_sword_001", 1], [&"wpn_spear_001", 2],
		[&"wpn_bow_001", 1], [&"wpn_pickaxe_001", 1], [&"wpn_staff_001", 1],
		[&"shd_wood_001", 2], [&"shd_wood_001", 1],
		[&"arm_head_leather", 2], [&"arm_chest_mail", 3], [&"arm_legs_cloth", 1],
		[&"arm_shoulder_leather", 1], [&"arm_hands_mail", 1], [&"arm_feet_leather", 1],
		[&"arm_back_leather", 1],
		[&"arm_head_mail", 1], [&"arm_chest_leather", 1], [&"arm_chest_plate", 1],
		[&"arm_legs_mail", 1], [&"arm_head_cloth_hood", 1], [&"arm_shoulder_cloth_cape", 1],
		[&"arm_back_leather_quiver", 1],
	]:
		inv.add_item(pair[0], 1, pair[1])
	for pair: Array in [
		[&"ammo_arrow_001", 50], [&"con_bandage", 5], [&"mat_stone", 32], [&"mat_iron", 8],
		[&"con_coin", 86],
	]:
		inv.add_item(pair[0], pair[1])
	for pair: Array in [
		[&"wpn_sword_001", 3], [&"shd_wood_001", 2], [&"arm_head_leather", 2],
		[&"arm_chest_mail", 3], [&"arm_legs_cloth", 1], [&"arm_shoulder_leather", 1],
		[&"arm_hands_mail", 1], [&"arm_feet_leather", 1], [&"arm_back_leather", 1],
	]:
		inv.equip_from_backpack(pair[0], pair[1])
	# 快捷栏预指派（开局口径：1 铁剑 2 长矛 3 短弓 4 铁镐 5 法杖 6 绷带）
	var hotbar: Array[StringName] = [
		&"wpn_sword_001", &"wpn_spear_001", &"wpn_bow_001",
		&"wpn_pickaxe_001", &"wpn_staff_001", &"con_bandage",
	]
	for i in hotbar.size():
		inv.hotbar_assign(i, hotbar[i])


## 造一个开着数据的背包屏，鼠标停在精良长矛行上（右栏切详情卡），返回屏幕根。
## 断言遍历都在这个状态上做：详情卡可见、该行选中，与玩家实看一致。
func _open_with_detail() -> Control:
	var svc := FakeService.new()
	_runner.track_node(svc)
	svc.inventory = PlayerInventory.new()
	_seed_inventory(svc.inventory)
	var screen: Control = _runner.track_node(InvScreen.new())
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	screen.open()
	await get_tree().process_frame
	await get_tree().process_frame
	var spear: Control = screen.find_row(&"wpn_spear_001", 2)
	_runner.assert_not_null(spear, "列表里有精良长矛行（夹具播种失败）")
	if spear != null:
		# 照出图自检台的 _hover：合成鼠标移动经真实 GUI 分发链触发悬停
		var mm := InputEventMouseMotion.new()
		mm.position = spear.get_global_rect().get_center()
		mm.global_position = mm.position
		get_viewport().push_input(mm, true)
		for i in 4:
			await get_tree().process_frame
	_runner.assert_true(screen._detail.is_visible_in_tree(),
			"悬停长矛行后右栏应出详情卡（悬停链不通则后续遍历无意义）")
	return screen


## 造一个开着的容器窗口：背包照播种，容器里放几样（武器 / 盾 / 护甲 / 消耗品 / 材料都有，
## 两栏都出分类块与行），返回屏幕根。
func _open_container() -> Control:
	var svc := FakeService.new()
	_runner.track_node(svc)
	svc.inventory = PlayerInventory.new()
	_seed_inventory(svc.inventory)
	var external: ItemContainer = ItemContainer.new()
	external.add(&"wpn_sword_001", 1, 2)
	external.add(&"shd_wood_001", 1, 3)
	external.add(&"arm_chest_mail", 1, 2)
	external.add(&"con_bandage", 4)
	external.add(&"mat_stone", 20)
	var screen: Control = _runner.track_node(ContainerScreen.new())
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	screen.open_with(external, "村口仓库")
	await get_tree().process_frame
	await get_tree().process_frame
	return screen


# ─────────────────────────────── 遍历与断言 ────────────────────────────────

## 子树全部后代（平铺进 out，含各层）
func _collect(root: Node, out: Array) -> void:
	for child in root.get_children():
		out.append(child)
		_collect(child, out)


## 五条遍历共用：违例路径 + 原因拼一条失败信息
func _assert_no_violations(violations: Array[String], rule: String) -> void:
	_runner.assert_true(violations.is_empty(),
			"%s违例 %d 处：%s" % [rule, violations.size(), "；".join(violations)])


## ① 字号下限：可见 Label 一律 ≥ FONT_HINT
func _test_font_floor() -> void:
	var screen: Control = await _open_with_detail()
	var all: Array = []
	_collect(screen, all)
	var bad: Array[String] = []
	for n in all:
		if n is Label and (n as Label).is_visible_in_tree():
			var fs: int = (n as Label).get_theme_font_size("font_size")
			if fs < Tokens.FONT_HINT:
				bad.append("%s（font_size=%d）" % [String((n as Node).get_path()), fs])
	_assert_no_violations(bad, "可见 Label 字号低于 FONT_HINT=%d 的" % Tokens.FONT_HINT)


## ② 正文类字号：末段在 BODY_NAME_ENDS → ≥ FONT_BODY；TitleBar/Title → ≥ FONT_TITLE
func _test_body_fonts() -> void:
	var screen: Control = await _open_with_detail()
	var all: Array = []
	_collect(screen, all)
	var bad: Array[String] = []
	for n in all:
		var l := n as Label
		if l == null or not l.is_visible_in_tree():
			continue
		var fs: int = l.get_theme_font_size("font_size")
		var p := String(l.get_path())
		if l.name in BODY_NAME_ENDS:
			if fs < Tokens.FONT_BODY:
				bad.append("%s（正文类末段 %s，font_size=%d）" % [p, String(l.name), fs])
		elif p.ends_with("TitleBar/Title") and fs < Tokens.FONT_TITLE:
			bad.append("%s（窗口标题，font_size=%d）" % [p, fs])
	_assert_no_violations(bad, "正文类/窗口标题字号不足（需 ≥%d / ≥%d）的" % [
			Tokens.FONT_BODY, Tokens.FONT_TITLE])


## ③ 皮肤：可见 Button ∈ SketchButton；可见 PanelContainer/Panel ∈ SketchPanel；
##    可见 ProgressBar ∈ SketchProgress
func _test_sketch_skin() -> void:
	var screen: Control = await _open_with_detail()
	var all: Array = []
	_collect(screen, all)
	var bad: Array[String] = []
	for n in all:
		if not (n is CanvasItem) or not (n as CanvasItem).is_visible_in_tree():
			continue
		var p := String((n as Node).get_path())
		if n is Button and not (n is SketchBtn):
			bad.append("%s（Button 不是 SketchButton）" % p)
		elif (n is PanelContainer or n is Panel) and not (n is SketchPane):
			bad.append("%s（面板不是 SketchPanel）" % p)
		elif n is ProgressBar and not (n is SketchBar):
			bad.append("%s（进度条不是 SketchProgress）" % p)
	_assert_no_violations(bad, "平直皮肤控件（未走手绘控件族）")


## ④ 行高：可见 ItemRow size.y ≥ 36（清单行高走 StickTokens.ROW_H）
func _test_row_height() -> void:
	var screen: Control = await _open_with_detail()
	var all: Array = []
	_collect(screen, all)
	var bad: Array[String] = []
	for n in all:
		if n is ItemRowScript and (n as Control).is_visible_in_tree():
			var h: float = (n as Control).size.y
			if h < 36.0:
				bad.append("%s（size.y=%.1f）" % [String((n as Node).get_path()), h])
	_assert_no_violations(bad, "行高低于 36 的 ItemRow")


## ⑤ 强调色预算：可见 SketchButton PRIMARY ≤ 1（主行动钮是全屏唯一琥珀实底钮）
func _test_accent_budget() -> void:
	var screen: Control = await _open_with_detail()
	var all: Array = []
	_collect(screen, all)
	var primaries: Array[String] = []
	for n in all:
		if n is SketchBtn and (n as CanvasItem).is_visible_in_tree() \
				and (n as SketchBtn).kind == SketchBtn.Kind.PRIMARY:
			primaries.append(String((n as Node).get_path()))
	_runner.assert_true(primaries.size() <= 1,
			"PRIMARY 实底钮应 ≤ 1，实得 %d：%s" % [primaries.size(), "；".join(primaries)])


## ⑥ 装备格说明：九格的说明文字整体居中在格子正下方、没有被截断的字。
##   量的是 Caption 里可见 Label 的**并集**——Caption 容器横跨整块 96 宽，中心恒等于
##   格子中心，比容器等于没比。带超宽省略的 Label 最小宽度只有 1px，在居中的 HBox 里
##    不撑满就会被挤成 1px、文字省略成空（物品名整个不显示），所以「没被截断」要单独量。
func _test_slot_captions() -> void:
	var screen: Control = await _open_with_detail()
	var Slot := PlayerInventory.SlotType
	var worn: int = 0
	var bad: Array[String] = []
	for v: int in Slot.values():
		var slot: Control = screen.doll_slot(v)
		var rect := Rect2()
		for lb: Label in slot.get_node("Caption").get_children():
			if not lb.visible:
				continue
			var r: Rect2 = lb.get_global_rect()
			rect = r if rect.size == Vector2.ZERO else rect.merge(r)
			var need: float = lb.get_theme_font("font").get_string_size(lb.text, HORIZONTAL_ALIGNMENT_LEFT,
					-1, lb.get_theme_font_size("font_size")).x
			if r.size.x < need - 0.5:
				bad.append("%s「%s」被截断（占 %.0fpx，文字要 %.0fpx）" % [slot.name, lb.text, r.size.x, need])
		if slot.has_item():
			worn += 1
		if rect.size == Vector2.ZERO:
			continue
		var dx: float = rect.get_center().x - slot.get_node("Cell").get_global_rect().get_center().x
		if absf(dx) > 1.0:
			bad.append("%s 说明文字整体偏离格子中心 %.1fpx" % [slot.name, dx])
	# 夹具九个部位都穿了东西：说明行必须是「部位名 + 物品名」两个词
	_runner.assert_true(worn == Slot.size(), "夹具应九格都有货，实得 %d" % worn)
	_assert_no_violations(bad, "装备格说明（没居中或被截断）")


## ⑦ 容器窗口：一遍遍历把 ①~⑤ 要的东西一起收齐，逐条断言各报各的节点路径。
##   栏头按节点认：栏名 = 名为 ColTitle 的 Label（左栏在先）；件数 = 路径以 Head/Count 结尾
##   的 Label——行内的数量列也叫 Count，但不在栏头下。
func _test_container_window() -> void:
	var screen: Control = await _open_container()
	var all: Array = []
	_collect(screen, all)
	var small_fonts: Array[String] = []
	var body_fonts: Array[String] = []
	var flat_skins: Array[String] = []
	var short_rows: Array[String] = []
	var primaries: Array[String] = []
	var col_titles: Array[String] = []
	var head_counts: Array[String] = []
	var rows_per_column: Dictionary = {}
	for n in all:
		if not (n is CanvasItem) or not (n as CanvasItem).is_visible_in_tree():
			continue
		var p := String((n as Node).get_path())
		# 字号（① ②）与栏头文案
		var l := n as Label
		if l != null:
			var fs: int = l.get_theme_font_size("font_size")
			if fs < Tokens.FONT_HINT:
				small_fonts.append("%s（font_size=%d）" % [p, fs])
			if l.name in BODY_NAME_ENDS and fs < Tokens.FONT_BODY:
				body_fonts.append("%s（正文类末段 %s，font_size=%d）" % [p, String(l.name), fs])
			elif p.ends_with("TitleBar/Title") and fs < Tokens.FONT_TITLE:
				body_fonts.append("%s（窗口标题，font_size=%d）" % [p, fs])
			if l.name == "ColTitle":
				col_titles.append(l.text)
			elif p.ends_with("Head/Count"):
				head_counts.append(l.text)
		# 皮肤（③）
		if n is Button and not (n is SketchBtn):
			flat_skins.append("%s（Button 不是 SketchButton）" % p)
		elif (n is PanelContainer or n is Panel) and not (n is SketchPane):
			flat_skins.append("%s（面板不是 SketchPanel）" % p)
		elif n is ProgressBar and not (n is SketchBar):
			flat_skins.append("%s（进度条不是 SketchProgress）" % p)
		# 行高（④）
		if n is ItemRowScript and (n as Control).size.y < 36.0:
			short_rows.append("%s（size.y=%.1f）" % [p, (n as Control).size.y])
		# 强调色（⑤）：本窗没有主行动钮，一个都不该有
		if n is SketchBtn and (n as SketchBtn).kind == SketchBtn.Kind.PRIMARY:
			primaries.append(p)
		# 夹具对账：两栏都得有行，上面几条才不是空跑
		if n is ItemRowScript:
			var column := "左栏" if p.contains("/Columns/Left/") else "右栏"
			rows_per_column[column] = int(rows_per_column.get(column, 0)) + 1
	_runner.assert_true(int(rows_per_column.get("左栏", 0)) > 0 and int(rows_per_column.get("右栏", 0)) > 0,
			"夹具应两栏都有行，实得 %s" % str(rows_per_column))
	_assert_no_violations(small_fonts,
			"容器窗口可见 Label 字号低于 FONT_HINT=%d 的" % Tokens.FONT_HINT)
	_assert_no_violations(body_fonts, "容器窗口正文类/窗口标题字号不足（需 ≥%d / ≥%d）的" % [
		Tokens.FONT_BODY, Tokens.FONT_TITLE])
	_assert_no_violations(flat_skins, "容器窗口平直皮肤控件（未走手绘控件族）")
	_assert_no_violations(short_rows, "容器窗口行高低于 36 的 ItemRow")
	_runner.assert_true(primaries.is_empty(),
			"容器窗口没有主行动钮，PRIMARY 实底钮应 = 0，实得 %d：%s" % [primaries.size(), "；".join(primaries)])
	_runner.assert_true("/".join(col_titles) == "容器/背包",
			"两栏栏名应可见且依次是 容器 / 背包，实得「%s」" % " / ".join(col_titles))
	_runner.assert_true(head_counts.size() == 2 and not head_counts.has(""),
			"两栏栏头件数应各有可见的一条非空文案，实得 %s" % str(head_counts))
