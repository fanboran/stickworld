class_name InventoryScreen
extends Control
## 背包·角色屏（E 键模态）：左「角色」立绘 + 九个装备格 + 属性摘要 / 中「背包」分类
## 列表 / 右「详情」对比卡与行动钮。
##
## 布局：三栏骨架与全部几何声明在 inventory_screen.tscn（UI 布局单一真相源）；本脚本
## 只实例化列表的行与分类块、往场景里声明好的节点填内容。全屏根由装配器经
## UIKit.full_rect() 创建（modules/inventory/setup.gd）。字号与颜色一律取 StickTokens
## （.tscn 引用不了常量，进树时贴到 Label 上）。面板与按钮全是手绘控件族。
## 强调色纪律：琥珀只在选中行（SketchButton ACCENT 档）与主行动钮（PRIMARY 档）。
##
## 交互（点击制，无拖拽）：
##   鼠标停在列表行 = 选中该行（琥珀底），右栏显示详情与「换上后」对比
##   左键列表行 / 主行动钮 = 穿上（装备）/ 使用（消耗品）；穿在身上的件 = 卸下
##   右键列表行 /「指派快捷栏」= 指派到快捷栏下一空格（已指派则取消）
##   点有货的装备格 = 卸下回背包；停在装备格上 = 看穿在那儿的这一件
## 做完一个动作，右栏钉住这次的结果（已穿上 / 已卸下 / 没穿上），鼠标一动再跟悬停走
## ——否则列表一重建，光标底下换了一行，回执立刻被顶掉。
## 数据只经 PlayerInventory 的换装与容器入口（本屏不改背包数据结构）；对比数值全在
## ItemPresenter（动作之前算好）。与 StickScreen 同契约：open / close / toggle / is_open。
## 动作编排（穿上 / 使用 / 卸下 / 指派）在子域助手 inventory_screen_actions.gd（持本宿主
## 回引）；本文件只留骨架、刷新、悬停选中与回执出口。

## 三栏骨架场景
const LAYOUT_SCENE: PackedScene = preload("res://modules/inventory/ui/inventory_screen.tscn")
const ROW_SCENE: PackedScene = preload("res://modules/inventory/ui/item_row.tscn")
const GROUP_SCENE: PackedScene = preload("res://modules/inventory/ui/item_group.tscn")
## 动作子域（RefCounted，持本宿主回引）
const ActionsHelper := preload("res://modules/inventory/ui/inventory_screen_actions.gd")

# 骨架场景里的节点路径（相对骨架根）
const _P_FRAME := "Panel/Frame"
const _P_TITLE := _P_FRAME + "/TitleBar/Title"
const _P_CLOSE := _P_FRAME + "/TitleBar/CloseButton"
const _P_HINT := _P_FRAME + "/Hint"
const _P_COLUMNS := _P_FRAME + "/Columns"
const _P_DOLL := _P_COLUMNS + "/Left/Doll"
const _P_SUMMARY := _P_COLUMNS + "/Left/Summary"
const _P_MID := _P_COLUMNS + "/Mid"
const _P_COUNT := _P_MID + "/Head/Count"
const _P_NOTE := _P_MID + "/Head/Note"
const _P_SCROLL := _P_MID + "/Scroll"
const _P_LIST := _P_MID + "/Scroll/List"
const _P_EMPTY := _P_MID + "/Empty"
const _P_RIGHT := _P_COLUMNS + "/Right"
const _P_OVERVIEW := _P_RIGHT + "/Overview"
const _P_CHARACTER := _P_RIGHT + "/Overview/Character"
const _P_DETAIL := _P_RIGHT + "/Detail"

