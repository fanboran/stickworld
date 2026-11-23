extends Node
## 集成测试：AI 攻玩家在场 FOCUS 城的真实守城战斗全链（不启动 GameRoot）。
##
## 覆盖（真组件：WorldWarLedger / FocusDefenseService / BattleDirector /
## BattleInstance / BattleOutcomeSink；只假地图与假单位）：
## ① 账本判真实守城 → 服务在当前图布阵开战（攻方 staging 投影 / 守方三源）；
## ② 真实战期间账本零日推进（防双算：不扣人口/财富/garrison）；
## ③ 守方胜：BattleOutcomeSink 扣守军 + 扣攻方 staging，服务 resolved(defended)，
##    账本只收场（不写归属/不重复广播）；
## ④ 攻方胜：sink 写归属 + territory_captured 恰一发，账本 resolved(captured)
##    只收场、garrison 不被 ledger 二次清零。
##
## 运行：godot --headless --path . res://tests/integration/test_focus_defense_flow.tscn -- --fresh-start

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptWS := preload("res://core/autoload/world_state.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptFaction := preload("res://core/entities/faction_state.gd")
const ScriptWar := preload("res://core/entities/world_war_ledger.gd")
const ScriptService := preload("res://modules/world/scripts/focus_defense_service.gd")
const ScriptDirector := preload("res://modules/combat/scripts/battle/battle_director.gd")
const ScriptSink := preload("res://modules/combat/scripts/battle/battle_outcome_sink.gd")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

const SID := "settlement_city_399"
const STAGING := "settlement_city_374"
const MAP_ID := "l1_settlement_02"
const PLAYER := "player"
const AI := "fac_ai"


class FakeUnit extends Node2D:
	var faction_id: int = 0
	var is_villager: bool = false
	var dead: bool = false

	func is_dead() -> bool:
		return dead

	func set_faction(f: int) -> void:
		faction_id = f

	func set_battle_instance(_b: Node) -> void:
		pass

	func set_battle_sim(_s: Variant, _sid: int = -1) -> void:
		pass

	func face_towards(_pos: Vector2) -> void:
		pass

	func is_user_controlled() -> bool:
		return false


class FakeMap extends Node2D:
	var map_left: float = 0.0
	var map_right: float = 2400.0
	var ground_y: float = 800.0
	var ground_bottom: float = 1000.0
	var spawned: Array = []
	var player_units: Array = []

	func _init() -> void:
		var anchor := Node2D.new()
		anchor.name = "BattleAnchor"
		anchor.position = Vector2(1500.0, 900.0)
		add_child(anchor)
		var cq := Node2D.new()
		cq.name = "ConquestAnchor"
		cq.position = Vector2(1900.0, 900.0)
		add_child(cq)

	func spawn_entity(_scene: PackedScene, pos: Vector2, _def_id: String = "") -> Node2D:
		var u := FakeUnit.new()
		u.position = pos
		add_child(u)
		spawned.append(u)
		return u

	func get_entities() -> Array:
		return player_units


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("守方胜: 真实战斗 → sink 双扣 → 账本只收场（不日推进/不重写）", _test_defended_flow)
	_runner.add_test("攻方胜: sink 易手 + territory_captured 一发 → 账本不双算", _test_captured_flow)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 夹具：真账本+服务+导演+结算端；假地图/假流水；返回句柄
func _make_fixture() -> Dictionary:
	var atk := _city(STAGING, AI, 40, 400, CityState.SimTier.LEDGER)
	var focus := _city(SID, PLAYER, 6, 300, CityState.SimTier.FOCUS)
	var cities := {STAGING: atk, SID: focus}
	var factions := {}
	for fid in [AI, PLAYER]:
		var f: FactionState = ScriptFaction.new()
		f.state_id = str(fid)
		f.name = str(fid)
		factions[str(fid)] = f
	var ws := ScriptWS.new()
	ws.run_seed = 20261123
	ws.cities = cities
	ws.factions = factions
	var map := FakeMap.new()
	_runner.track_node(map)
	add_child(map)  # CoverSystem 扫 group 需在树内
	var player_unit := FakeUnit.new()
	player_unit.position = Vector2(1200.0, 900.0)
	map.add_child(player_unit)
	map.player_units.append(player_unit)
	# 真导演（挂脚本）与真结算端
	var director: Node = _runner.track_node(ScriptDirector.new())
	director.name = "BattleDirector"
	add_child(director)
	var setter_calls: Array = []
	var sink: Node = _runner.track_node(ScriptSink.new())
	add_child(sink)
	sink.cities_provider = func() -> Dictionary: return cities
	sink.tile_owner_setter = func(tile_key: String, owner: String) -> void:
		setter_calls.append([tile_key, owner])
	# 真守城服务（假 loader/economy；spawner 场景空，FakeMap 不实例化真实体）
	var loader := FakeLoader.new()
	_runner.track_node(loader)
	loader.current_map = map
	loader.current_id = MAP_ID
	var service: Node = _runner.track_node(ScriptService.new())
	add_child(service)
	service.cities_provider = func() -> Dictionary: return cities
	service.economy_provider = func() -> Node: return null
	service.scene_loader = loader
	service.director = director
	service.spawner_scene = PackedScene.new()
	service.presence_override = SID
	service.setup(null)
	# 真账本 + 模拟 WorldLedgerSetup.Bridge 的收场转发
	var war: WorldWarLedger = ScriptWar.new()
	war.set_player_present(SID)
	var bridge := func(sid: String, attacker: String, outcome: String) -> void:
		war.on_focus_defense_resolved(sid, attacker, outcome)
	EventBus.focus_defense_resolved.connect(bridge)
	return {"atk": atk, "focus": focus, "cities": cities, "ws": ws, "map": map,
			"director": director, "sink": sink, "service": service, "war": war,
			"bridge": bridge, "setter_calls": setter_calls}


class FakeLoader extends Node:
	var current_map: Node2D = null
	var current_id: String = MAP_ID

	func get_current_map() -> Node2D:
		return current_map

	func get_current_map_id() -> String:
		return current_id


func _city(sid: String, owner: String, garrison: int, pop: int, tier: int) -> CityState:
	var c: CityState = ScriptCity.new()
	c.settlement_id = sid
	c.tile_key = "city_" + sid.right(3)
	c.owner_state_id = owner
	c.population = pop
	c.wealth = pop * 2
	c.anchor = Vector2(float(sid.right(3).to_int()), 0.0)
	c.garrison = {"stm_spear_001": garrison}
	c.sim_tier = tier
	return c


func _free_fixture(fx: Dictionary) -> void:
	EventBus.focus_defense_resolved.disconnect(fx["bridge"])
	(fx["ws"] as Node).free()


func _test_defended_flow() -> void:
	var fx := _make_fixture()
	var war: WorldWarLedger = fx["war"]
	var ws: Node = fx["ws"]
	var focus: CityState = fx["focus"]
	var atk: CityState = fx["atk"]
	war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 1, "真实守城战争已登记")
	_runner.assert_equal(str((war.wars.values()[0] as Dictionary)["status"]), "real",
			"登记 mode=real")
	_runner.assert_true(fx["service"].has_active_defense(), "服务已开真实守城战")
	var bi: Node = fx["director"].get_active_battles()[0]
	_runner.assert_not_null(bi, "真实 BattleInstance 在打")
	print("[probe] FOCUS 守城开战: 攻方 staging=%s / 场景投影实体=%d / 守方槽存活=%d / 玩家阵营=%d / 来源=%s" % [
			str(STAGING), fx["map"].spawned.size(),
			bi.get_alive_count(ScriptInstance.FACTION_DEFENDER),
			bi.get_player_faction(), str(bi.get_context().battle_source)])
	var ctx: Variant = bi.get_context()
	_runner.assert_equal(str(ctx.battle_source), "focus_defense", "context 来源")
	# 真实战期间账本不得日推进（防双算）
	var focus_g: Dictionary = focus.garrison.duplicate()
	var atk_g: Dictionary = atk.garrison.duplicate()
	var pop0: int = focus.population
	var wealth0: int = focus.wealth
	war.advance_day(ws)
	_runner.assert_equal(focus.garrison, focus_g, "真实战期间不扣守军账面")
	_runner.assert_equal(atk.garrison, atk_g, "真实战期间不扣攻方账面")
	_runner.assert_equal(focus.population, pop0, "真实战期间不扣人口")
	_runner.assert_equal(focus.wealth, wealth0, "真实战期间不扣财富")
	# 结算：手工注入伤亡（守方胜）+ 收束（不经物理帧，避免测试挂时长）
	bi._casualties_attacker = 3
	bi._casualties_defender = 2
	bi._end(ScriptInstance.State.DEFENDER_WIN, "annihilation")
	_runner.assert_equal(focus.owner_state_id, PLAYER, "守方胜 → 归属不变")
	_runner.assert_equal(war.active_war_count(), 0, "账本收到 resolved 后收场")
	_runner.assert_equal(int(war.stats["defended"]), 1, "defended 计数")
	# 守军扣 2 / 攻方 staging 扣 3（sink 两路各扣一次）
	var def_total := 0
	for pid in focus.garrison:
		def_total += int(focus.garrison[pid])
	_runner.assert_equal(def_total, 4, "守军按阵亡扣 2（6→4）")
	var atk_total := 0
	for pid in atk.garrison:
		atk_total += int(atk.garrison[pid])
	_runner.assert_equal(atk_total, 37, "攻方 staging 按阵亡扣 3（40→37）")
	print("[probe] 守方胜: 守军 6→%d / 攻方 staging 40→%d / 账本 defended=%d / 易手广播=%d" % [
			def_total, atk_total, int(war.stats["defended"]), fx["setter_calls"].size()])
	_runner.assert_equal(fx["setter_calls"], [], "未易手不染色")
	_runner.assert_false(fx["service"].has_active_defense(), "服务已收场")
	_free_fixture(fx)


