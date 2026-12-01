extends Node
## 单元测试：城门旅行状态机（T9 跨城旅行链路）。
##
## 覆盖：出发（门侧→进图侧取反）/ 过渡 / 到达 / 回程对称（从进图门出去落回
## 原门）/ 取消（不换图）/ 加载失败（FAILED 可重开）/ 非法转移拒绝 / 到达
## 图不符判失败。纯逻辑，不建场景树（城门链运行时编排见 GateTravelFlow）。

signal test_done(code: int)

const TestRunner := preload("res://tests/core/test_runner.gd")
const StateScript := preload("res://modules/world/scripts/travel/travel_flow_state.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("出发：确认目的地即锁定进图侧（反侧）", _test_depart)
	_runner.add_test("过渡：换图开始/到达落点", _test_transit_arrive)
	_runner.add_test("回程：从进图门出去落回原门（对称）", _test_return_symmetry)
	_runner.add_test("取消：收起选项框不换图，可重新开", _test_cancel)
	_runner.add_test("加载失败：FAILED 记录原因且可重开", _test_load_failure)
	_runner.add_test("到达图不符：按失败收口", _test_arrive_mismatch)
	_runner.add_test("非法转移：不改变状态", _test_invalid_transitions)
	_runner.add_test("非法门侧：open 拒绝", _test_invalid_side)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _new_state() -> RefCounted:
	return StateScript.new()


func _test_depart() -> void:
	var s := _new_state()
	_runner.assert_equal(int(s.phase), StateScript.Phase.IDLE, "初始空闲")
	_runner.assert_true(s.open(StateScript.ENTRY_LEFT, "a"), "西门开提示")
	_runner.assert_equal(int(s.phase), StateScript.Phase.PROMPT, "进入 PROMPT")
	_runner.assert_equal(int(s.exit_side), StateScript.ENTRY_LEFT, "记录出门侧")
	_runner.assert_equal(int(s.entry_side), StateScript.ENTRY_RIGHT, "进图侧 = 反侧（RIGHT）")
	_runner.assert_true(s.choose("b_map", "B 城"), "确认目的地")
	_runner.assert_equal(int(s.phase), StateScript.Phase.DEPARTING, "进入 DEPARTING")
	_runner.assert_equal(String(s.to_map_id), "b_map", "目标图已记")
	_runner.assert_equal(String(s.to_label), "B 城", "显示名已记")


func _test_transit_arrive() -> void:
	var s := _new_state()
	s.open(StateScript.ENTRY_RIGHT, "a")
	s.choose("b_map", "B")
	_runner.assert_true(s.begin_transit(), "DEPARTING → TRANSIT")
	_runner.assert_equal(int(s.phase), StateScript.Phase.TRANSIT, "过渡中")
	_runner.assert_true(s.arrive("b_map"), "目标图一致 → 到达")
	_runner.assert_equal(int(s.phase), StateScript.Phase.ARRIVED, "进入 ARRIVED")


func _test_return_symmetry() -> void:
	# A 东门出发（RIGHT）→ 进 B 西缘（LEFT）→ 落 B 西门（-1）。
	var s := _new_state()
	s.open(StateScript.ENTRY_RIGHT, "a")
	s.choose("b_map", "B")
	s.begin_transit()
	s.arrive("b_map")
	_runner.assert_equal(int(s.return_gate_side()), -1, "东门出发 → 来路门 = 目的地西门")
	_runner.assert_equal(int(s.return_exit_side()), StateScript.ENTRY_LEFT, "回程从西门出去")
	# 回程走同一套：从 B 西门出（LEFT）→ 进 A 东缘（RIGHT）→ 落回 A 东门（+1）
	_runner.assert_true(s.open(int(s.return_exit_side()), "b_map"), "回程可开提示（到达态可重开）")
	_runner.assert_true(s.choose("a", "A"), "回程确认目标 A")
	_runner.assert_equal(int(s.entry_side), StateScript.ENTRY_RIGHT, "回程进 A 东缘")
	s.begin_transit()
	_runner.assert_true(s.arrive("a"), "回到 A")
	_runner.assert_equal(int(s.return_gate_side()), 1, "落回 A 东门（与出发门对称）")


func _test_cancel() -> void:
	var s := _new_state()
	s.open(StateScript.ENTRY_LEFT, "a")
	_runner.assert_true(s.cancel(), "PROMPT 可取消")
	_runner.assert_equal(int(s.phase), StateScript.Phase.CANCELLED, "进入 CANCELLED")
	_runner.assert_true(not s.choose("b", "B"), "取消后不能再确认")
	_runner.assert_true(s.open(StateScript.ENTRY_RIGHT, "a"), "取消后可重新开提示")


func _test_load_failure() -> void:
	var s := _new_state()
	s.open(StateScript.ENTRY_LEFT, "a")
	s.choose("b", "B")
	s.begin_transit()
	_runner.assert_true(s.fail("换图失败"), "TRANSIT 可失败")
	_runner.assert_equal(int(s.phase), StateScript.Phase.FAILED, "进入 FAILED")
	_runner.assert_equal(String(s.fail_reason), "换图失败", "失败原因已记")
	_runner.assert_true(not s.arrive("b"), "失败后不能再到达")
	_runner.assert_true(s.open(StateScript.ENTRY_LEFT, "a"), "失败后可重开")


func _test_arrive_mismatch() -> void:
	var s := _new_state()
	s.open(StateScript.ENTRY_LEFT, "a")
	s.choose("b", "B")
	s.begin_transit()
	_runner.assert_true(not s.arrive("c"), "到达图不符判失败")
	_runner.assert_equal(int(s.phase), StateScript.Phase.FAILED, "进入 FAILED")
	_runner.assert_true(String(s.fail_reason).contains("到达图不符"), "原因写明")


func _test_invalid_transitions() -> void:
	var s := _new_state()
	_runner.assert_true(not s.choose("b", "B"), "未开提示不能确认")
	_runner.assert_true(not s.begin_transit(), "未确认不能过渡")
	_runner.assert_true(not s.arrive("b"), "未过渡不能到达")
	_runner.assert_true(not s.cancel(), "未开提示不能取消")
	_runner.assert_true(not s.fail("x"), "空闲不失败")
	_runner.assert_equal(int(s.phase), StateScript.Phase.IDLE, "状态未变")
	s.open(StateScript.ENTRY_LEFT, "a")
	_runner.assert_true(not s.begin_transit(), "PROMPT 不能直接过渡")
	s.choose("b", "B")
	_runner.assert_true(not s.choose("c", "C"), "不能重复确认目的地")
	_runner.assert_equal(String(s.to_map_id), "b", "目标图保持第一次确认")
	_runner.assert_true(not s.cancel(), "DEPARTING 不能再取消（已开始过渡）")


func _test_invalid_side() -> void:
	var s := _new_state()
	_runner.assert_true(not s.open(2, "a"), "非法门侧拒绝")
	_runner.assert_equal(int(s.phase), StateScript.Phase.IDLE, "状态保持空闲")
	_runner.assert_equal(StateScript.entry_side_for_exit(StateScript.ENTRY_LEFT),
			StateScript.ENTRY_RIGHT, "左出 → 右进")
	_runner.assert_equal(StateScript.entry_side_for_exit(StateScript.ENTRY_RIGHT),
			StateScript.ENTRY_LEFT, "右出 → 左进")
	_runner.assert_equal(StateScript.gate_side_for_entry(StateScript.ENTRY_LEFT), -1, "左进 = 西门")
	_runner.assert_equal(StateScript.gate_side_for_entry(StateScript.ENTRY_RIGHT), 1, "右进 = 东门")
