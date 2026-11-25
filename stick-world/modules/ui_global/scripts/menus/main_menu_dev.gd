class_name MainMenuDev
extends RefCounted
## 主菜单开发/QA 工装子域：调试构建的演示入口 + 导出包冒烟跳过菜单。
##
## 生产构建零行为：演示入口由 OS.is_debug_build() 门控；冒烟只在显式传
## `--smoke-new-game` 自定义参数时触发（配合 `--quit-after` 验证完整启动链）。
## 从主菜单拆出以保证 main_menu.gd 行数纪律（调试工装与主流程分离）。

const DEV_SHORTCUTS: Array[Dictionary] = [
	{"label": "组件一览（组件全族陈列）", "path": "res://modules/ui_global/scenes/templates/component_gallery.tscn"},
	{"label": "12v12 大乱斗战场", "path": "res://tests/dev/battle_arena.tscn"},
	{"label": "单位动作画廊", "path": "res://tests/dev/unit_action_gallery.tscn"},
	{"label": "开发者试玩场", "path": "res://tests/dev/dev_playtest.tscn"},
]


## 调试构建：菜单列右侧竖排演示场景入口（贴邻菜单列，留 20px 呼吸）。
static func build_shortcuts(menu: Node) -> void:
	if not OS.is_debug_build():
		return
	var box := VBoxContainer.new()
	box.name = "DevShortcuts"
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 6)
	# 菜单列（锚点居中 ±160）右侧贴邻：+180 起步，留 20px 呼吸
	box.anchor_left = 0.5
	box.anchor_top = 0.5
	box.anchor_right = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = 180.0
	box.offset_right = 440.0
	box.offset_top = -120.0
	box.offset_bottom = 120.0
	menu.add_child(box)
	# 组头/组脚：暖墨实色（亮天空上可读），自述临时 + ESC 出口。
	# StickKit.label 的 HINT 档自带 TEXT_DIM 的 modulate，字体色 override 会被
	# modulate 再乘一次（0.8 × 0.55 ≈ 0.44，实测糊成一片）——这里显式还原
	# modulate，只让 font_color 管亮度。
	var head := StickKit.label(box, "—— 临时演示入口（随时撤）——", StickKit.LabelKind.HINT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.modulate = Color.WHITE
	head.add_theme_color_override("font_color", Color(0.30, 0.20, 0.14, 0.82))
	for item: Dictionary in DEV_SHORTCUTS:
		var btn := StickKit.sketch_button(box, String(item["label"]),
				func() -> void: menu.get_tree().change_scene_to_file(String(item["path"])),
				StickKit.ButtonKind.PAPER, StickTokens.BTN_H)
		btn.font_size = 15
		btn.bg_alpha = 0.62
	var hint := StickKit.label(box, "场景内按 ESC 可退回主页", StickKit.LabelKind.HINT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color.WHITE
	hint.add_theme_color_override("font_color", Color(0.30, 0.20, 0.14, 0.68))


## QA 场景重定向：`--qa-scene=res://...` 启动即切到指定场景。导出包模板
## 不支持命令行直接指定场景路径，包内跑集成测试经此入口；仅显式传参时生效。
static func apply_qa_scene_if_requested(menu: Node) -> bool:
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--qa-scene="):
			continue
		var path := arg.trim_prefix("--qa-scene=")
		if path.is_empty() or not ResourceLoader.exists(path):
			push_warning("[MainMenuDev] --qa-scene 路径不存在: %s" % path)
			return false
		menu.get_tree().change_scene_to_file.call_deferred(path)
		return true
	return false


## QA 冒烟：`--smoke-new-game`（或 `--smoke-campaign`）跳过菜单直接新开局
## （部落出身），配合导出包验证完整启动链。`--smoke-campaign` 另由
## modules/world/scripts/setup/campaign_smoke.gd 驱动：新游戏地图/经济就绪后
## 自写 PASS/FAIL 结果文件并以对应退出码结束（tools/dev/export_full_flow.sh 消费）。
static func apply_smoke_if_requested(menu: Node) -> bool:
	var args := OS.get_cmdline_user_args()
	if not args.has("--smoke-new-game") and not args.has("--smoke-campaign"):
		return false
	WorldState.player_origin = "tribal"
	menu.call_deferred("_start_new_game")
	return true
