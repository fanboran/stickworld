class_name CharacterCard
extends VBoxContainer
## 角色状态块（背包·角色屏右栏的总览态：没悬停物品时显示）：接管实体的生命 /
## 五属性 / 伤痕状态；没接管实体时只留一行去向说明。
## 结构在 character_card.tscn 里声明（生命条 + 五个属性格 + 一行伤痕），本脚本只填字；
## 只读实体状态，refresh 由宿主调（模态开着时游戏是暂停的，实体状态不会变）。

## 属性键 → 中文名（GDD §6.1 个体属性标签；顺序 = 场景里 Attr0..4 的序）
const ATTR_NAMES: Array = [
	["str", "力量"], ["int", "智力"], ["agi", "敏捷"], ["cft", "工艺"], ["cmd", "指挥"],
]
## 状态效果 → 中文（伤痕状态）
const EFFECT_NAMES: Dictionary = {
	0: "燃烧", 1: "中毒", 2: "迟缓", 3: "眩晕", 4: "治疗中",
}

@onready var _hp_row: HBoxContainer = $HpRow
@onready var _hp_bar: SketchProgress = $HpRow/Bar
@onready var _hp_value: Label = $HpRow/Value
@onready var _effects: Label = $Effects
@onready var _no_entity: Label = $NoEntity
var _attr_values: Array[Label] = []


func _ready() -> void:
	InvUiType.label($Title as Label, StickTokens.FONT_SECTION)
	InvUiType.label($HpRow/Key as Label, StickTokens.FONT_BODY, StickTokens.TEXT_DIM)
	InvUiType.label(_hp_value, StickTokens.FONT_HUD)
	InvUiType.label(_effects, StickTokens.FONT_BODY, StickTokens.TEXT_DIM)
	InvUiType.label(_no_entity, StickTokens.FONT_HINT, StickTokens.TEXT_DIM)
	for cell in $Attrs.get_children():
		InvUiType.label((cell as Node).get_node("Key") as Label,
				StickTokens.FONT_SECTION, StickTokens.TEXT_DIM)
		var value: Label = (cell as Node).get_node("Value") as Label
		InvUiType.label(value, StickTokens.FONT_HUD)
		_attr_values.append(value)
	refresh(null)


## entity = 接管实体（null = 未接管）
func refresh(entity: Node) -> void:
	var has_entity: bool = entity != null
	_no_entity.visible = not has_entity
	_hp_row.visible = has_entity
	($Attrs as Control).visible = has_entity
	_effects.visible = has_entity
	if not has_entity:
		return
	var health: Node = entity.get_node_or_null("HealthComponent")
	var hp: float = float(health.hp) if health != null and "hp" in health else 0.0
	var max_hp: float = float(health.max_hp) if health != null and "max_hp" in health else 1.0
	_hp_bar.max_value = maxf(max_hp, 1.0)
	_hp_bar.value = hp
	_hp_value.text = "%d / %d" % [roundi(hp), roundi(max_hp)]
	var attrs: Dictionary = entity.attributes if "attributes" in entity else {}
	for i in _attr_values.size():
		_attr_values[i].text = str(int(attrs.get(ATTR_NAMES[i][0], 10)))
	var se: Node = entity.get_node_or_null("StatusEffects")
	var actives: Array = se.list_active() if se != null and se.has_method("list_active") else []
	if actives.is_empty():
		_effects.text = "无伤痕"
		return
	var parts: Array[String] = []
	for e: Dictionary in actives:
		parts.append("%s %.0fs" % [EFFECT_NAMES.get(int(e["type"]), "?"), float(e["remain"])])
	_effects.text = " · ".join(parts)
