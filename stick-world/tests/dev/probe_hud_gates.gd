extends Node
## HUD 顶栏组织门控探针（headless 可跑）：开局读锁定态 → 建军事组织 → 等轮询 → 验证点亮。
##   godot --headless --path . res://tests/dev/probe_hud_gates.tscn
## 判据：建军事组织后 FormationButton 的 gate_unlocked 变 true（tooltip 由示因恢复原文）；
## 开局已带军事组织时只验证点亮态（记录 before 供判读）。

const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var gr: Node = GameRootScene.instantiate()
	add_child(gr)
	var booted := false
	for i in 900:
		var ui: Variant = gr.get("ui_root")
		if gr.get_current_map() != null and ui != null and (ui as Node).get("global_hud") != null:
			booted = true
			break
		await get_tree().process_frame
	if not booted:
		print("[HUD-GATE] GameRoot 未就绪")
		get_tree().quit(1)
		return
	var ui: Node = gr.get("ui_root")
	var hud: Node = ui.get("global_hud")
	var btn: Button = hud.get_node_or_null("MarginContainer/HBoxContainer/FormationButton")
	if btn == null:
		print("[HUD-GATE] FormationButton 缺失")
		get_tree().quit(1)
		return
	var api: Variant = gr.get("_organization_api")
	if api == null:
		print("[HUD-GATE] _organization_api 缺失")
		get_tree().quit(1)
		return
	var before: bool = bool(btn.get_meta("gate_unlocked", false))
	print("[HUD-GATE] 建组织前: unlocked=%s tooltip=%s" % [before, btn.tooltip_text])
	var res: Dictionary = (api as Node).create_organization("探针常备军", "MILITARY", 1, "")
	print("[HUD-GATE] create_organization -> %s" % str(res.keys()))
	await get_tree().create_timer(1.6).timeout
	var after: bool = bool(btn.get_meta("gate_unlocked", false))
	print("[HUD-GATE] 建组织后: unlocked=%s tooltip=%s" % [after, btn.tooltip_text])
	var ok := after and not String(btn.tooltip_text).begins_with("未解锁")
	print("[HUD-GATE] %s（before=%s after=%s）" % ["PASS" if ok else "FAIL", before, after])
	get_tree().quit(0 if ok else 1)
