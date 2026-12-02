extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 摆街域组件（hd2d_street_placer）纯计算段。
##
## 摆街的"什么卡摆在哪"求解逻辑是纯函数，宿主门面 w 用 duck 替身注入即可驱动
## （不入树、不装配 3D 世界、零渲染——投影/关节图集/小地图已有套件，不重复）：
##   1. _gaps 占用区间补集（排序归并 + 0.5 格以下碎缝过滤）
##   2. _median 层基线采样（空表/奇数/偶数上中位）
##   3. _resolve_front_row 整格吸附 + 画面宽推挤（重叠不可能发生不变量）
##   4. 卡元数据缺失兜底（画面宽 <1 → 8.0）
##   5. _pick_card 顺位旋转取第一张放得下的卡（全放不下返回空串）
##   6. hd2d_gap_fill 露空补位：目标看前层墙体露空、落位看本层画面槽（漏天
##      修复点），近邻露空不再被跳过，补件不压本层已有卡，不留可看穿的余隙

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const StreetPlacer := preload("res://modules/hd2d/scripts/placer/hd2d_street_placer.gd")
const GapFill := preload("res://modules/hd2d/scripts/placer/hd2d_gap_fill.gd")
const BackdropLayout := preload("res://modules/hd2d/scripts/placer/hd2d_backdrop_layout.gd")

var _runner: TestRunner


## 卡画面宽表替身：键→格宽；查不到的卡返回 0.0（驱动 placer 缺失兜底分支）
class FakeCards:
	var widths := {}
	func _cw(card: String) -> float:
		return float(widths.get(card, 0.0))


## 宿主门面替身（placer.w 声明为 Node3D，替身必须同基类）
class FakeWorld extends Node3D:
	var cards := FakeCards.new()


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("摆街: _gaps 占用区间补集", _test_gaps)
	_runner.add_test("摆街: _median 层基线采样", _test_median)
	_runner.add_test("摆街: _resolve_front_row 整格吸附与推挤不变量", _test_resolve_front_row)
	_runner.add_test("摆街: 卡宽缺失兜底 8.0", _test_missing_card_fallback)
	_runner.add_test("摆街: _pick_card 顺位取卡与放不下回退", _test_pick_card)
	_runner.add_test("摆街: 露空补位规划（墙体账 × 画面槽）", _test_plan_gap_fill)
	_runner.add_test("摆街: 墙前留白（整卡宽度不得压墙）", _test_wall_clearance)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 建一个挂好替身门面的 placer（FakeWorld 登记 fixture，用例结束自动释放）
func _make_placer(widths: Dictionary) -> StreetPlacer:
	var p: StreetPlacer = StreetPlacer.new()
	var fw := FakeWorld.new()
	fw.cards.widths = widths
	p.w = _runner.track_node(fw)
	return p


# ── 用例 ────────────────────────────────────────────────────

## 用例 1：[x0,x1] 占用的补集 = 背景「缝」账本（bg2/bg3 吸缝插楼的数据源）
func _test_gaps() -> void:
	var p := _make_placer({})
	# 空占用 → 整段都是缝
	_runner.assert_equal(p._gaps([], -10.0, 10.0), [[-10.0, 10.0]], "无占用 → 整段为缝")
	# 中段占用 → 左右两缝
	_runner.assert_equal(p._gaps([[-2.0, 2.0]], -10.0, 10.0),
			[[-10.0, -2.0], [2.0, 10.0]], "中段占用 → 左右两缝")
	# 乱序 + 重叠占用先归并再取补（不产生碎缝）
	_runner.assert_equal(p._gaps([[5.0, 8.0], [0.0, 6.0]], -10.0, 10.0),
			[[-10.0, 0.0], [8.0, 10.0]], "乱序重叠占用应归并")
	# < 0.5 格的碎缝不算缝（过滤阈值）
	_runner.assert_equal(p._gaps([[0.0, 10.0], [10.2, 20.0]], 0.0, 20.0),
			[], "0.2 格碎缝应被过滤")
	# 占用贴左缘：不留 0 宽假缝
	_runner.assert_equal(p._gaps([[0.0, 5.0]], 0.0, 10.0),
			[[5.0, 10.0]], "贴缘占用不留 0 宽缝")


## 用例 2：层基线取中位数（bg 层结束写 w._bg_base_z 的采样口径）
func _test_median() -> void:
	var p := _make_placer({})
	_runner.assert_approx(p._median([]), 0.0, 0.0001, "空表应返回 0")
	_runner.assert_approx(p._median([3.0, 1.0, 2.0]), 2.0, 0.0001, "奇数个应取排序中位")
	_runner.assert_approx(p._median([1.0, 2.0, 3.0, 4.0]), 3.0, 0.0001, "偶数个应取上中位（size/2）")


