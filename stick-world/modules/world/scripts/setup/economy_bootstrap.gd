extends RefCounted
## 聚落经济启动器（world setup 助手）：API / 人口实体桥 / 管理面板一次装配。
##
## 放收尾不进加载屏步骤表（步骤数是加载屏副进度条契约）。所有消费端经
## group 查找（economy_api / settlement_panel），不给 GameRoot 加字段/接口。

const EconomySetupScript := preload("res://modules/economy/setup.gd")  # audit-exempt: world 组合根装配 economy 自装配器
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")  # audit-exempt: world 组合根挂载经济面板
const BridgeScript := preload("res://modules/world/scripts/settlement_bridge.gd")
const ObjectivesScript := preload("res://modules/world/scripts/settlement_objectives.gd")
const ChronicleScript := preload("res://modules/world/scripts/world_chronicle.gd")
const UnitsApi := preload("res://modules/units/api.gd")


static func assemble(root: Node) -> Node:
	if root == null:
		return null
	var api: Node = EconomySetupScript.assemble(root)
	# 人口 ↔ 场景实体桥（初始人口由 initial_content 绑；本桥补移民/离乡增减）
	var bridge := Node.new()
	bridge.set_script(BridgeScript)
	bridge.name = "SettlementBridge"
	root.add_child(bridge)
	bridge.setup(root)
	# 旧人口再生计时器退役：人口增长归经济内核（床位/移民），防双人口源。
	var recruit_mgr: Node = root.get_node_or_null("RecruitManager")
	if recruit_mgr != null:
		recruit_mgr.set_process(false)
	# 阶段目标卡：经济里程碑 → 既有 QuestPanel（左上 HUD 堆叠区）
	var objectives := Node.new()
	objectives.set_script(ObjectivesScript)
	objectives.name = "SettlementObjectives"
	root.add_child(objectives)
	objectives.setup(root)
	# 征服守军实体场景注入（GarrisonSpawner scene 必填；world→units/api.gd 合法）
	var combat_api: Variant = root.get("_combat_api")
	if combat_api is Node:
		var launcher: Node = (combat_api as Node).get_node_or_null("ConquestLauncher")
		if launcher != null:
			launcher.set("spawner_scene", UnitsApi.STICKMAN_ENTITY_SCENE)
	# 编年史：世界易手事件 → 通知 feed（W5 轻量先行）
	var chronicle := Node.new()
	chronicle.set_script(ChronicleScript)
	chronicle.name = "WorldChronicle"
	root.add_child(chronicle)
	chronicle.setup(root)
	# 聚落管理面板：挂 ModalOverlay（B 键开关；只读/转发经济 api）
	var ui_root: Variant = root.get("ui_root")
	if ui_root is Control:
		var sp: Control = UIKit.full_rect(PanelScript, "SettlementPanel")
		if (ui_root as Control).add_to_slot("ModalOverlay", sp):
			if sp.has_method("setup"):
				sp.setup(root)
		else:
			sp.queue_free()
	return api
