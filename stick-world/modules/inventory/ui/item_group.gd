class_name ItemGroup
extends VBoxContainer
## 背包列表的一个分类块：分类小标题 + 该分类的行容器。分类名与计数由宿主喂
## （ItemPresenter.GROUPS 是分组真相源），行是 ItemRow 场景实例，宿主挂到 rows_box()。

@onready var _header: Label = $Header
@onready var _rows: VBoxContainer = $Rows


func _ready() -> void:
	# 分类小标题走正文色：琥珀只留给选中行与主行动钮（设计语言 §1.2）
	InvUiType.label(_header, StickTokens.FONT_SECTION)


## 小标题（如「武器（5）」）
func set_title(text: String) -> void:
	_header.text = text


## 这一行行挂哪儿
func rows_box() -> VBoxContainer:
	return _rows
