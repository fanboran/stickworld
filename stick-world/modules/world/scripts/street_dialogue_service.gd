extends Node
## 城街人物对话服务（world）：把有名字的聚落人物放到主街，玩家靠近按交互键开对话窗。
##
## 人物来源（不新造人口）：
##   - 独特追随者（economy UNIQUE_NPCS 的 周铁匠/林药师/独眼老兵）——本人不在
##     人口里时，主街放一个常驻街头人物（anchor=true）；被雇佣/读档已在人口里时，
##     直接复用其实体（同一个人只有一份）。
##   - 既有聚落角色 动员官——只认经济人口里的实体，不复制（anchor=false）。
##
## 数据：config/dialogues/street_npcs.json（身份 + 状态台词 + 落脚语义点）。
## 台词条件 = street_dialogue_flags.gd 汇总的布尔旗标，数据表 requires/forbids 筛选；
## 台词只读，本服务不写经济/世界账面。
##
## 交互链路：units InteractionController 探测 group "dialogue_npc" →
## EventBus.dialogue_requested(npc_id) → 本服务构建 view → world/ui NpcDialoguePanel。
##
## 实体生命周期：随地图生灭（读档/离开主街即释放；回城重建）。锚点不是经济人口，
## 不占床位、不参与生产、不进存档；被雇佣后才接管为那个人口记录的场景实体。

const UnitsApi := preload("res://modules/units/api.gd")
const Catalog := preload("res://modules/world/scripts/dialogue/dialogue_catalog.gd")
const Flags := preload("res://modules/world/scripts/dialogue/street_dialogue_flags.gd")
const PanelScript := preload("res://modules/world/ui/npc_dialogue_panel.gd")

const DATA_PATH := "res://config/dialogues/street_npcs.json"
## 出生主街（聚落人口实体的所在图；其他图不摆对话人物）
const HOME_MAP_ID := "hd2d_street"
const SERVICE_GROUP := "street_dialogue_service"
const NPC_GROUP := "dialogue_npc"
## 玩家走开这么远自动关窗（px；交互距离的 3 倍左右）
const AUTO_CLOSE_DISTANCE := 260.0
## 自动关窗检查节流（秒）
const CHECK_INTERVAL := 0.25

var _root: Node = null
var _economy: Node = null
var _panel: NpcDialoguePanel = null
var _npcs: Array = []
## npc_id -> 场景实体（锚点或该人物的人口实体）
var _anchors: Dictionary = {}
## 当前对话对象（自动关窗用）
var _current_npc_id: String = ""
var _current_entity: Node2D = null
var _sync_queued := false
var _check_accum := 0.0
## 首次锚点同步看门狗（装配可能早于地图就绪；成功一次后停）
var _initial_sync_done := false
var _initial_sync_accum := 0.0


func setup(root: Node) -> void:
	_root = root
	add_to_group(SERVICE_GROUP)
	_npcs = Catalog.load_npcs(DATA_PATH)
	_economy = get_tree().get_first_node_in_group("economy_api")
	_mount_panel(root)
	_connect_signals()
	set_process(true)
	call_deferred("_sync_anchors")


func _connect_signals() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("map_loaded"):
			bus.map_loaded.connect(_on_map_loaded)
		if bus.has_signal("dialogue_requested"):
			bus.dialogue_requested.connect(_on_dialogue_requested)
		if bus.has_signal("game_loaded"):
			bus.game_loaded.connect(_on_loaded_reset)
	# new_run_started 是 WorldState 的信号（不在 EventBus）
	var ws := get_node_or_null("/root/WorldState")
	if ws != null and ws.has_signal("new_run_started"):
		ws.new_run_started.connect(_on_loaded_reset)
	if _economy != null:
		if _economy.has_signal("settlement_changed"):
			_economy.settlement_changed.connect(_queue_sync)
		if _economy.has_signal("person_joined"):
			_economy.person_joined.connect(_on_person_joined)


func _mount_panel(root: Node) -> void:
	var ui_root: Variant = root.get("ui_root")
	if not (ui_root is CanvasLayer):
		return
	var panel: Control = UIKit.full_rect(PanelScript, "NpcDialoguePanel")
	if not (ui_root as CanvasLayer).add_to_slot("ModalOverlay", panel):
		panel.queue_free()
		return
	_panel = panel as NpcDialoguePanel
	if _panel != null:
		_panel.add_to_group("npc_dialogue_panel")
		_panel.setup()


# ─────────────────────────── 地图 / 人口同步 ────────────────────────────

func _process(delta: float) -> void:
	if _initial_sync_done:
		set_process(false)
		return
	_initial_sync_accum += delta
	if _initial_sync_accum < 0.2:
		return
	_initial_sync_accum = 0.0
	if _is_home_map() and _current_map() != null:
		_sync_anchors()
	if not _anchors.is_empty():
		_initial_sync_done = true


