extends RefCounted
## 交互控制器子域：世界空间交互提示弹窗（跟随目标建筑/资源点/人物显示）。
##
## 由 InteractionController 持有（setup 时 new）；宿主每物理帧把
## `_find_interact_target()` 的结果传进来，本类只负责节点懒建/定位/文案刷新。
## 挂在当前地图的前景层（z_index = WorldZ.OVERLAY_HINT），目标建筑/资源点上方。

var _entity: Node2D = null
var _node: Node2D = null
var _label: Label = null


func _init(entity: Node2D) -> void:
	_entity = entity


## 刷新提示：info 为空/非接管/无地图 → 隐藏；否则在目标上方显示（文案未变不重写）。
func update(info: Dictionary) -> void:
	if _entity == null or not is_instance_valid(_entity):
		return
	if info.is_empty() or not _entity.is_user_controlled() or _entity.get_map() == null:
		hide()
		return
	if not _ensure():
		return
	var hint_y: float = float(info.get("hint_y", -1.0))
	if hint_y < 0.0:
		hint_y = PlacementMetrics.ground_y_of(_entity.get_map()) - 280.0
	_node.global_position = Vector2(float(info.get("center_x", 0.0)), hint_y)
	var hint_text := String(info.get("hint", ""))
	# text setter 每次赋值都触发 Label 重排：文案没变不写（本函数每物理帧被调）
	if _label.text != hint_text:
		_label.text = hint_text
	_node.visible = true


func hide() -> void:
	if _node != null and is_instance_valid(_node):
		_node.visible = false


## 确保提示节点存在（挂地图前景层；无前景层时挂地图根）。
func _ensure() -> bool:
	if _node != null and is_instance_valid(_node):
		return true
	var map: Node2D = _entity.get_map()
	if map == null:
		return false
	_node = Node2D.new()
	_node.name = "InteractHint"
	_node.visible = false
	_node.z_index = WorldZ.OVERLAY_HINT
	var layer: Node2D = map.get("foreground_layer") if "foreground_layer" in map else null
	if layer != null:
		layer.add_child(_node)
	else:
		map.add_child(_node)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 14)
	_label.position = Vector2(-100, -20)
	_label.size = Vector2(200, 24)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_stylebox_override("normal", _hint_style())
	_node.add_child(_label)
	return true


## 暗色圆角背景（80% 黑底 + 25% 白 1px 边框）。
func _hint_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.8)
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.border_width_bottom = 1
	style.border_width_top = 1
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_color = Color(1, 1, 1, 0.25)
	return style
