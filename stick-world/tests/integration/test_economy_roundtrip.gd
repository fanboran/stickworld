extends Node
## 集成测试：聚落经济真存档往返（GameRoot + SaveManager + SQLite 全链路）。
##
## 覆盖：
##   - 新开局真实 GameRoot 装配 EconomyAPI；
##   - SaveManager.save_game → game_saving → EconomyAPI 写 settlement_economy 行；
##   - 存档后篡改内存态（原木/游戏小时）→ load_game → game_loaded → 行回读；
##   - 人口/组织/建筑/库存/游戏小时/出身与存档时一致（旧档无行不回滚当前态另由单测钉）。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_economy_roundtrip.tscn -- --fresh-start
##
## 与单测（test_economy_save.gd 假 DB）的分工：本件走真 GameRoot/真 SQLite/真
## SaveHandler 时序（game_saving/game_loaded 与地图重载），验证生产接线不脱节。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")

const TEST_SLOT := 4
const BOOT_TIMEOUT := 20.0
const LOAD_TIMEOUT := 15.0


var _runner: TestRunner
var _game_root: Node = null
var _api: Node = null


func _ready() -> void:
	_runner = TestRunner.new()
	_flow_async()


func _flow_async() -> void:
	SaveManager.set_auto_save_enabled(false)
	SaveManager.delete_game(TEST_SLOT)

	# ── 1. 真实 GameRoot 开机 + 经济装配 ──
	_runner.begin_test("装配: 新开局 GameRoot 内 EconomyAPI 就位")
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_boot_world_phase") == false,
			BOOT_TIMEOUT, "GameRoot boot 完成")
	_runner.assert_true(booted, "GameRoot 应在 %.0fs 内 boot 完成" % BOOT_TIMEOUT)
	var api_ready: bool = await TestHelpers.await_condition(
			func() -> bool:
				_api = get_tree().get_first_node_in_group("economy_api")
				return _api != null and _api.is_initialized(),
			BOOT_TIMEOUT, "EconomyAPI 初始化")
	_runner.assert_true(api_ready, "经济内核应在新开局可玩")
	_runner.end_test()
	if not booted or not api_ready:
		_cleanup()
		print(_runner.summary())
		TestRunner.finish_process(self, 1)
		return

	# ── 2. 造可辨识的动态态（库存/小时/生产推进），记录快照 ──
	_runner.begin_test("存档: 动态态写入 settlement_economy 行")
	_api.state.add_stock("log", 55.0)
	_api.advance(2.0)
	await get_tree().process_frame
	# 固定住经济时钟，读写期间不让地图加载耗时决定到货时间。
	_api.set_process(false)
	var carrier := _start_loaded_trip()
	var before := _snapshot()
	_runner.assert_gt(float(before["log"]), 0.0, "存档前有原木")
	_runner.assert_gt(int(before["population"]), 0, "存档前有聚落人口")
	_runner.assert_true(SaveManager.save_game(TEST_SLOT), "save_game 应成功")
	_runner.end_test()

	# ── 3. 篡改内存 → 读档回滚 ──
	_runner.begin_test("读档: game_loaded 回读经济行并覆盖内存")
	_api.state.haul_jobs.clear()
	_api.state.add_stock("log", 999.0)
	_api.state.hours = 777.0
	# 先订阅地图重载再触发读档（await_signal 是协程，不能先等后触发）
	var landed_flag: Array = [false]
	var on_map_loaded := func(_map_id: String, _map_type: int) -> void:
		landed_flag[0] = true
	_game_root.scene_loader.map_loaded.connect(on_map_loaded, CONNECT_ONE_SHOT)
	var accepted: bool = _game_root.load_game_from_slot(TEST_SLOT)
	_runner.assert_true(accepted, "load_game_from_slot 应受理")
	var deadline_ms: int = Time.get_ticks_msec() + int(LOAD_TIMEOUT * 1000.0)
	while not landed_flag[0] and Time.get_ticks_msec() < deadline_ms:
		await get_tree().process_frame
	if not landed_flag[0] and _game_root.scene_loader.map_loaded.is_connected(on_map_loaded):
		_game_root.scene_loader.map_loaded.disconnect(on_map_loaded)
	_runner.assert_true(landed_flag[0], "读档后地图应在 %.0fs 内重载完成" % LOAD_TIMEOUT)
	# 地图恢复后的下一帧再读经济态（EconomyAPI 在 game_loaded 同步回读，留一帧防桥接重入）
	await get_tree().process_frame
	var after := _snapshot()
	_check_loaded_trip(carrier, float(before.log))
	# 地图重载期间时间仍在走（PAUSABLE 世界），小时允许微量前推，但必须远离篡改值 777
	_runner.assert_approx(float(after["hours"]), float(before["hours"]), 2.0,
			"游戏小时恢复为存档时刻（非篡改值 777）")
	_runner.assert_lt(float(after["hours"]), 100.0, "游戏小时未被篡改值污染")
	_runner.assert_approx(float(after["log"]), float(before["log"]), 0.5,
			"原木库存恢复为存档值（非篡改值 +999）")
	_runner.assert_equal(int(after["population"]), int(before["population"]), "人口数恢复")
	_runner.assert_equal(int(after["people"]), int(before["people"]), "人口明细条数恢复")
	_runner.assert_equal(int(after["orgs"]), int(before["orgs"]), "组织数恢复")
	_runner.assert_equal(int(after["buildings"]), int(before["buildings"]), "建筑数恢复")
	_runner.assert_equal(String(after["origin"]), String(before["origin"]), "出身恢复")
	_runner.assert_equal(int(after["housing"]), int(before["housing"]), "床位恢复")
	_runner.end_test()

	_runner.begin_test("退场: 面板工厂随宿主注销")
	var panels := ["codex", "tech_tree", "logistics", "empire_overview", "collection"]
	for key in panels:
		_runner.assert_true(UIAPI.empire_panel_opener(key).is_valid(), "%s 已装配" % key)
	_cleanup()
	for key in panels:
		_runner.assert_true(UIAPI.empire_panel_opener(key).is_null(), "%s 释放工厂" % key)
	_runner.end_test()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# 仅注入运输队与一堆原木。装卸、分车、快照和落位都走运行时接口。
