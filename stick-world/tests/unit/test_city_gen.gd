extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：CityGen 城市生成器（确定性种子 → 城市布局纯算法核心，喂 HD-2D 街图）。
## 管线已按域拆为纯函数步骤（city_gen_seq / city_gen_layout / city_gen_dress），
## 本套件两层验证：
## 1. 确定性契约：同 seed 同参 → plan 逐字段一致；换 seed 布局改变
## 2. 涌现契约（创始人 #1/#2）：需求 → 前排首尾相接、街长 = Σ需求宽 + 必要间距；
##    10 栋需求恰好 10 栋、相邻间距全为 MIN_GAP；需求 6/20/40 街宽单调增长；
##    无空档槽 / 无杂物占格 / 无装饰性开间
## 3. 各 _step 域关键不变量（直调纯函数，AAA）：
##    需求规划（档位默认需求已烘/含行政厅/不超上限）、
##    街道排布（首尾相接/城门居端/宽度口径/地块座号）、
##    背景两层（数量守恒/跨度契约/已烘卡）、街具组装（吸附/插槽容量/AABB 零穿模/
##    门廊走廊为空/契约键/各行零重叠/建筑已烘）、地块（进深档/退线 z/侧院/路缘开口）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")
const StreetDress := preload("res://modules/world/scripts/map/city_gen_dress.gd")
const StreetPlot := preload("res://modules/world/scripts/map/city_gen_plot.gd")
const StreetSlots := preload("res://modules/world/scripts/map/city_gen_slots.gd")
const StreetProps := preload("res://modules/world/scripts/map/city_gen_props.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("确定性契约: 同 seed 同参 plan 逐字段一致", _test_determinism_same_seed)
	_runner.add_test("确定性契约: 换 seed 布局改变", _test_seed_changes_layout)
	_runner.add_test("需求: 档位默认需求 = 功能建筑，不补装饰/空档", _test_demand_for_tier)
	_runner.add_test("序列规划: 分区侧位与区队列不变量", _test_step_zone_queues)
	_runner.add_test("涌现: 10 张 demand → 10 栋首尾相接", _test_front_continuous_10)
	_runner.add_test("涌现: demand 6/20/40 街宽单调增长、无空档", _test_front_length_emergent)
	_runner.add_test("街道排布: 城门/行政/宽度口径/地块座号", _test_step_layout_front_row)
	_runner.add_test("广场: 中心广场段楼后退、x 仍首尾相接", _test_center_plaza)
	_runner.add_test("街道排布: 背景两层数量守恒与跨度契约", _test_step_background_rows)
	_runner.add_test("档位解析: 未知档回退 townlet", _test_resolve_profile_fallback)
	_runner.add_test("街具组装: 契约键 + 各行零重叠 + 建筑已烘", _test_step_assemble)
	_runner.add_test("街具组装: 插槽容量 + AABB 零穿模 + 门廊走廊为空", _test_props_exclusion)
	_runner.add_test("地块: 前排进深/退线/侧院/路缘开口", _test_front_plots)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ── 公共 fixture：全档位走真实管线产物（宽表/占地表读盘，套件内一致）──────
func _widths() -> Dictionary:
	return CityGen.card_widths()


## 前排落位（直调排布域）：需求 = 默认档位需求或显式卡名表
func _front_of(demand: Array, widths: Dictionary) -> Dictionary:
	return StreetLayout._step_layout_front_row(demand, widths,
			SeqPlan.FLOAT_DEFS.get("townlet", []))


## 前排 row0 相邻间距（排序后；含城门）——[i] = 第 i 栋与第 i-1 栋之间的画面间隙
static func _row_gaps(placements: Array) -> Array:
	var bs: Array = placements.duplicate()
	bs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["x"]) < float(b["x"]))
	var out: Array = []
	for i in range(1, bs.size()):
		out.append(float(bs[i]["x"]) - float(bs[i - 1]["x"]) \
				- (float(bs[i]["w"]) + float(bs[i - 1]["w"])) * 0.5)
	return out


