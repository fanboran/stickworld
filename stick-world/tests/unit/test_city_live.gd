extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：玩家主街读经济清单（CityGen.generate_from_city / 卡族反查 / 街景运行时重建）。
##
## 主街＝聚落经济清单的投影（《建筑规制与模块化拼接》19 §九：楼是建出来的）。覆盖四件
## 「改了会静默出错」的事：
##   ① 确定性：同清单同种子两次生成逐字段相同；同一座楼每次反查同一张卡；
##   ② 增量稳定：清单往外多一栋，原有各栋的卡与位置不变，新楼落在外侧、贴着排；
##      去掉外侧一栋，街缩短且剩下的楼不挪；
##   ③ 契约：空清单 → 街宽只有墙留边（不设目标街宽）、无楼无街具；行政厅钉街心；
##      两翼按清单序由内向外**首尾相接**（间距恒 MIN_GAP，侧院不参与 x）；
##   ④ 覆盖：全部经济建筑类型都落到已烘卡，走兜底表的恰是正查落不到卡的那几个；
##   ⑤ 地块：同街前排进深 ≥2 档 / 退线 z ≥3 个不同值 / 门口路缘开口 / 侧院写在数据里；
##   ⑥ 运行期重建：relayout 连续 10 次场景树节点数不增长，清场只清布局立的节点。
## 街景世界（hd2d_world）在本套件里真建（headless：_ready 同步搭完，不等出图帧）。
## 依赖用 const preload，不依赖 class_name 全局注册（headless 下不可靠）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")
const StreetDress := preload("res://modules/world/scripts/map/city_gen_dress.gd")
const StreetPlot := preload("res://modules/world/scripts/map/city_gen_plot.gd")
const StreetSlots := preload("res://modules/world/scripts/map/city_gen_slots.gd")
const StreetProps := preload("res://modules/world/scripts/map/city_gen_props.gd")
const EconomyDB := preload("res://modules/economy/scripts/economy_db.gd")
const HD2D_WORLD := preload("res://modules/hd2d/api.gd").WORLD_SCENE

## 街心的厅（经济预置：市政厅一座；厅不在清单两翼里，单列）
const HALL := {"type": "town_hall", "instance_id": "b001", "storeys": 1}
const SEED := 20261127

var _runner: TestRunner
var _props: Dictionary = {}


func _ready() -> void:
	_runner = TestRunner.new()
	_props = CityGen.prop_names()
	_runner.add_test("确定性: 同清单同种子两次生成逐字段相同", _test_determinism)
	_runner.add_test("增量稳定: 清单多一栋，原有各栋的卡与位置不变", _test_incremental)
	_runner.add_test("涌现: 删一栋街缩短，剩下的楼不挪", _test_remove_shortens)
	_runner.add_test("契约: 空清单 → 街宽只有墙留边、无楼无街具", _test_empty)
	_runner.add_test("契约: 行政厅钉街心，两翼首尾相接由内向外排", _test_hall_and_wings)
	_runner.add_test("覆盖: 全部经济建筑类型落到已烘卡，兜底表不多不少", _test_card_coverage)
	_runner.add_test("成街: 同型连排不撞卡（邻楼回避）", _test_adjacent_distinct)
	_runner.add_test("楼脚杂物: 仓储/生产带每栋一件，加楼不挪已有杂物", _test_plat_clutter)
	_runner.add_test("街具: 插槽容量 + AABB 零穿模 + 门廊走廊为空", _test_slots_corridors)
	_runner.add_test("街具增量: 加楼不挪已有街具（街口件除外）", _test_props_incremental)
	_runner.add_test("地块: 主街进深/退线/侧院/路缘开口", _test_front_plots)
	_runner.add_test("重建: relayout 连续 10 次节点数不增长，清场不伤外部节点", _test_relayout_nodes)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── 夹具 ────────────────────────────────

## 一翼的清单条目：{type, instance_id, storeys}，下标 0 离街心最近
static func _wing(types: Array, first_id: int, storeys: int = 1) -> Array:
	var out: Array = []
	for i in types.size():
		out.append({"type": str(types[i]), "instance_id": "b%03d" % (first_id + i), "storeys": storeys})
	return out


func _gen(left: Array, right: Array, hall: Dictionary = HALL, seed_v: int = SEED) -> Dictionary:
	return CityGen.generate_from_city(left, right, seed_v, _props, hall, "townlet")