func _start_loaded_trip() -> String:
	var team := SimOrgs.add_org_raw(_api.state, "transport_team")
	var idle: Array = _api.state.idle_people()
	var pid := String(idle[1].id)
	_runner.assert_true(_api.put_person(team.id, "库管", idle[0].id), "库管到岗")
	_runner.assert_true(_api.put_person(team.id, "搬运", pid), "搬运者到岗")
	_api.state.person(pid).attrs.str = 5
	_api.state.buffers["树林|log"] = 23.0
	_api.state.stocks.handcart = 1.0
	_api.set_setting(team.id, "载具", "手推车")
	_api.set_intake("log", true)
	_api.advance(1.0)
	var trip: Dictionary = _api.get_haul_jobs().get(pid, {})
	_runner.assert_equal(trip.get("phase"), "deliver", "装货后存档")
	_runner.assert_approx(float(trip.get("amount", 0)), 23, 0.001, "手推车承运全量")
	return pid


func _check_loaded_trip(pid: String, stock: float) -> void:
	var trip: Dictionary = _api.get_haul_jobs().get(pid, {})
	_runner.assert_equal(trip.get("phase"), "deliver", "地图重载后仍由原搬运者在途")
	_runner.assert_approx(float(trip.get("amount", 0)), 23, 0.001, "SQLite 恢复货量")
	var workforce := get_tree().get_first_node_in_group("settlement_workforce")
	_runner.assert_true(workforce != null, "主街已装配岗位投影")
	if workforce != null:
		workforce.sync_now()
		var assignment: Dictionary = workforce.get_last_plan().get(pid, {})
		_runner.assert_equal(assignment.get("haul_phase"), "deliver", "在途者收到送货分派")
		_runner.assert_equal(assignment.get("building_id"), trip.get("destination"), "收货仓与经济座号一致")
		var eid := int(_api.get_person(pid).get("entity_id", "0"))
		var worker := instance_from_id(eid) as Node
		_runner.assert_true(worker != null and _game_root.get_current_map().is_ancestor_of(worker), "搬运者绑定当前主街")
		if worker != null:
			var command: Dictionary = worker.get_ai_controller().get_ordered_params()
			_runner.assert_equal(command.get("haul_phase"), "deliver", "场景实体收到送货命令")
	_api.advance(1.0)
	_runner.assert_true(_api.get_haul_jobs().is_empty(), "卸货后解除在途")
	_runner.assert_approx(_api.state.stock("log"), stock + 23, 0.001, "只入账一次")


func _snapshot() -> Dictionary:
	var people: Array = _api.get_people()
	var orgs: Dictionary = _api.get_orgs()
	var buildings: Dictionary = _api.get_buildings()
	return {
		"population": _api.get_population(),
		"people": people.size(),
		"orgs": orgs.size(),
		"buildings": buildings.size(),
		"log": float(_api.get_stocks().get("log", 0.0)),
		"hours": float(_api.get_hours()),
		"origin": _api.get_origin(),
		"housing": _api.get_housing_cap(),
	}


func _cleanup() -> void:
	SaveManager.delete_game(TEST_SLOT)
	SaveManager.set_auto_save_enabled(true)
	if _game_root != null and is_instance_valid(_game_root):
		remove_child(_game_root)
		_game_root.free()
		_game_root = null
