extends Node
## 城镇公共层（O3）：AI 城对个体期玩家开放「打工 / 交易」。
##
## 设计边界（蓝图 §3.9）：城指挥权（建筑/驻军/仓库）归城主；外乡人只能接活、
## 买卖，不能拆建/调兵。玩家在自己的聚落或荒野按 C 会被拒绝。
##
## 实现：本服务只做世界侧编排——当前城从 world_map api 的玩家所在地反查，
## 打工按游戏小时推进，完成/交易都记入玩家经济账本（coin/货物/人望）。
## UI = ui_global 的 PublicLayerPanel（TPL 注入 service）。

signal changed

const PANEL_GROUP := "public_layer_panel"
const SERVICE_GROUP := "public_layer_service"
## 交易价（铜币/单位；卖价 = 60%）；只列通用货物，装备走后续市场
const PRICES := {
	"log": 2, "crops": 2, "timber": 4, "plank": 6, "iron_ore": 3,
	"iron_ingot": 10, "iron_sword": 24, "potion": 12,
}
const GOODS_NAMES := {
	"log": "原木", "crops": "农作物", "timber": "木材", "plank": "木板",
	"iron_ore": "铁矿", "iron_ingot": "铁锭", "iron_sword": "铁剑", "potion": "药水",
}
## 打工池（id/title/desc/hours/pay/renown/goods）
const JOB_POOL := [
	{"id": "haul", "title": "搬运工", "desc": "替商队装卸货物，纯体力活",
		"hours": 4, "pay": 12, "renown": 1, "goods": {}},
	{"id": "lumber", "title": "伐木帮工", "desc": "跟本地伐木队进林子搭手",
		"hours": 6, "pay": 16, "renown": 1, "goods": {"log": 2}},
	{"id": "watch", "title": "守夜", "desc": "替城门守夜，防野狗与盗匪",
		"hours": 8, "pay": 20, "renown": 2, "goods": {}},
	{"id": "smith_help", "title": "工匠助手", "desc": "给铁匠拉风箱、递料",
		"hours": 6, "pay": 24, "renown": 2, "goods": {"iron_ingot": 1}},
]

var _root: Node = null
var _api: Node = null
var _panel: Control = null
var _city_id: String = ""
var _city_name: String = ""
var _faction_name: String = ""
var _owner_id: String = ""
var _is_ai_city: bool = false
var _city_level: int = 1
var _jobs: Array = []
var _jobs_city: String = ""
var _jobs_day: int = -1
var _active: Dictionary = {}
var _remaining: float = 0.0
var _ui_accum: float = 0.0
var _hint_city: String = ""


func setup(root: Node) -> void:
	_root = root
	add_to_group(SERVICE_GROUP)
	_api = root.get_tree().get_first_node_in_group("economy_api")
	var loader: Node = root.get("scene_loader")
	if loader != null and loader.has_signal("map_loaded"):
		loader.map_loaded.connect(_on_map_loaded)
	var bus := root.get_node_or_null("/root/EventBus")
	if bus != null:
		if bus.has_signal("game_loaded"):
			bus.game_loaded.connect(_on_game_loaded)
		if bus.has_signal("new_run_started"):
			bus.new_run_started.connect(_on_new_run)
		if bus.has_signal("territory_captured"):
			bus.territory_captured.connect(_on_territory_captured)
	_mount_panel(root)
	call_deferred("_refresh_context")


func _mount_panel(root: Node) -> void:
	var ui_root: Variant = root.get("ui_root")
	if not (ui_root is CanvasLayer):
		return
	_panel = UIAPI.create_public_layer_panel()
	if not (ui_root as CanvasLayer).add_to_slot("ModalOverlay", _panel):
		_panel.queue_free()
		_panel = null
		return
	_panel.setup(self)


func _on_map_loaded(_map_id: String, _map_type: int) -> void:
	# 离开当前城 = 放弃进行中的工作（打工绑定城）
	if not _active.is_empty() and _current_city_id() != String(_active.get("city_id", "")):
		_abandon("离城，工作自动放弃")
	_refresh_context()


