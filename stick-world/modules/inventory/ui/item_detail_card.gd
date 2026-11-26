class_name ItemDetailCard
extends VBoxContainer
## 详情卡（背包·角色屏右栏）：动作回执 · 物品名 + 品质纸签 · 部位 · 一句话描述 ·
## 数值 ·「换上后」前后对比（降红升绿是语义色）· 状态 · 底部两个钮。
##
## 数值与对比都不在这里算：全取自 ItemPresenter（纯函数）与 PlayerInventory 的假设
## 演算——卡片只排版。结构固定、条数有上限（数值至多 3 行、对比至多 2 行），行都
## 声明在 item_detail_card.tscn 里，脚本只填字与显隐。
## 强调色纪律：琥珀只上在主行动钮（SketchButton PRIMARY 档，全屏唯一）；品质只染
## 纸签底；对比里的红 / 绿是「变差 / 变好」的语义色。
## 行动钮只发信号，动作由宿主执行（它才知道这件是在背包里还是穿在身上）。

signal primary_pressed
signal assign_pressed

## 卡上现在显示的这件：{def_id, qual, slot, worn}——宿主的行动钮按它发令；
## 空 = 卡上没有物品（总览态 / 空装备格）
var _shown: Dictionary = {}

@onready var _note: Label = $Note
@onready var _name: Label = $NameRow/Name
@onready var _tag: SketchButton = $NameRow/Tag
@onready var _meta: Label = $Meta
@onready var _desc: Label = $Desc
@onready var _stats: VBoxContainer = $Stats
@onready var _sep: Control = $Sep
@onready var _compare_title: Label = $CompareTitle
@onready var _compare: VBoxContainer = $Compare
@onready var _status_row: HBoxContainer = $StatusRow
@onready var _status_tag: SketchButton = $StatusRow/StatusTag
@onready var _status: Label = $StatusRow/Status
@onready var _primary: SketchButton = $Actions/Primary
@onready var _assign: SketchButton = $Actions/Assign

## 数值行 [Key, Value] / 对比行 [Key, Before, Arrow, After, Delta]（场景里 Row0.. 的序）
var _stat_rows: Array[Array] = []
var _compare_rows: Array[Array] = []


func _ready() -> void:
	InvUiType.label(_note, StickTokens.FONT_BODY, StickTokens.TEXT, true)
	InvUiType.label(_name, StickTokens.FONT_BODY, StickTokens.TEXT, true)
	InvUiType.chip(_tag, StickTokens.FONT_HINT)
	InvUiType.label(_meta, StickTokens.FONT_BODY, StickTokens.TEXT_DIM)
	InvUiType.label(_desc, StickTokens.FONT_BODY)
	InvUiType.label(_compare_title, StickTokens.FONT_SECTION)
	InvUiType.chip(_status_tag, StickTokens.FONT_HINT)
	InvUiType.label(_status, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)
	_collect_rows(_stats, _stat_rows, [StickTokens.FONT_BODY, StickTokens.FONT_HUD],
			[StickTokens.TEXT_DIM, StickTokens.TEXT])
	_collect_rows(_compare, _compare_rows,
			[StickTokens.FONT_BODY, StickTokens.FONT_HUD, StickTokens.FONT_BODY,
				StickTokens.FONT_HUD, StickTokens.FONT_HUD],
			[StickTokens.TEXT, StickTokens.TEXT_DIM, StickTokens.TEXT_DIM,
				StickTokens.TEXT, StickTokens.TEXT_DIM])
	_primary.pressed.connect(func() -> void: primary_pressed.emit())
	_assign.pressed.connect(func() -> void: assign_pressed.emit())
	# 行动钮自带专属音（穿上 / 卸下 / 指派各不同），只挂 hover 手感
	InvUiType.button_feel(_primary)
	InvUiType.button_feel(_assign)


## 主行动钮（全屏唯一的琥珀实底钮）
func primary_button() -> SketchButton:
	return _primary


