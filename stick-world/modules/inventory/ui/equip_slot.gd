class_name EquipSlot
extends Control
## 装备格（背包·角色屏左栏，沿立绘两侧按部位落位）。格 = SketchPanel LIGHT 档 +
## 图标；格下一行字：部位名（空格时暗），有货时后面跟物品名。
##
## 三态一眼可分：空 = 只有暗的部位名（格不画）；有货 = 手绘格 + 图标 + 物品名；
## 悬停 = 格子描边亮（SketchDraw 手绘描边压在格上，与控件族同一套沸腾画法）。
## 双手武器锁副手时副手格写「双手占用」。
## 点有货的格子 = 卸下（宿主在 activated 里执行）；悬停 = 让详情卡显示穿在这儿的
## 这一件。本件只显示与转发，不读背包——穿什么由宿主 set_stack 喂进来。
## 部位（slot_index）与落位在 inventory_screen.tscn 的实例上声明；格子 64×64、
## 图标 48 在 equip_slot.tscn 里声明。

signal activated(slot: int)
signal hover_changed(slot: int, on: bool)

## 主手是双手武器时副手格的占位说明
const LOCKED_TEXT: String = "双手占用"
## 换装回执：格子描边亮起后衰减的时长（秒）
const FLASH_S: float = 0.45

## 装备槽（PlayerInventory.SlotType；场景实例上声明）
@export var slot_index: int = -1

var _stack: ItemStack = null
var _locked: bool = false
var _hovering: bool = false
## 换装回执的描边亮度（1 → 0）
var _flash: float = 0.0:
	set(v):
		_flash = v
		if _ring != null:
			_ring.queue_redraw()
var _seed: int = 0
var _boil: float = 0.0

@onready var _cell: PanelContainer = $Cell
@onready var _icon: ItemIcon = $Icon
@onready var _ring: Control = $Ring
@onready var _part: Label = $Caption/Part
@onready var _item: Label = $Caption/Item


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# 描边压在格之上：根节点自己画会落在子节点下面，借末位子节点 Ring 的 draw 信号画
	_ring.draw.connect(_draw_ring)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	_part.text = ItemPresenter.slot_label(slot_index)
	_render()


## 这一格现在穿的是什么（null / 空堆 = 空格）
func set_stack(stack: ItemStack) -> void:
	_stack = stack if stack != null and not stack.is_empty() else null
	if is_node_ready():
		_render()


## 副手被双手武器占住（空格时写明原因）
func set_locked(on: bool) -> void:
	_locked = on
	if is_node_ready():
		_render()


func has_item() -> bool:
	return _stack != null and _stack.def() != null


## 鼠标正停在这一格上（宿主解除回执钉住时，用它找回光标底下是哪一件）
func is_hovered() -> bool:
	return _hovering


## 换装即时反馈：格子描边亮一下再暗回去
func flash() -> void:
	_flash = 1.0
	var tw := create_tween()
	tw.tween_property(self, "_flash", 0.0, FLASH_S)
	tw.tween_callback(_sync_process)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		activated.emit(slot_index)
		accept_event()


func _on_hover(on: bool) -> void:
	_hovering = on
	_ring.queue_redraw()
	_sync_process()
	hover_changed.emit(slot_index, on)


## 悬停 / 回执期间才跑沸腾重掷（平时不空转）
func _sync_process() -> void:
	set_process(_hovering or _flash > 0.0)


func _process(delta: float) -> void:
	_boil += delta
	if _boil < SketchDraw.WOBBLE_INTERVAL:
		return
	_boil = 0.0
	_seed = randi()
	_ring.queue_redraw()


func _render() -> void:
	var filled: bool = has_item()
	_cell.visible = filled
	_icon.visible = filled
	if filled:
		_icon.setup(_stack.def())
		_item.text = _stack.def().display_name
		InvUiType.label(_item, StickTokens.FONT_SECTION)
	else:
		_item.text = LOCKED_TEXT if _locked else ""
		if _locked:
			InvUiType.label(_item, StickTokens.FONT_SECTION, StickTokens.TEXT_DISABLED)
	_item.visible = not _item.text.is_empty()
	# 空格：部位名暗（占位档）；有货：部位名退成辅助档，物品名用正文色压住
	InvUiType.label(_part, StickTokens.FONT_SECTION,
			StickTokens.TEXT_DIM if filled else StickTokens.TEXT_FAINT)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if filled \
			else Control.CURSOR_ARROW


## 悬停 = 手绘格提亮一档 + 强描边；回执 = 白描边随亮度衰减（不用琥珀）
func _draw_ring() -> void:
	if _flash <= 0.0 and not _hovering:
		return
	var wash: Color = StickTokens.BTN_BG_HOVER if _hovering else Color.TRANSPARENT
	if _flash > 0.0:
		wash.a = maxf(wash.a, StickTokens.BTN_BG_HOVER.a * _flash)
	var edge: float = StickTokens.BORDER_STRONG.a if _hovering else 0.0
	edge = maxf(edge, _flash)
	SketchDraw.draw_panel(_ring, Rect2(Vector2.ZERO, _ring.size), _seed, wash,
			Color(StickTokens.TEXT, edge))