func _test_determinism_same_seed() -> void:
	var props: Dictionary = CityGen.prop_names()
	for tier: String in ["townlet", "capital"]:
		var a: Dictionary = CityGen.generate(tier, 777, props)
		var b: Dictionary = CityGen.generate(tier, 777, props)
		_runner.assert_equal(JSON.stringify(a), JSON.stringify(b),
				"%s 同 seed 两次生成逐字段一致" % tier)
	var c: Dictionary = CityGen.generate("hamlet", -3, {})
	var d: Dictionary = CityGen.generate("hamlet", -3, {})
	_runner.assert_equal(JSON.stringify(c), JSON.stringify(d),
			"hamlet 空 prop_set 同 seed 一致")


func _test_seed_changes_layout() -> void:
	var seen: Dictionary = {}
	for seed_v: int in [1, 2, 3, 4, 5]:
		var plan: Dictionary = CityGen.generate("town", seed_v, {})
		seen[JSON.stringify(plan)] = true
	_runner.assert_gt(seen.size(), 1, "5 个 seed 至少产出 2 种布局（非全同）")


func _test_step_zone_queues() -> void:
	var widths: Dictionary = _widths()
	for tier: String in ["hamlet", "town", "metropolis"]:
		var conf: Dictionary = SeqPlan.resolve_profile(tier)
		var rng := RandomNumberGenerator.new()
		rng.seed = 42
		var out: Dictionary = SeqPlan._step_zone_queues(conf["prof"], conf["pools"], widths, rng,
				CityGen.card_meta())
		var sides: Dictionary = out["sides"]
		var queues: Dictionary = out["queues"]
		for z: String in ["market", "craft", "living", "production", "storage"]:
			# 八档链各分区计数均 >0 → 全部分到侧位（±1），队列非空
			_runner.assert_true(int(sides[z]) in [-1, 1], "%s/%s 侧位合法" % [tier, z])
			_runner.assert_false((queues[z] as Array).is_empty(), "%s/%s 队列非空" % [tier, z])
		for z: String in queues:
			var seen: Dictionary = {}
			for d: String in queues[z]:
				# 未烘卡过滤：队列卡必须全部已烘（含兜底 house_w8）
				_runner.assert_true(widths.has(d), "%s/%s 队列卡已烘: %s" % [tier, z, d])
				seen[d] = int(seen.get(d, 0)) + 1
			for d: String in seen:
				# 同名卡去重：每区至多 1 张；2 层卡（连排街屋同款相邻）至多 2 张
				var cap: int = 2 if SeqPlan.is_tall2(d, CityGen.card_meta()) else 1
				_runner.assert_true(int(seen[d]) <= cap,
						"%s/%s 同名卡 ≤ 去重上限: %s×%d" % [tier, z, d, seen[d]])


## 默认需求（档位池 → 功能建筑）：已烘、无空档/装饰占位、含当级行政厅、不超需求上限。
## 这是「建筑数量由需求决定」的入口——需求里出现一个非建筑项，街长就被凑了。
func _test_demand_for_tier() -> void:
	var widths: Dictionary = _widths()
	for tier: String in ["townlet", "town", "city", "metropolis"]:
		var demand: Array = CityGen.demand_for_tier(tier, 42)
		_runner.assert_gt(demand.size(), 4, "%s 默认需求非退化（%d 栋）" % [tier, demand.size()])
		var admin := ""
		for d: String in SeqPlan.TIERS[tier]["admin"]:
			if widths.has(d):
				admin = d
				break
		_runner.assert_true(demand.has(admin), "%s 默认需求含当级行政厅 %s" % [tier, admin])
		var copies: Dictionary = {}
		for d: String in demand:
			_runner.assert_true(widths.has(d), "%s 需求卡已烘: %s" % [tier, d])
			_runner.assert_false(d == SeqPlan.PASSAGE_SLOT or d.begins_with("_gap"),
					"%s 需求不含空档/通道占位: %s" % [tier, d])
			copies[d] = int(copies.get(d, 0)) + 1
		for d: String in copies:
			_runner.assert_true(int(copies[d]) <= 2,
					"%s 同卡 ≤ 2 张（%s×%d）" % [tier, d, copies[d]])
		var cap := int(SeqPlan.INGAME_FRONT_CAP.get(tier, 0))
		if cap > 0:
			_runner.assert_true(demand.size() <= cap,
					"%s 需求 %d 栋 ≤ 上限 %d（上限是约束不是目标）" % [tier, demand.size(), cap])