var _inv: PlayerInventory = null
var _game_root: Node = null
var _layout: Control = null
var _portrait: EquipPortrait = null
var _detail: ItemDetailCard = null
var _char: CharacterCard = null
## 动作子域助手（穿上 / 使用 / 卸下 / 指派）
var _actions: RefCounted = null
var _list: VBoxContainer = null
var _scroll: ScrollContainer = null
var _count: Label = null
var _note: Label = null
var _empty: Label = null
var _overview: VBoxContainer = null
## 装备槽（PlayerInventory.SlotType）→ EquipSlot
var _slots: Dictionary = {}
var _rows: Array[ItemRow] = []
## 属性摘要的行 [Key Label, Value Label]
var _summary: Array = []
var _refresh_queued: bool = false
## 当前选中的行 [def_id, qual]（空 = 没有选中）
var _selected: Array = []
## 动作回执钉住的截止时刻（毫秒时间戳；0 = 没钉）——期间悬停不改右栏
var _hold_until_ms: int = 0
## 卸下后要闪一下的那一行 [def_id, qual]（列表重建时对上号就闪）
var _flash_pending: Array = []


func _ready() -> void:
	# 模态骨架自声明 ALWAYS：背包屏打开即暂停，面板要在总闸落下后仍可交互
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_layout()


## 装配入口（setup.gd / 工装：先挂树再调）。
func setup(game_root: Node, service: Node) -> void:
	_game_root = game_root
	_inv = service.inventory
	_build_layout()
	_inv.inventory_changed.connect(queue_refresh)
	_inv.equipment_changed.connect(queue_refresh)
	refresh()


# ─────────────────────────────── 开关 ────────────────────────────────

func open() -> void:
	visible = true
	_portrait.set_active(true)
	_selected = []
	_flash_pending = []
	_hold_until_ms = 0
	_note.text = ""
	_show_overview()
	refresh()


func close() -> void:
	visible = false
	_portrait.set_active(false)


func toggle() -> void:
	if is_open():
		close()
	else:
		open()


func is_open() -> bool:
	return visible


# ─────────────────────────────── 骨架 ────────────────────────────────

## 实例化三栏骨架并接线（幂等：_ready 与 setup 谁先到都只建一次）
func _build_layout() -> void:
	if _layout != null:
		return
	_layout = LAYOUT_SCENE.instantiate() as Control
	_layout.name = "Layout"
	add_child(_layout)
	_actions = ActionsHelper.new(self)
	_portrait = _layout.get_node(_P_DOLL + "/Portrait") as EquipPortrait
	for child in (_layout.get_node(_P_DOLL) as Node).get_children():
		var slot := child as EquipSlot
		if slot != null:
			slot.activated.connect(_actions.slot_activated)
			slot.hover_changed.connect(_on_slot_hover)
			_slots[slot.slot_index] = slot
	_detail = _layout.get_node(_P_DETAIL) as ItemDetailCard
	_detail.primary_pressed.connect(_actions.primary)
	_detail.assign_pressed.connect(_actions.assign)
	_char = _layout.get_node(_P_CHARACTER) as CharacterCard
	_list = _layout.get_node(_P_LIST)
	_scroll = _layout.get_node(_P_SCROLL)
	_count = _layout.get_node(_P_COUNT)
	_note = _layout.get_node(_P_NOTE)
	_empty = _layout.get_node(_P_EMPTY)
	_overview = _layout.get_node(_P_OVERVIEW)
	for row in (_layout.get_node(_P_SUMMARY) as Node).get_children():
		_summary.append([(row as Node).get_node("Key"), (row as Node).get_node("Value")])
	_type_labels()
	var close_button := _layout.get_node(_P_CLOSE) as Button
	close_button.pressed.connect(close)
	InvUiType.button_feel(close_button, true)