## plan 前排：instance_id → 条目（含卡 / x / cells / def）
static func _front(plan: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for b: Variant in plan["buildings"]:
		if int(b.get("row", 0)) == 0:
			out[str(b.get("instance_id", ""))] = b
	return out


## 递归节点数（不含 owned 过滤：运行时建的节点没有 owner）；skip 及其子树不计
static func _count(n: Node, skip: Node = null) -> int:
	if n == skip:
		return 0
	var c := 1
	for ch: Node in n.get_children():
		c += _count(ch, skip)
	return c


## 节点的「类名路径」清单：自动名（@Node3D@12）归一成类名，显式名照用——两个世界实例的
## 自动名各带各的 instance_id，按名逐条对不上，按「谁挂在谁下面、是什么」才对得上
static func _shapes(n: Node, base: String, out: Array, skip: Node = null) -> void:
	for ch: Node in n.get_children():
		if ch == skip:
			continue
		var nm := str(ch.name)
		if nm.begins_with("@"):
			nm = ch.get_class()
		var p := "%s/%s:%s" % [base, nm, ch.get_class()]
		out.append(p)
		_shapes(ch, p, out, skip)


## 两份类名路径清单的差集（多重集）：a 少的记 "-…"，a 多的记 "+…"
static func _shape_diff(a: Array, b: Array) -> Array:
	var ca: Dictionary = {}
	for p: String in a:
		ca[p] = int(ca.get(p, 0)) + 1
	for p: String in b:
		ca[p] = int(ca.get(p, 0)) - 1
	var out: Array = []
	for p: Variant in ca:
		if int(ca[p]) != 0:
			out.append("%s%s ×%d" % ["+" if int(ca[p]) > 0 else "-", p, absi(int(ca[p]))])
	out.sort()
	return out


# ─────────────────────────────── 用例 ────────────────────────────────

func _test_determinism() -> void:
	var left := _wing(["house", "smithy"], 10)
	var right := _wing(["warehouse", "house", "sawmill"], 20)
	var left_snap := var_to_str(left)
	var right_snap := var_to_str(right)
	for seed_v: int in [7, SEED]:
		var a := _gen(left, right, HALL, seed_v)
		var b := _gen(_wing(["house", "smithy"], 10), _wing(["warehouse", "house", "sawmill"], 20), HALL, seed_v)
		_runner.assert_equal(var_to_str(a), var_to_str(b), "seed=%d 两次生成逐字段相同" % seed_v)
	_runner.assert_equal(var_to_str(left), left_snap, "生成不改写入参（左翼）")
	_runner.assert_equal(var_to_str(right), right_snap, "生成不改写入参（右翼）")
	# 同一座楼每次反查同一张卡：层数相同 → 卡相同；层数变了 → 候选换更高的卡
	var widths: Dictionary = CityGen.card_widths()
	var meta: Dictionary = CityGen.card_meta()
	var c1 := Cards.card_for_runtime("house", "b042", 2, [], widths, meta)
	for i in 12:
		_runner.assert_equal(Cards.card_for_runtime("house", "b042", 2, [], widths, meta), c1,
			"同一座楼第 %d 次反查同一张卡" % i)
	_runner.assert_true(widths.has(c1), "反查到的卡已烘")
	var c3 := Cards.card_for_runtime("house", "b042", 3, [], widths, meta)
	_runner.assert_true(int(Cards.attrs(c3, meta.get(c3, {}))["floors"]) > int(Cards.attrs(c1, meta.get(c1, {}))["floors"]),
		"加层后换成层数更高的卡（%s → %s）" % [c1, c3])


func _test_incremental() -> void:
	var left_a := _wing(["house", "sawmill"], 10)
	var right_a := _wing(["warehouse", "house"], 20)
	var left_b := left_a + _wing(["smithy"], 30)
	var right_b := right_a + _wing(["barracks", "alchemy"], 40)
	var a := _gen(left_a, right_a)
	var b := _gen(left_b, right_b)
	var fa := _front(a)
	var fb := _front(b)
	_runner.assert_equal(fa.size(), 5, "加楼前前排 5 栋（厅 + 左 2 + 右 2）")
	_runner.assert_equal(fb.size(), 8, "加楼后前排 8 栋——每一栋真实建筑都上街，不舍弃")
	for iid: String in fa:
		_runner.assert_true(fb.has(iid), "原有楼 %s 仍在街上" % iid)
		if fb.has(iid):
			_runner.assert_equal(str(fb[iid]["card"]), str(fa[iid]["card"]), "原有楼 %s 的卡不变" % iid)
			_runner.assert_approx(float(fb[iid]["x"]), float(fa[iid]["x"]), 0.0001,
				"原有楼 %s 的位置不变" % iid)
			# 地块参数也随楼钉死：加楼只动外侧 → 已有楼进深/退线/路缘开口逐项不变
			for k: String in ["depth_m", "depth", "setback", "curb_w", "spur", "z"]:
				_runner.assert_approx(float(fb[iid].get(k, 0.0)), float(fa[iid].get(k, 0.0)),
					0.0001, "原有楼 %s 的 %s 不变（%s → %s）" % [iid, k,
						str(fa[iid].get(k)), str(fb[iid].get(k))])
			for k: String in ["curb_cut", "plot_group", "plot_rank", "plot_side"]:
				_runner.assert_equal(fb[iid].get(k), fa[iid].get(k),
					"原有楼 %s 的 %s 不变（%s → %s）" % [iid, k,
						str(fa[iid].get(k)), str(fb[iid].get(k))])
	_runner.assert_true(float(b["width_cells"]) >= float(a["width_cells"]), "加楼街宽不减")
	# 新楼落在本翼原最外一楼的外侧
	var right_edge := float(fa["b021"]["x"]) + float(fa["b021"]["cells"]) * 0.5
	_runner.assert_gt(float(fb["b040"]["x"]) - float(fb["b040"]["cells"]) * 0.5, right_edge - 0.0001,
		"新楼 b040 落在原最外一楼 b021 的外侧")
	_runner.assert_true(float(fb["b040"]["x"]) - float(fb["b040"]["cells"]) * 0.5 - right_edge < 3.0,
		"新楼贴着往外长（间隙 < 3 格，不留随机空档）")


## 涌现（不变量 #1）：街长跟着建筑数走——去掉一栋，街缩短；剩下的楼卡与位置不变。
## 右侧清单由外向内删（删最外一栋），左翼不动 → 右翼仍是最长翼，墙宽必须回缩。
func _test_remove_shortens() -> void:
	var left := _wing(["house", "sawmill"], 10)
	var right_full := _wing(["warehouse", "house", "barracks", "alchemy"], 20)
	var right_cut: Array = right_full.slice(0, 3)
	var full := _gen(left, right_full)
	var cut := _gen(left, right_cut)
	var ff := _front(full)
	var fc := _front(cut)
	_runner.assert_equal(ff.size(), 7, "满清单前排 7 栋（厅 + 左 2 + 右 4）")
	_runner.assert_equal(fc.size(), 6, "去掉一栋后前排 6 栋")
	_runner.assert_lt(float(cut["width_cells"]), float(full["width_cells"]),
		"去掉最外一栋后街宽回缩（%d < %d）" % [int(cut["width_cells"]), int(full["width_cells"])])
	var removed := str(right_full[3]["instance_id"])
	_runner.assert_false(fc.has(removed), "被删的楼不在街上")
	for iid: String in fc:
		_runner.assert_equal(str(fc[iid]["card"]), str(ff[iid]["card"]), "剩下的楼 %s 卡不变" % iid)
		_runner.assert_approx(float(fc[iid]["x"]), float(ff[iid]["x"]), 0.0001,
			"剩下的楼 %s 位置不变" % iid)


func _test_empty() -> void:
	var plan := CityGen.generate_from_city([], [], SEED, _props)
	_runner.assert_equal(int(plan["width_cells"]), int(StreetLayout.WALL_MARGIN * 2.0),
		"空清单街宽只有墙留边（不设目标街宽）")
	_runner.assert_equal((plan["buildings"] as Array).size(), 0, "空清单无楼（无背景剪影）")
	_runner.assert_equal((plan["props"] as Array).size(), 0, "空清单无街具")
	# 只有厅、两翼皆空：街宽由厅 + 墙留边推出，没有 112 格之类的目标街宽
	var hall_only := _gen([], [])
	var hall_w := float(CityGen.card_widths().get(str(_front(hall_only)["b001"]["card"]), 12.0))
	_runner.assert_equal(int(hall_only["width_cells"]),
		int(ceilf((hall_w * 0.5 + StreetLayout.WALL_MARGIN) * 2.0)), "只有厅时街宽 = 厅宽 + 墙留边")
	_runner.assert_lt(int(hall_only["width_cells"]), 60, "只有厅的街短（不撑到名义街宽）")
	_runner.assert_equal(_front(hall_only).size(), 1, "只有厅时前排就厅一栋")


func _test_hall_and_wings() -> void:
	var left := _wing(["house", "smithy", "sawmill"], 10)
	var right := _wing(["warehouse", "house", "barracks"], 20)
	var plan := _gen(left, right)
	var front := _front(plan)
	_runner.assert_true(front.has("b001"), "厅在街上")
	_runner.assert_approx(float(front["b001"]["x"]), 0.0, 0.0001, "行政厅钉在街心 x=0")
	_runner.assert_equal(str(front["b001"]["zone"]) if front["b001"].has("zone") else "core", "core",
		"行政厅归核心分区")
	# 左翼：全部 x<0，按清单序 |x| 递增（下标 0 离街心最近）；右翼镜像。
	# 首尾相接：相邻楼间距恰为 MIN_GAP（侧院不参与 x），没有随机开间 / 空档。
	for wing: Array in [[-1.0, left], [1.0, right]]:
		# 上一栋（第一栋的内侧邻楼 = 厅）的外沿到街心的距离
		var prev := float(front["b001"]["cells"]) * 0.5
		for i in (wing[1] as Array).size():
			var e: Dictionary = wing[1][i]
			var b: Dictionary = front[str(e["instance_id"])]
			var x := float(b["x"])
			_runner.assert_true(x * float(wing[0]) > 0.0, "%s 落在自己的翼侧" % str(e["instance_id"]))
			var inner := absf(x) - float(b["cells"]) * 0.5
			_runner.assert_approx(inner - prev, StreetLayout.MIN_GAP, 0.03,
				"%s 与内侧邻楼间距 = MIN_GAP（实 %.3f）" % [str(e["instance_id"]), inner - prev])
			prev = absf(x) + float(b["cells"]) * 0.5
	# 街宽：墙线在两侧触达较大者之外再留墙留边，且不小于下限
	var half := float(plan["width_cells"]) * 0.5
	for b: Dictionary in front.values():
		_runner.assert_true(absf(float(b["x"])) + float(b["cells"]) * 0.5 + StreetLayout.WALL_MARGIN <= half + 0.001,
			"%s 没被截在墙外" % str(b.get("instance_id", "")))
	# 经济身份回填到前排条目（物化 / 对账用）
	_runner.assert_equal(str(front["b010"]["econ_type"]), "house", "前排条目带经济类型")
	_runner.assert_equal(int(front["b010"]["storeys"]), 1, "前排条目带层数")
	# 中心广场：厅在街心 → 广场跨街心；该段楼后退但 x 仍首尾相接（上一条已逐栋核过）
	var plaza: Dictionary = plan.get("plaza", {})
	_runner.assert_false(plaza.is_empty(), "主街街心段有广场")
	if not plaza.is_empty():
		_runner.assert_true(float(plaza["x0"]) < 0.0 and float(plaza["x1"]) > 0.0,
			"广场跨街心（%.1f~%.1f）" % [float(plaza["x0"]), float(plaza["x1"])])
		var n_plaza := 0
		for b: Dictionary in front.values():
			if bool(b.get("plaza", false)):
				n_plaza += 1
				_runner.assert_true(float(b.get("setback", 0.0)) >= StreetLayout.PLAZA_SETBACK - 0.01,
					"广场段 %s 后退（setback %.2f）" % [str(b.get("instance_id", "")),
						float(b.get("setback", 0.0))])
		_runner.assert_gt(n_plaza, 0, "广场段至少一栋楼")


func _test_card_coverage() -> void:
	var widths: Dictionary = CityGen.card_widths()
	var meta: Dictionary = CityGen.card_meta()
	var all: Variant = EconomyDB.all_buildings()
	var defs: Array = all.values() if all is Dictionary else all
	_runner.assert_gt(defs.size(), 0, "经济建筑定义表非空")
	var fallback_types: Array = []
	for def: Variant in defs:
		var t := str((def as Dictionary)["id"])
		for fl: int in [1, 2, 3]:
			var c := Cards.card_for_runtime(t, "b003", fl, [], widths, meta)
			_runner.assert_true(widths.has(c), "%s %d 层落到的卡已烘（实「%s」）" % [t, fl, c])
		if Cards.runtime_uses_fallback(t, widths):
			fallback_types.append(t)
	var table: Array = Cards.RUNTIME_FALLBACK.keys()
	table.sort()
	fallback_types.sort()
	_runner.assert_equal(fallback_types, table, "兜底表的键 = 正查落不到卡的类型（不多不少）")
	for t: String in table:
		for fam: String in Cards.RUNTIME_FALLBACK[t]:
			_runner.assert_false(Cards.family_cards(fam, widths).is_empty(),
				"兜底族 %s（%s）有已烘卡" % [fam, t])
	# 正查落不到卡、兜底表也没有的类型：push_warning（上面那条警告是本例故意触发的）
	# 并退通用件照常出楼——楼不许静默从街上消失
	var plan := _gen([], [{"type": "no_such_type", "instance_id": "x1", "storeys": 1}])
	_runner.assert_equal(_front(plan).size(), 2, "未知类型的楼照样上街")
	_runner.assert_true(widths.has(str(_front(plan)["x1"]["card"])), "未知类型的楼落到一张已烘卡")


func _test_adjacent_distinct() -> void:
	# 同一翼连排四座民居（都不加层）：相邻不得同卡——候选够多时靠邻楼回避，不靠舍弃
	var plan := _gen([], _wing(["house", "house", "house", "house"], 50))
	var row: Array = []
	for b: Variant in plan["buildings"]:
		if int(b.get("row", 0)) == 0 and float(b["x"]) > 0.0:
			row.append(str(b["card"]))
	_runner.assert_equal(row.size(), 4, "四座民居全部上街（不做同卡去重）")
	for i in range(1, row.size()):
		_runner.assert_not_equal(row[i], row[i - 1], "右翼第 %d 栋与内侧邻楼不同卡" % i)


## 地块参数（plot）在主街同一条生成链上：同一份清单 → 进深至少 2 档、退线 z 至少
## 3 个不同值、门口路缘开口存在且浅支路 ≥0.3 米、同 plot 组共享进深；
## 中心广场段（厅前）的楼后退一档，其余楼仍 0~3 格退线。
func _test_front_plots() -> void:
	var left := _wing(["house", "sawmill", "smithy", "warehouse", "house", "barracks"], 10)
	var right := _wing(["warehouse", "house", "smithy", "house", "alchemy", "house"], 30)
	var plan := _gen(left, right)
	var plots: Array = []
	for b: Variant in plan["buildings"]:
		if int(b.get("row", 0)) == 0 and b.has("depth_m"):
			plots.append(b)
	_runner.assert_gt(plots.size(), 7, "主街地块非退化（%d 栋）" % plots.size())
	var zs: Dictionary = {}
	var dbuckets: Dictionary = {}
	var groups: Dictionary = {}
	var cuts := 0
	var sides := {-1: [], 1: [], 0: []}
	for b_v: Dictionary in plots:
		var card := str(b_v["card"])
		(sides[int(b_v.get("plot_side", 0))] as Array).append(b_v)
		var ground := StreetDress.GROUND_DEFS.has(card.rsplit("_w", true, 1)[0])
		if ground:
			_runner.assert_approx(float(b_v["z"]), StreetDress.GROUND_Z, 0.001,
				"%s 路面楼留在路面带" % card)
			_runner.assert_false(bool(b_v["curb_cut"]), "%s 路面楼无路缘开口" % card)
			continue
		zs[snappedf(float(b_v["z"]), 0.01)] = true
		dbuckets[int(roundf(float(b_v["depth_m"]) / 1.5))] = true
		if bool(b_v["curb_cut"]):
			cuts += 1
			_runner.assert_true(float(b_v["curb_w"]) >= float(StreetPlot.CURB_CUT_W[0]) - 0.011,
				"%s 路缘开口宽在档内（实 %.2f）" % [card, float(b_v["curb_w"])])
			_runner.assert_true(float(b_v["spur"]) * StreetPlot.M_PER_CELL >= 0.3 - 0.001,
				"%s 门口浅支路 ≥0.3 米（实 %.2f 米）" % [card,
					float(b_v["spur"]) * StreetPlot.M_PER_CELL])
		var g := str(b_v["plot_group"])
		if not groups.has(g):
			groups[g] = []
		(groups[g] as Array).append(float(b_v["depth_m"]))
	_runner.assert_true(zs.size() >= 3,
		"主街前排 z ≥3 个不同值（实 %d）" % zs.size())
	_runner.assert_true(dbuckets.size() >= 2,
		"主街前排进深 ≥2 档（实 %d）" % dbuckets.size())
	_runner.assert_gt(cuts, 0, "主街门口路缘开口存在")
	# 同侧相邻楼 z 必不同（街面不一条线）
	for sd: int in [-1, 1]:
		var bs: Array = sides[sd]
		bs.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			return int(a.get("plot_rank", 0)) < int(c.get("plot_rank", 0)))
		for i in range(1, bs.size()):
			_runner.assert_gt(absf(float(bs[i]["z"]) - float(bs[i - 1]["z"])), 0.1,
				"侧 %d 相邻地块 z 不同（%.2f / %.2f）" % [sd, float(bs[i]["z"]),
					float(bs[i - 1]["z"])])
	# 同 plot 组共享进深
	for g: String in groups:
		var ds: Array = groups[g]
		for k in range(1, ds.size()):
			_runner.assert_approx(float(ds[k]), float(ds[0]), 0.001,
				"plot 组 %s 共享进深（%.2f / %.2f）" % [g, float(ds[k]), float(ds[0])])


