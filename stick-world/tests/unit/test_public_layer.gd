extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：城镇公共层服务（打工/交易）——真 EconomyAPI + 假战略图 API。
##
## 覆盖：AI 城识别、打工按游戏小时完成并结算铜币/人望、买/卖铜币与货物、
## 非 AI 城拒绝、离城放弃工作。不 boot GameRoot、不挂 UI。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ServiceScript := preload("res://modules/world/scripts/public_layer_service.gd")
const ApiScript := preload("res://modules/economy/api.gd")
const CityScript := preload("res://core/entities/city_state.gd")

const CITY_ID := "settlement_city_test"


class FakeRef extends RefCounted:
	var name: String = "测试城"


class FakeMapApi extends Node:
	var city_id: String = CITY_ID
	var ref: FakeRef = FakeRef.new()

	func get_player_settlement() -> String:
		return city_id

	func get_settlement_ref(_settlement_id: String) -> FakeRef:
		return ref


class FakeStrategicMap extends CanvasLayer:
	var content: Node2D = null

	func _init() -> void:
		content = Node2D.new()
		content.name = "Content"
		add_child(content)
		var api := FakeMapApi.new()
		api.name = "Api"
		content.add_child(api)


class FakeRoot extends Node:
	var _strategic_map: Node = null
	var scene_loader: Node = null
	var ui_root: Variant = null


var _runner: TestRunner
var _root: FakeRoot = null
var _api: Node = null
var _svc: Node = null
var _saved_cities: Dictionary = {}


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("公共层: AI 城识别 + 打工结算铜币/人望", _test_job)
	_runner.add_test("公共层: 买/卖铜币与货物", _test_trade)
	_runner.add_test("公共层: 非 AI 城拒绝 + 离城放弃", _test_gate_and_abandon)
	_runner.run()
	print(_runner.summary())
	_cleanup()
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _make_fixture() -> void:
	_cleanup()
	_saved_cities = WorldState.cities.duplicate()
	var city := CityScript.new()
	city.settlement_id = CITY_ID
	city.owner_state_id = "fac_test"
	city.level = 2
	WorldState.cities[CITY_ID] = city
	_root = FakeRoot.new()
	_root.name = "FakeRoot"
	_root._strategic_map = FakeStrategicMap.new()
	_root._strategic_map.name = "StrategicMap"
	add_child(_root)
	add_child(_root._strategic_map)
	_api = ApiScript.new()
	_api.name = "EconomyAPI"
	add_child(_api)
	_api.set_process(false)
	_api.setup(4242)
	_svc = ServiceScript.new()
	_svc.name = "PublicLayerService"
	add_child(_svc)
	_svc.setup(_root)
	_svc._refresh_context()


func _cleanup() -> void:
	if _svc != null and is_instance_valid(_svc):
		remove_child(_svc)
		_svc.free()
	_svc = null
	if _api != null and is_instance_valid(_api):
		remove_child(_api)
		_api.free()
	_api = null
	if _root != null and is_instance_valid(_root):
		remove_child(_root)
		_root.free()
	_root = null
	WorldState.cities = _saved_cities


func _test_job() -> void:
	_make_fixture()
	_runner.assert_true(bool(_svc._is_ai_city), "识别为 AI 城")
	_runner.assert_equal(String(_svc._city_name), "测试城", "城名取自 settlement_ref")
	var coin0 := float(_api.get_stocks().get("coin", 0.0))
	var renown0 := int(_api.state.renown)
	_svc.start_job("haul")
	_runner.assert_false((_svc._active as Dictionary).is_empty(), "接下搬运工")
	_svc._process(100.0)   # 600s/日 → 4h
	_runner.assert_true((_svc._active as Dictionary).is_empty(), "4h 后工作完成")
	_runner.assert_approx(float(_api.get_stocks().get("coin", 0.0)), coin0 + 14.0, 0.01,
			"铜币 +14（2 级城 1.15 倍取整）")
	_runner.assert_equal(int(_api.state.renown), renown0 + 1, "人望 +1")


func _test_trade() -> void:
	_make_fixture()
	var coin0 := float(_api.get_stocks().get("coin", 0.0))
	var log0 := float(_api.get_stocks().get("log", 0.0))
	_svc.buy("log")
	_runner.assert_approx(float(_api.get_stocks().get("coin", 0.0)), coin0 - 2.0, 0.01, "买原木扣 2 铜")
	_runner.assert_approx(float(_api.get_stocks().get("log", 0.0)), log0 + 1.0, 0.01, "原木 +1")
	var coin1 := float(_api.get_stocks().get("coin", 0.0))
	_svc.sell("log")
	_runner.assert_approx(float(_api.get_stocks().get("coin", 0.0)), coin1 + 1.0, 0.01, "卖原木得 1 铜（六折向下取整）")
	_runner.assert_approx(float(_api.get_stocks().get("log", 0.0)), log0, 0.01, "原木回到原量")


func _test_gate_and_abandon() -> void:
	_make_fixture()
	_svc.start_job("haul")
	_runner.assert_false((_svc._active as Dictionary).is_empty(), "先接活")
	# 非 AI 城：改归属为玩家 → 刷新 → 工作放弃/服务拒绝
	var city: CityScript = WorldState.cities[CITY_ID]
	city.owner_state_id = WorldState.PLAYER_FACTION_ID
	_svc._refresh_context()
	_svc.start_job("haul")
	_runner.assert_true((_svc._active as Dictionary).is_empty(), "非 AI 城接活被拒")
	_runner.assert_false(bool(_svc._is_ai_city), "玩家城不算公共层")