## 场景里写死的那些字：字号与颜色从 Token 贴。栏目标题走正文色——琥珀只留给
## 选中行与主行动钮（设计语言 §1.2）。
func _type_labels() -> void:
	InvUiType.label(_layout.get_node(_P_TITLE) as Label, StickTokens.FONT_TITLE)
	InvUiType.label(_layout.get_node(_P_HINT) as Label, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)
	for path in [_P_COLUMNS + "/Left/ColTitle", _P_MID + "/Head/ColTitle", _P_RIGHT + "/ColTitle"]:
		InvUiType.label(_layout.get_node(path) as Label, StickTokens.FONT_SECTION)
	InvUiType.label(_count, StickTokens.FONT_SECTION, StickTokens.TEXT_DIM)
	InvUiType.label(_note, StickTokens.FONT_SECTION, StickTokens.TEXT_DIM)
	InvUiType.label(_empty, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)
	for pair: Array in _summary:
		InvUiType.label(pair[0] as Label, StickTokens.FONT_BODY, StickTokens.TEXT_DIM)
		InvUiType.label(pair[1] as Label, StickTokens.FONT_HUD)


# ─────────────────────────────── 刷新 ────────────────────────────────

## 背包 / 装备信号洪峰（一次换装连发两个信号）合并到帧末一刷；屏关着时不刷（开屏必刷）。
func queue_refresh() -> void:
	if not visible or _refresh_queued:
		return
	_refresh_queued = true
	refresh.call_deferred()


## 重读背包：立绘、装备格、列表、属性摘要、角色状态。右栏不在这里动——它跟悬停走。
func refresh() -> void:
	_refresh_queued = false
	if _inv == null:
		return
	_portrait.refresh(_inv)
	for slot: int in _slots:
		var w: EquipSlot = _slots[slot]
		w.set_locked(slot == PlayerInventory.SlotType.OFF_HAND and _inv.is_offhand_locked())
		w.set_stack(_inv.get_equipped(slot))
	_rebuild_list()
	var rows: Array = ItemPresenter.overview_rows(_inv.equip_stats())
	for i in _summary.size():
		(_summary[i][0] as Label).text = String((rows[i] as Dictionary)["label"])
		(_summary[i][1] as Label).text = String((rows[i] as Dictionary)["value"])
	_char.refresh(_get_entity())


## 背包列表重建：按 分组 → 部位 → 材质 → 名称 → 品质 排成一张表（排序与分组在
## ItemPresenter，容器自己的条目序是存档口径）。
func _rebuild_list() -> void:
	_rows.clear()
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	var entries: Array = ItemPresenter.sort_entries(_inv.bag.entries())
	_count.text = "" if entries.is_empty() else "%d 项" % entries.size()
	_scroll.visible = not entries.is_empty()
	_empty.visible = entries.is_empty()
	if entries.is_empty():
		return
	var counts: Dictionary = {}
	for e: Dictionary in entries:
		var g: int = ItemPresenter.group_index((e["def"] as ItemDef).category)
		counts[g] = int(counts.get(g, 0)) + 1
	var group: ItemGroup = null
	var last_group: int = -1
	for e: Dictionary in entries:
		var def: ItemDef = e["def"]
		var g: int = ItemPresenter.group_index(def.category)
		if g != last_group:
			group = GROUP_SCENE.instantiate() as ItemGroup
			_list.add_child(group)
			group.set_title("%s（%d）" % [ItemPresenter.group_name(def.category), counts[g]])
			last_group = g
		_rows.append(_make_row(group.rows_box(), e))
	_apply_selection()


func _make_row(box: VBoxContainer, e: Dictionary) -> ItemRow:
	var def: ItemDef = e["def"]
	var qual: int = int(e.get("qual", ItemQuality.NORMAL))
	var row: ItemRow = ROW_SCENE.instantiate() as ItemRow
	box.add_child(row)
	row.setup(e["def_id"], qual, int(e["count"]))
	row.show_tooltip = false
	row.hotbar_key = _hotbar_key_of(def.id)
	row.dimmed = def.is_equipment() and not _inv.can_equip(def.id)
	row.left_clicked.connect(_actions.row_left)
	row.right_clicked.connect(_actions.toggle_assign)
	row.hover_changed.connect(_on_row_hover)
	# 刚卸下的那一件回到列表：这一行从暗浮到亮（动作回执落在它身上）
	if not _flash_pending.is_empty() and _flash_pending[0] == def.id \
			and int(_flash_pending[1]) == qual:
		_flash_pending = []
		row.flash()
	return row


