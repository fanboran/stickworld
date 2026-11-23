extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：FOCUS 城真实守城战（AI 攻玩家在场城）。
##
## 钉死链路与边界（任务「AI 主动攻玩家在场 FOCUS 城」）：
## ① 玩家在场 → 攻方按 staging 账面投影从左缘入场、守方 = 我方单位 + 目标城
##    守军 + 经济常备军投影；start_battle_at 玩家阵营 = 守方、context 完整；
## ② 玩家不在目标图 / 战斗互斥 / 无当前图 → resolved("deferred")，不开战；
## ③ 防重入：同目标重复请求静默忽略；不同目标 deferred；
## ④ 结算：攻方胜 → captured、守方胜 → defended；我方 faction 复原、攻/守投影
##    实体释放（账面已由 BattleOutcomeSink 结算，防场景残兵）；
## ⑤ 读档/离图：game_loaded 清活动登记；map_unloaded 发 aborted 让账本恢复账面。
##
## 准入（batch 纪律）：不读 autoload 状态——cities/economy/scene_loader/director/
## world_map_api 全注入假件；EventBus 仅用于结算/收场信号断言（既有套件先例）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptService := preload("res://modules/world/scripts/focus_defense_service.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

const SID := "settlement_city_399"
const STAGING := "settlement_city_374"
const MAP_ID := "l1_settlement_02"
const PLAYER := "player"
const AI := "fac_ai"


class FakeWeapon extends Node:
	var weapon_type: int = -1


class FakeUnit extends Node2D:
	var faction_id: int = 0
	var is_villager: bool = false
	var dead: bool = false
	var user_controlled: bool = false
	var weapon_mount: FakeWeapon = null

	func _init() -> void:
		weapon_mount = FakeWeapon.new()
		add_child(weapon_mount)

	func is_dead() -> bool:
		return dead

	func set_faction(f: int) -> void:
		faction_id = f

	func set_user_controlled(v: bool) -> void:
		user_controlled = v


## 目标图假件：左缘/右缘/地面带 + ConquestAnchor + spawn_entity
class FakeMap extends Node2D:
	var spawned: Array = []
	var player_units: Array = []
	var map_left: float = 0.0
	var map_right: float = 2400.0
	var ground_y: float = 800.0
	var ground_bottom: float = 1000.0

	func _init() -> void:
		var anchor := Node2D.new()
		anchor.name = "ConquestAnchor"
		anchor.position = Vector2(1900.0, 900.0)
		add_child(anchor)

	func spawn_entity(_scene: PackedScene, pos: Vector2, def_id: String = "") -> Node2D:
		var u := FakeUnit.new()
		u.position = pos
		u.set_meta("spawn_def_id", def_id)
		add_child(u)
		spawned.append(u)
		return u

	func get_entities() -> Array:
		return player_units


class FakeLoader extends Node:
	var current_map: Node2D = null
	var current_id: String = MAP_ID
	var travel_calls: Array = []

	func get_current_map() -> Node2D:
		return current_map

	func get_current_map_id() -> String:
		return current_id

	func travel_to_map(map_id: String, mode: int = 0, entry: int = 0) -> Node2D:
		travel_calls.append([map_id, mode, entry])
		return current_map


class FakeBattle extends Node:
	var id: String = ""

	func get_battle_id() -> String:
		return id


class FakeDirector extends Node:
	var started: Array = []
	var active: bool = false

	func has_active_battle() -> bool:
		return active

	func start_battle_at(map: Node2D, attackers: Array, defenders: Array,
			player_faction: int, context: Variant = null) -> Node:
		started.append({"map": map, "attackers": attackers, "defenders": defenders,
				"player_faction": player_faction, "context": context})
		var bi := FakeBattle.new()
		bi.id = "battle_%d" % started.size()
		add_child(bi)
		return bi


class FakeEconomy extends Node:
	var people: Array = []
	var bound: Dictionary = {}
	var removed: Array = []

	func is_initialized() -> bool:
		return true

	func get_people() -> Array:
		return people

	func bind_entity(pid: String, eid: String) -> void:
		bound[pid] = eid

	func remove_person(pid: String) -> void:
		removed.append(pid)


class FakeMapApi extends RefCounted:
	func get_data() -> Dictionary:
		return {"tiles": [], "spawn_settlement_id": SID}


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("在场: 攻方 staging 投影左缘入场 + 守方三类合流 + 玩家阵营守方", _test_launch)
	_runner.add_test("不在场/战斗互斥: resolved deferred 且不开战", _test_deferred_paths)
	_runner.add_test("防重入: 同目标忽略 / 异目标 deferred", _test_reentry)
	_runner.add_test("结算: 守方胜 → defended + 我方复原 + 投影释放", _test_defended)
	_runner.add_test("结算: 攻方胜 → captured", _test_captured)
	_runner.add_test("读档: game_loaded 清活动登记（不误结算）", _test_game_loaded_clears)
	_runner.add_test("离图: map_unloaded → aborted（账本恢复账面）", _test_map_unloaded_aborts)
	_runner.add_test("经济投影: 已有活实体不重复刷 / 无实体补刷", _test_levy_projection)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 夹具：玩家 FOCUS 城 + AI staging 城（garrison 超上限，考察裁剪）+ 全假件
