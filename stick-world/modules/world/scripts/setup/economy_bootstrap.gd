extends RefCounted
## 聚落经济启动器（world setup 助手）：API / 人口实体桥 / 管理面板一次装配。
##
## 放收尾不进加载屏步骤表（步骤数是加载屏副进度条契约）。所有消费端经
## group 查找（economy_api / settlement_panel），不给 GameRoot 加字段/接口。

const EconomySetupScript := preload("res://modules/economy/setup.gd")  # audit-exempt: world 组合根装配 economy 自装配器
const PanelScript := preload("res://modules/economy/ui/settlement_panel.gd")  # audit-exempt: world 组合根挂载经济面板
const BridgeScript := preload("res://modules/world/scripts/settlement_bridge.gd")
## 经济岗位 → 场景工作点投影（E7 生产可见性；只驱动上下班/动作，产量仍归 economy tick）
const WorkforceScript := preload("res://modules/world/scripts/settlement/settlement_workforce.gd")
## 经济反馈：建造/组织/停摆/士兵/聚落信号 → 即时通知+音效（核心循环回声）
const FeedbackScript := preload("res://modules/world/scripts/settlement/economy_feedback_service.gd")
const ObjectivesScript := preload("res://modules/world/scripts/settlement_objectives.gd")
const ChronicleScript := preload("res://modules/world/scripts/world_chronicle.gd")
const ConquestRewardsScript := preload("res://modules/world/scripts/settlement_conquest_rewards.gd")
const MilitaryServiceScript := preload("res://modules/world/scripts/settlement_military_service.gd")
const FocusDefenseServiceScript := preload("res://modules/world/scripts/focus_defense_service.gd")
const PlayerDeathServiceScript := preload("res://modules/world/scripts/player_death_service.gd")
const PolityServiceScript := preload("res://modules/world/scripts/player_polity_service.gd")
const VictoryServiceScript := preload("res://modules/world/scripts/world_victory_service.gd")
const PublicLayerServiceScript := preload("res://modules/world/scripts/public_layer_service.gd")
## 城街人物对话（主街有名人物 + 只读对话窗）与一次性新手提示
const StreetDialogueServiceScript := preload("res://modules/world/scripts/street_dialogue_service.gd")
const BeginnerTipsServiceScript := preload("res://modules/world/scripts/beginner_tips_service.gd")
## 导出包全流程冒烟驱动（--smoke-campaign；无参数时零行为）
const CampaignSmokeScript := preload("res://modules/world/scripts/setup/campaign_smoke.gd")
const UnitsApi := preload("res://modules/units/api.gd")
const AchievementApi := preload("res://modules/achievement/api.gd")  # api.gd 契约（成就解锁服务装配）
# 帝国功能面板（顶栏/K/O/L 真实面板；占位预设经 UIAPI 接管登记）
const SkillLedgerPanelScript := preload("res://modules/skill/ui/skill_ledger_panel.gd")  # audit-exempt: 组合根装配面板工厂
const LogisticsPanelScript := preload("res://modules/economy/ui/logistics_panel.gd")  # audit-exempt: 组合根装配面板工厂
const OverviewReportPanelScript := preload("res://modules/world/ui/overview_report_panel.gd")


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
	# 经济岗位 → 场景工作点（E7）：在编工人上班走到建筑工作点干活、夜间归家；
	# 纯视觉投影，经济离屏/无实体时数值照常推进（不双算）
	var workforce := Node.new()
	workforce.set_script(WorkforceScript)
	workforce.name = "SettlementWorkforce"
	root.add_child(workforce)
	workforce.setup(root)
	# 经济反馈：建造完成/组织就绪/生产停摆/士兵入列/聚落建立 → 通知+音效
	# （此前这些信号只有内部消费，玩家在场景里看不到"刚才发生了什么"）
	var feedback := Node.new()
	feedback.set_script(FeedbackScript)
	feedback.name = "EconomyFeedback"
	root.add_child(feedback)
	feedback.setup(root)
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
	# 占领反哺：玩家易手 → 经济内核归附人口/战利品（C6 先行）
	var rewards := Node.new()
	rewards.set_script(ConquestRewardsScript)
	rewards.name = "SettlementConquestRewards"
	root.add_child(rewards)
	rewards.setup(root)
	# 兵役桥：经济征募 → 实体换装；战损 → 人口移除
	var military := Node.new()
	military.set_script(MilitaryServiceScript)
	military.name = "SettlementMilitaryService"
	root.add_child(military)
	military.setup(root)
	# FOCUS 真实守城：AI 攻玩家在场城 → 当前场景接敌（账本请求 → 布阵 → 结算回流）
	var focus_defense := Node.new()
	focus_defense.set_script(FocusDefenseServiceScript)
	focus_defense.name = "FocusDefenseService"
	root.add_child(focus_defense)
	focus_defense.setup(root)
	# 玩家死亡语义：真身死亡惩罚/复活；接管单位死亡只退出接管（无惩罚）
	var player_death := Node.new()
	player_death.set_script(PlayerDeathServiceScript)
	player_death.name = "PlayerDeathService"
	root.add_child(player_death)
	player_death.setup(root)
	# 成政权节点：玩家聚落 tile 归属改 player（AI 开始把你纳入战争判定）
	var polity := Node.new()
	polity.set_script(PolityServiceScript)
	polity.name = "PlayerPolityService"
	root.add_child(polity)
	polity.setup(root)
	# 终局判定：玩家控制 ≥80% 城市 → 统合世界面板
	var victory := Node.new()
	victory.set_script(VictoryServiceScript)
	victory.name = "WorldVictoryService"
	root.add_child(victory)
	victory.setup(root)
	# 叙事档案（V 键）：战报/信件/字幕容器服务（易手/战斗结算/经济佳报生产端
	# + 面板与字幕条挂载；阶段目标完成信件由 objectives 直写）
	UIAPI.mount_narrative_service(root)
	# 成就解锁服务：EventBus/经济信号 → 幂等解锁 + 图章墙接管顶栏「成就」入口
	AchievementApi.mount(root)
	# 聚落管理面板：挂 ModalOverlay（B 键开关；只读/转发经济 api）
	# 旧资源条退役显示：经济内核面板是唯一资源真相（旧 resources.tres 账本
	# 仅 legacy 建造链路用；双条并排会让玩家读两套木材/铁锭）
	var ui_root: Variant = root.get("ui_root")
	if ui_root is CanvasLayer:
		var hud: Variant = (ui_root as CanvasLayer).get("global_hud")
		if hud is Control:
			var legacy_host: Node = (hud as Control).get_node_or_null("ResourceBarHost")
			if legacy_host is CanvasItem:
				(legacy_host as CanvasItem).visible = false
		var sp: Control = UIKit.full_rect(PanelScript, "SettlementPanel")
		if (ui_root as CanvasLayer).add_to_slot("ModalOverlay", sp):
			if sp.has_method("setup"):
				sp.setup(root)
		else:
			sp.queue_free()
	# 城镇公共层（AI 城打工/交易；C 键；自挂 PublicLayerPanel）
	var public_layer := Node.new()
	public_layer.set_script(PublicLayerServiceScript)
	public_layer.name = "PublicLayerService"
	root.add_child(public_layer)
	public_layer.setup(root)
	# 城街人物对话：主街常驻有名人物（复用独特追随者/既有角色），F 开只读对话窗
	var street_dialogue := Node.new()
	street_dialogue.set_script(StreetDialogueServiceScript)
	street_dialogue.name = "StreetDialogueService"
	root.add_child(street_dialogue)
	street_dialogue.setup(root)
	# 新手提示分层：关键节点只提示一次，读档不重弹（模块自有 beginner_tips 存档行）
	var beginner_tips := Node.new()
	beginner_tips.set_script(BeginnerTipsServiceScript)
	beginner_tips.name = "BeginnerTipsService"
	root.add_child(beginner_tips)
	beginner_tips.setup(root)
	_register_empire_panels(root)
	# 导出包冒烟：--smoke-campaign 时挂驱动，等新游戏经济就绪后以退出码判 PASS/FAIL
	CampaignSmokeScript.attach_if_requested(root)
	return api


