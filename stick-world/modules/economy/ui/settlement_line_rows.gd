extends RefCounted
## 产线工序行组：一张厂卡 = 卡头 + 逐道工序行 + 选中工序的操作条。
##
## 工序行（settlement_slot_row.gd 工序态）一行说清一道工序：设备在不在、配方（投入→产出）、
## 谁在编、厂内半成品堆位、这道是在转还是停在哪。生产页（settlement_view_production.gd）
## 与建筑详情的产线配置（settlement_building_detail.gd）共用——同一张卡两处摆。
## 点行与组织页同路：空槽＝自动任命；有人＝展开操作条（点名任命 / 撤下）。

const Supply := preload("res://modules/economy/ui/settlement_supply.gd")
const Row := preload("res://modules/economy/ui/settlement_slot_row.gd")
const Head := preload("res://modules/economy/ui/settlement_org_head.gd")
const OrgView := preload("res://modules/economy/ui/settlement_view_org.gd")


static func build(panel, box: VBoxContainer, org: Dictionary) -> void:
	var org_id := String(org.get("id", ""))
	var sel_org := String(panel.selection["org"]) == org_id
	var head := Head.new(panel, org)
	head.name = "LineHead_" + org_id
	head.selected = sel_org and String(panel.selection["slot"]).is_empty()
	head.head_pressed.connect(func(id: String) -> void: panel.select_org(id))
	box.add_child(head)
	Supply.build(panel, box, org_id)
	var steps: Array = org.get("steps", [])
	for i in steps.size():
		var step_name := String((steps[i] as Dictionary).get("name", ""))
		var row := Row.new(panel, org, step_name, i)
		row.name = "Step_%s_%s" % [org_id, step_name]
		row.selected = sel_org and String(panel.selection["slot"]) == step_name
		row.row_pressed.connect(OrgView._on_row.bind(panel))
		row.action_pressed.connect(OrgView._on_row.bind(panel))
		row.org_jump.connect(func(id: String) -> void: panel.select_org(id))
		box.add_child(row)
		if row.selected:
			OrgView._build_ops(panel, box, org, step_name)