## 涌现契约（创始人不变量 #1）：10 张卡的显式 demand → 恰好 10 栋前排楼，
## 相邻间距全部等于 MIN_GAP（没有装饰间距 / 空档槽掺进去）。
func _test_front_continuous_10() -> void:
	var widths: Dictionary = _widths()
	var demand: Array = []
	for i in 10:
		demand.append("house_w8")
	var front: Dictionary = _front_of(demand, widths)
	var placements: Array = front["placements"]
	var blds: Array = placements.filter(func(p: Dictionary) -> bool:
		return str(p["zone"]) != "gate")
	_runner.assert_equal(blds.size(), 10, "10 张 demand = 10 栋前排楼（不多不少）")
	var gaps: Array = _row_gaps(placements)
	_runner.assert_equal(gaps.size(), 11, "10 栋 + 2 城门 = 12 件 → 11 处相邻")
	for g: float in gaps:
		_runner.assert_approx(g, StreetLayout.MIN_GAP, 0.001,
				"相邻间隙 = MIN_GAP（实 %.4f）" % g)
	# 街宽 = 前排跨度 + 两侧墙留边
	var lo: float = INF
	var hi: float = -INF
	for p: Dictionary in placements:
		lo = minf(lo, float(p["x"]) - float(p["w"]) * 0.5)
		hi = maxf(hi, float(p["x"]) + float(p["w"]) * 0.5)
	_runner.assert_approx(float(front["width_cells"]),
			hi - lo + StreetLayout.WALL_MARGIN * 2.0, 0.5, "街宽 = 前排跨度 + 墙留边")


## 长度涌现（创始人不变量 #1）：需求 6 / 20 / 40 栋，街宽随 Σ宽 单调增长；
## 每一处相邻间隙都是 MIN_GAP——不存在「无 passage 的空白段」。
func _test_front_length_emergent() -> void:
	var widths: Dictionary = _widths()
	var last_w := 0.0
	var last_sum := 0.0
	for n: int in [6, 20, 40]:
		var demand: Array = []
		for i in n:
			demand.append("house_w8")
		var front: Dictionary = _front_of(demand, widths)
		var placements: Array = front["placements"]
		var sum: float = 0.0
		for p: Dictionary in placements:
			if str(p["zone"]) != "gate":
				sum += float(p["w"])
		var width := float(front["width_cells"])
		_runner.assert_gt(width, last_w, "%d 栋街宽 %.1f > %d 栋 %.1f" % [n, width, n, last_w])
		_runner.assert_gt(sum, last_sum, "%d 栋 Σ宽 %.1f > 前档" % [n, sum])
		var gaps: Array = _row_gaps(placements)
		for g: float in gaps:
			_runner.assert_approx(g, StreetLayout.MIN_GAP, 0.001,
					"%d 栋：无空白段（间隙 %.4f）" % [n, g])
		last_w = width
		last_sum = sum


