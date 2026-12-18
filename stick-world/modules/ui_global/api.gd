class_name UIAPI
extends RefCounted
## 全局 UI 层公共接口契约
##
## 本层提供三层 UI 容器：
## - GlobalHUD       顶层常驻：时间速度、资源数、通知
## - ModePanel       模式相关：整体替换（Village/Battle/UserControl 槽位）
## - ContextPanel    上下文相关：选中什么显示什么
## - ModalOverlay    弹窗（暂停菜单、组织架构总览、世界地图）
##
## 业务面板（BuildMenu/BattlePanel/FormationPanel/UserControlPanel 等）归属各模块
## `ui/` 子目录，由 SystemSetup 装配到本层容器槽位，详见 modules/README.md。
##
## 占位面板（scripts/placeholders/）：依赖系统未建立的大界面空面板（科技树等），
## 清单与将来接入点见 placeholder_presets.gd，验收入口 scenes/placeholders/
## ui_placeholder_preview.tscn（F6）。系统落地后把对应面板移入业务模块 ui/ 子目录，
## 入口改接大界面注册挂点（见 docs/技术/UI/拓展性.md §五）。

# ─────────────────────────────── 模式面板 ID ────────────────────────────────
enum PanelType {
	VILLAGE,    ## 聚落/城镇面板（建设菜单、村民管理、库存）
	BATTLE,     ## 战斗面板（框选信息、指令按钮、编制树）
	USER_CONTROL,    ## User Control 面板（角色控制 HUD）
}

# ─────────────────────────────── 节点路径 ────────────────────────────────
const PATH_GLOBAL_HUD := "GlobalHUD"
const PATH_MODE_PANEL := "ModePanel"
const PATH_CONTEXT_PANEL := "ContextPanel"
const PATH_MODAL_OVERLAY := "ModalOverlay"

# ─────────────────────────────── 面板构造入口 ────────────────────────────────
## 创建存档面板实例（全屏模态）。挂载与生命周期由装配方负责（ModalOverlay 槽）。
## world 等模块经此统一获取，不直接引用 ui_global 内部脚本。
static func create_save_panel() -> Control:
	const SavePanelScript := preload("res://modules/ui_global/scripts/menus/save_panel.gd")
	return UIKit.full_rect(SavePanelScript, "SavePanel")


## 阶段目标卡脚本（world 阶段目标链实例化后经 place_in_zone 钉进左上堆叠区；
## 该部件自声明体量、坐标由 zone 表算，故暴露脚本而非全屏工厂）。
const QUEST_PANEL_SCRIPT: GDScript = preload("res://modules/ui_global/scripts/hud/quest_panel.gd")


## 创建叙事档案面板（V 键模态；战报/信件/字幕三类版式，数据 = narrative_store）。
static func create_narrative_panel() -> Control:
	const PanelScript := preload("res://modules/ui_global/scripts/narrative/narrative_panel.gd")
	return UIKit.full_rect(PanelScript, "NarrativePanel")


# ─────────────────────────── 叙事容器（数据驱动文本载体）────────────────────────────────
# 战报/信件/字幕三类版式共库：队列（未读）/已读/历史见 NarrativeStore；
# 任意模块经下面静态入口写入（零跨模块 get_node）。条目为运行时环形缓冲
# （world_chronicle 同口径，读档重开）。

const NARRATIVE_REPORT := NarrativeEntry.KIND_REPORT      ## 战报版式
const NARRATIVE_LETTER := NarrativeEntry.KIND_LETTER      ## 信件版式
const NARRATIVE_SUBTITLE := NarrativeEntry.KIND_SUBTITLE  ## 字幕版式

## 叙事档案库进程级单例（ItemDB 同模式 static var；无 autoload——经本契约按需首建）
static var _narrative: NarrativeStore = null

## 叙事服务节点（mount_narrative_service 挂进树；组 narrative_service）
static var _narrative_service: Node = null


## 叙事档案库（懒建；面板/服务/推送方共用同一实例）。
static func narrative_store() -> NarrativeStore:
	if _narrative == null:
		_narrative = NarrativeStore.new()
	return _narrative


## 压入一条叙事（kind 用 NARRATIVE_*；opts: sender/day/meta）。
static func narrative_push(kind: String, title: String, body: String, opts: Dictionary = {}) -> NarrativeEntry:
	return narrative_store().push(kind, title, body, opts)


## 未读条数（顶栏角标等消费）。
static func narrative_unread_count() -> int:
	return narrative_store().unread_count()


## 新开局清档（运行时环形缓冲，读档不恢复——world_chronicle 同口径）。
static func narrative_reset() -> void:
	narrative_store().clear()


## 装配叙事服务（幂等）：EventBus/经济佳报 → 战报/字幕生产端 + 面板与字幕条挂载。
## 由 world 组合根在聚落装配步调用一次；服务节点入组 narrative_service。
static func mount_narrative_service(root: Node) -> void:
	if _narrative_service != null and is_instance_valid(_narrative_service):
		return
	const ServiceScript := preload("res://modules/ui_global/scripts/narrative/narrative_service.gd")
	var svc: Node = ServiceScript.new()
	svc.name = "NarrativeService"
	root.add_child(svc)
	if svc.has_method("setup"):
		svc.setup(root)
	_narrative_service = svc


# ─────────────────────────── 帝国功能面板接管登记 ─────────────────────────────────
# 占位大界面（placeholder_presets）被真实面板接管的运行时注入通道：业务模块
# setup 时登记预设 id → 开面板工厂，顶栏按钮与快捷键经 UIPlaceholderPanel.open_panel
# 自动路由到真面板（未登记的环境——主菜单模板预览——回退占位内容）。
# 登记方只持 Callable，本层不反向依赖业务模块（L1 无 L2 出向）。

