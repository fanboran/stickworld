extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 后景专用建筑池（BACKDROP_POOL）
##
## 1. 分类：住宅/壳体/店坊/地标/组合卡/门洞变体
## 2. Stage 准入：bg1 允许中低层街屋与低频地标；bg2/horizon 只允许更矮更简的
##    住宅/壳体，地标与店坊不进；组合卡与门洞变体任何 Stage 都不进
## 3. 候选排序确定性：rank → 高度 → 宽度 → 卡名
## 4. recent 窗口避重：窗口内已用卡不再出；窗口耗尽放开重采样
## 5. slot_pick 宽度上限：窄槽只出窄卡
## 6. 地标概率：chance=0 不出地标，chance=1 必出地标
## 7. 同 seed/同 recent → 同选卡（确定性）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Pool := preload("res://modules/hd2d/scripts/placer/hd2d_backdrop_pool.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("后景池: 单卡分类（住宅/壳体/店坊/地标/组合/门洞）", _test_classify)
	_runner.add_test("后景池: Stage 准入（bg1/bg2/horizon 高度与 rank 带）", _test_allowed)
	_runner.add_test("后景池: 候选排序确定性", _test_candidates_order)
	_runner.add_test("后景池: recent 窗口避重与耗尽回退", _test_recent)
	_runner.add_test("后景池: forbidden 前排同卡硬排除（回退不放开）", _test_forbidden)
	_runner.add_test("后景池: relaxed 放宽档只放高度/宽度/rank", _test_relaxed)
	_runner.add_test("后景池: slot_pick 宽度上限", _test_slot_width)
	_runner.add_test("后景池: 地标概率与同 seed 确定性", _test_landmark_and_determinism)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 卡名 → meta：units 按 32px/格记账；h/w 直接给格数便于断言
func _cards() -> Dictionary:
	return {
		"house_w8": {"def": "house", "units": [12.0 * 32.0, 12.0 * 32.0]},
		"cottage_w6": {"def": "cottage", "units": [9.1 * 32.0, 9.9 * 32.0]},
		"shell_wood_f1_w12": {"def": "shell_wood", "units": [16.4 * 32.0, 12.1 * 32.0]},
		"smithy1_w8": {"def": "smithy1", "units": [11.9 * 32.0, 11.3 * 32.0]},
		"townhouse_w12": {"def": "townhouse", "units": [16.4 * 32.0, 19.0 * 32.0]},
		"barn_w12": {"def": "barn", "units": [16.4 * 32.0, 14.5 * 32.0]},
		"cathedral_w16": {"def": "cathedral", "units": [17.1 * 32.0, 24.9 * 32.0]},
		"mage_tower_w8": {"def": "mage_tower", "units": [8.0 * 32.0, 32.7 * 32.0]},
		"guildhall_w12": {"def": "guildhall", "units": [16.6 * 32.0, 23.0 * 32.0]},
		"shell_brick_c_shop_v8_w30_door_win": {"def": "shell_brick",
			"units": [34.4 * 32.0, 19.3 * 32.0]},
		"house_w8_door_win": {"def": "house", "units": [12.0 * 32.0, 12.0 * 32.0]},
		"gatehouse_w8": {"def": "gatehouse", "units": [8.9 * 32.0, 13.6 * 32.0]},
		"tall_house_w8": {"def": "house", "units": [12.0 * 32.0, 18.0 * 32.0]},
	}


func _test_classify() -> void:
	var cards := _cards()
	var h := Pool.classify("house_w8", cards["house_w8"])
	_runner.assert_true(bool(h["ok"]), "住宅可分类")
	_runner.assert_equal(int(h["rank"]), 0, "住宅 rank 0")
	_runner.assert_false(bool(h["landmark"]), "住宅不是地标")
	var sh := Pool.classify("shell_wood_f1_w12", cards["shell_wood_f1_w12"])
	_runner.assert_equal(int(sh["rank"]), 1, "壳体 rank 1")
	var sm := Pool.classify("smithy1_w8", cards["smithy1_w8"])
	_runner.assert_equal(int(sm["rank"]), 2, "店坊 rank 2")
	var lm := Pool.classify("cathedral_w16", cards["cathedral_w16"])
	_runner.assert_true(bool(lm["landmark"]), "教堂是地标")
	_runner.assert_equal(int(lm["rank"]), 3, "地标 rank 3")
	var comp := Pool.classify("shell_brick_c_shop_v8_w30_door_win",
			cards["shell_brick_c_shop_v8_w30_door_win"])
	_runner.assert_false(bool(comp["ok"]), "组合卡不进后景")
	_runner.assert_true(bool(comp["composed"]), "组合卡标记")
	var door := Pool.classify("house_w8_door_win", cards["house_w8_door_win"])
	_runner.assert_false(bool(door["ok"]), "带门洞的前排变体不进后景")
	_runner.assert_true(bool(door["front_only"]), "门洞变体标记")
	var gate := Pool.classify("gatehouse_w8", cards["gatehouse_w8"])
	_runner.assert_false(bool(gate["ok"]), "门楼不进后景")