func _test_captured_flow() -> void:
	var fx := _make_fixture()
	var war: WorldWarLedger = fx["war"]
	var ws: Node = fx["ws"]
	var focus: CityState = fx["focus"]
	var atk: CityState = fx["atk"]
	war.advance_day(ws)
	var bi: Node = fx["director"].get_active_battles()[0]
	# 攻方胜：sink 写归属 + 染色 + territory_captured 一发；账本只收场
	var captured: Array = []
	var on_cap := func(sid: String, from: String, to: String) -> void:
		captured.append([sid, from, to])
	EventBus.territory_captured.connect(on_cap)
	bi._casualties_attacker = 2
	bi._casualties_defender = 6
	bi._end(ScriptInstance.State.ATTACKER_WIN, "annihilation")
	_runner.assert_equal(focus.owner_state_id, AI, "sink 打赢即易手")
	_runner.assert_equal(captured, [[SID, PLAYER, AI]], "territory_captured 恰一发")
	_runner.assert_equal(fx["setter_calls"], [["city_399", AI]], "tile 染色恰一次")
	_runner.assert_equal(war.active_war_count(), 0, "账本收场")
	_runner.assert_equal(int(war.stats["captured"]), 1, "captured 计数一次")
	# 账本不得再清 garrison（W8 `_capture` 才清零；真实守城由 sink 扣减）
	var total := 0
	for pid in focus.garrison:
		total += int(focus.garrison[pid])
	_runner.assert_equal(total, 0, "守军 6 全阵亡 → sink 扣到 0")
	print("[probe] 攻方胜: owner=%s / territory_captured=%d 发 / 账本 captured=%d / 守军余=%d" % [
			focus.owner_state_id, captured.size(), int(war.stats["captured"]), total])
	EventBus.territory_captured.disconnect(on_cap)
	_free_fixture(fx)