## 街具插槽制（主街同一条生成链）：道具全部落在地块插槽上、每槽 ≤ 容量；
## 实际 AABB 不穿楼、不进「门格 → 路缘」走廊、道具间零重叠。
func _test_slots_corridors() -> void:
	var left := _wing(["house", "sawmill", "smithy", "warehouse", "house", "barracks"], 10)
	var right := _wing(["warehouse", "house", "smithy", "house", "alchemy", "house"], 30)
	var plan := _gen(left, right)
	_assert_props_clean(plan)
	_runner.assert_gt((plan["props"] as Array).size(), 3, "主街街具有产出（%d 件）"
		% (plan["props"] as Array).size())


## 街具增量稳定：清单往外加楼后，原有楼/中心所带的街具（旗帜、灯、楼脚杂物）
## 卡与位置逐点不变；街口件（路标/里程碑/最外端灯）跟街端走，不计入。
func _test_props_incremental() -> void:
	var short := _gen(_wing(["house", "sawmill", "smithy"], 10),
		_wing(["warehouse", "house", "smithy"], 30))
	var full := _gen(_wing(["house", "sawmill", "smithy", "warehouse", "house", "barracks"], 10),
		_wing(["warehouse", "house", "smithy", "house", "alchemy", "house"], 30))
	var before: Dictionary = {}
	for pr_v: Variant in short["props"]:
		var pr: Dictionary = pr_v
		var sid := str(pr.get("slot", ""))
		# 街口件（路标/里程碑）与最外端灯跟街端走，不是「已有楼带的东西」
		if sid == "" or sid.contains("|curb|end") or sid.contains("|curb|gate") 				or str(pr["card"]) in ["signpost", "milestone"]:
			continue
		before[sid] = [str(pr["card"]), float(pr["x"]), float(pr["z"])]
	_runner.assert_gt(before.size(), 2, "加楼前有可比的固定街具（%d 件）" % before.size())
	var after: Dictionary = {}
	for pr_v2: Variant in full["props"]:
		var pr2: Dictionary = pr_v2
		var sid2 := str(pr2.get("slot", ""))
		if sid2 != "":
			after[sid2] = [str(pr2["card"]), float(pr2["x"]), float(pr2["z"])]
	for sid3: String in before:
		_runner.assert_true(after.has(sid3), "加楼后插槽 %s 的街具仍在" % sid3)
		if after.has(sid3):
			_runner.assert_equal(after[sid3], before[sid3],
				"加楼不挪已有街具: %s（%s）" % [sid3, str(before[sid3])])


