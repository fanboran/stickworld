extends Node
## 验收出图（dev 工装，不进 CI）：叙事档案面板 + 图章墙，1920x1080。
##
## 文本全部来自真实事件管线：本场景播种 WorldState 账面（FactionState/CityState）
## 后，按游戏内同一入口发射 EventBus 信号（territory_captured / battle_settled /
## user_control_started）与 economy 鸭型面（group economy_api + feed_posted，
## 桩见 _narrative_shot_econ_stub.gd）——叙事服务/成就服务对信号的处理与
## GameRoot 内完全同码，无硬编码展示文本。
## 用法（带显示跑，headless 无 viewport 纹理）：
##   godot --path stick-world --resolution 1920x1080 res://tests/dev/narrative_achievement_shot.tscn -- --out <目录>

const UIRootScene := preload("res://modules/ui_global/scenes/ui_root.tscn")
const EconStub := preload("res://tests/dev/_narrative_shot_econ_stub.gd")

## 供叙事/成就服务 duck 读取（economy_bootstrap 同款：root.get("ui_root")）
var ui_root: CanvasLayer = null

var _out_dir := ""


func _ready() -> void:
	_parse_args()
	_seed_world_state()
	_build_ui()
	# UIRoot _ready 内建好槽位与 zone 表后再装配服务
	await get_tree().process_frame
	UIAPI.mount_narrative_service(self)
	AchievementAPI.mount(self)
	await get_tree().process_frame
	_fire_real_events()
	await _settle(0.3)
	await _shot_narrative_list()
	await _shot_letter_detail()
	await _shot_wall()
	print("[narrative_shot] 完成，产物目录: %s" % _out_dir)
	get_tree().quit(0)


func _parse_args() -> void:
	_out_dir = ProjectSettings.globalize_path("res://") + "../temp/验收截图/narrative_achievement"
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size() - 1:
		if args[i] == "--out":
			_out_dir = args[i + 1]
		i += 1
	DirAccess.make_dir_recursive_absolute(_out_dir)


## 播种战略账面：2 AI 政权 + 玩家 5 城（人口 60 → 人烟渐起/割据一方的真实账面条件）
func _seed_world_state() -> void:
	var west := FactionState.new()
	west.state_id = "west"
	west.name = "西岭城邦"
	var east := FactionState.new()
	east.state_id = "east"
	east.name = "东原联盟"
	var player := FactionState.new()
	player.state_id = "player"
	player.name = "玩家政权"
	WorldState.factions = {"west": west, "east": east, "player": player}
	WorldState.cities = {}
	var layouts := [
		["city_p1", "青木镇", "player", 34],
		["city_p2", "涧水村", "player", 18],
		["city_p3", "坡前集", "player", 9],
		["city_p4", "石桥堡", "player", 12],
		["city_p5", "芦花渡", "player", 5],
		["city_w1", "西岭城", "west", 40],
		["city_e1", "东原港", "east", 33],
	]
	for row: Array in layouts:
		var city := CityState.new()
		city.settlement_id = String(row[0])
		city.tile_key = String(row[1])
		city.owner_state_id = String(row[2])
		city.population = int(row[3])
		WorldState.cities[city.settlement_id] = city
	WorldState.game_time = 84.0  # 第 4 天（叙事条目 day 与顶栏时钟同口径）


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.08, 0.1)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	ui_root = UIRootScene.instantiate()
	add_child(ui_root)
	# 经济鸭型面挂进组（消费方经 group economy_api 查找——与游戏内同一路径）
	var econ: Node = EconStub.new()
	econ.name = "EconStub"
	add_child(econ)
	econ.add_to_group("economy_api")


## 按游戏内发射方同款语义触发真实事件（发射点见 EventBus 信号注释）
func _fire_real_events() -> void:
	EventBus.battle_settled.emit("battle_01", {
		"result": "victory", "reason": "rout", "duration": 42.0,
		"player_wins": true, "player_faction": "player",
		"casualties": {"attacker": 5, "defender": 9},
		"alive": {"attacker": 27, "defender": 0},
	})
	EventBus.territory_captured.emit("city_w1", "west", "player")
	EventBus.territory_captured.emit("city_e1", "east", "west")
	EventBus.user_control_started.emit(null)
	# 经济呈报流佳报（科研院文本口径 = sim_research.gd 的真实呈报行）
	var econ: Node = get_tree().get_first_node_in_group("economy_api")
	econ.post_feed("科研院：李四 研究出「锻造」——技能长在本人身上（可带徒/训练扩散）")
	# 阶段目标信件（settlement_objectives._notify_objective_done 同款调用）
	UIAPI.narrative_push(UIAPI.NARRATIVE_LETTER, "阶段目标达成：锯木坊出材",
			"「锯木坊出材」达成。\n\n建锯木坊 → 装锯架 → 给锯解槽派人（原木→木材）\n\n下一程的路已在账上排开——账房会继续呈报。",
			{"sender": "聚落账房", "day": 4, "meta": {"objective_id": "sawmill"}})


func _settle(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func _shot_path(tag: String) -> String:
	return "%s/%s_1920x1080.png" % [_out_dir, tag]


func _capture(tag: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(_shot_path(tag))
	print("[narrative_shot] 已存: %s" % _shot_path(tag))


## 图一：叙事档案面板（战报/信件/字幕流水，未读标记）
func _shot_narrative_list() -> void:
	var panel: Control = get_tree().get_first_node_in_group("narrative_panel")
	if panel == null:
		push_error("[narrative_shot] 叙事面板未挂载")
		return
	panel.open()
	await _settle(0.3)
	await _capture("narrative_panel")


## 图二：信件版式详情（点开一封信 = 信纸页）
func _shot_letter_detail() -> void:
	var panel: Control = get_tree().get_first_node_in_group("narrative_panel")
	var letters: Array = UIAPI.narrative_store().entries(UIAPI.NARRATIVE_LETTER)
	if panel != null and not letters.is_empty():
		panel._on_row_pressed(String(letters[0].id))
		await _settle(0.2)
		await _capture("narrative_letter")
	panel.close()


## 图三：图章墙（走真实接管工厂路径）+ 字幕条在屏
func _shot_wall() -> void:
	var opener: Callable = UIAPI.empire_panel_opener("collection")
	if not opener.is_valid():
		push_error("[narrative_shot] collection 预设未被接管")
		return
	opener.call(ui_root.get_slot("ModalOverlay"))
	# 字幕条在屏（底部中央，淡入后截图）
	var econ: Node = get_tree().get_first_node_in_group("economy_api")
	econ.post_feed("占领反哺：3 名归附者入城，铁剑2/铁锭4/药水1入库")
	await _settle(0.5)
	await _capture("achievement_wall")
