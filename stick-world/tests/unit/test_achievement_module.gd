extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：achievement 模块（真实图章清单/幂等解锁/快照隔离/计数器/round-trip）。
## 纯逻辑：不碰 autoload（直 new manager，不走 AchievementAPI 静态入口）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptAchievementManager := preload("res://modules/achievement/manager.gd")
const Conditions := preload("res://modules/achievement/scripts/achievement_conditions.gd")

func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("清单: 装载真实图章（平权/条件列齐备）", _test_defs_load)
	_runner.add_test("解锁: 幂等+快照存副本", _test_unlock)
	_runner.add_test("解锁: 未知 id 拒绝", _test_unknown_reject)
	_runner.add_test("计数器: 累加与读取", _test_counters)
	_runner.add_test("记录: round-trip 保真（含计数器）", _test_roundtrip)
	_runner.add_test("图章墙入口: 宿主交接与退场", _test_panel_owner)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


var _runner: TestRunner


func _test_defs_load() -> void:
	var m := ScriptAchievementManager.new()
	var defs: Array = m.get_achievement_defs()
	_runner.assert_true(defs.size() >= 10, "真实清单 ≥10 枚（%d 枚）" % defs.size())
	var seen_ids: Dictionary = {}
	for row: Dictionary in defs:
		var id := String(row.get("id", ""))
		_runner.assert_true(id.begins_with("ach_"), "id 前缀 ach_: %s" % id)
		_runner.assert_false(seen_ids.has(id), "id 无重复: %s" % id)
		seen_ids[id] = true
		_runner.assert_false(String(row.get("name_zh", "")).is_empty(), "名称非空: %s" % id)
		_runner.assert_false(String(row.get("condition_desc", "")).is_empty(), "条件描述非空: %s" % id)
		_runner.assert_false(String(row.get("category", "")).is_empty(), "类目非空: %s" % id)
		_runner.assert_false(String(row.get("icon", "")).is_empty(), "图标母题非空: %s" % id)
		_runner.assert_true(Conditions.KNOWN_CONDS.has(String(row.get("cond", ""))),
				"cond 为已知条件: %s (%s)" % [id, String(row.get("cond", ""))])
		_runner.assert_true(int(row.get("threshold", 0)) >= 1, "threshold ≥1: %s" % id)
		_runner.assert_false(row.has("rarity"), "无稀有度列（平权清单）: %s" % id)


func _test_unlock() -> void:
	var m := ScriptAchievementManager.new()
	var snapshot: Dictionary = {"population": 10, "cities": 10}
	var r: Dictionary = m.unlock("ach_first_blood", 10.0, snapshot)
	_runner.assert_true(bool(r.get("ok")), "解锁成功")
	_runner.assert_true(m.is_unlocked("ach_first_blood"), "is_unlocked 命中")
	# 幂等：重复解锁不新增记录（收藏不膨胀）
	var again: Dictionary = m.unlock("ach_first_blood", 20.0, snapshot)
	_runner.assert_true(bool(again.get("ok")) and bool(again.get("already")), "重复解锁=无操作")
	_runner.assert_equal(m.get_records().size(), 1, "记录不膨胀")
	# 快照存副本：解锁后改原字典不影响档内记录
	snapshot["population"] = 999
	var record = m.get_records()[0]
	_runner.assert_equal(int(record.empire_snapshot.get("population", 0)), 10, "快照隔离（存副本）")


func _test_unknown_reject() -> void:
	var m := ScriptAchievementManager.new()
	_runner.assert_false(bool(m.unlock("ach_nope", 0.0).get("ok")), "未知成就 id 拒绝")
	_runner.assert_equal(m.get_records().size(), 0, "拒绝不产生记录")


func _test_counters() -> void:
	var m := ScriptAchievementManager.new()
	_runner.assert_equal(m.get_counter("battle_wins"), 0, "初值 0")
	m.increment_counter("battle_wins")
	m.increment_counter("battle_wins", 3)
	_runner.assert_equal(m.get_counter("battle_wins"), 4, "累加 1+3=4")
	_runner.assert_equal(m.get_counter("captures"), 0, "不同键互不串")


func _test_roundtrip() -> void:
	var m := ScriptAchievementManager.new()
	m.unlock("ach_ten_wins", 30.0, {"era": "测试纪元"})
	m.increment_counter("battle_wins", 7)
	var m2 := ScriptAchievementManager.new()
	m2.from_dict(m.to_dict())
	_runner.assert_true(m2.is_unlocked("ach_ten_wins"), "round-trip 解锁态")
	_runner.assert_equal(m2.get_records().size(), 1, "round-trip 记录数")
	var record = m2.get_records()[0]
	_runner.assert_equal(record.unlocked_at, 30.0, "round-trip 时刻")
	_runner.assert_equal(String(record.empire_snapshot.get("era", "")), "测试纪元", "round-trip 快照")
	_runner.assert_equal(m2.get_counter("battle_wins"), 7, "round-trip 计数器（阈值成就读档不重数）")


func _test_panel_owner() -> void:
	var old_owner := Node.new()
	var current_owner := Node.new()
	add_child(old_owner)
	add_child(current_owner)
	const KEY := "test_collection"
	UIAPI.register_empire_panel_opener(old_owner, KEY, func(_layer): return "old")
	UIAPI.register_empire_panel_opener(current_owner, KEY, func(_layer): return "new")
	old_owner.free()
	var active := UIAPI.empire_panel_opener(KEY)
	_runner.assert_true(active.is_valid(), "前一宿主退出保留新入口")
	if active.is_valid():
		_runner.assert_equal(active.call(null), "new", "仅新宿主响应")
	current_owner.free()
	_runner.assert_true(UIAPI.empire_panel_opener(KEY).is_null(), "回到菜单没有残留工厂")