## 占位预设 → 真实面板接管登记（UIAPI 运行时注入通道，L1 不反向依赖业务模块）：
##   tech_tree(K) 技能台账 · logistics(L) 物流网络 · empire_overview(O) 总览报表
## 未登记环境（主菜单模板预览）仍回退 ui_global 占位内容。
static func _register_empire_panels(root: Node) -> void:
	UIAPI.register_empire_panel_opener(root, "tech_tree", func(layer: Control) -> Control:
		var panel := UIKit.full_rect(SkillLedgerPanelScript, "SkillLedgerPanel")
		var econ: Node = root.get_tree().get_first_node_in_group("economy_api")
		panel.setup(Callable(econ, "get_people") if econ != null else Callable())
		return UIAPI.present_empire_screen(layer, panel))
	UIAPI.register_empire_panel_opener(root, "logistics", func(layer: Control) -> Control:
		var panel := UIKit.full_rect(LogisticsPanelScript, "LogisticsNetworkPanel")
		panel.setup(root.get_tree().get_first_node_in_group("economy_api"))
		return UIAPI.present_empire_screen(layer, panel))
	UIAPI.register_empire_panel_opener(root, "empire_overview", func(layer: Control) -> Control:
		var panel := UIKit.full_rect(OverviewReportPanelScript, "OverviewReportPanel")
		panel.setup(root)
		return UIAPI.present_empire_screen(layer, panel))
