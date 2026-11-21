extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：EconomyAPI 存档行（world_state/settlement_economy）读写。
## 用假 DB 注入，不碰真 SQLite/autoload。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ApiScript := preload("res://modules/economy/api.gd")


class FakeDB extends RefCounted:
	var saved_data: String = ""
	var query_result: Array = []
	var error_message: String = ""

	func query_with_bindings(sql: String, _params: Array) -> bool:
		if "SELECT" in sql:
			query_result = [{"data": saved_data}] if not saved_data.is_empty() else []
		return true

	func insert_row(_table: String, row: Dictionary) -> bool:
		saved_data = String(row.get("data", ""))
		return true


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("经济存档: 写行→改状态→读回恢复", _test_save_load)
	_runner.add_test("经济存档: 无行时保持当前状态", _test_missing_row)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_save_load() -> void:
	var db := FakeDB.new()
	var api: Node = ApiScript.new()
	api.save_db_override = db
	api.setup(1234)
	var before := float(api.get_stocks().get("log", 0.0))
	_runner.assert_gt(before, 0.0, "开局有原木")
	api._on_game_saving(0)
	_runner.assert_false(db.saved_data.is_empty(), "写出 settlement_economy 行")
	api.state.add_stock("log", 99.0)
	api._on_game_loaded(0)
	_runner.assert_approx(float(api.get_stocks().get("log", 0.0)), before, 0.01,
			"读档恢复原木存量")
	api.free()


func _test_missing_row() -> void:
	var db := FakeDB.new()
	var api: Node = ApiScript.new()
	api.save_db_override = db
	api.setup(4321)
	api.state.add_stock("log", 5.0)
	var current := float(api.get_stocks().get("log", 0.0))
	api._on_game_loaded(1)  # 无行
	_runner.assert_approx(float(api.get_stocks().get("log", 0.0)), current, 0.01,
			"无存档行不覆盖当前状态")
	api.free()