func _on_game_loaded(_slot: int) -> void:
	_abandon("读档，工作放弃")
	_refresh_context()


func _on_new_run() -> void:
	_abandon("新开局")
	_refresh_context()


func _on_territory_captured(settlement_id: String, _from: String, _to: String) -> void:
	if settlement_id == _city_id:
		_refresh_context()


func _refresh_context() -> void:
	_city_id = _current_city_id()
	_city_name = _city_id
	_faction_name = ""
	_owner_id = ""
	_is_ai_city = false
	_city_level = 1
	if not _city_id.is_empty():
		var ws := _root.get_node_or_null("/root/WorldState")
		var city: Variant = ws.cities.get(_city_id) if ws != null else null
		if city != null:
			_owner_id = str(city.owner_state_id)
			_city_level = int(city.level)
			if ws.has_method("faction_display_name"):
				_faction_name = String(ws.faction_display_name(_owner_id))
			var faction: Variant = ws.factions.get(_owner_id)
			if _faction_name.is_empty() and faction != null and "name" in faction:
				_faction_name = String(faction.name)
		_city_name = _settlement_name(_city_id)
		_is_ai_city = not _owner_id.is_empty() \
				and _owner_id != str(ws.PLAYER_FACTION_ID if ws != null else "player")
	_refresh_jobs()
	if not _is_ai_city:
		_abandon("城镇归属变更")
	elif _hint_city != _city_id:
		_hint_city = _city_id
		_notify("城镇公共层", "这是 %s 的城——按 C 可以打工、买卖货物（城主仍是 %s）。" % [
			_city_name, _faction_name], "info")
	changed.emit()


func _current_city_id() -> String:
	var sm: Variant = _root.get("_strategic_map")
	if sm == null:
		return ""
	var content: Node = (sm as Node).get_node_or_null("Content")
	var api: Node = content.get_node_or_null("Api") if content != null else null
	if api == null or not api.has_method("get_player_settlement"):
		return ""
	return String(api.get_player_settlement())


func _settlement_name(settlement_id: String) -> String:
	var sm: Variant = _root.get("_strategic_map")
	if sm == null:
		return settlement_id
	var content: Node = (sm as Node).get_node_or_null("Content")
	var api: Node = content.get_node_or_null("Api") if content != null else null
	if api == null or not api.has_method("get_settlement_ref"):
		return settlement_id
	var ref: Variant = api.get_settlement_ref(settlement_id)
	if ref != null and "name" in ref and not String(ref.name).is_empty():
		return String(ref.name)
	return settlement_id


func _refresh_jobs() -> void:
	var day := int(float(get_node_or_null("/root/WorldState").game_time if get_node_or_null("/root/WorldState") else 0.0) / 24.0)
	_jobs_city = _city_id
	_jobs_day = day
	_jobs = []
	if not _is_ai_city:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(_city_id) + day * 97
	var count := mini(3, 1 + _city_level / 2)
	var pool: Array = JOB_POOL.duplicate(true)
	var picks: Array = []
	while picks.size() < count and not pool.is_empty():
		var idx := rng.randi_range(0, pool.size() - 1)
		picks.append(pool.pop_at(idx))
	for job_v in picks:
		var job: Dictionary = job_v
		var scale := 1.0 + 0.15 * float(maxi(0, _city_level - 1))
		job["pay"] = int(round(float(job.get("pay", 0)) * scale))
		job["city_id"] = _city_id
		_jobs.append(job)


func toggle_panel() -> void:
	if _panel == null:
		return
	if not _is_ai_city:
		_notify("城镇公共层", "这里不是 AI 城镇——打工/交易只在城主不是你的城里开放。", "info")
		return
	if _panel.visible:
		_panel.close()
	else:
		_panel.open()


func start_job(job_id: String) -> void:
	if not _is_ai_city:
		_notify("打工", "这里不是 AI 城镇", "bad")
		return
	if not _active.is_empty():
		return
	for job_v in _jobs:
		var job: Dictionary = job_v
		if String(job.get("id", "")) != job_id:
			continue
		_active = job.duplicate(true)
		_remaining = float(job.get("hours", 4))
		changed.emit()
		_notify("打工", "接下「%s」：预计 %d 小时" % [
			String(job.get("title", "")), int(job.get("hours", 4))], "info")
		return