## 一份主街 plan 的街具体检：全部带 slot id、不超槽容量、AABB 不穿楼 / 不进
## 门格走廊 / 道具间零重叠（与 city_gen_props 的落位端同一套判据）。
func _assert_props_clean(plan: Dictionary) -> void:
	var props: Array = plan["props"]
	var blds := StreetSlots.from_plan(plan)
	var cors := StreetSlots.corridors(blds)
	var prop_fp: Dictionary = CityGen.prop_footprints()
	_runner.assert_gt(blds.size(), 3, "前排楼非退化")
	_runner.assert_gt(cors.size(), 3, "门格走廊存在")
	var slot_count: Dictionary = {}
	var aabbs: Array = []
	for pr_v: Variant in props:
		var pr: Dictionary = pr_v
		var card := str(pr["card"])
		var sid := str(pr.get("slot", ""))
		_runner.assert_not_equal(sid, "", "街具 %s 带插槽 id" % card)
		_runner.assert_not_equal(StreetSlots.slot_type(sid), "", "街具 %s 插槽类型可读" % card)
		slot_count[sid] = int(slot_count.get(sid, 0)) + 1
		_runner.assert_true(int(slot_count[sid]) <= StreetSlots.slot_cap(
			StreetSlots.slot_type(sid)), "插槽不超容量: %s ×%d" % [sid, int(slot_count[sid])])
		var half := StreetProps.prop_half(card, prop_fp, _props)
		var a := StreetSlots.aabb(float(pr["x"]), float(pr["z"]), half)
		for c_v: Variant in cors:
			_runner.assert_false(StreetSlots.overlap(a, StreetSlots.corridor_aabb(c_v), 0.0),
				"走廊为空: %s@%.1f" % [card, float(pr["x"])])
		for b_v: Variant in blds:
			_runner.assert_false(StreetSlots.facade_hit(float(pr["x"]), float(pr["z"]),
				half.x, b_v), "不穿楼: %s@%.1f" % [card, float(pr["x"])])
		for other: Variant in aabbs:
			_runner.assert_false(StreetSlots.overlap(a, other, 0.0),
				"道具 AABB 零重叠: %s@%.1f" % [card, float(pr["x"])])
		aabbs.append(a)


