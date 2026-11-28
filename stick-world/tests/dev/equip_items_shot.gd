extends Node
## dev 工装：装备界面出图 + 点击链自检（背包·角色屏 / 容器窗口）。
##
## 出图三张（1920×1080，存 temp/shots_equip/）：
##   01  背包屏总览：立绘 + 9 装备格 + 背包列表 + 右栏总览态（没悬停物品）
##   02  鼠标停在一件武器行上：该行选中（琥珀底）+ 右栏的详情与「换上后」对比
##   03  容器窗口（左外部容器 / 右玩家背包）
##
## 点击链自检（真实输入事件经 Viewport.push_input 走 GUI 分发，不碰系统鼠标）：
##   列表行左键穿上 / 右键指派与取消 / 装备格点卸下 / 关闭钮 / 容器两侧转移，
##   外加容器窗口三项：有遮罩（铺满视口）/ 两栏栏头（栏名 + 件数）/ 关闭钮关窗。
## 任一项不过 → 退出码 1（stdout 有 [FAIL] 行），出图照存方便判读。
## 取节点一律走屏的工装入口（InventoryScreen：find_row / doll_slot / close_button；
## ContainerScreen：find_row / column_head / dim / close_button），不认场景树内部路径。
## 找不到行时报 FAIL 并跳过后续点击，不让自检崩在中途。
##
## 运行（带窗；经 tools/dev/shot.sh 起在不可见桌面上）：
##   bash tools/dev/shot.sh res://tests/dev/equip_items_shot.tscn

const InvScreenScript := preload("res://modules/inventory/ui/inventory_screen.gd")
const ContainerScreenScript := preload("res://modules/inventory/ui/container_screen.gd")
const PlayerInventoryScript := preload("res://modules/inventory/scripts/player_inventory.gd")
const ItemContainerScript := preload("res://modules/items/core/item_container.gd")

const OUT_DIR := "res://../temp/shots_equip"
const SHOT_INVENTORY := OUT_DIR + "/01_inventory_doll.png"
const SHOT_DETAIL := OUT_DIR + "/02_detail_weapon.png"
const SHOT_CONTAINER := OUT_DIR + "/03_container.png"
## 截图前等的帧数（布局排完 + 沸腾贴图出帧）
const SETTLE_FRAMES: int = 12

var _fails: int = 0
var _checks: int = 0


