class_name ItemRow
extends SketchButton
## 背包列表的一行（背包界面 / 容器窗口共用）。列依次是 图标 · 名称 · 部位 · 品质标签 ·
## 关键数值 · 数量 · 快捷栏号，列位在 item_row.tscn 里定死，上下行对齐成表。
##
## 皮肤：整行是一枚手绘按钮（SketchButton）——未选中 DARK 档，选中切 ACCENT 档
## （琥珀底 = 选中态，设计语言 §1.2）。ACCENT 档悬停 / 按下是亮面，此时行内文字换
## 暖墨色（与变体表「亮面暖墨字」同理：白字压亮面会糊）。
## 品质标签是 PAPER 档纸签，品质色只染纸签底（ItemPresenter.quality_tag_color）；
## 快捷栏号是同一款纸签，不染色。
## 交互：左键 = 主动作（穿上 / 使用 / 转移），右键 = 次动作（指派快捷栏 / 整类转完）。
## 行只转发点击，动作由宿主决定（它才知道这一列是背包还是外部容器）。
## 文案与列内容全部取自 ItemPresenter（纯函数，可单测）。
## 实例化走 create()（item_row.tscn）；行高 48 声明在场景根上。

signal left_clicked(def_id: StringName, qual: int)
signal right_clicked(def_id: StringName)
signal hover_changed(def_id: StringName, qual: int, on: bool)

## 行的场景（骨架与列宽的唯一真相源；load 不 preload——场景根挂的就是本脚本）
const SCENE_PATH: String = "res://modules/inventory/ui/item_row.tscn"
## 换装回执：回到背包的那一行从暗浮到亮的时长（秒）
const FLASH_S: float = 0.6

var def_id: StringName = &""
var qual: int = ItemQuality.NORMAL
var count: int = 1
## 悬停是否弹原生 tooltip（背包界面用右侧详情卡代替，关掉免得两处抢眼）
var show_tooltip: bool = true
## 已指派快捷栏时显示按键号（1~9、0）；0 = 未指派（宿主可在 setup 之后随时改）
var hotbar_key: int = 0:
	set(v):
		hotbar_key = v
		if is_node_ready():
			_key_slot.visible = v > 0
			_key.text = str(v)
## 压暗（穿不上的件；原因由详情卡说明）
var dimmed: bool = false:
	set(v):
		dimmed = v
		if is_node_ready():
			_refresh_dim()

var _selected: bool = false
var _hovering: bool = false
var _held: bool = false
var _def: ItemDef = null
## 换装回执的淡入亮度（0 暗 → 1 正常）
var _fade: float = 1.0:
	set(v):
		_fade = v
		_refresh_dim()

@onready var _content: Control = $Content
@onready var _icon: ItemIcon = $Content/Icon
@onready var _name: Label = $Content/Name
@onready var _slot: Label = $Content/Slot
@onready var _tag_slot: Control = $Content/TagSlot
@onready var _tag: SketchButton = $Content/TagSlot/Tag
@onready var _stats: Label = $Content/Stats
@onready var _count: Label = $Content/Count
@onready var _key_slot: Control = $Content/KeySlot
@onready var _key: SketchButton = $Content/KeySlot/Key


## 造一行（场景实例；宿主 add_child 后调 setup）
static func create() -> ItemRow:
	return (load(SCENE_PATH) as PackedScene).instantiate() as ItemRow


func _ready() -> void:
	super._ready()
	focus_mode = Control.FOCUS_NONE
	InvUiType.label(_name, StickTokens.FONT_BODY)
	InvUiType.label(_slot, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)
	InvUiType.label(_stats, StickTokens.FONT_HUD)
	InvUiType.label(_count, StickTokens.FONT_BODY, StickTokens.TEXT_DIM)
	InvUiType.chip(_tag, StickTokens.FONT_HINT)
	InvUiType.chip(_key, StickTokens.FONT_HINT)
	pressed.connect(func() -> void: left_clicked.emit(def_id, qual))
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	button_down.connect(_set_held.bind(true))
	button_up.connect(_set_held.bind(false))
	_render()


## 填内容（宿主先挂父再调；进树前调也行，进树后 _ready 统一渲染）
func setup(p_def_id: StringName, p_qual: int, p_count: int) -> void:
	def_id = p_def_id
	qual = ItemQuality.normalize(p_qual)
	count = p_count
	_def = ItemDB.get_def(def_id)
	if is_node_ready():
		_render()


## 选中态（宿主裁决唯一选中；此处只切档——琥珀底即选中，§1.2）
func set_selected(on: bool) -> void:
	if _selected == on:
		return
	_selected = on
	kind = SketchButton.Kind.ACCENT if on else SketchButton.Kind.DARK
	if is_node_ready():
		_apply_ink()


## 换装即时反馈：整行从暗浮到亮（卸下后回到背包的那一行用它）
func flash() -> void:
	_fade = 0.0
	var tw := create_tween()
	tw.tween_property(self, "_fade", 1.0, FLASH_S)


## 右键是次动作：脚本的 _gui_input 先于 BaseButton 原生处理，这里只截右键，
## 左键放行给原生 pressed。
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_RIGHT:
		right_clicked.emit(def_id)
		accept_event()


func _on_hover(on: bool) -> void:
	_hovering = on
	_apply_ink()
	hover_changed.emit(def_id, qual, on)


func _set_held(on: bool) -> void:
	_held = on
	_apply_ink()


func _render() -> void:
	if _def == null:
		return
	var gear: bool = _def.is_equipment()
	_icon.setup(_def)
	_name.text = _def.display_name
	_slot.text = ItemPresenter.slot_label(ItemPresenter.slot_of(_def))
	_tag_slot.visible = gear
	if gear:
		_tag.text = ItemQuality.name_of(qual)
		_tag.modulate = ItemPresenter.quality_tag_color(qual)
	_stats.text = ItemPresenter.row_stat_line(_def, qual)
	_count.text = "" if count <= 1 else "×%d" % count
	_key_slot.visible = hotbar_key > 0
	_key.text = str(hotbar_key)
	tooltip_text = ItemPresenter.tooltip_text(_def, qual) if show_tooltip else ""
	_apply_ink()
	_refresh_dim()


## 行内文字色：ACCENT 档悬停 / 按下是亮面 → 暖墨；其余 → 正文白与辅助灰
func _apply_ink() -> void:
	var bright: bool = _selected and (_hovering or _held)
	var body: Color = StickTokens.ACCENT_TEXT if bright else StickTokens.TEXT
	var soft: Color = Color(StickTokens.ACCENT_TEXT, StickTokens.TEXT_DIM.a) if bright \
			else StickTokens.TEXT_DIM
	InvUiType.ink(_name, body)
	InvUiType.ink(_stats, body)
	InvUiType.ink(_slot, soft)
	InvUiType.ink(_count, soft)


## 整行内容透明度 = 回执淡入 × 压暗档（压暗取辅助文字的透明度，不另造档位）
func _refresh_dim() -> void:
	if _content == null:
		return
	var a: float = _fade * (StickTokens.TEXT_DIM.a if dimmed else 1.0)
	_content.modulate = Color(1.0, 1.0, 1.0, a)