func _is_home_map() -> bool:
	if _root == null:
		return false
	var loader: Variant = _root.get("scene_loader")
	if loader is Node and (loader as Node).has_method("get_current_map_id"):
		return String((loader as Node).call("get_current_map_id")) == HOME_MAP_ID
	return false


func _on_map_loaded(map_id: String, _map_type: int) -> void:
	# 旧图实体随场景释放：清登记，避免持有已释放引用
	_anchors.clear()
	_current_npc_id = ""
	_current_entity = null
	if _panel != null:
		_panel.close()
	if map_id == HOME_MAP_ID:
		call_deferred("_sync_anchors")


## 读档/新开局：实体全部换新，登记作废；读档后由 map_loaded 重建。
func _on_loaded_reset(_arg: Variant = null) -> void:
	_anchors.clear()
	_current_npc_id = ""
	_current_entity = null
	if _panel != null:
		_panel.close()


## 雇佣生效后：若该独特人物已有街头锚点，把锚点直接绑成它的人口实体
## （同一个人不出现两份；免得 SettlementBridge 再 spawn 一个重复实体）。
func _on_person_joined(person_id: String) -> void:
	if _economy == null or not _economy.has_method("get_person"):
		return
	var person: Dictionary = _economy.get_person(person_id)
	var unique_id := String(person.get("unique_id", ""))
	if unique_id.is_empty():
		return
	var anchor: Variant = _anchors.get(unique_id)
	if anchor == null or not is_instance_valid(anchor):
		return
	if String(person.get("entity_id", "")).is_empty() and _economy.has_method("bind_entity"):
		_economy.bind_entity(person_id, str((anchor as Node).get_instance_id()))
	_queue_sync()


func _queue_sync() -> void:
	if _sync_queued:
		return
	_sync_queued = true
	call_deferred("_sync_anchors")


func _sync_anchors() -> void:
	_sync_queued = false
	var map: Node2D = _current_map()
	if map == null or not _is_home_map():
		return
	for npc_v: Variant in _npcs:
		var npc: Dictionary = npc_v
		var npc_id := String(npc.get("id", ""))
		var existing: Node2D = _valid_entity(_anchors.get(npc_id))
		var bound := _resolve_person_entity(npc)
		if bound != null:
			# 人口实体优先：已有锚点则让位（同一个人只保留场景里那份）
			if existing != null and existing != bound:
				existing.queue_free()
			_anchors[npc_id] = bound
			_attach_entity(bound, npc)
			continue
		if existing != null:
			_attach_entity(existing, npc)
			continue
		# 人口里已有此人但实体尚未 spawn（SettlementBridge 会补）：不另造锚点
		if not bool(npc.get("anchor", false)) or _person_exists(npc):
			continue
		var spawned := _spawn_anchor(map, npc)
		if spawned != null:
			_anchors[npc_id] = spawned
			_attach_entity(spawned, npc)


func _spawn_anchor(map: Node2D, npc: Dictionary) -> Node2D:
	var pos := _spot_position(map, String(npc.get("spot", "market")))
	var entity: Node2D = map.spawn_entity(UnitsApi.STICKMAN_ENTITY_SCENE, pos)
	if entity == null:
		return null
	entity.name = "StreetNpc_%s" % String(npc.get("id", "npc"))
	if entity.has_method("set_user_controlled"):
		entity.set_user_controlled(false)
	# is_villager=true：不进"出征可用部队"收集（conquest 排除村民），也不参与生产
	entity.set("is_villager", true)
	return entity


## 给实体挂对话身份（幂等）：group + meta + 头顶小名牌；AIController 见 meta 不闲逛。
func _attach_entity(entity: Node2D, npc: Dictionary) -> void:
	if entity == null or not is_instance_valid(entity):
		return
	if not entity.is_in_group(NPC_GROUP):
		entity.add_to_group(NPC_GROUP)
	entity.set_meta("dialogue_npc_id", String(npc.get("id", "")))
	entity.set_meta("dialogue_npc_name", String(npc.get("name", "")))
	entity.set_meta("dialogue_anchor", true)
	_ensure_name_tag(entity, String(npc.get("name", "")))


## 头顶名牌：街上一眼能认出"这个人有名字"（Kenshi 式独特人物的可发现性）。
## 小字 + 黑色描边，不抢画面；跟随实体节点，随地图释放。
func _ensure_name_tag(entity: Node2D, npc_name: String) -> void:
	var tag: Label = entity.get_node_or_null("DialogueNameTag") as Label
	if tag == null:
		tag = Label.new()
		tag.name = "DialogueNameTag"
		tag.position = Vector2(-60.0, -142.0)
		tag.size = Vector2(120.0, 22.0)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tag.add_theme_font_size_override("font_size", 13)
		tag.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.92))
		tag.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
		tag.add_theme_constant_override("outline_size", 4)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entity.add_child(tag)
	tag.text = npc_name


