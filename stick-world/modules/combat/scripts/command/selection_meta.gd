class_name SelectionMeta
extends RefCounted
## selection_meta.gd —— 选中状态 → 单位的 meta 推送（血条显示门消费）。
##
## 血条侧只读 `has_meta("ui_selected")`（units 模块零反向依赖 combat），本助手
## 是唯一写入方：SelectionSystem 每次选择变化（`_emit_selection_changed`）调
## `SelectionMeta.sync(self)`，按"是否在选中集合"给全图可选单位打/清标记。
## 选择变化是低频事件，O(全图单位) 扫描可忽略；死亡单位随节点释放自然清标记。
##
## 为什么不用逐单位 diff：call site 有框选/点选/Shift 增删/清空/自然减员五条，
## 逐处维护 prev 集合容易漏一处 = 血条残留/漏显示；状态变化后全量对账更稳。


## 对账：sel 为 SelectionSystem（duck：_get_current_map/_selectable_faction/
## _selected_units 三处只读面）。
static func sync(sel: Node) -> void:
	if sel == null or not is_instance_valid(sel):
		return
	var map: Node2D = sel.call("_get_current_map")
	if map == null or not map.has_method("get_entities"):
		return
	var selected: Array = sel.get("_selected_units")
	var faction: int = int(sel.get("_selectable_faction"))
	for e in map.get_entities():
		if not (e is CharacterBody2D):
			continue
		if e.has_method("is_dead") and e.is_dead():
			continue
		if faction != 0:
			var fid: int = e.faction_id if "faction_id" in e else 0
			if fid != faction:
				continue
		var want: bool = e in selected
		var has_mark: bool = e.has_meta("ui_selected")
		if want and not has_mark:
			e.set_meta("ui_selected", true)
		elif not want and has_mark:
			e.remove_meta("ui_selected")