func _test_allowed() -> void:
	var cards := _cards()
	_runner.assert_true(Pool.allowed_for_stage("house_w8", cards["house_w8"], "back_row_1"),
			"住宅进 bg1")
	_runner.assert_true(Pool.allowed_for_stage("house_w8", cards["house_w8"], "back_row_2"),
			"低层住宅进 bg2")
	_runner.assert_true(Pool.allowed_for_stage("house_w8", cards["house_w8"], "horizon"),
			"低层住宅进 horizon")
	_runner.assert_false(Pool.allowed_for_stage("townhouse_w12", cards["townhouse_w12"], "horizon"),
			"高层住宅不进 horizon（高 19 > 13）")
	_runner.assert_true(Pool.allowed_for_stage("townhouse_w12", cards["townhouse_w12"], "back_row_1"),
			"高层住宅仍可进 bg1（高 19 ≤ 20）")
	_runner.assert_false(Pool.allowed_for_stage("smithy1_w8", cards["smithy1_w8"], "back_row_2"),
			"店坊不进 bg2（rank 2 > 1）")
	_runner.assert_true(Pool.allowed_for_stage("smithy1_w8", cards["smithy1_w8"], "back_row_1"),
			"店坊可进 bg1")
	_runner.assert_false(Pool.allowed_for_stage("smithy1_w8", cards["smithy1_w8"], "horizon"),
			"店坊不进 horizon")
	_runner.assert_true(Pool.allowed_for_stage("cathedral_w16", cards["cathedral_w16"], "back_row_1"),
			"地标只进 bg1")
	_runner.assert_false(Pool.allowed_for_stage("cathedral_w16", cards["cathedral_w16"], "back_row_2"),
			"地标不进 bg2")
	_runner.assert_false(Pool.allowed_for_stage("mage_tower_w8", cards["mage_tower_w8"], "horizon"),
			"法师塔不进 horizon")
	_runner.assert_false(Pool.allowed_for_stage("shell_brick_c_shop_v8_w30_door_win",
			cards["shell_brick_c_shop_v8_w30_door_win"], "back_row_1"), "组合卡任何 Stage 不进")
	_runner.assert_false(Pool.allowed_for_stage("house_w8_door_win", cards["house_w8_door_win"],
			"back_row_1"), "门洞变体任何 Stage 不进")
	_runner.assert_false(Pool.allowed_for_stage("house_w8", cards["house_w8"], "front_row"),
			"非后景 Stage 一律拒绝")


func _test_candidates_order() -> void:
	var cards := _cards()
	var horizon: Array[String] = Pool.candidates("horizon", cards)
	_runner.assert_true(not horizon.has("cathedral_w16"), "horizon 候选无地标")
	_runner.assert_true(not horizon.has("smithy1_w8"), "horizon 候选无店坊")
	_runner.assert_true(not horizon.has("townhouse_w12"), "horizon 候选无高层住宅")
	_runner.assert_true(horizon.has("house_w8"), "horizon 候选含低层住宅")
	# rank 0 在 rank 1 前：house/cottage 排壳体前
	var idx_house := horizon.find("house_w8")
	var idx_shell := horizon.find("shell_wood_f1_w12")
	_runner.assert_true(idx_house < idx_shell, "rank 0 住宅排在 rank 1 壳体前")
	# bg1 候选（不含地标）按 rank → 高度 → 宽度 → 卡名
	var bg1: Array[String] = Pool.candidates("back_row_1", cards)
	_runner.assert_true(not bg1.has("cathedral_w16"), "默认候选不含地标")
	var bg1_land: Array[String] = Pool.candidates("back_row_1", cards, [], true)
	_runner.assert_true(bg1_land.has("cathedral_w16"), "allow_landmark 时候选含地标")


func _test_recent() -> void:
	var cards := _cards()
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	var recent: Array[String] = ["house_w8", "cottage_w6"]
	var card := Pool.pick("back_row_1", cards, rng, recent)
	_runner.assert_true(card != "house_w8" and card != "cottage_w6",
			"recent 窗口内已用卡不重复")
	# 窗口覆盖全部候选 → 放开 recent 重采样，仍能出卡
	var all: Array[String] = Pool.candidates("horizon", cards)
	var card2 := Pool.pick("horizon", cards, rng, all)
	_runner.assert_true(card2 != "", "recent 耗尽时放开重采样")
	_runner.assert_true(all.has(card2), "放开后仍从候选集出")


