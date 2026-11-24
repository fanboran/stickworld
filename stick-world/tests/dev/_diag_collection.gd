extends Node
## 临时诊断：成就服务装配后 collection 预设是否登记（用完即删）。

func _ready() -> void:
	AchievementAPI.mount(self)
	print("collection_valid=", UIAPI.empire_panel_opener("collection").is_valid())
	print("codex_valid=", UIAPI.empire_panel_opener("codex").is_valid())
	print("service=", get_tree().get_first_node_in_group("achievement_service"))
	get_tree().quit(0)