func _make_fixture(present: String = SID) -> Dictionary:
	var city: RefCounted = ScriptCity.new()
	city.settlement_id = SID
	city.tile_key = "city_399"
	city.owner_state_id = PLAYER
	city.sim_tier = ScriptCity.SimTier.FOCUS
	city.level = 2
	city.population = 400
	city.garrison = {"stm_spear_001": 6, "stm_bow_001": 2}
	var staging: RefCounted = ScriptCity.new()
	staging.settlement_id = STAGING
	staging.tile_key = "city_374"
	staging.owner_state_id = AI
	staging.garrison = {"stm_spear_001": 30, "stm_bow_001": 20}
	var cities := {SID: city, STAGING: staging}
	var map := FakeMap.new()
	_runner.track_node(map)
	var loader := FakeLoader.new()
	_runner.track_node(loader)
	loader.current_map = map
	var director := FakeDirector.new()
	_runner.track_node(director)
	var economy := FakeEconomy.new()
	_runner.track_node(economy)
	var service: Node = _runner.track_node(ScriptService.new())
	add_child(service)
	service.cities_provider = func() -> Dictionary: return cities
	service.economy_provider = func() -> Node: return economy
	service.scene_loader = loader
	service.director = director
	service.spawner_scene = PackedScene.new()
	service.world_map_api = FakeMapApi.new()
	service.presence_override = present
	service.setup(null)
	return {"city": city, "staging": staging, "cities": cities, "map": map,
			"loader": loader, "director": director, "economy": economy, "service": service}


func _add_player_unit(map: FakeMap, villager: bool = false, dead: bool = false) -> FakeUnit:
	var u := FakeUnit.new()
	u.is_villager = villager
	u.dead = dead
	map.add_child(u)
	map.player_units.append(u)
	return u


## 捕获 focus_defense_resolved（返回断开用 Callable；用例末必须 disconnect）
func _capture_resolved(sink: Array) -> Callable:
	var cb := func(sid: String, attacker: String, outcome: String) -> void:
		sink.append({"sid": sid, "attacker": attacker, "outcome": outcome})
	EventBus.focus_defense_resolved.connect(cb)
	return cb


func _test_launch() -> void:
	var fx := _make_fixture()
	var player := _add_player_unit(fx["map"])
	_add_player_unit(fx["map"], true)  # 村民不入战
	fx["economy"].people = [{"id": "p1", "soldier": true, "entity_id": "",
			"weapon": "iron_spear"}]
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	_runner.assert_equal(fx["director"].started.size(), 1, "发起一场守城战")
	var rec: Dictionary = fx["director"].started[0]
	_runner.assert_equal(int(rec["player_faction"]), ScriptInstance.FACTION_DEFENDER, "玩家阵营 = 守方")
	var ctx: Variant = rec["context"]
	_runner.assert_equal(str(ctx.attacker_faction_id), AI, "context 攻方政权")
	_runner.assert_equal(str(ctx.defender_faction_id), PLAYER, "context 守方政权")
	_runner.assert_equal(str(ctx.target_settlement_id), SID, "context 目标城")
	_runner.assert_equal(str(ctx.battle_source), "focus_defense", "context 来源标记")
	_runner.assert_equal(ctx.attacker_staging_ids, [STAGING], "context staging 账面来源")
	# 攻方投影按上限 20 裁剪、从左缘入场；守方 = 1 玩家 + 8 守军 + 1 经济征募
	_runner.assert_equal((rec["attackers"] as Array).size(), 20, "攻方投影裁到上限")
	_runner.assert_equal((rec["defenders"] as Array).size(), 1 + 8 + 1, "守方三源合流")
	var atk: Array = rec["attackers"]
	_runner.assert_true((atk[0] as Node2D).global_position.x < 400.0, "攻方从地图左缘入场")
	for u in atk:
		_runner.assert_equal(int((u as FakeUnit).faction_id), ScriptInstance.FACTION_ATTACKER, "攻方槽位 1")
	_runner.assert_true(fx["service"].has_active_defense(), "活动登记已建立")
	_runner.assert_true(player.faction_id == 0, "玩家单位交给 BattleDirector 前保持我方槽位")


func _test_deferred_paths() -> void:
	# 不在场
	var fx := _make_fixture("settlement_city_999")
	var resolved: Array = []
	var cb := _capture_resolved(resolved)
	_add_player_unit(fx["map"])
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	_runner.assert_equal(fx["director"].started, [], "不在场不开战")
	_runner.assert_equal(resolved, [{"sid": SID, "attacker": AI, "outcome": "deferred"}],
			"不在场回 deferred（账本降级账面）")
	EventBus.focus_defense_resolved.disconnect(cb)
	# 战斗互斥
	resolved.clear()
	fx = _make_fixture()
	cb = _capture_resolved(resolved)
	_add_player_unit(fx["map"])
	fx["director"].active = true
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	_runner.assert_equal(fx["director"].started, [], "战斗互斥不开战")
	_runner.assert_equal(str(resolved[0]["outcome"]), "deferred", "互斥回 deferred")
	EventBus.focus_defense_resolved.disconnect(cb)