## forbidden（同屏前排同卡）是硬排除：recent 耗尽回退、relaxed 放宽都不放开它。
func _test_forbidden() -> void:
	var cards := _cards()
	var rng := RandomNumberGenerator.new()
	rng.seed = 250
	var cs: Array[String] = Pool.candidates("back_row_1", cards, [], false, ["house_w8"])
	_runner.assert_false(cs.has("house_w8"), "forbidden 卡不进候选")
	# 把 horizen 的全部严格候选都列为 forbidden → 无卡可选，不得回退到 forbidden
	var all: Array[String] = Pool.candidates("horizon", cards)
	var picked := Pool.slot_pick("horizon", cards, rng, [], 999.0, false, 0.0, all, false)
	_runner.assert_equal(picked, "", "全候选被 forbidden 时返回空，不放开前排卡")
	# relaxed 仍尊重 forbidden（放宽档的全部候选也列入 forbidden）
	var all_relaxed: Array[String] = Pool.candidates("horizon", cards, [], false, [], true)
	var picked2 := Pool.slot_pick("horizon", cards, rng, [], 999.0, false, 0.0,
			all_relaxed, true)
	_runner.assert_equal(picked2, "", "relaxed 也不放开 forbidden")


## 严格档排空时，relaxed 放宽高度/宽度/rank；地标仍只进 bg1。
func _test_relaxed() -> void:
	var cards := _cards()
	_runner.assert_false(Pool.allowed_for_stage("barn_w12", cards["barn_w12"], "horizon"),
			"barn 高 14.5 > horizon 严格 13")
	_runner.assert_true(Pool.allowed_for_stage("barn_w12", cards["barn_w12"], "horizon", true),
			"relaxed 允许 barn 进 horizon（14.5 ≤ 16）")
	_runner.assert_false(Pool.allowed_for_stage("smithy1_w8", cards["smithy1_w8"], "back_row_2"),
			"店坊严格不进 bg2")
	_runner.assert_true(Pool.allowed_for_stage("smithy1_w8", cards["smithy1_w8"], "back_row_2", true),
			"relaxed 允许店坊进 bg2")
	_runner.assert_false(Pool.allowed_for_stage("cathedral_w16", cards["cathedral_w16"],
			"back_row_2", true), "relaxed 也不让地标进 bg2")


func _test_slot_width() -> void:
	var cards := _cards()
	var rng := RandomNumberGenerator.new()
	rng.seed = 202
	# 窄槽 10 格：只能出 cottage(9.1) / house(12 不行) / shell(16.4 不行)
	var narrow: Array[String] = []
	for i in 20:
		var c := Pool.slot_pick("back_row_1", cards, rng, narrow, 10.0)
		_runner.assert_true(c == "" or Pool.width_cells(cards[c]) <= 10.0,
				"窄槽只能出 ≤10 格的卡: %s" % c)
		if c != "":
			narrow.append(c)
	# 宽槽 30 格：可出现壳体和住宅
	var wide: Array[String] = Pool.candidates("back_row_1", cards)
	var maxw := 30.0
	for c: String in wide:
		if Pool.width_cells(cards[c]) <= maxw:
			_runner.assert_true(Pool.allowed_for_stage(c, cards[c], "back_row_1"),
					"宽槽候选仍须过 Stage 准入")


func _test_landmark_and_determinism() -> void:
	var cards := _cards()
	var rng := RandomNumberGenerator.new()
	# chance=0：地标权重不参与抽取（allow_landmark=true 但概率 0）
	for i in 10:
		rng.seed = 300 + i
		var c := Pool.pick("back_row_1", cards, rng, [], true, 0.0)
		_runner.assert_false(Pool.is_landmark(c, cards[c]), "chance=0 不出地标")
	# chance=1：有地标候选时必出地标
	rng.seed = 400
	var lm := Pool.pick("back_row_1", cards, rng, [], true, 1.0)
	_runner.assert_true(Pool.is_landmark(lm, cards[lm]), "chance=1 必出地标")
	# 同 seed/同 recent → 同结果
	var a_rng := RandomNumberGenerator.new()
	a_rng.seed = 555
	var b_rng := RandomNumberGenerator.new()
	b_rng.seed = 555
	var a := Pool.pick("back_row_1", cards, a_rng, ["house_w8"])
	var b := Pool.pick("back_row_1", cards, b_rng, ["house_w8"])
	_runner.assert_equal(a, b, "同 seed/同 recent 选卡确定性")