## 「指派快捷栏」钮
func assign_button() -> SketchButton:
	return _assign


## 卡上这件（{def_id, qual, slot, worn}；空字典 = 没有）
func current() -> Dictionary:
	return _shown.duplicate()


## 背包里的一件：属性 + 换上后的对比。note / result_rows / result_caption 非空 = 刚对它
## 做了动作，此时给出已经发生的变化（动作之前算好的前后对比——装备已经进槽，事后
## 重算只会得到一堆「不变」）。denied = 没做成，回执用危险色。
func show_item(inv: PlayerInventory, def_id: StringName, qual: int, note: String = "",
		result_rows: Array = [], result_caption: String = "", denied: bool = false) -> void:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null or inv == null:
		return
	var q: int = ItemQuality.normalize(qual)
	var cmp: Dictionary = ItemPresenter.compare(inv, def_id, qual)
	var slot: int = int(cmp["slot"])
	var worn: bool = bool(cmp["worn"])
	var rows: Array = ItemPresenter.compare_unequip(inv, slot) if worn else cmp["rows"]
	_shown = {"def_id": def_id, "qual": q, "slot": slot, "worn": worn}
	_present(def, q, slot, note, result_rows, result_caption, rows, "卸下后" if worn else "", denied)
	if worn:
		_set_status("已装备", "", false)
	elif result_rows.is_empty():
		if bool(cmp["ok"]) or not def.is_equipment():
			_set_status("", _store_hint(def), false)
		else:
			_set_status("", String(cmp["reason"]), true)
	_set_actions(inv, def, worn, not bool(cmp["ok"]) and not worn)


## 穿在某个装备格上的这一件（卸下后会怎样）
func show_worn(inv: PlayerInventory, slot: int, note: String = "") -> void:
	var s: ItemStack = inv.get_equipped(slot) if inv != null else null
	if s == null or s.is_empty() or s.def() == null:
		show_empty(slot)
		return
	_shown = {"def_id": s.def_id, "qual": s.qual, "slot": slot, "worn": true}
	_present(s.def(), s.qual, slot, note, [], "", ItemPresenter.compare_unequip(inv, slot),
			"卸下后", false)
	_set_status("已装备", "", false)
	_set_actions(inv, s.def(), true, false)


## 空装备格：部位名 + 一句去向
func show_empty(slot: int) -> void:
	_clear()
	_shown = {}
	_name.text = ItemPresenter.slot_label(slot)
	_desc.text = "这个部位还空着。左键背包里一件这个部位的装备，就穿在这里。"
	_desc.visible = true


## 收起（没悬停时的总览态由宿主切到另一块）
func show_overview() -> void:
	_clear()
	_shown = {}


func _present(def: ItemDef, qual: int, slot: int, note: String, result_rows: Array,
		result_caption: String, rows: Array, caption: String, denied: bool) -> void:
	_clear()
	var gear: bool = def.is_equipment()
	_name.text = def.display_name
	_tag.visible = gear
	if gear:
		_tag.text = ItemQuality.name_of(qual)
		_tag.modulate = ItemPresenter.quality_tag_color(qual)
	var bits: Array[String] = []
	if slot >= 0:
		bits.append(ItemPresenter.slot_label(slot))
	var mat: String = ItemPresenter.material_name(def)
	if not mat.is_empty():
		bits.append(mat)
	_meta.text = " · ".join(bits)
	_meta.visible = not bits.is_empty()
	_desc.text = def.description
	_desc.visible = not def.description.is_empty()
	# 回执
	_note.text = note
	_note.visible = not note.is_empty()
	InvUiType.ink(_note, StickTokens.DANGER if denied else StickTokens.TEXT)
	# 这一件自己的数值
	var stats: Array = ItemPresenter.stat_rows(def, qual)
	for i in _stat_rows.size():
		var on: bool = i < stats.size()
		((_stat_rows[i][0] as Label).get_parent() as Control).visible = on
		if on:
			(_stat_rows[i][0] as Label).text = String((stats[i] as Dictionary)["label"])
			(_stat_rows[i][1] as Label).text = String((stats[i] as Dictionary)["value"])
	# 前后对比：刚做完动作报结果，否则报「换上 / 卸下后会怎样」
	var use: Array = result_rows if not result_rows.is_empty() else rows
	_sep.visible = not use.is_empty()
	_compare_title.text = result_caption if not result_caption.is_empty() else caption
	_compare_title.visible = not use.is_empty()
	_compare.visible = not use.is_empty()
	for i in _compare_rows.size():
		var shown: bool = i < use.size()
		((_compare_rows[i][0] as Label).get_parent() as Control).visible = shown
		if shown:
			_fill_compare(_compare_rows[i], use[i] as Dictionary)


