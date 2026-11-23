extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：CityGen 八档全链不变量（规划表完整性 / 卡库元数据链 / 产物几何）。
##
## 与 test_city_gen.gd 分工：那套按 _step 域做细粒度单测（hamlet/burgh/city 取样），
## 本套按**八档 × 多 seed 的最终产物**做端到端不变量锁定——找的是"档位池被静默
## 吞掉/背景排越墙线/产物级修复级联"这类跨步骤才暴露的问题（P2c 验收线）：
##   1. 规划表完整性：TIERS ↔ ZONE_POOLS ↔ FLOAT_DEFS 键集一致、行政候选非空
##   2. 卡库元数据链：所有池/浮动/城门用卡都在 card_widths() 里（防元数据检索链
##      断链 → 高档池被"未烘过滤"静默清空——本批根因，capital/metropolis 曾连
##      总督府/帝国宫殿都生成不出来）
##   3. 产物几何（8 档 × 3 seed）：前排整格/零重叠/街宽内；背景两排零重叠/不越
##      街宽；街道两端是城门；行政槽在产物中
##   4. 街具零穿模 + 契约键（plan 结构）
##
## batch 准入：纯逻辑（CityGen 全静态纯函数读盘元数据），零 autoload 触碰。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")

const TIERS: Array[String] = ["hamlet", "village", "townlet", "town",
		"burgh", "city", "capital", "metropolis"]
const SEEDS: Array[int] = [11, 22, 33]

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("规划表: 八档键集一致 + 行政候选非空 + 分区计数非负", _test_tier_tables)
	_runner.add_test("卡库: 池/浮动/城门用卡全部已烘（元数据链不断）", _test_pool_cards_baked)
	_runner.add_test("产物: 8 档 × 3 seed 前排整格/零重叠/街宽内", _test_front_geometry)
	_runner.add_test("产物: 8 档 × 3 seed 背景两排零重叠/不越街宽", _test_background_geometry)
	_runner.add_test("产物: 8 档 × 3 seed 城门在两端 + 行政槽存在", _test_gates_and_admin)
	_runner.add_test("产物: 8 档 × 3 seed 街具同带互斥 + 契约键", _test_props_and_contract)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 用例 ────────────────────────────

func _test_tier_tables() -> void:
	var tier_keys: Array = SeqPlan.TIERS.keys()
	var pool_keys: Array = SeqPlan.ZONE_POOLS.keys()
	var float_keys: Array = SeqPlan.FLOAT_DEFS.keys()
	_runner.assert_equal(tier_keys.size(), TIERS.size(), "TIERS 恰八档")
	for t: String in TIERS:
		_runner.assert_true(SeqPlan.TIERS.has(t), "TIERS 含 " + t)
		_runner.assert_true(SeqPlan.ZONE_POOLS.has(t), "ZONE_POOLS 含 " + t)
		_runner.assert_true(SeqPlan.FLOAT_DEFS.has(t), "FLOAT_DEFS 含 " + t)
		_runner.assert_false((SeqPlan.TIERS[t]["admin"] as Array).is_empty(),
				"%s 行政候选非空" % t)
		for z: String in SeqPlan.TIERS[t]["zones"]:
			_runner.assert_true(SeqPlan.ZONE_POOLS[t].has(z), "%s 分区池含 %s" % [t, z])
	_runner.assert_equal(tier_keys.size(), pool_keys.size(), "TIERS/ZONE_POOLS 同档数")
	_runner.assert_equal(tier_keys.size(), float_keys.size(), "TIERS/FLOAT_DEFS 同档数")


## 元数据链锁：CityGen 的 widths/pools 消费必须覆盖全部布局用卡——
## 缺一张 = 该 def 在 _step_zone_queues 的 widths.has 过滤中被静默吞掉
func _test_pool_cards_baked() -> void:
	var widths: Dictionary = CityGen.card_widths()
	_runner.assert_gt(widths.size(), 40, "卡库宽度表规模正常（≥40 卡）")
	for t: String in TIERS:
		for z: String in SeqPlan.ZONE_POOLS[t]:
			for d: String in SeqPlan.ZONE_POOLS[t][z]:
				_runner.assert_true(widths.has(d), "%s/%s 池卡已烘: %s" % [t, z, d])
		for d: String in SeqPlan.FLOAT_DEFS[t]:
			_runner.assert_true(widths.has(d), "%s 浮动卡已烘: %s" % [t, d])
		for d: String in SeqPlan.TIERS[t]["admin"]:
			_runner.assert_true(widths.has(d), "%s 行政候选已烘: %s" % [t, d])
	_runner.assert_true(widths.has(StreetLayout.GATE_DEF),
			"城门卡已烘: " + StreetLayout.GATE_DEF)
	var prop_set: Dictionary = CityGen.prop_names()
	_runner.assert_gt(prop_set.size(), 20, "道具卡表规模正常（≥20 件）")