## 楼脚杂物（C8b / C8b2）：仓储带箱/桶/麻袋堆、生产带草垛/柴堆/料槽——每座楼脚一件。
## 清单与 city_live_shot 的 c_plus_8 档逐条一致（同一座号、同一顺序）；按 x 最近归属把
## 杂物对回各楼（相邻两栋的楼脚件可能落进彼此的粗略半径，最近者才算自己的）。
## 落位分带：台面楼贴楼脚带（z=1.55、plat=true）；路面楼（GROUND_DEFS 的 barn/cottage，
## 楼卡 z=2.4 在台面带之前）的杂物须落到楼卡之前（z = 楼 z + 0.35、plat=false），
## 否则被楼卡挡住。
## 增量稳定：b_plus_3 → c_plus_8 加楼后，已有楼（b002 仓库 / b004 锯木厂）的杂物卡与
## 位置逐点不变。
func _test_plat_clutter() -> void:
	var left_b: Array = [
		{"type": "house", "instance_id": "b003", "storeys": 1},
		{"type": "sawmill", "instance_id": "b004", "storeys": 1},
	]
	var right_b: Array = [{"type": "warehouse", "instance_id": "b002", "storeys": 1},
		{"type": "house", "instance_id": "b005", "storeys": 1}]
	var left_c: Array = left_b + [
		{"type": "lumber_camp", "instance_id": "b006", "storeys": 1},
		{"type": "barracks", "instance_id": "b007", "storeys": 1},
		{"type": "house", "instance_id": "b008", "storeys": 1},
		{"type": "charcoal_kiln", "instance_id": "b009", "storeys": 1},
	]
	var right_c: Array = right_b + [
		{"type": "smithy", "instance_id": "b010", "storeys": 1},
		{"type": "house", "instance_id": "b011", "storeys": 1},
		{"type": "woodshop", "instance_id": "b012", "storeys": 1},
		{"type": "smelter", "instance_id": "b013", "storeys": 1},
	]
	var plan_b := _gen(left_b, right_b)
	var plan_c := _gen(left_c, right_c)
	var at_b := _clutter_at_buildings(plan_b)
	var at_c := _clutter_at_buildings(plan_c)
	_runner.assert_equal(at_b.size(), 2, "b_plus_3 档仓储/生产带 2 栋各得一件楼脚杂物（实 %d）" % at_b.size())
	_runner.assert_true(at_c.size() >= 3, "c_plus_8 档楼脚杂物 ≥ 3 件（实 %d）" % at_c.size())
	_runner.assert_equal(at_c.size(), 4, "c_plus_8 档仓储/生产带 4 栋各得一件（实 %d）" % at_c.size())
	# 卡名归区 + 分带落位：台面楼（ground=false）贴楼脚带；路面楼（GROUND_DEFS 的
	# barn/cottage，楼卡 z=2.4 在台面带之前）的杂物落在楼卡之前，否则被楼卡挡住
	for plan: Dictionary in [plan_b, plan_c]:
		var at := _clutter_at_buildings(plan)
		for iid: String in at:
			var hit: Array = at[iid]
			var zone := str(hit[2])
			_runner.assert_true((StreetDress.PLAT_CLUTTER[zone] as Array).has(str(hit[0])),
				"%s（%s 带）楼脚件 %s 属于本区名单" % [iid, zone, str(hit[0])])
			if bool(hit[4]):
				_runner.assert_false(bool(hit[5]),
					"%s 路面楼的楼脚件不走台面带（实 plat=%s）" % [iid, str(hit[5])])
				_runner.assert_approx(float(hit[6]), float(hit[3]) + 0.35, 0.011,
					"%s 路面楼脚件在楼卡之前（z %.2f = 楼 z %.2f + 0.35）" % [
						iid, float(hit[6]), float(hit[3])])
				_runner.assert_gt(float(hit[6]), float(hit[3]), "%s 路面楼脚件的 z 大于楼卡 z" % iid)
			else:
				_runner.assert_true(bool(hit[5]), "%s 台面楼的楼脚件踩台面（plat=true）" % iid)
				_runner.assert_approx(float(hit[6]), StreetDress.FURNITURE_Z_PLAT, 0.001,
					"%s 台面楼脚件在贴楼脚带（z %.2f）" % [iid, float(hit[6])])
	# 增量稳定：加楼后已有楼的杂物卡与位置逐点不变
	for iid: String in at_b:
		_runner.assert_true(at_c.has(iid), "加楼后 %s 仍有楼脚杂物" % iid)
		if at_c.has(iid):
			_runner.assert_equal(at_c[iid], at_b[iid],
				"%s 的楼脚杂物卡与位置不变（%s）" % [iid, str(at_b[iid])])