## 对比一行：项目 | 之前 → 之后 | 变化（之后 = 正文白；变化按好坏取绿 / 红 / 灰）
func _fill_compare(cells: Array, r: Dictionary) -> void:
	(cells[0] as Label).text = String(r["label"])
	(cells[1] as Label).text = String(r["before"])
	(cells[3] as Label).text = String(r["after"])
	var delta: Label = cells[4]
	delta.text = String(r["delta_text"])
	var better: int = int(r["better"])
	var color: Color = StickTokens.SUCCESS if better > 0 \
			else (StickTokens.DANGER if better < 0 else StickTokens.TEXT_DIM)
	InvUiType.ink(delta, color)


## 状态行：左边一枚纸签（如「已装备」），右边一句说明（denied = 危险色）
func _set_status(tag: String, text: String, denied: bool) -> void:
	_status_tag.visible = not tag.is_empty()
	_status_tag.text = tag
	_status.text = text
	_status.visible = not text.is_empty()
	InvUiType.ink(_status, StickTokens.DANGER if denied else StickTokens.TEXT_DIM)
	_status_row.visible = _status_tag.visible or _status.visible


## 行动钮：穿上 / 使用 / 卸下（主行动）与指派快捷栏。只存放的物品没有主行动，
## 这时屏上没有琥珀钮。
func _set_actions(inv: PlayerInventory, def: ItemDef, worn: bool, blocked: bool) -> void:
	if def.category == ItemDef.Category.CONSUMABLE:
		_primary.text = "使用"
		_primary.disabled = false
		_primary.visible = true
	elif def.is_equipment():
		_primary.text = "卸下" if worn else "穿上"
		_primary.disabled = blocked
		_primary.visible = true
	_assign.visible = inv != null and inv.hotbar_assignable(def.id)
	_assign.text = "取消指派" if inv.hotbar.has(def.id) else "指派快捷栏"


## 只存放的物品（材料 / 弹药）的一句去向
static func _store_hint(def: ItemDef) -> String:
	if def.category == ItemDef.Category.MATERIAL or def.category == ItemDef.Category.AMMO:
		return "只存放，不装备"
	return ""


func _clear() -> void:
	_note.visible = false
	_tag.visible = false
	_meta.visible = false
	_desc.visible = false
	_sep.visible = false
	_compare_title.visible = false
	_compare.visible = false
	_status_row.visible = false
	_primary.visible = false
	_assign.visible = false
	for pair: Array in _stat_rows:
		((pair[0] as Label).get_parent() as Control).visible = false
	for pair: Array in _compare_rows:
		((pair[0] as Label).get_parent() as Control).visible = false


## 把场景里声明好的行收成 [列 Label…] 表，并贴字号 / 字色
func _collect_rows(box: VBoxContainer, out: Array[Array], sizes: Array, colors: Array) -> void:
	for row in box.get_children():
		var cells: Array = []
		var i: int = 0
		for label in (row as Container).get_children():
			if label is Label:
				InvUiType.label(label as Label, int(sizes[i]), colors[i])
				cells.append(label)
				i += 1
		out.append(cells)