## 进程共享，条目只活到注册宿主退出场景树。面板自行管理 EMPIRE_PANEL 压栈。
static var _empire_openers: Dictionary = {}


## 业务模块登记接管（重复登记覆盖）。
static func register_empire_panel_opener(owner: Node, preset_id: String, factory: Callable) -> void:
	var id := owner.get_instance_id()
	_empire_openers[preset_id] = {"owner_id": id, "factory": factory}
	# 同一宿主可以挂多个面板。每个宿主只接一次退场信号，避免绑参不同的 Callable 被判重。
	var release := _release_empire_panels.bind(id)
	if not owner.tree_exiting.is_connected(release):
		owner.tree_exiting.connect(release, CONNECT_ONE_SHOT)


static func _release_empire_panels(id: int) -> void:
	# 进出地图时新旧宿主短暂并存，旧宿主只注销自己的入口。
	for key in _empire_openers.keys():
		if _empire_openers[key].owner_id == id:
			_empire_openers.erase(key)


## 查接管工厂（未登记返回不可用 Callable）。
static func empire_panel_opener(preset_id: String) -> Callable:
	return _empire_openers.get(preset_id, {}).get("factory", Callable())


## 把 StickScreen 系全屏面板按 EMPIRE_PANEL 层语义压进模态槽（同类单例：
## 同脚本实例已开 → 提到栈顶；同层异类 → 替换）。UIPlaceholderPanel.open_panel
## 与接管工厂共用此路径，模态栈规则单点实现（docs/技术/UI/弹窗与模态.md §五）。
static func present_empire_screen(layer: Control, panel: Control) -> Control:
	var stack := UIModalStack.find(layer)
	if stack != null and stack.is_open(UIModalStack.Layer.EMPIRE_PANEL):
		var existing: Control = stack.get_entry(UIModalStack.Layer.EMPIRE_PANEL)
		if existing != null and existing.get_script() == panel.get_script():
			stack.raise_to_top(UIModalStack.Layer.EMPIRE_PANEL)
			panel.queue_free()
			return existing
		stack.pop(UIModalStack.Layer.EMPIRE_PANEL)
	layer.add_child(panel)
	# 工厂若已在 setup 里建过（_bg 非空）则不再重复建窗——否则会出现一个居中
	# 主窗 + 一个未定位的左上角副本（双 _build_screen）。
	if panel.has_method("_build_screen") and panel.get("_bg") == null:
		panel.call("_build_screen")
	if stack != null:
		stack.push(panel, UIModalStack.Layer.EMPIRE_PANEL)
	else:
		panel.open()
	return panel


## 创建统合世界终局面板（玩家控制 ≥80% 城市时由 world_victory_service 打开）。
static func create_world_victory_panel() -> Control:
	const VictoryPanelScript := preload("res://modules/ui_global/scripts/overlays/world_victory_panel.gd")
	return UIKit.full_rect(VictoryPanelScript, "WorldVictoryPanel")


## 创建城镇公共层面板（AI 城打工/交易；数据/规则由 world 的 PublicLayerService 注入）。
static func create_public_layer_panel() -> Control:
	const PublicLayerPanelScript := preload("res://modules/ui_global/scripts/panels/public_layer_panel.gd")
	var panel: Control = UIKit.full_rect(PublicLayerPanelScript, "PublicLayerPanel")
	panel.add_to_group("public_layer_panel")
	return panel


## 打开图鉴（物品/建筑/组织只读条目；J / 顶栏「图鉴」的 collection 真面板）。
static func open_codex(layer: Control) -> void:
	if layer == null:
		return
	const CodexPanelScript := preload("res://modules/ui_global/scripts/codex/codex_panel.gd")
	var stack := UIModalStack.find(layer)
	if stack != null and stack.is_open(UIModalStack.Layer.EMPIRE_PANEL):
		var existing: Control = stack.get_entry(UIModalStack.Layer.EMPIRE_PANEL)
		if existing != null and existing.get_script() == CodexPanelScript:
			stack.raise_to_top(UIModalStack.Layer.EMPIRE_PANEL)
			return
		stack.pop(UIModalStack.Layer.EMPIRE_PANEL)
	var panel: Control = UIKit.full_rect(CodexPanelScript, "CodexPanel")
	layer.add_child(panel)
	panel.setup()
	if stack != null:
		stack.push(panel, UIModalStack.Layer.EMPIRE_PANEL)
	else:
		panel.open()

# ─────────────────────────────── 场景与组件路径 ────────────────────────────────
# 跨模块取用本层场景/组件一律经本契约常量，消费方不写 ui_global 内部路径
# （audit_deps 口径：跨模块路径字符串指向非 api.gd 文件记越界）。

## 主菜单场景（dev_scene_escape ESC 回主页等切场景入口）
const MAIN_MENU_SCENE := "res://modules/ui_global/scenes/menus/main_menu.tscn"
## 界面模板陈列目录（dev 浏览族场景前缀；DevSceneEscape ESC 拦截判定用）
const TEMPLATE_SCENE_DIR := "res://modules/ui_global/scenes/templates/"
## 手绘云组件（sketch 族；hd2d 云牌烘贴图用，程序化画风实现归本层 sketch/）
const SKETCH_CLOUD: GDScript = preload("res://modules/ui_global/scripts/sketch/sketch_cloud.gd")