## 楼脚杂物归楼：仓储 / 生产带的每栋前排楼 → [卡, x, 分区, 楼 z, ground, plat, 杂物 z]。
## 归属取「|杂物 x − 楼中心| 最近」且不超出该楼半宽 + 楼宽 0.3 + 4 格落位预算的那一栋。
## 带不进筛选条件：台面楼与路面楼的楼脚件带不同（1.55 vs 楼 z+0.35），由用例按楼分带判。
func _clutter_at_buildings(plan: Dictionary) -> Dictionary:
	var names: Dictionary = {}   # 杂物卡 → 所在分区名单
	for zone: String in StreetDress.PLAT_CLUTTER:
		for c: String in StreetDress.PLAT_CLUTTER[zone]:
			names[c] = zone
	var hosts: Array = []   # [iid, x, w, zone, 楼 z, ground]
	for b: Variant in plan["buildings"]:
		if int(b.get("row", 0)) != 0:
			continue
		var card := str(b["card"])
		var zone := Cards.zone_of(Cards.family(card))
		if StreetDress.PLAT_CLUTTER.has(zone):
			hosts.append([str(b.get("instance_id", "")), float(b["x"]), float(b["cells"]), zone,
				float(b.get("z", 0.0)),
				StreetDress.GROUND_DEFS.has(card.rsplit("_w", true, 1)[0])])
	var out: Dictionary = {}
	for pr: Variant in plan["props"]:
		var p: Dictionary = pr
		if not names.has(str(p["card"])):
			continue
		var best_i := -1
		var best_d := INF
		for i in hosts.size():
			var d: float = absf(float(p["x"]) - float(hosts[i][1]))
			if d <= float(hosts[i][2]) * 0.3 + 4.0 + 0.6 and d < best_d:
				best_d = d
				best_i = i
		if best_i < 0:
			continue
		out[str(hosts[best_i][0])] = [str(p["card"]), float(p["x"]), str(hosts[best_i][3]),
			float(hosts[best_i][4]), bool(hosts[best_i][5]), bool(p.get("plat", false)),
			float(p["z"])]
	return out


