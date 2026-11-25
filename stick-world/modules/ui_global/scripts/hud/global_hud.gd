class_name GlobalHUD
extends Control
## 全局 HUD —— 顶层常驻 UI。
##
## 顶栏左段=按钮群（编制+帝国功能常驻入口+居中/脱困/预览+设置）；速度控制
## 收进右上角时钟的 P 社式速度弧（ClockWidget 下半圆四段，点击调速），天数/
## 时间显示在时钟正下方；资源条为顶栏下方左侧横条（ResourceBarHost，
## attach_resources 注入，避开顶部中央小地图）。

const _ResourceBarScript: GDScript = preload("res://modules/ui_global/scripts/hud/resource_bar.gd")

# ─────────────────────────────── 子节点引用 ────────────────────────────────
@onready var day_time_label: Label = get_node_or_null("DayTimeLabel")
@onready var centered_button: Button = get_node_or_null("MarginContainer/HBoxContainer/CenteredButton")
@onready var formation_button: Button = get_node_or_null("MarginContainer/HBoxContainer/FormationButton")
@onready var org_button: Button = get_node_or_null("MarginContainer/HBoxContainer/OrgButton")
@onready var settings_button: Button = get_node_or_null("MarginContainer/HBoxContainer/SettingsButton")
## 帝国功能入口（预设 id → UIAPI 接管路由到业务模块真面板）
const EMPIRE_PRESETS: Dictionary = {
	"OverviewButton": "empire_overview", "TechButton": "tech_tree",
	"LogisticsButton": "logistics", "CollectionButton": "collection",
}
## 顶栏按钮群管线图标（设置齿轮已挂 tscn；icon_max_width 防挤压短文本）
const TOPBAR_MOTIFS: Dictionary = {
	"FormationButton": &"战鼓", "OrgButton": &"旗帜", "OverviewButton": &"账本",
	"TechButton": &"羽毛笔", "LogisticsButton": &"手推车", "CollectionButton": &"奖章",
	"CenteredButton": &"罗盘",
}
## 帝国功能门控：组织 tag → [按钮名, 未解锁示因]。
## 语义（比照组织模拟台页签门槛）：入口由对应组织诞生点亮——锁而不藏，
## 灰显 + 点击示因，玩家能看见"还有哪些面板等着组织长出来"。
const TOPBAR_GATES: Dictionary = {
	"FormationButton": ["MILITARY", "先建立军事组织（常备军/兵营）"],
	"OverviewButton": ["ADMINISTRATION", "先建立行政组织（政务厅）"],
	"TechButton": ["RESEARCH", "先建立研究组织（科学院/训练营）"],
	"LogisticsButton": ["LOGISTICS", "先建立运输组织（运输队）"],
}
## 门控轮询间隔：组织增删是低频事件，1s 足够且省每帧开销
const GATE_POLL_INTERVAL := 1.0
## 材料面板（顶栏下方左侧横条，ResourceBar 挂这里）
@onready var _resource_host: PanelContainer = get_node_or_null("ResourceBarHost")


# ─────────────────────────────── 生命周期 ────────────────────────────────

## 由 SystemSetup 装配时调用，注入 CameraRig / GameRoot（不自行向上遍历查找）。
func setup(camera_rig: Node, game_root: Node) -> void:
	_camera_rig = camera_rig
	_game_root = game_root


## 注入资源条（SystemSetup 在资源系统装配后调用）：材料显示挂进顶栏下方横条。
## 返回资源条实例（供装配方存引用），失败返回 null。
func attach_resources(resources_api: Node) -> Control:
	if _resource_bar != null or resources_api == null:
		return _resource_bar
	if _resource_host == null:
		return null
	_resource_bar = _ResourceBarScript.new()
	_resource_bar.name = "ResourceBar"
	_resource_host.add_child(_resource_bar)
	if _resource_bar.has_method("setup"):
		_resource_bar.setup(resources_api)
	return _resource_bar


func _ready() -> void:
	_bind_event_bus()
	_wire_topbar_icons()
	if centered_button != null:
		centered_button.pressed.connect(_on_centered_button_pressed)
		_update_centered_button_text()
	if formation_button != null:
		formation_button.pressed.connect(_on_formation_button_pressed)
	if org_button != null:
		org_button.pressed.connect(_on_org_button_pressed)
	if settings_button != null:
		settings_button.pressed.connect(_on_settings_button_pressed)
	for node_name: String in EMPIRE_PRESETS:
		var btn: Button = get_node_or_null("MarginContainer/HBoxContainer/" + node_name)
		if btn != null:
			btn.pressed.connect(_on_empire_panel_pressed.bind(EMPIRE_PRESETS[node_name], node_name))
	for node_name: String in TOPBAR_GATES:
		var btn: Button = get_node_or_null("MarginContainer/HBoxContainer/" + node_name)
		if btn != null:
			_base_tooltips[node_name] = btn.tooltip_text
	_refresh_gates()