## 重放同一 seed 的步骤 1（配平+队列），供拼接不变量比对队列多重集
func _rng_at(seed_v: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	return rng


func _test_step_layout_front_row() -> void:
	var widths: Dictionary = _widths()
	for tier: String in ["hamlet", "burgh"]:
		var demand: Array = CityGen.demand_for_tier(tier, 42)
		var front: Dictionary = StreetLayout._step_layout_front_row(demand, widths,
				SeqPlan.FLOAT_DEFS.get(tier, []))
		var placements: Array = front["placements"]
		var sorted_placements: Array = placements.duplicate()
		sorted_placements.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		# 首尾相接：全部相邻间隙（含城门）恰为 MIN_GAP
		for g: float in _row_gaps(placements):
			_runner.assert_approx(g, StreetLayout.MIN_GAP, 0.001,
					"%s 相邻间距 = MIN_GAP（实 %.4f）" % [tier, g])
		# 行政居中唯一 + 城门恰两座分居两端（door=true）
		var cores := 0
		var gates: Array = []
		for p: Dictionary in placements:
			if str(p["zone"]) == "core":
				cores += 1
			if str(p["zone"]) == "gate":
				gates.append(p)
				_runner.assert_true(bool(p["door"]), "%s 城门 door=true" % tier)
		_runner.assert_equal(cores, 1, "%s 行政槽恰 1 座" % tier)
		_runner.assert_equal(gates.size(), 2, "%s 城门恰 2 座" % tier)
		_runner.assert_true(float(gates[0]["x"]) < float(gates[1]["x"]),
				"%s 城门分列左右" % tier)
		_runner.assert_true(gates[0] == sorted_placements[0] or gates[1] == sorted_placements[0],
				"%s 最左落位是城门" % tier)
		_runner.assert_true(gates[0] == sorted_placements[sorted_placements.size() - 1] \
				or gates[1] == sorted_placements[sorted_placements.size() - 1],
				"%s 最右落位是城门" % tier)
		# 城市宽度口径：width_cells = 跨度 + 两侧墙留边（WALL_MARGIN×2）
		var lo: float = float(sorted_placements[0]["x"]) - float(sorted_placements[0]["w"]) * 0.5
		var hi: float = float(sorted_placements[sorted_placements.size() - 1]["x"]) \
				+ float(sorted_placements[sorted_placements.size() - 1]["w"]) * 0.5
		_runner.assert_equal(int(front["width_cells"]), int(round(hi - lo + StreetLayout.WALL_MARGIN * 2.0)),
				"%s width_cells = 跨度 + 墙留边" % tier)
		# 地块座号：街心那栋 rank=-1 / side=0；两侧由街心向外 0..n-1 连续无洞
		var ranks := {-1: [], 1: []}
		var centers := 0
		for p: Dictionary in placements:
			if str(p["zone"]) == "gate":
				continue
			var rank := int(p.get("plot_rank", -2))
			if rank < 0:
				centers += 1
			else:
				(ranks[int(p.get("plot_side", 0))] as Array).append(rank)
		_runner.assert_equal(centers, 1, "%s 街心地块恰 1 块" % tier)
		for sd: int in [-1, 1]:
			var rs: Array = ranks[sd]
			rs.sort()
			for i in rs.size():
				_runner.assert_equal(int(rs[i]), i, "%s 侧 %d 地块座号连续" % [tier, sd])


func _test_step_background_rows() -> void:
	var widths: Dictionary = _widths()
	for tier: String in ["hamlet", "village", "city", "metropolis"]:
		var conf: Dictionary = SeqPlan.resolve_profile(tier)
		var demand: Array = CityGen.demand_for_tier(tier, 42)
		var front: Dictionary = StreetLayout._step_layout_front_row(demand, widths,
				SeqPlan.FLOAT_DEFS.get(tier, []))
		var placements: Array = front["placements"]
		var bg: Dictionary = StreetLayout._step_background_rows(conf["pools"], widths,
				placements, _rng_at(7))
		var rows: Dictionary = bg["rows"]
		# 数量：背景 ≤ 2×前排分区建筑数（core/gate 不产生背景）。
		# 适配装填在跨度过紧时预丢弃（先丢最宽非浮动卡），所以是 ≤ 不是 =
		var zone_count := 0
		for p: Dictionary in placements:
			if not ["core", "gate"].has(str(p["zone"])):
				zone_count += 1
		var n_bg: int = int(rows[1].size()) + int(rows[2].size())
		_runner.assert_true(n_bg <= 2 * zone_count,
				"%s 背景数 ≤ 2×分区建筑数（%d ≤ %d）" % [tier, n_bg, 2 * zone_count])
		_runner.assert_gt(n_bg, 0, "%s 背景非空" % tier)
		# 跨度契约 + 适配装填不变量：每排完全落在 [front_lo+3, front_hi-3]
		# （零越墙线）、内部零重叠（间隙 ≥ MIN_GAP − 取整容差）、铺满后排跨度
		var lo: float = INF
		var hi: float = -INF
		for p: Dictionary in placements:
			lo = minf(lo, float(p["x"]) - float(p["w"]) * 0.5)
			hi = maxf(hi, float(p["x"]) + float(p["w"]) * 0.5)
		for row: int in [1, 2]:
			var bs: Array = rows[row]
			_runner.assert_true(bs.size() >= 2, "%s 背景第 %d 排非退化" % [tier, row])
			bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
			var rlo: float = float(bs[0]["x"]) - float(bs[0]["w"]) * 0.5
			var rhi: float = float(bs[bs.size() - 1]["x"]) + float(bs[bs.size() - 1]["w"]) * 0.5
			_runner.assert_true(rhi - rlo >= (hi - lo) - 6.0 - 0.01,
					"%s 第 %d 排跨度 %.1f ≥ 前排 %.1f − 6" % [tier, row, rhi - rlo, hi - lo])
			_runner.assert_true(rlo >= lo + 3.0 - 0.02 and rhi <= hi - 3.0 + 0.02,
					"%s 第 %d 排适配装填不出前端跨度 [%.2f, %.2f] ⊂ [%.2f, %.2f]" % [
						tier, row, rlo, rhi, lo + 3.0, hi - 3.0])
			for i: int in range(1, bs.size()):
				var gap: float = float(bs[i]["x"]) - float(bs[i - 1]["x"]) \
						- (float(bs[i]["w"]) + float(bs[i - 1]["w"])) * 0.5
				_runner.assert_true(gap >= StreetLayout.MIN_GAP - 0.01,
						"%s 第 %d 排相邻间隙 %.3f ≥ MIN_GAP" % [tier, row, gap])


## 中心广场（创始人 #2）：唯一允许的楼前大铺装。断言三件事——
##   ① 街心段有广场范围（x0 < x1，front_z 伸进路面带）；
##   ② 该段楼后退（plaza 标记 + setback 比常规上限多 PLAZA_SETBACK）；
##   ③ 广场不是 x 空档：前排相邻间隙仍全部 = MIN_GAP。
func _test_center_plaza() -> void:
	var props: Dictionary = CityGen.prop_names()
	for tier: String in ["townlet", "town", "city"]:
		var plan: Dictionary = CityGen.generate(tier, 42, props)
		var plaza: Dictionary = plan.get("plaza", {})
		_runner.assert_false(plaza.is_empty(), "%s 街心段有广场" % tier)
		if plaza.is_empty():
			continue
		var x0 := float(plaza.get("x0", 0.0))
		var x1 := float(plaza.get("x1", 0.0))
		_runner.assert_lt(x0, x1, "%s 广场跨度非退化（%.1f~%.1f）" % [tier, x0, x1])
		_runner.assert_gt(float(plaza.get("front_z", 0.0)), 1.95,
			"%s 广场铺装伸进路面带（front_z %.1f）" % [tier, float(plaza.get("front_z", 0.0))])
		var front: Array = []
		for b: Variant in plan["buildings"]:
			if int(b["row"]) == 0:
				front.append(b)
		front.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		var lo: float = float(front[0]["x"]) - float(front[0]["cells"]) * 0.5
		var hi: float = float(front[front.size() - 1]["x"]) + float(front[front.size() - 1]["cells"]) * 0.5
		_runner.assert_true(x0 >= lo - 0.01 and x1 <= hi + 0.01,
			"%s 广场落在前排跨度内（%.1f~%.1f ⊂ %.1f~%.1f）" % [tier, x0, x1, lo, hi])
		# 该段楼后退：plaza 标记的楼在自身退线档上再加 PLAZA_SETBACK
		var n_plaza := 0
		for b: Dictionary in front:
			if bool(b.get("plaza", false)):
				n_plaza += 1
				_runner.assert_approx(float(b.get("plaza_setback", 0.0)),
						StreetLayout.PLAZA_SETBACK, 0.001,
						"%s 广场段 %s 带后退量" % [tier, str(b["card"])])
				_runner.assert_true(float(b.get("setback", 0.0)) \
						>= StreetLayout.PLAZA_SETBACK - 0.01,
						"%s 广场段 %s 后退（setback %.2f ≥ %.1f）" % [tier, str(b["card"]),
							float(b.get("setback", 0.0)), StreetLayout.PLAZA_SETBACK])
			if str(b["card"]).begins_with("_gap"):
				_runner.assert_true(false, "%s 产物里不得有占格空档" % tier)
		_runner.assert_gt(n_plaza, 0, "%s 广场段至少一栋楼" % tier)
		# 广场不是 x 空档：相邻间隙仍全部 MIN_GAP（含城门与广场段）
		for i in range(1, front.size()):
			var gap: float = float(front[i]["x"]) - float(front[i - 1]["x"]) \
					- (float(front[i]["cells"]) + float(front[i - 1]["cells"])) * 0.5
			_runner.assert_approx(gap, StreetLayout.MIN_GAP, 0.03,
				"%s 广场段两侧仍首尾相接（间隙 %.3f）" % [tier, gap])


func _test_resolve_profile_fallback() -> void:
	var conf: Dictionary = SeqPlan.resolve_profile("nonexistent_tier")
	_runner.assert_equal(conf["prof"], SeqPlan.TIERS["townlet"], "未知档 prof 回退 townlet")
	_runner.assert_equal(conf["pools"], SeqPlan.ZONE_POOLS["townlet"], "未知档 pools 回退 townlet")
	_runner.assert_equal(SeqPlan.resolve_profile("town")["prof"], SeqPlan.TIERS["town"],
			"已知档取原配置")


func _test_step_assemble() -> void:
	var widths: Dictionary = _widths()
	var plan: Dictionary = CityGen.generate("burgh", 2024, {})
	# layout_data 契约键：cell_w/tier/seed 回显、buildings/props/trees 齐备
	_runner.assert_equal(int(plan["cell_w"]), 32, "契约 cell_w=32")
	_runner.assert_equal(str(plan["tier"]), "burgh", "契约 tier 回显")
	_runner.assert_equal(int(plan["seed"]), 2024, "契约 seed 回显")
	_runner.assert_true(int(plan["width_cells"]) > 0, "width_cells > 0")
	_runner.assert_true((plan["trees"] as Array).is_empty(), "trees 空（本版不出树）")
	# 各排零重叠：产物级修复后同排相邻间距 ≥ 半宽和 + MIN_GAP
	var rows: Dictionary = {}
	for b: Dictionary in plan["buildings"]:
		var row: int = int(b["row"])
		if not rows.has(row):
			rows[row] = []
		rows[row].append(b)
	for row: int in rows:
		var bs: Array = rows[row]
		_runner.assert_true(bs.size() > 0, "第 %d 排非空" % row)
		bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		for i: int in range(1, bs.size()):
			var gap: float = float(bs[i]["x"]) - float(bs[i - 1]["x"]) \
					- (float(bs[i]["cells"]) + float(bs[i - 1]["cells"])) * 0.5
			# 产物 x/cells 各按 0.01 取整，标称 MIN_GAP 最多缩水 0.02~0.03 格
			_runner.assert_true(gap >= StreetLayout.MIN_GAP - 0.03,
					"第 %d 排相邻间距 %.3f ≥ MIN_GAP" % [row, gap])
	for b: Dictionary in plan["buildings"]:
		# 空档槽只占格不出卡（不出现在产物）；背景排取自未过滤分区池，卡可未烘
		# （渲染端兜底）——已烘过滤的断言在队列/序列/前排各步
		_runner.assert_false(str(b["card"]).begins_with("_gap"), "空档槽不出卡")
	for b: Dictionary in plan["buildings"]:
		if int(b["row"]) == 0:
			# 前排口径：全部经未烘过滤（区队列/浮动/行政候选），卡必已烘
			_runner.assert_true(widths.has(str(b["card"])), "前排建筑卡已烘: " + str(b["card"]))


func _test_props_exclusion() -> void:
	var plan: Dictionary = CityGen.generate("city", 555, {})   # prop_set 空 → AABB 半宽走 footprint
	var props: Array = plan["props"]
	_runner.assert_true(props.size() > 0, "city 档有街具产出")
	var blds := StreetSlots.from_plan(plan)
	var cors := StreetSlots.corridors(blds)
	_runner.assert_gt(blds.size(), 3, "前排楼非退化")
	_runner.assert_gt(cors.size(), 3, "门格 → 路缘走廊存在")
	var prop_fp: Dictionary = CityGen.prop_footprints()
	var slot_count: Dictionary = {}
	var aabbs: Array = []
	for pr_v: Variant in props:
		var pr: Dictionary = pr_v
		var card := str(pr["card"])
		var x := float(pr["x"])
		_runner.assert_true(is_finite(x), "道具 %s x 有限" % card)
		_runner.assert_true(is_equal_approx(x, snappedf(x, 0.1)),
				"道具 %s x 吸附 0.1 格" % card)
		var a := _prop_aabb(pr, prop_fp)
		# ① 门格 → 路缘走廊内的任何道具都算堵门（含 0.3 米浅支路）
		for c_v: Variant in cors:
			_runner.assert_false(StreetSlots.overlap(a, StreetSlots.corridor_aabb(c_v), 0.0),
				"走廊为空: %s@%.1f" % [card, x])
		# ② 道具不落进建筑体（x 与楼宽相交且基线在楼脚之后）
		for b_v: Variant in blds:
			var b: Dictionary = b_v
			_runner.assert_false(StreetSlots.facade_hit(x, float(pr["z"]),
				(float(a[1]) - float(a[0])) * 0.5, b),
				"不穿楼: %s@%.1f / %s@%.1f" % [card, x, str(b["card"]), float(b["x"])])
		# ③ 插槽容量：每槽 ≤ 容量（本版 1）；落槽件都带 slot id（插槽制，无全局扫描件）
		if pr.has("slot"):
			var sid := str(pr["slot"])
			_runner.assert_not_equal(sid, "", "道具 %s 插槽 id 非空" % card)
			_runner.assert_not_equal(StreetSlots.slot_type(sid), "",
				"道具 %s 插槽类型可读" % card)
			slot_count[sid] = int(slot_count.get(sid, 0)) + 1
			_runner.assert_true(int(slot_count[sid]) <= StreetSlots.slot_cap(
				StreetSlots.slot_type(sid)),
				"插槽不超容量: %s ×%d" % [sid, int(slot_count[sid])])
		# ④ 道具↔道具实际 AABB 零重叠
		for other: Variant in aabbs:
			_runner.assert_false(StreetSlots.overlap(a, other, 0.0),
				"道具 AABB 零重叠: %s@%.1f" % [card, x])
		aabbs.append(a)


## 道具 AABB（测试口径）：占格杂物 = occ_cells 宽 × footprint 纵深；插槽件 =
## StreetProps.prop_half（与落位端同函数；prop_set 空 = 本用例的生成参数）。
func _prop_aabb(pr: Dictionary, prop_fp: Dictionary) -> Array:
	var x := float(pr["x"])
	var z := float(pr["z"])
	var fp: Array = prop_fp.get(str(pr["card"]), [1.5, 1.5])
	var half_z := maxf(float(fp[1]), 0.6) * 0.5
	if pr.has("occ_cells"):
		return [x - float(pr["occ_cells"]) * 0.5, x + float(pr["occ_cells"]) * 0.5,
			z - half_z, z + half_z]
	return StreetSlots.aabb(x, z, StreetProps.prop_half(str(pr["card"]), prop_fp, {}))


## 地块参数（plot）：每栋前排楼有进深 / 退线 z / 门口路缘开口。
## 断言「同街不重样」的硬指标：z 至少 3 个不同值、同侧相邻 z 必不同（街面不一条线）、
## 进深至少 2 档、门口路缘开口存在且浅支路 ≥0.3 米、同 plot 组共享进深。
## 中心广场段的楼后退一档（setback 上限放宽 PLAZA_SETBACK），其余楼仍 0~3 格。
func _test_front_plots() -> void:
	var props: Dictionary = CityGen.prop_names()
	for tier: String in ["townlet", "town", "city"]:
		for seed_v: int in [11, 22, 33]:
			var plan: Dictionary = CityGen.generate(tier, seed_v, props)
			var plots: Array = []
			for b: Variant in plan["buildings"]:
				if int(b["row"]) == 0 and b.has("depth_m"):
					plots.append(b)
			_runner.assert_gt(plots.size(), 3, "%s/%d 地块非退化" % [tier, seed_v])
			var zs: Dictionary = {}
			var dbuckets: Dictionary = {}
			var cuts := 0
			var sides := {-1: [], 1: [], 0: []}
			var groups: Dictionary = {}
			for b_v: Dictionary in plots:
				var card := str(b_v["card"])
				var sd := int(b_v.get("plot_side", 0))
				(sides[sd] as Array).append(b_v)
				# 路面楼（谷仓 / 村舍）留在路面带、不参与退线、不设路缘开口
				if StreetDress.GROUND_DEFS.has(card.rsplit("_w", true, 1)[0]):
					_runner.assert_approx(float(b_v["z"]), StreetDress.GROUND_Z, 0.001,
						"%s 路面楼留在路面带" % card)
					_runner.assert_false(bool(b_v["curb_cut"]), "%s 路面楼无路缘开口" % card)
					continue
				zs[snappedf(float(b_v["z"]), 0.01)] = true
				dbuckets[int(roundf(float(b_v["depth_m"]) / 1.5))] = true
				_runner.assert_gt(float(b_v["depth_m"]), 3.0, "%s/%d %s 进深为正" % [tier, seed_v, card])
				_runner.assert_true(float(b_v["depth"]) > 0.0, "%s 进深格数 > 0" % card)
				# 中心广场段的楼按设计后退 PLAZA_SETBACK（setback 上限相应放宽）
				var plaza_extra: float = StreetLayout.PLAZA_SETBACK if bool(b_v.get("plaza", false)) else 0.0
				_runner.assert_true(float(b_v["setback"]) >= 0.0 \
						and float(b_v["setback"]) <= 3.0 + plaza_extra + 0.001,
						"%s 退线 0~%.1f 格（实 %.2f）" % [card, 3.0 + plaza_extra,
							float(b_v["setback"])])
				# z = CURB_Z − setback − 抖动（0~SETBACK_JITTER）
				_runner.assert_true(float(b_v["z"]) <= StreetPlot.CURB_Z \
						- float(b_v["setback"]) + 0.011,
						"%s z 不超过贴路缘位（实 %.2f）" % [card, float(b_v["z"])])
				_runner.assert_true(float(b_v["z"]) >= StreetPlot.CURB_Z \
						- float(b_v["setback"]) - StreetPlot.SETBACK_JITTER - 0.011,
						"%s z 含抖动（实 %.2f）" % [card, float(b_v["z"])])
				if bool(b_v["curb_cut"]):
					cuts += 1
					var cw := float(b_v["curb_w"])
					_runner.assert_true(cw >= float(StreetPlot.CURB_CUT_W[0]) - 0.011 \
							and cw <= float(StreetPlot.CURB_CUT_W[1]) + 0.011,
							"%s 路缘开口宽在档内（实 %.2f）" % [card, cw])
					_runner.assert_true(float(b_v["spur"]) * StreetPlot.M_PER_CELL >= 0.3 - 0.001,
							"%s 门口浅支路 ≥0.3 米（实 %.2f 米）" % [card,
								float(b_v["spur"]) * StreetPlot.M_PER_CELL])
				var g := str(b_v["plot_group"])
				if not groups.has(g):
					groups[g] = []
				(groups[g] as Array).append(float(b_v["depth_m"]))
			# 同街不重样三项：z ≥3 个不同值 / 进深 ≥2 档 / 门口路缘开口存在
			_runner.assert_true(zs.size() >= 3,
					"%s/%d 同街前排 z ≥3 个不同值（实 %d）" % [tier, seed_v, zs.size()])
			_runner.assert_true(dbuckets.size() >= 2,
					"%s/%d 同街前排进深 ≥2 档（实 %d）" % [tier, seed_v, dbuckets.size()])
			_runner.assert_gt(cuts, 0, "%s/%d 门口路缘开口存在" % [tier, seed_v])
			# 同侧相邻楼 z 必不同（退线循环兑现，整条街面不一条线）
			for sd: int in [-1, 1]:
				var bs: Array = sides[sd]
				bs.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
					return absf(float(a["x"])) < absf(float(c["x"])))
				for i in range(1, bs.size()):
					_runner.assert_gt(absf(float(bs[i]["z"]) - float(bs[i - 1]["z"])), 0.1,
							"%s/%d 侧 %d 相邻 z 不同（%.2f / %.2f）" % [tier, seed_v, sd,
								float(bs[i]["z"]), float(bs[i - 1]["z"])])
			# 同 plot 组共享进深（相邻楼结组时进深逐位相同）
			for g: String in groups:
				var ds: Array = groups[g]
				for k in range(1, ds.size()):
					_runner.assert_approx(float(ds[k]), float(ds[0]), 0.001,
							"%s/%d plot 组 %s 共享进深（%.2f / %.2f）" % [tier, seed_v, g,
								float(ds[k]), float(ds[0])])