func drop_job() -> void:
	_abandon("主动放弃工作")


func _abandon(reason: String) -> void:
	if _active.is_empty():
		return
	_notify("打工", "%s（%s）" % [String(_active.get("title", "工作")), reason], "info")
	_active = {}
	_remaining = 0.0
	changed.emit()


func _process(delta: float) -> void:
	if _active.is_empty() or _api == null or not _api.is_initialized():
		return
	var env: Node = _root.get_node_or_null("EnvironmentSystem") if _root != null else null
	var day_seconds := 600.0
	if env != null and "seconds_per_day" in env:
		day_seconds = maxf(1.0, float(env.seconds_per_day))
	var hours := 24.0 / day_seconds * (TimeManager.sim_delta(delta) if TimeManager != null else delta)
	_remaining -= hours
	_ui_accum += delta
	if _ui_accum >= 0.25:
		_ui_accum = 0.0
		changed.emit()
	if _remaining > 0.0:
		return
	_complete_job()


func _complete_job() -> void:
	var job := _active.duplicate(true)
	_active = {}
	_remaining = 0.0
	var pay := int(job.get("pay", 0))
	_api.state.add_stock("coin", float(pay))
	for gid in (job.get("goods", {}) as Dictionary):
		_api.state.add_stock(String(gid), float(job.goods[gid]))
	if _api.followers != null:
		_api.followers.add_renown(int(job.get("renown", 1)))
	else:
		_api.settlement_changed.emit()
	_notify("打工完成", "「%s」：铜币 +%d%s" % [
		String(job.get("title", "")), pay,
		"、人望 +%d" % int(job.get("renown", 0)) if int(job.get("renown", 0)) > 0 else ""],
		"good")
	changed.emit()


func buy(goods_id: String) -> void:
	if _api == null or not _api.is_initialized() or not _is_ai_city:
		return
	var price := int(PRICES.get(goods_id, 0))
	if price <= 0:
		return
	if float(_api.get_stocks().get("coin", 0.0)) < float(price):
		_notify("交易", "铜币不足（%s 需 %d）" % [GOODS_NAMES.get(goods_id, goods_id), price], "bad")
		return
	_api.state.add_stock("coin", -float(price))
	_api.state.add_stock(goods_id, 1.0)
	_api.settlement_changed.emit()
	changed.emit()


func sell(goods_id: String) -> void:
	if _api == null or not _api.is_initialized() or not _is_ai_city:
		return
	var price := int(PRICES.get(goods_id, 0))
	if price <= 0 or float(_api.get_stocks().get(goods_id, 0.0)) < 1.0:
		return
	_api.state.add_stock(goods_id, -1.0)
	_api.state.add_stock("coin", floorf(float(price) * 0.6))
	_api.settlement_changed.emit()
	changed.emit()


func get_view() -> Dictionary:
	var prices: Array = []
	var stocks: Dictionary = _api.get_stocks() if _api != null and _api.is_initialized() else {}
	for gid in PRICES:
		prices.append({
			"id": gid, "name": String(GOODS_NAMES.get(gid, gid)),
			"price": int(PRICES[gid]), "stock": int(float(stocks.get(gid, 0.0))),
		})
	return {
		"city_name": _city_name, "faction": _faction_name,
		"owner_label": "城主 %s" % _faction_name if _is_ai_city else "非 AI 城镇",
		"where": "公共层开放" if _is_ai_city else "不可用",
		"coin": int(float(stocks.get("coin", 0.0))),
		"renown": int(_api.state.renown) if _api != null and _api.is_initialized() else 0,
		"jobs": _jobs.duplicate(true),
		"active": _active.duplicate(true),
		"remaining": _remaining,
		"prices": prices,
	}


func _notify(title: String, body: String, level: String) -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus != null and bus.has_signal("ui_notification"):
		bus.ui_notification.emit(title, body, level)
