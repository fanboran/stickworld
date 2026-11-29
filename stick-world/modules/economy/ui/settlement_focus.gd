extends RefCounted
## 剖视图 → 右栏的定位（点设备 / 点未建层）：选中 + 滚动 + 短促高亮。
##
## 与 settlement_panel.focus_building 同一种做法：先改 selection 再刷新页面（结构指纹变了才重建）。
## 行高随内容变、重建当帧还没排版——等两帧再量行位置。高亮是一亮再淡出的琥珀底色
## （settlement_slot_row.focus_flash），不占布局、不改变选中态。
## 面板只留 focus_step 一两行壳，滚动 / 高亮的几何都在这里。

## 高亮满亮停留时长（秒）：够玩家把视线从剖视图移到右栏，又不至于误读成新状态。
const FLASH_T := 0.8

## 点设备：定位到产线配置里这道工序的行（选中该槽＝展开操作条，同时高亮）。
static func focus_step(panel, org_id: String, step_id: String) -> void:
	panel.selection["org"] = org_id
	panel.selection["slot"] = step_id
	panel.request_refresh()
	panel.set_meta("last_focus", {"kind": "step", "org": org_id, "step": step_id})
	await _reveal(panel, "Step_%s_%s" % [org_id, step_id])


## 点未建层：滚到加层段（selection 不动——虚影层不是工序槽）。
static func focus_floor(panel) -> void:
	panel.request_refresh()
	panel.set_meta("last_focus", {"kind": "floor"})
	await _reveal(panel, "FloorHead")


## 操作成功后闪一行（任命 / 撤下 / 开工 / 装 / 拆）：只等高亮行的重建落定，不滚动——
## 操作者的手指就在那一行，页面跳动反而丢视线。node_name 找不到 / 无 focus_flash 即静默跳过
## （该行已随结构变化消失，例如最后一座可加层的楼开工后清单行收起）。
static func flash_node(panel, node_name: String) -> void:
	var tree: SceneTree = panel.get_tree() if is_instance_valid(panel) else null
	if tree == null:
		return
	await tree.process_frame
	await tree.process_frame
	if not is_instance_valid(panel):
		return
	var row := panel.find_child(node_name, true, false) as Control
	if row != null and row.has_method("focus_flash"):
		row.focus_flash()


## 组织页槽位行：任命 / 撤下后闪被改的那一行。
static func flash_slot(panel, org_id: String, slot_name: String) -> void:
	await flash_node(panel, "Slot_%s_%s" % [org_id, slot_name])


## 建造页右栏「下一步能建」的一行：开工后闪被点的选项（行已收起则静默）。
static func flash_next(panel, key: String) -> void:
	await flash_node(panel, "Next_%s" % key)


## 建筑详情软装行：装 / 拆成交后闪那一行。
static func flash_soft(panel, item: String) -> void:
	await flash_node(panel, "Soft_" + item)


## 未解锁行的去处：切到组织页并选中能筹建它的入口（父组织里该 host 槽 / 已建成的该组织卡）。
## 选中即展开操作条（settlement_view_org 的槽位选中态）；有具体槽时再闪一下，视线落在入口上。
static func goto_org_slot(panel, org_id: String, slot_name: String) -> void:
	panel.selection = {"org": org_id, "slot": slot_name, "building_type": "", "building_idx": -1}
	panel.set_tab("org")
	panel.set_meta("last_focus", {"kind": "unlock", "org": org_id, "slot": slot_name})
	if not slot_name.is_empty():
		await flash_node(panel, "Slot_%s_%s" % [org_id, slot_name])


## 等布局落定后把某一行滚进右栏视野（行放视线偏上处），再闪一下高亮。
## 行已在视野内就不滚——点近处的设备不该把整页拽跳，只闪高亮。
static func _reveal(panel, node_name: String) -> void:
	var tree: SceneTree = panel.get_tree() if is_instance_valid(panel) else null
	if tree == null:
		return
	await tree.process_frame
	await tree.process_frame
	if not is_instance_valid(panel):
		return
	var scroll := panel.find_child("DetailScroll", true, false) as ScrollContainer
	var row := panel.find_child(node_name, true, false) as Control
	if scroll == null or row == null:
		return
	var view := scroll.get_global_rect()
	var band := row.get_global_rect()
	if band.position.y < view.position.y or band.end.y > view.end.y:
		var y := scroll.scroll_vertical + int(band.position.y - view.position.y - view.size.y * 0.28)
		scroll.scroll_vertical = maxi(0, y)
	if row.has_method("focus_flash"):
		row.focus_flash()