## 顶栏按钮群挂管线图标（缺图静默跳过）。⚠ 勿开 expand_icon：与文字并存时
## 图标被布局压到不可见（_diag_btn_icon 对照实验实锤），纯图标按钮才用它
func _wire_topbar_icons() -> void:
	for node_name: String in TOPBAR_MOTIFS:
		var btn: Button = get_node_or_null("MarginContainer/HBoxContainer/" + node_name)
		var tex := StickIcons.tex(TOPBAR_MOTIFS[node_name])
		if btn != null and tex != null:
			btn.icon = tex
			btn.add_theme_constant_override("icon_max_width", 18)


func _process(delta: float) -> void:
	_update_time_display()
	_gate_timer += delta
	if _gate_timer >= GATE_POLL_INTERVAL:
		_gate_timer = 0.0
		_refresh_gates()


func _bind_event_bus() -> void:
	if not EventBus:
		return
	if EventBus.has_signal("game_paused"):
		EventBus.game_paused.connect(_on_pause_changed.bind(true))
	if EventBus.has_signal("game_resumed"):
		EventBus.game_resumed.connect(_on_pause_changed.bind(false))
	if EventBus.has_signal("battle_started"):
		EventBus.battle_started.connect(_on_battle_started)
	if EventBus.has_signal("battle_ended"):
		EventBus.battle_ended.connect(_on_battle_ended)


func _on_battle_started(_battle_id: String) -> void:
	_notify("战斗开始", "已自动暂停布置战术——按 空格 恢复开打", "info")


func _on_battle_ended(_battle_id: String, victory: bool) -> void:
	# victory 语义 = 玩家阵营胜（C2 修正；攻方/守方双场景下按阵营报我方胜负）
	var result: String = "我方获胜" if victory else "我方战败"
	_notify("战斗", "战斗结束：%s" % result, "info")


# ─────────────────────────────── 更新显示 ────────────────────────────────

func _update_time_display() -> void:
	if day_time_label == null:
		return
	# 优先从 WorldState 读取；按"当日分钟数"脏检查，分钟没跳过不重写
	if WorldState:
		var t: float = WorldState.game_time
		var minute_of_day: int = int(t * 60.0) % 1440
		var day: int = int(t / 24.0) + 1
		if minute_of_day == _last_minute_of_day and day == _last_day:
			return
		_last_minute_of_day = minute_of_day
		_last_day = day
		day_time_label.text = "第%d天 %02d:%02d" % [day, minute_of_day / 60, minute_of_day % 60]


func _on_pause_changed(_paused: bool) -> void:
	pass  # 速度弧高亮由 ClockWidget 自行监听 TimeManager 状态驱动


# ─────────────────────────────── 顶栏组织门控 ────────────────────────────────

## 刷新帝国功能入口的组织门控。首刷只记录状态、不发"解锁"通知
## （读档进局已有组织的场景不该弹一串解锁提示）。
func _refresh_gates() -> void:
	for node_name: String in TOPBAR_GATES:
		var btn: Button = get_node_or_null("MarginContainer/HBoxContainer/" + node_name)
		if btn == null:
			continue
		var gate: Array = TOPBAR_GATES[node_name]
		var unlocked := _org_tag_exists(String(gate[0]))
		btn.modulate = Color.WHITE if unlocked else Color(0.55, 0.55, 0.55, 0.72)
		if unlocked:
			btn.tooltip_text = String(_base_tooltips.get(node_name, ""))
		else:
			btn.tooltip_text = "未解锁：%s" % String(gate[1])
		btn.set_meta("gate_unlocked", unlocked)
		btn.set_meta("gate_reason", String(gate[1]))
		var was: bool = bool(_gate_unlocked.get(node_name, false))
		_gate_unlocked[node_name] = unlocked
		if _gate_primed and unlocked and not was:
			_notify("新面板解锁", "「%s」入口已点亮" % btn.text, "info")
	_gate_primed = true


