extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 后景专用建筑池（BACKDROP_POOL）
##
## 1. 分类：住宅/壳体/店坊/地标/组合卡/门洞变体
## 2. 普通带准入：bg1/bg2/horizon 各按高度/宽度/rank 筛；地标不进普通带
## 3. 地标带：bg1/bg2 各有独立高度带与 1~2 槽配额；horizon 无地标槽
## 4. 候选排序确定性：rank → 高度 → 宽度 → 卡名；地标按高度降序
## 5. recent 窗口避重（只管普通卡）；地标用 used 唯一性账
## 6. slot_pick 宽度上限；landmark_pick 按槽宽/遮挡高度过滤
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
	_runner.add_test("后景池: 地标分层带与槽位配额（bg1/bg2/horizon）", _test_landmark_bands)
	_runner.add_test("后景池: 地标选卡唯一性/槽宽/同屏硬排除", _test_landmark_pick)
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
		"cathedral_w8": {"def": "cathedral", "units": [8.9 * 32.0, 17.4 * 32.0]},
		"mage_tower_w8": {"def": "mage_tower", "units": [8.0 * 32.0, 32.7 * 32.0]},
		"guildhall_w12": {"def": "guildhall", "units": [16.6 * 32.0, 23.0 * 32.0]},
		"belfry_w6": {"def": "belfry", "units": [8.2 * 32.0, 21.7 * 32.0]},
		"belfry_w4": {"def": "belfry", "units": [6.0 * 32.0, 19.6 * 32.0]},
		"tower_w6": {"def": "tower", "units": [7.0 * 32.0, 16.9 * 32.0]},
		"observatory_w8": {"def": "observatory", "units": [7.7 * 32.0, 15.8 * 32.0]},
		"imperial_palace_w16": {"def": "imperial_palace",
			"units": [20.4 * 32.0, 33.2 * 32.0]},
		"abbey_w24": {"def": "abbey", "units": [28.4 * 32.0, 23.9 * 32.0]},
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
	_runner.assert_false(Pool.allowed_for_stage("cathedral_w16", cards["cathedral_w16"],
			"back_row_1"), "地标不走普通带（须显式 allow_landmark）")
	_runner.assert_true(Pool.allowed_for_stage("cathedral_w16", cards["cathedral_w16"],
			"back_row_1", false, true), "allow_landmark 时地标可进 bg1")
	_runner.assert_true(Pool.allowed_landmark("cathedral_w16", cards["cathedral_w16"],
			"back_row_1"), "地标带允许 bg1 教堂")
	_runner.assert_true(Pool.allowed_landmark("cathedral_w16", cards["cathedral_w16"],
			"back_row_2"), "地标带允许 bg2 教堂（独立低一档的高度带）")
	_runner.assert_false(Pool.allowed_landmark("mage_tower_w8", cards["mage_tower_w8"],
			"horizon"), "法师塔不进 horizon（无地标槽）")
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
	var bg2_land: Array[String] = Pool.candidates("back_row_2", cards, [], true)
	_runner.assert_true(bg2_land.has("cathedral_w16"), "bg2 也有地标带候选")
	_runner.assert_false(bg2_land.has("abbey_w24"), "bg2 地标宽上限排除 28.4 格修道院")
	var horizon_land: Array[String] = Pool.candidates("horizon", cards, [], true)
	_runner.assert_false(horizon_land.has("cathedral_w16"), "horizon 候选无地标")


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
			"back_row_2", true), "relaxed 普通带仍不含地标（地标走独立地标带）")
	_runner.assert_true(Pool.allowed_landmark("cathedral_w16", cards["cathedral_w16"],
			"back_row_2"), "地标带本身允许 bg2 教堂")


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