func _test_relayout_nodes() -> void:
	var plan_a := _gen(_wing(["house"], 10), _wing(["warehouse", "house"], 20))
	var plan_b := _gen(_wing(["house", "sawmill", "smithy"], 10),
			_wing(["warehouse", "house", "barracks", "alchemy", "house"], 20))
	var w: Node3D = HD2D_WORLD.instantiate()
	w.set("layout_data", plan_a)
	add_child(w)
	# 外部节点 / 外部账目哨兵：模拟宿主落的自然物卡与它登记的实心区间——都不归布局管
	var sentinel := Node3D.new()
	sentinel.name = "Nature_probe"
	(w.get_node("Props") as Node).add_child(sentinel)
	var solids: Array = w.get("_prop_solids")
	solids.append([-999.0, -998.0, 0.0, 1.0])
	var cam: Node = w.get("_cam")
	var cam_pos: Vector3 = (cam as Node3D).position
	var chars_root: Node = w.get_node("CharEntities")
	var n_a := _count(w, sentinel)
	var shape_a: Array = []
	_shapes(w, "", shape_a, sentinel)
	for i in 10:
		w.relayout(plan_b if i % 2 == 0 else plan_a)
	_runner.assert_equal(_count(w, sentinel), n_a, "10 次交替重建回到原 plan：节点数与首建相同（零残留）")
	var shape_a2: Array = []
	_shapes(w, "", shape_a2, sentinel)
	_runner.assert_equal(_shape_diff(shape_a, shape_a2).size(), 0,
		"回到原 plan 的场景树与首建逐节点相同（差集 %s）" % str(_shape_diff(shape_a, shape_a2).slice(0, 6)))
	w.relayout(plan_b)
	var n_ab := _count(w, sentinel)
	var shape_ab: Array = []
	_shapes(w, "", shape_ab, sentinel)
	# 对照组：全新世界直接吃同一 plan。建对照时把 w 摘出树——后处理层按组取首个（同树里
	# 已有就不再建），两个世界同树会让对照少两个节点，那是环境层的既有行为，与重建无关
	remove_child(w)
	var w2: Node3D = HD2D_WORLD.instantiate()
	w2.set("layout_data", plan_b)
	add_child(w2)
	var n_b := _count(w2)
	var shape_b: Array = []
	_shapes(w2, "", shape_b)
	w2.free()
	add_child(w)
	_runner.assert_equal(n_ab, n_b, "重建到 plan_b 的节点数 = 全新建 plan_b 的世界")
	var diff: Array = _shape_diff(shape_ab, shape_b)
	_runner.assert_equal(diff.size(), 0, "重建到 plan_b 的场景树与全新世界逐节点相同（差集 %s）"
		% str(diff.slice(0, 6)))
	# 状态跟着新布局走
	_runner.assert_equal(var_to_str(w.get("layout_data")), var_to_str(plan_b), "layout_data 换成新 plan")
	_runner.assert_approx(float(w.call("get_layout_width")), float(plan_b["width_cells"]), 0.001, "街宽跟着新 plan")
	var front_n := _front(plan_b).size()
	_runner.assert_equal((w.call("get_minimap_layout", 24.0) as Dictionary)["buildings"].size(), front_n,
		"小地图平面图随重建刷新到新前排")
	_runner.assert_equal((w.get("_front_occ") as Array).size(), front_n, "前排占用账 = 新前排")
	var cards_root: Node = w.get_node("Cards")
	var seen: Array = []
	for i in front_n:
		var c: Node = cards_root.get_child(i)
		var tag := "%s@%.2f" % [str(c.name), (c as Node3D).position.x]
		_runner.assert_true(str(c.name).begins_with("Card_"), "Cards 根第 %d 个是前排卡（实际 %s / %s / %s）" % [i, str(c.name), c.get_class(), str((c as Node3D).position)])
		_runner.assert_false(seen.has(tag), "前排卡 %s 不重复（无残留重复节点）" % tag)
		seen.append(tag)
	# 清场范围：外部节点与外部账目原样保留；相机与角色容器没动
	_runner.assert_true(is_instance_valid(sentinel) and sentinel.get_parent() == w.get_node("Props"),
		"外部落的自然物卡不被清场")
	_runner.assert_true((w.get("_prop_solids") as Array).has([-999.0, -998.0, 0.0, 1.0]),
		"外部登记的实心区间不被清场")
	_runner.assert_true(w.get("_cam") == cam and (cam as Node3D).position == cam_pos, "相机不动")
	_runner.assert_true(w.get_node("CharEntities") == chars_root, "角色容器不动")
	_runner.assert_equal(w.find_children("CityWalls*", "Node3D", false, false).size(), 1, "城墙只有一份")
	remove_child(w)
	w.free()