## 组织 tag 是否存在。组织 API 由 L3 装配挂在本局 GameRoot 上（非 autoload）；
## 装配未完成/独立测试场景按未解锁处理，下一轮轮询自愈。
func _org_tag_exists(tag: String) -> bool:
	var gr := _game_root
	if gr == null:
		return false
	var api: Variant = gr.get("_organization_api")
	if api == null or not (api is Node) or not (api as Node).has_method("get_orgs_by_tag"):
		return false
	var orgs: Array = (api as Node).get_orgs_by_tag(tag)
	return orgs.size() > 0


## 点击门控：锁定态入口不打开面板，改为 toast 示因（入口不消失，玩家知道缺什么）
func _gate_allows(btn_name: String) -> bool:
	var btn: Button = get_node_or_null("MarginContainer/HBoxContainer/" + btn_name)
	if btn == null:
		return true
	if bool(btn.get_meta("gate_unlocked", true)):
		return true
	_notify("未解锁", String(btn.get_meta("gate_reason", "先建立对应组织")), "info")
	return false


# ─────────────────────────────── 通知 ────────────────────────────────

## 发一条通知（统一走 EventBus ui_notification → UIRoot 左下堆叠 feed）
func _notify(title: String, body: String, level: String = "info") -> void:
	if EventBus != null and EventBus.has_signal("ui_notification"):
		EventBus.ui_notification.emit(title, body, level)


# ─────────────────────────────── 居中模式 ────────────────────────────────

var _camera_rig: Node = null
var _game_root: Node = null
## 顶栏内嵌资源条（attach_resources 注入）
var _resource_bar: Control = null
## 时间显示脏检查缓存（-1 = 从未写过，首帧必写）
var _last_minute_of_day: int = -1
var _last_day: int = -1
## 组织门控轮询计时/首刷标记/上次状态/未锁定前 tooltip 原文
var _gate_timer: float = 0.0
var _gate_primed: bool = false
var _gate_unlocked: Dictionary = {}
var _base_tooltips: Dictionary = {}


func _on_centered_button_pressed() -> void:
	var cam := _camera_rig
	if cam == null or not cam.has_method("set_centered_mode") or not cam.has_method("is_centered_mode"):
		return
	cam.set_centered_mode(not cam.is_centered_mode())
	_update_centered_button_text()


func _update_centered_button_text() -> void:
	if centered_button == null:
		return
	var cam := _camera_rig
	if cam == null or not cam.has_method("is_centered_mode"):
		return
	centered_button.text = "居中: 开" if cam.is_centered_mode() else "居中: 关"


# 脱离卡死已迁设置面板（游戏分类）——自救类功能按行业惯例收进设置/帮助页，
# 不占主界面按钮位；HUD 侧 H 键快捷通道仍在（game_root 按键处理）


# ─────────────────────────────── 编制管理窗口 ────────────────────────────────

## 帝国功能入口（总览/技能/物流/成就——经 UIAPI 路由到真面板；锁定态点击示因）
func _on_empire_panel_pressed(preset_id: String, btn_name: String) -> void:
	if not _gate_allows(btn_name):
		return
	var gr := _game_root
	if gr == null or not ("ui_root" in gr):
		return
	var overlay: Node = gr.ui_root
	var modal: Control = overlay.get_slot("ModalOverlay")
	if modal == null:
		return
	UIPlaceholderPanel.open_panel(modal, preset_id)


## 打开/关闭编制管理窗口（队伍类型编制：创建/配置编队）
func _on_formation_button_pressed() -> void:
	if not _gate_allows("FormationButton"):
		return
	var gr := _game_root
	if gr == null:
		_notify("编制", "未找到游戏根节点", "error")
		return
	if gr.has_method("toggle_formation_panel"):
		gr.toggle_formation_panel()


# ─────────────────────────────── 组织管理窗口 ────────────────────────────────

## 打开/关闭组织管理窗口（通用组织树：任命统辖/层级/人事/预设）
func _on_org_button_pressed() -> void:
	var gr := _game_root
	if gr == null:
		_notify("组织", "未找到游戏根节点", "error")
		return
	if gr.has_method("toggle_org_panel"):
		gr.toggle_org_panel()


# ─────────────────────────────── 设置菜单（齿轮按钮）────────────────────────────────

## 打开/关闭设置菜单（调试地图选择/速度控制）
func _on_settings_button_pressed() -> void:
	var gr := _game_root
	if gr == null:
		_notify("设置", "未找到游戏根节点", "error")
		return
	if gr.has_method("toggle_settings_menu"):
		gr.toggle_settings_menu()