## 用例 3：摆位求解器不变量——意图锚点只是「想要的位置」：
##   输出 x 一律整格（中心吸附 + 左→右整格步进），相邻卡画面区间不重叠
##   且保底间隙 ≥ 0.6 格（整格步进兑现为 ≥1）。
func _test_resolve_front_row() -> void:
	var p := _make_placer({"house_w8": 9.0, "cottage_w6": 9.1})
	var out: Array = p._resolve_front_row([
		{"card": "house_w8", "x": 10.4, "z": 0.7, "door": true},
		{"card": "cottage_w6", "x": 11.0, "z": 2.4},
	])
	_runner.assert_equal(out.size(), 2, "输出应与意图一一对应")
	var x0: float = float(out[0]["x"])
	var x1: float = float(out[1]["x"])
	# 第一栋：10.4 吸附整格 → 10.0（首位不受推挤）
	_runner.assert_equal(x0, 10.0, "首位应中心吸附整格")
	# 第二栋：意图 11 距前栋右缘(14.5)过近，推挤到「右缘 + 0.6 缝 + 半宽 4.55」
	# = 19.65 的上整格 → 20.0
	_runner.assert_equal(x1, 20.0, "重叠意图应推挤到不重叠的整格")
	# 不变量：画面区间不重叠 + 间隙 ≥ 0.6
	var gap: float = (x1 - 9.1 * 0.5) - (x0 + 9.0 * 0.5)
	_runner.assert_true(gap >= 0.6, "推挤后保底间隙应 ≥ 0.6（实测 %s）" % gap)
	# z / door 契约透传（缺省 door=false、z=0.6）
	_runner.assert_equal(bool(out[0]["door"]), true, "door 应透传")
	_runner.assert_approx(float(out[0]["z"]), 0.7, 0.0001, "z 应透传")
	_runner.assert_equal(bool(out[1]["door"]), false, "缺省 door 应为 false")
	_runner.assert_approx(float(out[1]["z"]), 2.4, 0.0001, "z 应透传")


## 用例 4：卡元数据缺失（画面宽 <1）兜底 8.0——摆位求解不因缺卡数据而崩/漂
func _test_missing_card_fallback() -> void:
	# ghost 不在卡宽表 → cw 取兜底 8.0（半宽 4）：第二栋推挤落点 9+0.6+4=13.6 → 14
	var p := _make_placer({})
	var out: Array = p._resolve_front_row([
		{"card": "ghost_a", "x": 5.0},
		{"card": "ghost_b", "x": 6.0},
	])
	_runner.assert_equal(float(out[0]["x"]), 5.0, "首位缺失兜底应照常整格吸附")
	_runner.assert_equal(float(out[1]["x"]), 14.0, "缺失卡宽应按兜底 8.0 推挤（13.6 上整格）")


## 用例 5：背景取卡——从 ci 起顺位找第一张画面宽 ≤ room 的卡；
## 全放不下返回空串（调用方补洞兜底）；元数据缺失的卡直接可用
func _test_pick_card() -> void:
	var p := _make_placer({"a": 5.0, "b": 12.0, "c": 7.0})
	_runner.assert_equal(p._pick_card(["a", "b", "c"], 0, 6.0), "a", "首张放得下即取")
	_runner.assert_equal(p._pick_card(["b", "a"], 0, 6.0), "a", "过宽卡应跳过取下一张")
	_runner.assert_equal(p._pick_card(["b"], 0, 6.0), "", "全放不下应返回空串")
	_runner.assert_equal(p._pick_card(["a", "b", "c"], 1, 20.0), "b", "ci 应顺位旋转起点")
	_runner.assert_equal(p._pick_card(["zz"], 0, 20.0), "zz", "元数据缺失的卡应直接可用")