func _test_reentry() -> void:
	var fx := _make_fixture()
	_add_player_unit(fx["map"])
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	_runner.assert_equal(fx["director"].started.size(), 1, "首战开打")
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	_runner.assert_equal(fx["director"].started.size(), 1, "同目标重复请求静默忽略（不降级当前战）")
	var resolved: Array = []
	var cb := _capture_resolved(resolved)
	fx["service"]._on_focus_defense_requested("settlement_city_998", AI, PLAYER, [STAGING])
	_runner.assert_equal(fx["director"].started.size(), 1, "异目标不再开第二场")
	_runner.assert_equal(str(resolved[0]["outcome"]), "deferred", "异目标回 deferred")
	EventBus.focus_defense_resolved.disconnect(cb)


func _test_defended() -> void:
	var fx := _make_fixture()
	var player := _add_player_unit(fx["map"])
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	var rec: Dictionary = fx["director"].started[0]
	# 模拟真实 BattleInstance/BattleDirector 把参战单位写进槽位
	for u in rec["defenders"]:
		(u as FakeUnit).faction_id = ScriptInstance.FACTION_DEFENDER
	var resolved: Array = []
	var cb := _capture_resolved(resolved)
	EventBus.battle_settled.emit("battle_1", {"result": ScriptInstance.State.DEFENDER_WIN,
			"casualties": {1: 5, 2: 2}})
	_runner.assert_false(fx["service"].has_active_defense(), "结算后清活动登记")
	_runner.assert_equal(resolved, [{"sid": SID, "attacker": AI, "outcome": "defended"}],
			"守方胜 → defended")
	_runner.assert_equal(player.faction_id, 0, "我方单位 faction 复原 0")
	for u in rec["attackers"]:
		_runner.assert_true((u as Node).is_queued_for_deletion(), "攻方投影战后释放")
	var garrison_units: Array = []
	for u in rec["defenders"]:
		if (u as Node).has_meta("garrison_unit"):
			garrison_units.append(u)
	_runner.assert_equal(garrison_units.size(), 8, "守军投影 8 人")
	for u in garrison_units:
		_runner.assert_true((u as Node).is_queued_for_deletion(), "守军投影战后释放（账面已结算）")
	EventBus.focus_defense_resolved.disconnect(cb)


func _test_captured() -> void:
	var fx := _make_fixture()
	_add_player_unit(fx["map"])
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	var resolved: Array = []
	var cb := _capture_resolved(resolved)
	EventBus.battle_settled.emit("battle_1", {"result": ScriptInstance.State.ATTACKER_WIN,
			"casualties": {1: 3, 2: 8}})
	_runner.assert_equal(resolved, [{"sid": SID, "attacker": AI, "outcome": "captured"}],
			"攻方胜 → captured（归属由 sink 先行写回）")
	EventBus.focus_defense_resolved.disconnect(cb)


func _test_game_loaded_clears() -> void:
	var fx := _make_fixture()
	_add_player_unit(fx["map"])
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	_runner.assert_true(fx["service"].has_active_defense(), "前提：战斗登记在")
	EventBus.game_loaded.emit(0)
	_runner.assert_false(fx["service"].has_active_defense(), "读档清活动登记（旧战斗不结算）")


func _test_map_unloaded_aborts() -> void:
	var fx := _make_fixture()
	_add_player_unit(fx["map"])
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	var resolved: Array = []
	var cb := _capture_resolved(resolved)
	EventBus.map_unloaded.emit(MAP_ID)
	_runner.assert_false(fx["service"].has_active_defense(), "离图清活动登记")
	_runner.assert_equal(resolved, [{"sid": SID, "attacker": AI, "outcome": "aborted"}],
			"离图 → aborted（账本恢复账面推进）")
	EventBus.focus_defense_resolved.disconnect(cb)


func _test_levy_projection() -> void:
	var fx := _make_fixture()
	var player := _add_player_unit(fx["map"])
	# p1 已有活实体（当前图我方单位）：不重复刷；p2 无实体：补刷
	fx["economy"].people = [
		{"id": "p1", "soldier": true, "entity_id": str(player.get_instance_id()),
			"weapon": "iron_sword"},
		{"id": "p2", "soldier": true, "entity_id": "", "weapon": "wood_bow"},
	]
	var before: int = fx["map"].spawned.size()
	fx["service"]._on_focus_defense_requested(SID, AI, PLAYER, [STAGING])
	var rec: Dictionary = fx["director"].started[0]
	# 守军 8 + p2 一人；p1 复用玩家实体
	_runner.assert_equal((rec["defenders"] as Array).size(), 1 + 8 + 1, "征募只补无实体者")
	_runner.assert_equal(fx["map"].spawned.size(), before + 20 + 8 + 1, "实际 spawn 数 = 攻方+守军+征募")
	_runner.assert_true(fx["economy"].bound.has("p2"), "补刷实体回绑经济人口")