## 语义落脚点 → 世界坐标（沿用地图已有的村民落点语义，不另造布局常量）。
func _spot_position(map: Node2D, spot: String) -> Vector2:
	var cell := PlacementMetrics.CELL_PX
	var half := 95.0
	if map.has_method("get_wall_px"):
		half = maxf(1.0, float(map.call("get_wall_px")) / cell)
	match spot:
		"anvil":
			if map.has_method("get_open_work_sites"):
				for site: Variant in map.call("get_open_work_sites"):
					if site is Dictionary and (site as Dictionary).has("pos"):
						return (site.pos as Vector2) + Vector2(0.0, 60.0)
			return Vector2(-2.0 * cell, 752.5)
		"west_gate":
			return Vector2(-0.55 * half * cell, 742.5)
		"east_street":
			return Vector2(0.3 * half * cell, 757.5)
		"hall":
			return Vector2(0.0, 747.5)
		_:
			return Vector2(-6.0 * cell, 752.5)  # market


## 经济人口里对应此人的实体（unique_id 或既有角色名匹配）；无则 null。
func _resolve_person_entity(npc: Dictionary) -> Node2D:
	var person := _find_person(npc)
	if person.is_empty():
		return null
	return _valid_entity(instance_from_id(int(String(person.get("entity_id", "0")))))


func _person_exists(npc: Dictionary) -> bool:
	return not _find_person(npc).is_empty()


func _find_person(npc: Dictionary) -> Dictionary:
	if _economy == null or not _economy.has_method("get_people"):
		return {}
	var match: Dictionary = npc.get("match", {})
	var unique_id := String(match.get("unique_id", ""))
	var person_name := String(match.get("person_name", ""))
	for p: Variant in _economy.get_people():
		if not (p is Dictionary):
			continue
		var person: Dictionary = p
		if not unique_id.is_empty() and String(person.get("unique_id", "")) == unique_id:
			return person
		if not person_name.is_empty() and String(person.get("name", "")) == person_name:
			return person
	return {}


# ─────────────────────────── 对话窗口 ────────────────────────────

func _on_dialogue_requested(npc_id: String) -> void:
	var view := build_dialogue_view(npc_id)
	if view.is_empty():
		return
	_current_npc_id = npc_id
	_current_entity = _valid_entity(_anchors.get(npc_id))
	if _panel != null:
		_panel.show_dialogue(view)


## 构建一帧对话 view（面板只渲染；测试/工装直调此口）。只读，不写任何账面。
func build_dialogue_view(npc_id: String) -> Dictionary:
	var npc := Catalog.find_npc(_npcs, npc_id)
	if npc.is_empty():
		return {}
	var flags := Flags.build(_economy, get_node_or_null("/root/WorldState"), _wars())
	return {
		"id": npc_id,
		"name": String(npc.get("name", "路人")),
		"identity": String(npc.get("identity", "")),
		"status": _status_line(),
		"lines": Catalog.select_lines(npc, flags),
		"readonly": true,
	}


## 抬头状态行：玩家一眼知道这些台词是照着哪个时的账面说的。
func _status_line() -> String:
	var day := 0
	var ws := get_node_or_null("/root/WorldState")
	if ws != null and ws.get("game_time") != null:
		day = int(float(ws.get("game_time")) / 24.0) + 1
	if _economy == null or not _economy.has_method("is_initialized") or not _economy.is_initialized():
		return "第 %d 天" % day
	var st: Variant = _economy.get("state")
	var renown := int(st.get("renown")) if st != null else 0
	return "第 %d 天｜人望 %d｜人口 %d/床位 %d｜铜币 %d" % [
		day, renown, int(_economy.get_population()), int(_economy.get_housing_cap()),
		int(float(_economy.get_stocks().get("coin", 0.0))),
	]


func _wars() -> Dictionary:
	if _root == null:
		return {}
	var bridge: Node = _root.get_node_or_null("WorldDayPulseBridge")
	if bridge == null:
		return {}
	var war: Variant = bridge.get("war")
	if war == null:
		return {}
	var wars_v: Variant = war.get("wars")
	return wars_v if wars_v is Dictionary else {}


# ─────────────────────────── 运行时 ────────────────────────────

func _process(delta: float) -> void:
	if _panel == null or not _panel.is_open():
		return
	_check_accum += delta
	if _check_accum < CHECK_INTERVAL:
		return
	_check_accum = 0.0
	if _current_entity == null or not is_instance_valid(_current_entity):
		return
	if _root == null or not _root.has_method("get_player_entity"):
		return
	var player: Node2D = _root.get_player_entity()
	if player == null or not is_instance_valid(player):
		return
	if player.global_position.distance_to(_current_entity.global_position) > AUTO_CLOSE_DISTANCE:
		_panel.close()
		_current_npc_id = ""
		_current_entity = null


# ─────────────────────────── 小工具 ────────────────────────────

func _current_map() -> Node2D:
	if _root == null or not _root.has_method("get_current_map"):
		return null
	return _root.get_current_map()


func _valid_entity(value: Variant) -> Node2D:
	if value == null:
		return null
	var node := value as Node2D
	if node == null or not is_instance_valid(node):
		return null
	return node