## 用例 6：露空补位规划（漏天修复的回归锁）。候选池替身 =
## [卡名, 画面宽, 墙宽, 画面高]，按序全量返回；card_info 照 [画面宽, 墙宽, 画面高]
## 回。库里最窄卡的画面宽就是 9.1 格，而后层露空多为 1~3 格——只认"居中放得下"
## 的旧口径会把这些窄缝整段跳过。
func _test_plan_gap_fill() -> void:
	var p := _make_placer({})
	var pool: Array = [["wide", 16.0, 12.0, 13.0], ["narrow", 9.1, 7.0, 10.0],
		["eaved", 14.0, 6.0, 25.0]]
	var candidates := func(_x: float) -> Array:
		return pool.map(func(e: Array) -> String: return str(e[0]))
	var card_info := func(c: String) -> Array:
		for e: Array in pool:
			if str(e[0]) == c:
				return [float(e[1]), float(e[2]), float(e[3])]
		return [8.0, 8.0]
	var covers := func(f: Dictionary, c: float) -> bool:
		return float(f["w0"]) <= c and c <= float(f["w1"])
	var wide_open: Array = [[-100.0, 200.0]]   # 敞槽须罩住下面全部用例的露空

	# 檐口高度两轮选卡：露空带"邻楼高 20" → 先只在檐口 ≥ 20 − SKY_SLIT_TOL 的候选
	# 里选（eaved 25）；不带邻楼高照候选序取 wide
	var tall: Array = GapFill.plan_gap_fill([[10.0, 12.0, 20.0]], wide_open, candidates,
			card_info)
	_runner.assert_equal(str(tall[0]["card"]), "eaved", "邻楼高 20：取檐口够高的卡，缝上方不留天缝")
	var flat: Array = GapFill.plan_gap_fill([[10.0, 12.0]], wide_open, candidates, card_info)
	_runner.assert_equal(str(flat[0]["card"]), "wide", "不带邻楼高：照候选序取卡")
	# 没有任何候选檐口够高 → 放开高度限制（够不到也补，总比漏天好）
	var none_tall: Array = GapFill.plan_gap_fill([[10.0, 12.0, 60.0]], wide_open, candidates,
			card_info)
	_runner.assert_equal(str(none_tall[0]["card"]), "wide", "无够高的候选：放开高度限制")

	# 墙体账本 → 露空处 + 两侧邻楼较高者的画面高
	var wg: Array = GapFill.wall_gaps([[0.0, 10.0, 12.0], [14.0, 24.0, 20.0]], -100.0, 100.0)
	_runner.assert_equal(wg.size(), 3, "两段墙体 → 首/中/尾三条露空")
	_runner.assert_equal([float(wg[1][0]), float(wg[1][1])], [10.0, 14.0], "中段露空 = 两墙之间")
	_runner.assert_equal(float(wg[1][2]), 20.0, "露空的邻楼高取两侧较高者")

	# 单条露空 + 敞槽：候选序第一张，墙体贴露空中心（此处两侧对称 = 居中）
	var one: Array = GapFill.plan_gap_fill([[10.0, 12.0]], wide_open, candidates, card_info)
	_runner.assert_equal(one.size(), 1, "单条露空出一枚补件")
	_runner.assert_approx(float(one[0]["x"]), 11.0, 0.0001, "敞槽内补件居露空中心")
	_runner.assert_approx(float(one[0]["x1"]), 19.0, 0.0001, "画面右缘 = 中心 + 半宽")
	_runner.assert_approx(float(one[0]["w1"]), 17.0, 0.0001, "墙体右缘 = 中心 + 半墙宽（不含出檐）")

	# 近邻露空：中心离前一枚补件画面右缘仅 2 格（旧口径 room=1，最窄卡也放不下，
	# 整段跳过 = 漏天）→ 换一张画面挤得进去、墙体仍盖住中心的卡贴着放
	var two: Array = GapFill.plan_gap_fill([[10.0, 12.0], [20.0, 22.0]], wide_open, candidates,
			card_info)
	_runner.assert_equal(two.size(), 2, "近邻露空不再被跳过")
	_runner.assert_approx(float(two[1]["x0"]), 19.0 + GapFill.FILL_TUCK, 0.0001,
		"贴前一枚：画面左缘 = 前一枚右缘 + FILL_TUCK")
	_runner.assert_true(covers.call(two[1], 21.0), "补件的墙体盖住露空中心")
	_runner.assert_equal(str(two[1]["card"]), "narrow",
		"取墙体压住露空最多的卡（wide 的出檐把墙推到露空右侧，压不到）")

	# 前一枚补件的墙体已盖住后面的露空 → 不重复插
	var cov: Array = GapFill.plan_gap_fill([[10.0, 12.0], [13.0, 15.0]], wide_open, candidates,
			card_info)
	_runner.assert_equal(cov.size(), 1, "已盖住的露空不重复插楼")

	# 槽壁约束：本层已有卡占着画面 [0,10] 与 [30,60]，补件画面必须整段落进槽
	# [10,30]——wide 画面 16 挤得进，但位置被槽壁夹住（不再居露空中心）
	var slotted: Array = GapFill.plan_gap_fill([[20.0, 24.0]], [[10.0, 30.0]], candidates, card_info)
	_runner.assert_equal(slotted.size(), 1, "槽内放得下就补")
	_runner.assert_true(float(slotted[0]["x0"]) >= 10.0 + GapFill.FILL_TUCK - 0.0001
			and float(slotted[0]["x1"]) <= 30.0 - GapFill.FILL_TUCK + 0.0001,
		"补件画面整段落在槽内（不压本层已有卡）")
	_runner.assert_true(covers.call(slotted[0], 22.0), "被槽壁夹位后墙体仍盖住露空中心")

	# 露空整段落在本层已有卡的画面后面（檐下）→ 槽内无露空可补，本层不放
	var hidden: Array = GapFill.plan_gap_fill([[20.0, 26.0]], [[0.0, 19.0], [27.0, 80.0]],
			candidates, card_info)
	_runner.assert_equal(hidden.size(), 0, "露空在本层已有卡画面后 → 留给后层")

	# 槽比最窄卡还窄 → 放不下任何卡，不硬放
	var tight: Array = GapFill.plan_gap_fill([[12.0, 15.0]], [[10.0, 18.0]], candidates, card_info)
	_runner.assert_equal(tight.size(), 0, "槽内放不下任何卡时不放")

	# 不足 1 格的露空不补
	_runner.assert_equal(GapFill.plan_gap_fill([[10.0, 10.8]], wide_open, candidates,
			card_info).size(), 0, "不足 1 格的露空不补")

	# 不变量：露空密布（间距 11 格）+ 敞槽时——
	#   ① 补件画面两两不重叠（间隔 ≥ FILL_TUCK）；
	#   ② 每条露空内"既无墙体、又无画面遮挡"的连续段 < 1 格（≥1 格 = 缝里剩一条
	#      能看穿到天的余隙）。压在前一枚补件檐下（画面内、墙体外的段本层放不进
	#      任何卡，由后层按墙体账接着补——不算违例）。
	var gaps: Array = []
	for i in 14:
		gaps.append([float(i) * 11.0, float(i) * 11.0 + 2.5])
	var many: Array = GapFill.plan_gap_fill(gaps, wide_open, candidates, card_info)
	var ok_gap := true
	var ok_see := true
	for i in range(1, many.size()):
		if float(many[i]["x0"]) - float(many[i - 1]["x1"]) < GapFill.FILL_TUCK - 0.0001:
			ok_gap = false
	for g: Array in gaps:
		# 遮挡账 = 本层补件的墙体 ∪ 画面区间；露空内的无遮挡段用区间补集求（不采样
		# ——逐 0.1 格采样在区间边界上会因浮点累加多计一点）
		var cover: Array = []
		for f: Dictionary in many:
			cover.append([float(f["x0"]), float(f["x1"])])
			cover.append([float(f["w0"]), float(f["w1"])])
		for open: Array in p._gaps(cover, float(g[0]), float(g[1])):
			# _gaps 的补集右端落在下一遮挡区的左缘、不夹到 hi——此处只量露空内的部分
			var open_w: float = minf(float(open[1]), float(g[1])) - float(open[0])
			if open_w >= GapFill.MIN_EXPOSED - 0.0001:
				ok_see = false
	_runner.assert_true(ok_gap, "同层补件画面零重叠（间隔 ≥ FILL_TUCK）")
	_runner.assert_true(ok_see, "露空内无遮挡连续段 < 1 格（不留可看穿的余隙）")


