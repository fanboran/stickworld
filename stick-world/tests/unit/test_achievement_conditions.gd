extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：成就条件评估器（纯静态：计数类阈值 / 状态类 / 防御语义）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Conditions := preload("res://modules/achievement/scripts/achievement_conditions.gd")

func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("条件: 计数类阈值判定", _test_count_conds)
	_runner.add_test("条件: 状态类布尔判定", _test_flag_conds)
	_runner.add_test("条件: 防御语义（未知/缺键/零阈值）", _test_defensive)
	_runner.add_test("清单对账: 表内 cond 全部可评估", _test_table_alignment)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


var _runner: TestRunner


func _test_count_conds() -> void:
	_runner.assert_true(Conditions.evaluate("battle_wins", 1, {"battle_wins": 1}), "1/1 达标")
	_runner.assert_true(Conditions.evaluate("battle_wins", 10, {"battle_wins": 12}), "12/10 达标")
	_runner.assert_false(Conditions.evaluate("battle_wins", 10, {"battle_wins": 9}), "9/10 不达标")
	_runner.assert_true(Conditions.evaluate("iron_swords", 50, {"iron_swords": 50}), "铁剑 50/50 达标")
	_runner.assert_true(Conditions.evaluate("research_done", 3, {"research_done": 3}), "科研 3/3 达标")
	_runner.assert_false(Conditions.evaluate("captures", 1, {}), "缺键判 false")


func _test_flag_conds() -> void:
	_runner.assert_true(Conditions.evaluate("takeover", 1, {"takeover": true}), "接管=true 达标")
	_runner.assert_false(Conditions.evaluate("takeover", 1, {"takeover": false}), "接管=false 不达标")
	_runner.assert_true(Conditions.evaluate("world_unified", 1, {"world_unified": true}), "统一=true 达标")
	_runner.assert_true(Conditions.evaluate("standing_army", 1, {"standing_army": true}), "成军=true 达标")
	_runner.assert_true(Conditions.evaluate("forge_ready", 1, {"forge_ready": true}), "开炉=true 达标")


func _test_defensive() -> void:
	_runner.assert_false(Conditions.evaluate("cond_nope", 1, {"cond_nope": 99}), "未知 cond 判 false")
	_runner.assert_true(Conditions.evaluate("population", 0, {"population": 1}),
			"threshold 0 钳为 ≥1（1 人达标）")
	_runner.assert_false(Conditions.evaluate("population", 0, {"population": 0}), "0 人不达标")


func _test_table_alignment() -> void:
	# 清单里出现过的每种 cond 都在 KNOWN_CONDS 注册（表→评估器对账）
	var table := load("res://config/achievements/achievements.tres") as BalanceResource
	_runner.assert_true(table != null, "清单可装载")
	if table == null:
		return
	var used: Dictionary = {}
	for row: Dictionary in BalanceResource.sanitized_rows(table):
		used[String(row.get("cond", ""))] = true
	for cond: String in used:
		_runner.assert_true(Conditions.KNOWN_CONDS.has(cond), "表内 cond 已注册: %s" % cond)
	_runner.assert_true(used.size() >= 8, "条件覆盖面 ≥8 种（实际 %d）" % used.size())
