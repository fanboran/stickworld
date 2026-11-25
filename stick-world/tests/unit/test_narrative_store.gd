extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：叙事档案库（队列/已读/历史环形缓冲/过滤/条目 round-trip）。
## 纯逻辑：NarrativeStore/NarrativeEntry 均为 RefCounted，零 autoload 依赖。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptStore := preload("res://modules/ui_global/scripts/narrative/narrative_store.gd")
const ScriptEntry := preload("res://modules/ui_global/scripts/narrative/narrative_entry.gd")

func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("推送: id 分配与未读入队", _test_push)
	_runner.add_test("已读: 单条/全部（幂等）", _test_read)
	_runner.add_test("历史: 环形缓冲挤旧", _test_ring)
	_runner.add_test("查询: 类目/未读过滤 + 新→旧序", _test_filter)
	_runner.add_test("条目: dict round-trip 保真", _test_entry_roundtrip)
	_runner.add_test("清档: clear 归零", _test_clear)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


var _runner: TestRunner


func _test_push() -> void:
	var s = ScriptStore.new()
	var a = s.push(ScriptEntry.KIND_REPORT, "据点易手", "第1天：攻占城A", {"day": 1})
	var b = s.push(ScriptEntry.KIND_LETTER, "阶段目标达成", "锯木坊出材", {"sender": "聚落账房", "day": 2})
	_runner.assert_true(a.id != "" and a.id != b.id, "id 非空且唯一")
	_runner.assert_equal(a.kind, ScriptEntry.KIND_REPORT, "kind 原样")
	_runner.assert_equal(b.sender, "聚落账房", "sender 原样")
	_runner.assert_equal(s.unread_count(), 2, "推送即未读")
	_runner.assert_false(a.read, "新条目未读")


func _test_read() -> void:
	var s = ScriptStore.new()
	var a = s.push(ScriptEntry.KIND_REPORT, "t", "b", {})
	var fired: Array = []
	s.read_state_changed.connect(func() -> void: fired.append(1))
	_runner.assert_true(s.mark_read(a.id), "首标已读生效")
	_runner.assert_false(s.mark_read(a.id), "重复标已读=无变化")
	_runner.assert_equal(s.unread_count(), 0, "未读清零")
	_runner.assert_equal(fired.size(), 1, "信号只发一次（幂等不重发）")
	s.push(ScriptEntry.KIND_SUBTITLE, "", "c", {})
	s.mark_all_read()
	_runner.assert_equal(s.unread_count(), 0, "全部已读")


func _test_ring() -> void:
	var s = ScriptStore.new()
	for i in range(ScriptStore.MAX_ENTRIES + 5):
		s.push(ScriptEntry.KIND_REPORT, "t%d" % i, "b%d" % i, {})
	_runner.assert_equal(s.entries().size(), ScriptStore.MAX_ENTRIES, "历史上限钳制")
	# 挤掉的是最旧 5 条（新→旧序首条应为最后一条）
	var newest = s.entries()[0]
	_runner.assert_equal(newest.title, "t%d" % (ScriptStore.MAX_ENTRIES + 4), "最旧被挤掉")
	_runner.assert_equal(s.unread_count(), ScriptStore.MAX_ENTRIES, "未读连带挤旧")


func _test_filter() -> void:
	var s = ScriptStore.new()
	s.push(ScriptEntry.KIND_REPORT, "r1", "战报1", {})
	s.push(ScriptEntry.KIND_LETTER, "l1", "信1", {})
	s.push(ScriptEntry.KIND_SUBTITLE, "", "字幕1", {})
	var reports: Array = s.entries(ScriptEntry.KIND_REPORT)
	_runner.assert_equal(reports.size(), 1, "类目过滤")
	var all: Array = s.entries()
	_runner.assert_equal(all.size(), 3, "无过滤取全部")
	_runner.assert_equal(String(all[0].body), "字幕1", "新→旧序")
	_runner.assert_equal(s.entries("", true).size(), 3, "未读过滤（全未读）")
	s.mark_read(String(all[2].id))
	_runner.assert_equal(s.entries("", true).size(), 2, "已读出队")


func _test_entry_roundtrip() -> void:
	var e = ScriptEntry.new()
	e.id = "n9"
	e.kind = ScriptEntry.KIND_LETTER
	e.title = "图章入册"
	e.body = "初战告捷 已入册"
	e.sender = "图章册"
	e.day = 7
	e.meta = {"achievement_id": "ach_first_blood"}
	var e2 = ScriptEntry.from_dict(e.to_dict())
	_runner.assert_equal(e2.id, "n9", "id 保真")
	_runner.assert_equal(e2.kind, ScriptEntry.KIND_LETTER, "kind 保真")
	_runner.assert_equal(e2.sender, "图章册", "sender 保真")
	_runner.assert_equal(e2.day, 7, "day 保真")
	_runner.assert_false(e2.read, "read 默认未读")
	_runner.assert_equal(String((e2.meta as Dictionary).get("achievement_id", "")),
			"ach_first_blood", "meta 保真")


func _test_clear() -> void:
	var s = ScriptStore.new()
	s.push(ScriptEntry.KIND_REPORT, "t", "b", {})
	s.clear()
	_runner.assert_equal(s.entries().size(), 0, "历史清零")
	_runner.assert_equal(s.unread_count(), 0, "未读清零")