func _test_front_geometry() -> void:
	var props: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props)
			var wall: float = float(plan["width_cells"]) * 0.5
			var front: Array = []
			for b: Variant in plan["buildings"]:
				if int(b["row"]) == 0:
					front.append(b)
			_runner.assert_gt(front.size(), 4, "%s/%d 前排非退化" % [t, seed_v])
			front.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
			for i: int in front.size():
				var b: Dictionary = front[i]
				# 整格吸附（创始人：建筑位置必须整格摆放）
				_runner.assert_true(is_equal_approx(float(b["x"]), roundf(float(b["x"]))),
						"%s/%d 前排整格: %s@%s" % [t, seed_v, b["card"], b["x"]])
				_runner.assert_gt(float(b["cells"]), 0.0, "cells 为正")
				# 街宽内：前排不可能越墙线（width_cells 已含两侧墙留边）
				var l: float = float(b["x"]) - float(b["cells"]) * 0.5
				var r: float = float(b["x"]) + float(b["cells"]) * 0.5
				_runner.assert_true(l >= -wall and r <= wall,
						"%s/%d 前排街宽内: %s [%.1f,%.1f] ⊂ ±%.0f" % [
							t, seed_v, b["card"], l, r, wall])
				if i > 0:
					var gap: float = float(b["x"]) - float(front[i - 1]["x"]) \
							- (float(b["cells"]) + float(front[i - 1]["cells"])) * 0.5
					_runner.assert_true(gap >= StreetLayout.MIN_GAP - 0.02,
							"%s/%d 前排零重叠（间隙 %.3f）" % [t, seed_v, gap])


func _test_background_geometry() -> void:
	var props: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props)
			var wall: float = float(plan["width_cells"]) * 0.5
			var rows := {1: [], 2: []}
			for b: Variant in plan["buildings"]:
				var row: int = int(b["row"])
				if rows.has(row):
					rows[row].append(b)
			for row: int in [1, 2]:
				var bs: Array = rows[row]
				_runner.assert_gt(bs.size(), 3, "%s/%d bg%d 非退化" % [t, seed_v, row])
				bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
				var maxr := -INF
				for b: Variant in bs:
					maxr = maxf(maxr, float(b["x"]) + float(b["cells"]) * 0.5)
				var l: float = float(bs[0]["x"]) - float(bs[0]["cells"]) * 0.5
				_runner.assert_true(l >= -wall and maxr <= wall,
						"%s/%d bg%d 不出街宽: [%.1f,%.1f] ⊂ ±%.0f" % [
							t, seed_v, row, l, maxr, wall])
				for i: int in range(1, bs.size()):
					var gap: float = float(bs[i]["x"]) - float(bs[i - 1]["x"]) \
							- (float(bs[i]["cells"]) + float(bs[i - 1]["cells"])) * 0.5
					_runner.assert_true(gap >= StreetLayout.MIN_GAP - 0.03,
							"%s/%d bg%d 零重叠（间隙 %.3f）" % [t, seed_v, row, gap])


func _test_gates_and_admin() -> void:
	var props: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props)
			var front: Array = []
			for b: Variant in plan["buildings"]:
				if int(b["row"]) == 0:
					front.append(b)
			front.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
			_runner.assert_equal(str(front[0]["card"]), StreetLayout.GATE_DEF,
					"%s/%d 最左是城门" % [t, seed_v])
			_runner.assert_equal(str(front[front.size() - 1]["card"]), StreetLayout.GATE_DEF,
					"%s/%d 最右是城门" % [t, seed_v])
			# 行政槽：该档第一张已烘行政候选必在产物中
			var widths: Dictionary = CityGen.card_widths()
			var admin := ""
			for d: String in SeqPlan.TIERS[t]["admin"]:
				if widths.has(d):
					admin = d
					break
			var found := false
			for b: Variant in front:
				if str(b["card"]) == admin:
					found = true
					break
			_runner.assert_true(found, "%s/%d 行政槽在产物中: %s" % [t, seed_v, admin])


func _test_props_and_contract() -> void:
	var props_set: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props_set)
			_runner.assert_equal(int(plan["cell_w"]), 32, "契约 cell_w=32")
			_runner.assert_equal(str(plan["tier"]), t, "契约 tier 回显")
			_runner.assert_equal(int(plan["seed"]), seed_v, "契约 seed 回显")
			_runner.assert_true((plan["trees"] as Array).is_empty(), "trees 空")
			_runner.assert_gt(int(plan["width_cells"]), 40, "width_cells 正常")
			var props: Array = plan["props"]
			_runner.assert_gt(props.size(), 3, "%s/%d 街具有产出" % [t, seed_v])
			# 同带互斥零穿模（z 差 <1.5 的道具占格不相交；z 差≥1.5 前后遮挡合法）
			for i: int in props.size():
				var a: Dictionary = props[i]
				_runner.assert_true(is_equal_approx(float(a["x"]), snappedf(float(a["x"]), 0.1)),
						"道具 %s x 吸附 0.1" % a["card"])
				for j: int in range(i + 1, props.size()):
					var b: Dictionary = props[j]
					if absf(float(a["z"]) - float(b["z"])) >= 1.5:
						continue
					var ha: float = _prop_half(a, props_set)
					var hb: float = _prop_half(b, props_set)
					_runner.assert_true(float(a["x"]) + ha <= float(b["x"]) - hb + 0.001 \
							or float(b["x"]) + hb <= float(a["x"]) - ha + 0.001,
							"%s/%d 同带道具不穿模: %s / %s" % [
								t, seed_v, a["card"], b["card"]])


## 道具占格半宽（与 _step_street_props 登记表同口径）：杂物=occ_cells/2；
## 灯柱=1.0（登记 ±1）；其余功能件=画面宽/2+0.1，缺卡兜底 1.5
func _prop_half(pr: Dictionary, prop_set: Dictionary) -> float:
	if pr.has("occ_cells"):
		return float(pr["occ_cells"]) * 0.5
	if str(pr["card"]).begins_with("lamp_post") or str(pr["card"]) == "lantern":
		return 1.0
	return float(prop_set.get(str(pr["card"]), 1.5)) * 0.5 + 0.1
