extends Node
## 真实帝国面板出图（技能台账 K / 物流网络 L / 总览报表 O，经占位接管路由）。
## 运行（须带窗）：
##   godot --path stick-world res://tests/dev/empire_panels_shot.tscn --resolution 1920x1080
## 产物：user://shots/panel_skill_ledger.png / panel_logistics.png / panel_overview.png

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const SHOT_DIR := "user://shots"
const PRESETS: Array[String] = ["tech_tree", "logistics", "empire_overview"]
const FILE_NAMES: Array[String] = ["panel_skill_ledger", "panel_logistics", "panel_overview"]


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	get_window().size = Vector2i(1920, 1080)
	await get_tree().process_frame
	var gr := GameRootScene.instantiate()
	add_child(gr)
	var booted := await TestHelpers.await_condition(
			func() -> bool:
				var root_ui: Variant = gr.get("ui_root")
				return gr.get("_boot_world_phase") == false and gr.get_current_map() != null \
						and root_ui != null and root_ui is CanvasLayer \
						and (root_ui as CanvasLayer).get_node_or_null("ModalOverlay") != null,
			40.0, "GameRoot boot + UIRoot 就绪")
	if not booted:
		print("[EmpirePanelsShot] UIRoot 未就绪")
		get_tree().quit(1)
		return
	var ui: CanvasLayer = gr.get("ui_root")
	var modal: Control = ui.get_node_or_null("ModalOverlay") if ui != null else null
	if modal == null:
		print("[EmpirePanelsShot] ModalOverlay 缺失")
		get_tree().quit(1)
		return
	for i in PRESETS.size():
		UIPlaceholderPanel.open_panel(modal, PRESETS[i])
		await _frames(14)
		await RenderingServer.frame_post_draw
		var path := "%s/%s.png" % [SHOT_DIR, FILE_NAMES[i]]
		get_viewport().get_texture().get_image().save_png(path)
		print("[EmpirePanelsShot] %s" % ProjectSettings.globalize_path(path))
		for c in modal.get_children():
			if c is StickScreen:
				(c as StickScreen).close()  # 走模态栈 pop，不能裸 queue_free（栈会留悬空引用）
		await _frames(4)
	print("[EmpirePanelsShot] done")
	get_tree().quit(0)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