## 用例 7：墙前留白——卡宽是**整卡宽度**，卡中心在界内不代表卡缘不进墙。
## 旧口径 _bg_lo/_bg_hi=±93 只夹卡中心，8 格宽卡放在 93 会把卡缘送到 97，
## 与 95 的墙线穿模（创始人 2026-12-02：月余未修的可见问题）。
func _test_wall_clearance() -> void:
	# 城内：完整画面必须停在墙内侧面 − 2.2 格留白（95 − 1.4 − 2.2 = 91.4）
	_runner.assert_true(BackdropLayout.card_clears_wall(95.0, 2.8, 87.0, 8.0),
			"门楼卡 87±4 = 83..91：留 0.4 格，合法")
	_runner.assert_true(not BackdropLayout.card_clears_wall(95.0, 2.8, 87.5, 8.0),
			"87.5±4 = 83.5..91.5：越过留白线，应判压墙")
	_runner.assert_true(not BackdropLayout.card_clears_wall(95.0, 2.8, 93.0, 8.0),
			"旧口径卡心 93 + 半宽 4 = 97：伸进墙里，应判压墙（回归锁）")
	# 只禁跨墙/压墙；整体在城外的孤屋（cottage 等）允许
	_runner.assert_true(BackdropLayout.card_misses_wall(95.0, 2.8, -102.0, 6.0),
			"墙外孤屋 −105..−99：整体在城外侧，合法")
	_runner.assert_true(BackdropLayout.card_misses_wall(95.0, 2.8, 0.0, 8.0),
			"街心卡不碰墙")
	_runner.assert_true(not BackdropLayout.card_misses_wall(95.0, 2.8, 95.0, 8.0),
			"卡心压在墙线上，应判压墙")
	_runner.assert_true(not BackdropLayout.card_misses_wall(95.0, 2.8, 92.0, 8.0),
			"88..96 与墙前留白带 91.4..98.6 相交，应判压墙")