## 列表里 (def_id, qual) 那一行（找不到返回 null；工装用）
func find_row(def_id: StringName, qual: int) -> ItemRow:
	for row in _rows:
		if row.def_id == def_id and row.qual == qual:
			return row
	return null


## 某个装备槽的格子（工装用）
func doll_slot(slot: int) -> EquipSlot:
	return _slots.get(slot, null)


## 关闭钮（工装用真实点击关窗）
func close_button() -> Button:
	return _layout.get_node(_P_CLOSE) as Button


func _hotbar_key_of(def_id: StringName) -> int:
	var i: int = _inv.hotbar.find(def_id)
	return 0 if i < 0 else (i + 1) % PlayerInventory.HOTBAR_SIZE


func _apply_selection() -> void:
	for row in _rows:
		row.set_selected(not _selected.is_empty() and row.def_id == _selected[0] \
				and row.qual == int(_selected[1]))


# ─────────────────────────────── 悬停与选中 ────────────────────────────────

## 鼠标停在列表行上：选中它，右栏跟随
func _on_row_hover(def_id: StringName, qual: int, on: bool) -> void:
	if not on or _is_held():
		return
	_selected = [def_id, qual]
	_apply_selection()
	_detail.show_item(_inv, def_id, qual)
	_show_detail()


## 鼠标停在装备格上：看穿在那儿的这一件（空格给一句去向）
func _on_slot_hover(slot: int, on: bool) -> void:
	if not on or _is_held():
		return
	_selected = []
	_apply_selection()
	if (_slots[slot] as EquipSlot).has_item():
		_detail.show_worn(_inv, slot)
	else:
		_detail.show_empty(slot)
	_show_detail()


## 鼠标真动了才解除回执钉住（点击本身不产生位移），并让右栏跟上此刻光标底下的那一件
func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _hold_until_ms != 0:
		_hold_until_ms = 0
		_follow_hover()


func _follow_hover() -> void:
	for row in _rows:
		if is_instance_valid(row) and row.is_hovered():
			_on_row_hover(row.def_id, row.qual, true)
			return
	for slot: int in _slots:
		if (_slots[slot] as EquipSlot).is_hovered():
			_on_slot_hover(slot, true)
			return


func _is_held() -> bool:
	return Time.get_ticks_msec() < _hold_until_ms


## 回执钉住的时长取通知停留档（T_TOAST）：够读完一行结果，又不会一直占着右栏
func _pin() -> void:
	_hold_until_ms = Time.get_ticks_msec() + int(StickTokens.T_TOAST * 1000.0)


func _show_detail() -> void:
	_overview.visible = false
	(_detail as Control).visible = true


func _show_overview() -> void:
	_overview.visible = true
	(_detail as Control).visible = false
	_detail.show_overview()


# ─────────────────────────────── 回执出口 ────────────────────────────────

## 动作回执（动作子域调）：右栏钉住这次的结果，选中行清掉（那一件已经离开背包列表）
func show_result(def_id: StringName, qual: int, note: String, rows: Array = [],
		caption: String = "", denied: bool = false) -> void:
	_pin()
	_selected = []
	_apply_selection()
	_detail.show_item(_inv, def_id, qual, note, rows, caption, denied)
	_show_detail()


## 指派回执落在背包列表的表头（动作子域调）
func set_note(text: String) -> void:
	_note.text = text


func _get_entity() -> Node:
	if _game_root == null or not _game_root.has_method("get_player_entity"):
		return null
	var e: Node = _game_root.get_player_entity()
	return e if e != null and is_instance_valid(e) else null


## 动作音效
func _sfx(event: String) -> void:
	InvUiType.sfx(event)
