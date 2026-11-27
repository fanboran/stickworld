class_name ItemIcon
extends Control
## 物品图标（背包·角色屏的叶子件，尺寸由所在场景声明）：有贴图等比缩放居中，
## 无贴图走程序简笔——画法与 Hotbar 格子是同一份（ItemSlotWidget.draw_item），
## 列表行、装备格、详情里的同一件物品长同一个样。只画不收鼠标。
##
## 用法：作为节点声明在行 / 格 / 卡的场景里，宿主调 setup(def)。

var _def: ItemDef = null


## 换一件（同一件不重画）
func setup(def: ItemDef) -> void:
	if _def == def:
		return
	_def = def
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	if _def != null:
		ItemSlotWidget.draw_item(self, _def, Rect2(Vector2.ZERO, size))
