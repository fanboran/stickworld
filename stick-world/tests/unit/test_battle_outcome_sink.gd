extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：战斗结算消费端 BattleOutcomeSink（征服外壳 C1）。
##
## 钉死五条语义（完整版蓝图 §3.2 打赢即易手）：
## ① 守方战败（攻方胜）= 目标城 owner_state_id 易手 + tile 染色入口被调
##    + EventBus.territory_captured 发射；
## ② 守军按阵亡等比扣减（伤亡不看胜负，下限 0）；
## ③ 幂等：同 battle_id 二次 settled 不重复结算；
## ④ 缺 CityState / 无 context：不崩、零账面写入（旧野战路径零回归）；
## ⑤ 等比摊派（最大余数法）：总扣减恒等于应扣数、各兵种不越界。
##
## 准入（batch 纪律）：不读 autoload 状态——cities_provider / tile_owner_setter
## 注入假账面；EventBus 只用于 territory_captured 断言（既有套件先例）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptSink := preload("res://modules/combat/scripts/battle/battle_outcome_sink.gd")
const ScriptContext := preload("res://modules/combat/scripts/battle/battle_context.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

const ATK := "fac_atk"
const DEF := "fac_def"
const SID := "settlement_city_001"
const TILE := "city_001"
const STAGING := "settlement_city_002"


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("攻方胜: 守军等比扣减 + 易手 + 染色 + 信号", _test_attacker_win_captures)
	_runner.add_test("攻方败: 无易手，守军仍扣", _test_defender_win_no_capture)
	_runner.add_test("幂等: 同 battle_id 只结算一次", _test_idempotent_settlement)
	_runner.add_test("缺 CityState: 不崩不染色不发射", _test_missing_city_safe)
	_runner.add_test("无 context: 静默跳过（旧战斗零回归）", _test_no_context_skipped)
	_runner.add_test("等比摊派: 余数名额给最大小数", _test_proportional_deduction)
	_runner.add_test("AI 攻方 staging: 阵亡按账面扣回（与守军扣减互不重复）", _test_attacker_staging_deduction)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


var _runner: TestRunner


## 结算夹具：假账面字典（守军 6/3/1）+ 注入式 sink；返回句柄表。
func _make_fixture() -> Dictionary:
	var city: RefCounted = ScriptCity.new()
	city.settlement_id = SID
	city.tile_key = TILE
	city.owner_state_id = DEF
	city.garrison = {"stm_spear_001": 6, "stm_sword_001": 3, "stm_bow_001": 1}
	var cities := {SID: city}
	var setter_calls: Array = []
	var sink: Node = _runner.track_node(ScriptSink.new())
	add_child(sink)  # _ready 连 battle_settled（方法绑定，套件收尾随节点释放自动断）
	sink.cities_provider = func() -> Dictionary: return cities
	sink.tile_owner_setter = func(tile_key: String, owner_id: String) -> void:
		setter_calls.append({"tile": tile_key, "owner": owner_id})
	return {"cities": cities, "city": city, "sink": sink, "setter_calls": setter_calls}


## 结算摘要（BattleInstance.get_summary 同形载荷；context 任意可空）
func _make_summary(result: int, defender_dead: int, ctx: Variant) -> Dictionary:
	return {
		"result": result,
		"reason": "annihilation",
		"duration": 1.0,
		"player_wins": true,
		"player_faction": 1,
		"casualties": {1: 0, 2: defender_dead},
		"alive": {1: 1, 2: 0},
		"context": ctx,
	}


func _make_context() -> RefCounted:
	var ctx: RefCounted = ScriptContext.new()
	ctx.attacker_faction_id = ATK
	ctx.defender_faction_id = DEF
	ctx.target_settlement_id = SID
	ctx.target_tile_key = TILE
	return ctx


## territory_captured 捕获（返回断开用 Callable；用例末必须 disconnect）
func _capture_captured(captured: Array) -> Callable:
	var on_cap := func(settlement_id: String, from_faction: String, to_faction: String) -> void:
		captured.append({"sid": settlement_id, "from": from_faction, "to": to_faction})
	EventBus.territory_captured.connect(on_cap)
	return on_cap


func _test_attacker_win_captures() -> void:
	var fx := _make_fixture()
	var captured: Array = []
	var off := _capture_captured(captured)
	var ctx := _make_context()
	fx["sink"]._on_battle_settled("b1", _make_summary(ScriptInstance.State.ATTACKER_WIN, 4, ctx))
	# 守军等比扣 4（Hamilton：spear 2.4→floor 2 + 余数名额、sword 1.2→1、bow 0.4→0）
	_runner.assert_equal(fx["city"].garrison,
			{"stm_spear_001": 3, "stm_sword_001": 2, "stm_bow_001": 1}, "守军按阵亡等比扣减")
	# 打赢即易手
	_runner.assert_equal(String(fx["city"].owner_state_id), ATK, "守方战败 → 城易手攻方政权")
	# 染色入口被调（tile_key 口径）
	_runner.assert_equal(fx["setter_calls"], [{"tile": TILE, "owner": ATK}], "tile 归属染色同步")
	# territory_captured 恰一发，载荷完整
	_runner.assert_equal(captured, [{"sid": SID, "from": DEF, "to": ATK}], "territory_captured 载荷")
	EventBus.territory_captured.disconnect(off)


func _test_defender_win_no_capture() -> void:
	var fx := _make_fixture()
	var captured: Array = []
	var off := _capture_captured(captured)
	# 攻方败（守方胜）：守方全灭边打边扣（守军 10 全阵亡——惨胜也是胜）
	fx["sink"]._on_battle_settled("b2", _make_summary(ScriptInstance.State.DEFENDER_WIN, 10, _make_context()))
	_runner.assert_equal(String(fx["city"].owner_state_id), DEF, "攻方败 → 归属不变")
	_runner.assert_equal(fx["setter_calls"], [], "攻方败 → 不染色")
	_runner.assert_equal(captured, [], "攻方败 → 不发射易手信号")
	for pid in fx["city"].garrison:
		_runner.assert_equal(int(fx["city"].garrison[pid]), 0, "守军阵亡照扣（%s 下限 0）" % pid)
	EventBus.territory_captured.disconnect(off)


func _test_idempotent_settlement() -> void:
	var fx := _make_fixture()
	var ctx := _make_context()
	var summary := _make_summary(ScriptInstance.State.ATTACKER_WIN, 4, ctx)
	var snapshot: Dictionary = fx["city"].garrison.duplicate()
	fx["sink"]._on_battle_settled("b3", summary)
	fx["sink"]._on_battle_settled("b3", summary)  # 同 id 重放
	_runner.assert_equal(fx["city"].garrison,
			{"stm_spear_001": 3, "stm_sword_001": 2, "stm_bow_001": 1}, "二次 settled 不重复扣减")
	_runner.assert_equal(fx["setter_calls"].size(), 1, "二次 settled 不重复染色")
	_runner.assert_not_equal(fx["city"].garrison, snapshot, "首次结算确已生效")


func _test_missing_city_safe() -> void:
	var fx := _make_fixture()
	var captured: Array = []
	var off := _capture_captured(captured)
	var ctx := _make_context()
	ctx.target_settlement_id = "settlement_city_999"  # 账面无此城
	fx["sink"]._on_battle_settled("b4", _make_summary(ScriptInstance.State.ATTACKER_WIN, 4, ctx))
	_runner.assert_equal(String(fx["city"].owner_state_id), DEF, "缺目标城 → 现存城不受扰")
	_runner.assert_equal(fx["setter_calls"], [], "缺目标城 → 不染色")
	_runner.assert_equal(captured, [], "缺目标城 → 不发射")
	_runner.assert_equal(fx["city"].garrison,
			{"stm_spear_001": 6, "stm_sword_001": 3, "stm_bow_001": 1}, "缺目标城 → 守军不动")
	EventBus.territory_captured.disconnect(off)


func _test_no_context_skipped() -> void:
	var fx := _make_fixture()
	var captured: Array = []
	var off := _capture_captured(captured)
	# 旧野战/演练场：无 context 键（get_summary 旧行为）
	var old_summary := _make_summary(ScriptInstance.State.ATTACKER_WIN, 4, null)
	old_summary.erase("context")
	fx["sink"]._on_battle_settled("b5", old_summary)
	_runner.assert_equal(String(fx["city"].owner_state_id), DEF, "无账面语境 → 归属不变")
	_runner.assert_equal(fx["city"].garrison,
			{"stm_spear_001": 6, "stm_sword_001": 3, "stm_bow_001": 1}, "无账面语境 → 守军不动")
	_runner.assert_equal(fx["setter_calls"], [], "无账面语境 → 不染色")
	_runner.assert_equal(captured, [], "无账面语境 → 不发射")
	EventBus.territory_captured.disconnect(off)


func _test_proportional_deduction() -> void:
	# Hamilton 名额分配：floor 保底 + 余数按最大小数补，总扣恒等于应扣
	# （{6,3,1} 扣 5 → 份额 spear 3.0→3 / sword 1.5→1+余数名额 / bow 0.5→0，
	#   sword 与 bow 余数并列 0.5 取现量大者 sword；剩余 = {3, 1, 1}）
	var g := {"spear": 6, "sword": 3, "bow": 1}
	var got := ScriptSink._deduct_garrison(g, 5)
	_runner.assert_equal(got, 5, "返回实际扣减数")
	_runner.assert_equal(g, {"spear": 3, "sword": 1, "bow": 1}, "余数名额给最大小数，编成形状近似不变")
	# 超额扣减钳到总兵力
	var g2 := {"spear": 2}
	_runner.assert_equal(ScriptSink._deduct_garrison(g2, 99), 2, "超额扣减钳到总兵力")
	_runner.assert_equal(g2, {"spear": 0}, "守军可扣到 0")
	# 零/负/空表安全
	var g3: Dictionary = {}
	_runner.assert_equal(ScriptSink._deduct_garrison(g3, 3), 0, "空守军账面返回 0")
	_runner.assert_equal(ScriptSink._deduct_garrison({"spear": 4}, 0), 0, "零伤亡返回 0")


## AI 守城攻势：攻方兵力来自 staging 城账面，阵亡必须扣回（否则凭空再生）；
## 守方扣减仍按 target 城自身阵亡，两条扣减互不重复（防双算）。
func _test_attacker_staging_deduction() -> void:
	var fx := _make_fixture()
	var staging: RefCounted = ScriptCity.new()
	staging.settlement_id = STAGING
	staging.tile_key = "city_002"
	staging.owner_state_id = ATK
	staging.garrison = {"stm_spear_001": 6, "stm_sword_001": 4}
	fx["cities"][STAGING] = staging
	var ctx := _make_context()
	ctx.attacker_staging_ids = [STAGING]
	# 攻方阵亡 4、守方阵亡 2：守方胜（target 归属不变）
	var summary := _make_summary(ScriptInstance.State.DEFENDER_WIN, 2, ctx)
	summary["casualties"] = {1: 4, 2: 2}
	fx["sink"]._on_battle_settled("b6", summary)
	_runner.assert_equal(staging.garrison,
			{"stm_spear_001": 4, "stm_sword_001": 2}, "攻方 staging 按阵亡等比扣回")
	_runner.assert_equal(fx["city"].garrison,
			{"stm_spear_001": 5, "stm_sword_001": 2, "stm_bow_001": 1}, "守方只扣自身阵亡 2")
	_runner.assert_equal(String(fx["city"].owner_state_id), DEF, "守方胜 → 归属不变")
	# 空 staging（玩家出征旧口径）：攻方阵亡不扣任何账面
	var fx2 := _make_fixture()
	var ctx2 := _make_context()
	ctx2.attacker_staging_ids = []
	var s2 := _make_summary(ScriptInstance.State.DEFENDER_WIN, 1, ctx2)
	s2["casualties"] = {1: 9, 2: 1}
	fx2["sink"]._on_battle_settled("b7", s2)
	_runner.assert_equal(fx2["city"].garrison,
			{"stm_spear_001": 5, "stm_sword_001": 3, "stm_bow_001": 1}, "无 staging 不扣攻方账面")