## 地标分层：bg1/bg2 各有独立高度带与 2 槽配额；horizon 无地标带；
## 短排 1 槽、长排 2 槽，配额是硬上限。
func _test_landmark_bands() -> void:
	var cards := _cards()
	_runner.assert_equal(Pool.landmark_quota("back_row_1"), 2, "bg1 地标配额 2")
	_runner.assert_equal(Pool.landmark_quota("back_row_2"), 2, "bg2 地标配额 2")
	_runner.assert_equal(Pool.landmark_quota("horizon"), 0, "horizon 无地标配额")
	_runner.assert_true(Pool.has_landmark_band("back_row_1"), "bg1 有地标带")
	_runner.assert_true(Pool.has_landmark_band("back_row_2"), "bg2 有地标带")
	_runner.assert_false(Pool.has_landmark_band("horizon"), "horizon 无地标带")
	_runner.assert_equal(Pool.landmark_slot_target("back_row_1", 10), 1,
			"短排只开 1 个地标槽")
	_runner.assert_equal(Pool.landmark_slot_target("back_row_1", 20), 2,
			"长排开 2 个地标槽")
	_runner.assert_equal(Pool.landmark_slot_target("back_row_2", 30), 2,
			"bg2 长排 2 槽，不超过配额")
	_runner.assert_equal(Pool.landmark_slot_target("horizon", 99), 0,
			"horizon 永不设地标槽")
	# bg1 下限 20：16.9 的塔、17.4 的教堂不够高；21.7 的钟楼可以
	_runner.assert_false(Pool.allowed_landmark("tower_w6", cards["tower_w6"], "back_row_1"),
			"tower 16.9 不够 bg1 地标下限 20")
	_runner.assert_false(Pool.allowed_landmark("cathedral_w8", cards["cathedral_w8"],
			"back_row_1"), "cathedral_w8 17.4 不够 bg1 地标下限 20")
	_runner.assert_true(Pool.allowed_landmark("belfry_w6", cards["belfry_w6"], "back_row_1"),
			"belfry_w6 21.7 可进 bg1 地标带")
	# bg2 下限 15：塔/钟楼/观星台都能在二排露头
	_runner.assert_true(Pool.allowed_landmark("tower_w6", cards["tower_w6"], "back_row_2"),
			"tower 16.9 可进 bg2 地标带")
	_runner.assert_true(Pool.allowed_landmark("observatory_w8", cards["observatory_w8"],
			"back_row_2"), "observatory 15.8 可进 bg2 地标带")
	_runner.assert_false(Pool.allowed_landmark("observatory_w8", cards["observatory_w8"],
			"back_row_1"), "observatory 15.8 不够 bg1 地标下限")
	# bg2 地标宽上限 28：28.4 的修道院只进 bg1
	_runner.assert_true(Pool.allowed_landmark("abbey_w24", cards["abbey_w24"], "back_row_1"),
			"abbey 28.4 可进 bg1（宽上限 30）")
	_runner.assert_false(Pool.allowed_landmark("abbey_w24", cards["abbey_w24"], "back_row_2"),
			"abbey 28.4 不进 bg2（宽上限 28）")
	_runner.assert_equal(float(Pool.landmark_band("back_row_1").get("min_h", 0.0)), 20.0,
			"bg1 地标带下限 20")
	_runner.assert_equal(float(Pool.landmark_band("back_row_2").get("min_h", 0.0)), 15.0,
			"bg2 地标带下限 15")
	var cs: Array[String] = Pool.landmark_candidates("back_row_1", cards)
	_runner.assert_true(cs.has("cathedral_w16"), "bg1 地标候选含教堂")
	_runner.assert_false(cs.has("tower_w6"), "bg1 地标候选不含低于下限的塔")
	_runner.assert_true(Pool.height_cells(cards[cs[0]]) >= Pool.height_cells(cards[cs[1]]),
			"地标候选按高度降序")


## 地标选卡：全后景唯一、窄槽只出窄卡、forbidden 硬排除、同 seed 确定性。
func _test_landmark_pick() -> void:
	var cards := _cards()
	var rng := RandomNumberGenerator.new()
	rng.seed = 700
	var used: Array[String] = []
	var a := Pool.landmark_pick("back_row_1", cards, rng, used)
	_runner.assert_true(a != "", "bg1 有地标可选")
	_runner.assert_true(Pool.allowed_landmark(a, cards[a], "back_row_1"),
			"选出的卡过 bg1 地标准入")
	used.append(a)
	var b := Pool.landmark_pick("back_row_1", cards, rng, used)
	_runner.assert_true(b != "" and b != a, "第二座地标不复用第一张卡")
	used.append(b)
	var c := Pool.landmark_pick("back_row_2", cards, rng, used)
	_runner.assert_true(c != "" and c != a and c != b, "bg2 地标与 bg1 全后景唯一")
	# 同 def 变体也算重复：cathedral_w16 已用则 cathedral_w8 不再进候选
	var def_used: Array[String] = ["cathedral_w16"]
	var cs_def: Array[String] = Pool.landmark_candidates("back_row_2", cards, def_used)
	_runner.assert_false(cs_def.has("cathedral_w8"), "同 def 小教堂不与大教堂同城重复")
	# 窄槽 9 格：只出画面宽 ≤9 的地标（belfry/tower/observatory/mage/cathedral_w8）
	var narrow := Pool.landmark_pick("back_row_2", cards, rng, [], 9.0)
	_runner.assert_true(narrow == "" or Pool.width_cells(cards[narrow]) <= 9.0,
			"窄槽地标不过宽")
	_runner.assert_true(narrow == "" or Pool.allowed_landmark(narrow, cards[narrow],
			"back_row_2"), "窄槽选出的仍是合法地标")
	# forbidden（同屏前排同卡）是硬排除：全部地标候选禁掉后返回空
	var all: Array[String] = Pool.landmark_candidates("back_row_2", cards)
	var none := Pool.landmark_pick("back_row_2", cards, rng, [], 999.0, all)
	_runner.assert_equal(none, "", "地标候选全被 forbidden 时返回空")
	# 同 seed → 同结果
	var r1 := RandomNumberGenerator.new()
	r1.seed = 901
	var r2 := RandomNumberGenerator.new()
	r2.seed = 901
	_runner.assert_equal(Pool.landmark_pick("back_row_1", cards, r1),
			Pool.landmark_pick("back_row_1", cards, r2), "地标同 seed 确定性")