## 背包窗口服务桩（InventoryScreen / ContainerScreen 只消费 service.inventory）
class FakeService extends Node:
	var inventory: RefCounted = null


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	get_window().size = Vector2i(1920, 1080)
	var svc := FakeService.new()
	add_child(svc)
	svc.inventory = PlayerInventoryScript.new()
	_seed_inventory(svc.inventory)
	var Slot := PlayerInventoryScript.SlotType
	var inv: RefCounted = svc.inventory

	# ── ① 背包屏总览 ──
	var inv_screen: Control = _open_inventory(svc)
	await _wait_frames(SETTLE_FRAMES)
	_save(SHOT_INVENTORY)
	_check("纸娃娃骨架就绪", inv_screen._portrait.has_rig())
	_check("纸娃娃 9 槽齐", inv_screen._slots.size() == 9)
	var main_cell: Control = inv_screen.doll_slot(Slot.MAIN_HAND).get_node("Cell")
	_check("装备格 64×64", main_cell.size.x == 64.0 and main_cell.size.y == 64.0)
	_check("装备格说明文字居中", _captions_centered(inv_screen))
	_check("没悬停时右栏是总览态", inv_screen._overview.visible)

	# ── ② 武器行的详情对比卡（鼠标停在长矛行上）──
	var spear: Control = inv_screen.find_row(&"wpn_spear_001", 2)
	_check("列表里有精良长矛行", spear != null)
	if spear != null:
		_hover(spear)
		await _wait_frames(4)
		_check("悬停 → 详情卡显示这件", _card_text(inv_screen._detail).contains("长矛"))
		_check("悬停的行选中（琥珀底）",
				(spear as SketchButton).kind == SketchButton.Kind.ACCENT
				and spear.is_visible_in_tree())
		_check("全屏至多一枚琥珀实底钮（实得 %d）" % _primary_count(get_tree().root),
				_primary_count(get_tree().root) <= 1)
	_save(SHOT_DETAIL)

	# ── 点击链：列表行左键 = 穿上 ──
	var before: StringName = _worn_id(inv, Slot.MAIN_HAND)
	var before_count: int = inv.count_of(before)
	if spear != null:
		await _click(_center(spear))
	_check("行左键穿上长矛（主手 %s → 长矛）" % before,
			_worn_id(inv, Slot.MAIN_HAND) == &"wpn_spear_001")
	_check("穿上后详情卡报「已穿上」", _card_text(inv_screen._detail).contains("已穿上"))
	_check("旧武器回背包", inv.count_of(before) == before_count + 1)

	# ── 点击链：装备格主手 = 卸下回背包 ──
	var spear_count: int = inv.count_of(&"wpn_spear_001", 2)
	await _click(_center(main_cell))
	_check("点纸娃娃主手格卸下（主手清空）",
			_worn_id(inv, Slot.MAIN_HAND) == &"")
	_check("卸下的长矛回背包", inv.count_of(&"wpn_spear_001", 2) == spear_count + 1)
	_check("卸下后详情卡报「已卸下」", _card_text(inv_screen._detail).contains("已卸下"))

	# ── 点击链：行右键 = 取消指派 / 再右键 = 指派到下一空格 ──
	_check("长矛开局指派在快捷栏 2", inv.hotbar[1] == &"wpn_spear_001")
	spear = inv_screen.find_row(&"wpn_spear_001", 2)
	_check("卸下后列表里有长矛行", spear != null)
	if spear != null:
		await _click(_center(spear), MOUSE_BUTTON_RIGHT)
	_check("右键取消指派", not inv.hotbar.has(&"wpn_spear_001"))
	spear = inv_screen.find_row(&"wpn_spear_001", 2)
	if spear != null:
		await _click(_center(spear), MOUSE_BUTTON_RIGHT)
	_check("再右键指派到下一空格", inv.hotbar.has(&"wpn_spear_001"))

	# ── 点击链：关闭钮 ──
	await _click(_center(inv_screen.close_button()))
	_check("关闭钮关窗", not inv_screen.visible)

	# ── ③ 容器窗口 + 两侧转移 ──
	var external := ItemContainerScript.new()
	external.add(&"wpn_sword_001", 1, 2)
	external.add(&"shd_wood_001", 1, 1)
	external.add(&"arm_chest_mail", 1, 2)
	external.add(&"arm_head_cloth_hood", 1, 1)
	external.add(&"con_bandage", 4)
	# 对面留的余量要装得下背包那一整堆（石料堆叠上限 50；32 + 10 才转得完，
	# 20 的话按上限截断会剩 2 件，「整类转完」这条断言就永远过不了）
	external.add(&"mat_stone", 10)
	external.add(&"con_coin", 120)
	var container_screen: Control = ContainerScreenScript.new()
	add_child(container_screen)
	container_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	container_screen.setup(null, svc)
	container_screen.open_with(external, "村口仓库")
	await _wait_frames(SETTLE_FRAMES)

	# 容器窗口与背包屏同一规格的两项：遮罩铺满视口、两栏栏头有栏名与件数
	var Col := ContainerScreenScript.Column
	var dim: Control = container_screen.dim()
	var dim_rect: Rect2 = dim.get_global_rect()
	var vp_rect: Rect2 = get_viewport().get_visible_rect()
	_check("容器窗口有遮罩（遮罩 %.0f×%.0f，视口 %.0f×%.0f）" % [
			dim_rect.size.x, dim_rect.size.y, vp_rect.size.x, vp_rect.size.y],
			dim.is_visible_in_tree() and dim_rect.is_equal_approx(vp_rect))
	var left_head: Array = container_screen.column_head(Col.CONTAINER)
	var right_head: Array = container_screen.column_head(Col.BAG)
	_check("两栏标题与件数（左「%s」%s · 右「%s」%s）" % [
			(left_head[0] as Label).text, (left_head[1] as Label).text,
			(right_head[0] as Label).text, (right_head[1] as Label).text],
			_column_head_ok(left_head, "容器") and _column_head_ok(right_head, "背包"))
	_save(SHOT_CONTAINER)

	var n_band: int = inv.count_of(&"con_bandage")
	var ext_band: Control = container_screen.find_row(&"con_bandage", 1, Col.CONTAINER)
	if ext_band != null:
		await _click(_center(ext_band))
	_check("容器左键转 1 件到背包（绷带 %d → %d）" % [n_band, inv.count_of(&"con_bandage")],
			inv.count_of(&"con_bandage") == n_band + 1 and external.count_of(&"con_bandage") == 3)
	var n_stone: int = inv.count_of(&"mat_stone")
	var bag_stone: Control = container_screen.find_row(&"mat_stone", 1, Col.BAG)
	if bag_stone != null:
		await _reveal(bag_stone)
		await _click(_center(bag_stone), MOUSE_BUTTON_RIGHT)
	_check("容器右键整类转完（石料 %d → 0）" % n_stone,
			inv.count_of(&"mat_stone") == 0 and external.count_of(&"mat_stone") == 10 + n_stone)
	# 出图前把两栏滚回顶部（看全栏头与分类块）：上一步为了右键石料把背包栏滚下去了
	for row in [container_screen.find_row(&"wpn_sword_001", 2, Col.CONTAINER),
			container_screen.find_row(&"wpn_sword_001", 3, Col.BAG)]:
		if row != null:
			_scroll_to_top(row)
	await _wait_frames(SETTLE_FRAMES)
	_save(SHOT_CONTAINER)

	# 关闭钮（照背包屏那项：合成点击经真实 GUI 分发）；关窗 = 隐藏 + 解绑容器
	await _click(_center(container_screen.close_button()))
	_check("容器窗口关闭钮关窗（visible=%s，容器%s）" % [
			container_screen.visible, "已解绑" if container_screen._external == null else "仍绑着"],
			not container_screen.visible and container_screen._external == null)
	# 让关窗的点击音放完再退：声音还在播就退出，引擎收尾时会把 AudioStreamPlayback 记成泄漏噪音
	await _wait_frames(SETTLE_FRAMES * 2)

	print("EQUIP-SHOT-EXIT checks=%d fails=%d" % [_checks, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


# ─────────────────────────────── 夹具 ────────────────────────────────

## 穿戴几件（三大件混档 + 部位化小件 + 背包），背包留可试穿的件。
## 装备件 = [def_id, 品质]（每件一件）；可堆叠 = [def_id, 件数]
func _seed_inventory(inv) -> void:
	for pair: Array in [
		[&"wpn_sword_001", 3], [&"wpn_sword_001", 1], [&"wpn_spear_001", 2],
		[&"wpn_bow_001", 1], [&"wpn_pickaxe_001", 1], [&"wpn_staff_001", 1],
		[&"wpn_axe_001", 1], [&"wpn_hammer_001", 1], [&"wpn_halberd_001", 1],
		[&"wpn_crossbow_001", 1], [&"wpn_sling_001", 1],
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
	# 快捷栏预指派（开局口径：1 铁剑 2 长矛 3 短弓 4 铁镐 5 法杖 6 绷带
	# 7 战斧 8 战锤 9 长戟 0 手弩；投石索留在背包）
	var hotbar: Array[StringName] = [
		&"wpn_sword_001", &"wpn_spear_001", &"wpn_bow_001",
		&"wpn_pickaxe_001", &"wpn_staff_001", &"con_bandage",
		&"wpn_axe_001", &"wpn_hammer_001", &"wpn_halberd_001", &"wpn_crossbow_001",
	]
	for i in hotbar.size():
		inv.hotbar_assign(i, hotbar[i])


func _open_inventory(svc: Node) -> Control:
	var screen: Control = InvScreenScript.new()
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.setup(null, svc)
	screen.open()
	return screen


# ─────────────────────────────── 输入与查找 ────────────────────────────────

## 推一对按下/抬起（真实 GUI 分发路径：Viewport → 命中控件的 _gui_input）
func _click(at: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = button
	press.pressed = true
	press.position = at
	press.global_position = at
	get_viewport().push_input(press, true)
	var release: InputEventMouseButton = press.duplicate()
	release.pressed = false
	get_viewport().push_input(release, true)
	await _wait_frames(3)


## 鼠标移到控件中心（触发 mouse_entered → 悬停链）
func _hover(c: Control) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = _center(c)
	mm.global_position = mm.position
	get_viewport().push_input(mm, true)


func _center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


## 把行滚进所在滚动区的可视范围再点：行在折叠线外时中心点落在滚动区之外，
## 合成点击会打到别处（玩家真实操作前总会先滚动，自检要照做）
func _reveal(c: Control) -> void:
	var scroll := _scroll_of(c)
	if scroll != null:
		scroll.ensure_control_visible(c)
	await _wait_frames(2)


## 控件所在的滚动区（向上找到的第一个 ScrollContainer；没有返回 null）
func _scroll_of(c: Control) -> ScrollContainer:
	var p: Node = c.get_parent()
	while p != null and not p is ScrollContainer:
		p = p.get_parent()
	return p as ScrollContainer


## 把控件所在滚动区滚回顶部（出图前用：看全栏头与分类块）
func _scroll_to_top(c: Control) -> void:
	var scroll := _scroll_of(c)
	if scroll != null:
		scroll.scroll_vertical = 0


## 容器窗口一栏的栏头 [栏名 Label, 件数 Label]：栏名可见且是指定的词、件数可见且非空
func _column_head_ok(head: Array, title: String) -> bool:
	var name_label: Label = head[0]
	var count_label: Label = head[1]
	return name_label.is_visible_in_tree() and name_label.text == title \
			and count_label.is_visible_in_tree() and not count_label.text.is_empty()


func _worn_id(inv: RefCounted, slot: int) -> StringName:
	var s = inv.get_equipped(slot)
	return s.def_id if s != null and not s.is_empty() else &""


## 控件子树里当前显示的全部文字（判读详情卡现在显示什么；藏着的节点不算）
func _card_text(root: Node) -> String:
	var out: String = ""
	if root is Label and (root as Label).is_visible_in_tree():
		out += (root as Label).text + "\n"
	if root is Button and (root as Button).is_visible_in_tree():
		out += (root as Button).text + "\n"
	for child in root.get_children():
		out += _card_text(child)
	return out


## 子树里可见的琥珀实底钮数（SketchButton PRIMARY 档）
func _primary_count(root: Node) -> int:
	var n: int = 0
	if root is SketchButton and (root as SketchButton).kind == SketchButton.Kind.PRIMARY \
			and (root as SketchButton).is_visible_in_tree():
		n += 1
	for child in root.get_children():
		n += _primary_count(child)
	return n


## 九个装备格的说明文字（部位名 + 物品名）都水平居中在格子（Cell）正下方、没有被截断的字。
## 量的是 Caption 里**可见 Label 的并集**，不是 Caption 容器本身——容器横跨整块 96 宽，
## 中心恒等于格子中心，比它等于没比（曾因此漏掉「物品名被挤成 1px、整个不显示」）。
## 有毛病时打出具体哪一格、差多少，方便定位。
func _captions_centered(inv_screen: Control) -> bool:
	var Slot := PlayerInventoryScript.SlotType
	for v: int in Slot.values():
		var slot: Control = inv_screen.doll_slot(v)
		var fault: String = _caption_fault(slot)
		if not fault.is_empty():
			print("  装备格说明 %s%s" % [slot.name, fault])
			return false
	return true


## 说明行的毛病（空串 = 没毛病）：有字被截断，或文字整体没落在格子中心 ±1px 内
func _caption_fault(slot: Control) -> String:
	var rect := Rect2()
	for lb: Label in slot.get_node("Caption").get_children():
		if not lb.visible:
			continue
		var r: Rect2 = lb.get_global_rect()
		rect = r if rect.size == Vector2.ZERO else rect.merge(r)
		var need: float = lb.get_theme_font("font").get_string_size(lb.text, HORIZONTAL_ALIGNMENT_LEFT,
				-1, lb.get_theme_font_size("font_size")).x
		if r.size.x < need - 0.5:
			return "：「%s」被截断（占 %.0fpx，文字要 %.0fpx）" % [lb.text, r.size.x, need]
	if rect.size == Vector2.ZERO:
		return ""
	var dx: float = rect.get_center().x - slot.get_node("Cell").get_global_rect().get_center().x
	if absf(dx) > 1.0:
		return "：说明文字整体偏离格子中心 %.1fpx" % dx
	return ""


func _check(what: String, ok: bool) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("[OK]  " if ok else "[FAIL]", " ", what)


func _save(path: String) -> void:
	var img: Image = get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path))
	print("SHOT-SAVED ", ProjectSettings.globalize_path(path), " ", img.get_size(),
			" window=", get_window().size)


func _wait_frames(n: int) -> void:
	for i in n:
		await RenderingServer.frame_post_draw
