class_name PauseMenuPanel
extends StickScreen
## 暂停菜单 —— ESC 打开的标准暂停界面（游戏暂停 + 全屏遮罩屏蔽一切输入）。
##
## 由 SystemSetup 装配到 UIRoot.ModalOverlay；ESC 由 GameRoot 统一处理（见 game_root.gd
## _handle_escape）：未开任何模态时开本菜单，已开则逐层退栈。
## 打开即暂停（StickScreen.open + UIModalStack 双重保险），关闭恢复原速度。
## User Control 模式下 ESC 保留给"退出接管"，不弹本菜单。
## 从本菜单打开设置/存档时不自行隐藏：UIModalStack 压上层时自动盖住本菜单
## （防双重遮罩），ESC 退栈后自动恢复可见。

const PANEL_SIZE: Vector2 = Vector2(400, 480)
const MAIN_MENU_SCENE := "res://modules/ui_global/scenes/menus/main_menu.tscn"

var _game_root: Node = null

## 功能面板入口（依赖系统未建 → 打开空面板占位；系统落地后替换为真实面板）。
## icon = 管线母题名（StickIcons 取图）；无匹配母题的入口不挂（见 docs/技术/UI/图标生成名单.md）
const EMPIRE_ENTRIES: Array[Dictionary] = [
	{"id": "empire_overview", "label": "总览报表", "icon": &"账本"},
	{"id": "tech_tree", "label": "技能台账", "icon": &"羽毛笔"},
	{"id": "logistics", "label": "物流网络", "icon": &"手推车"},
	{"id": "codex", "label": "图鉴", "icon": &"放大镜"},
	{"id": "collection", "label": "成就", "icon": &"奖章"},
]


## 由 SystemSetup 调用，注入 GameRoot 并构建 UI。
func setup(game_root: Node) -> void:
	_game_root = game_root
	panel_size = PANEL_SIZE
	panel_title = "已暂停"
	_build_screen()


## 给按钮挂母题角标（左缘叠加不占排版位，居中文字不偏；motif 为空则跳过）
static func _motif_icon(btn: Button, motif: Variant) -> void:
	if motif == null or motif == &"":
		return
	StickKit.motif_badge(btn, motif)


## 构建内容：动作按钮列表（继续/设置/存档/回主菜单）
func _build_content() -> void:
	var btn_continue := StickKit.sketch_button(_body, "继续游戏", close, StickKit.ButtonKind.ACCENT, StickTokens.BTN_H_LG)
	_motif_icon(btn_continue, &"卷轴")
	var btn_settings := StickKit.sketch_button(_body, "设置", _on_settings, StickKit.ButtonKind.NORMAL, StickTokens.BTN_H_LG)
	_motif_icon(btn_settings, &"齿轮")
	var btn_save := StickKit.sketch_button(_body, "存档管理", _on_save_panel, StickKit.ButtonKind.NORMAL, StickTokens.BTN_H_LG)
	_motif_icon(btn_save, &"两本书")
	# 功能面板（空面板占位，内容留白但入口可达；系统接入后替换真实面板）。
	# 分区不用「帝国」等头衔预设——头衔随实际职位、指挥链与统辖规模成长。
	var sec := StickKit.section(_body, "功能")
	for entry in EMPIRE_ENTRIES:
		var btn := StickKit.sketch_button(sec, entry["label"], _open_placeholder.bind(entry["id"]),
				StickKit.ButtonKind.NORMAL, StickTokens.BTN_H)
		_motif_icon(btn, entry.get("icon"))
	var btn_return := StickKit.sketch_button(_body, "保存并回到主菜单", _on_return_menu, StickKit.ButtonKind.NORMAL, StickTokens.BTN_H_LG)
	_motif_icon(btn_return, &"房屋")


## 打开功能空面板（叠放在暂停菜单上：ModalOverlay 层序在暂停菜单之后，遮罩盖住它；
## ESC 先关占位面板、再关暂停菜单，逐层返回）
func _open_placeholder(preset_id: String) -> void:
	var layer := get_parent() as Control
	if layer == null:
		return
	UIPlaceholderPanel.open_panel(layer, preset_id)


func _on_settings() -> void:
	# 不自行隐藏：模态栈压设置层时自动盖住本菜单，ESC 退栈后自动恢复
	if _game_root != null and _game_root.has_method("toggle_settings_menu"):
		_game_root.toggle_settings_menu()


func _on_save_panel() -> void:
	if _game_root != null and _game_root.has_method("toggle_save_panel"):
		_game_root.toggle_save_panel()


func _on_return_menu() -> void:
	StickKit.confirm(self, "回到主菜单", "将保存当前进度（槽位 0）并回到主菜单。",
			func():
				close()
				if SaveManager and SaveManager.has_method("save_game"):
					SaveManager.save_game(0)
				get_tree().change_scene_to_file(MAIN_MENU_SCENE),
			"保存并退出")
