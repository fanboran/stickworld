extends RefCounted
## 城市生成·街道排布域（city_gen 管线第 4~5 段，由 CityGen.generate 编排）。
## 职责：行政居中 → 两侧序列按成街规则排序与定距（规则属主在 city_gen_street.gd：
## 《建筑规制与模块化拼接》19 §八）→ 从街心向两侧排开 → 跨度中点回正 → 整格吸附 +
## 推挤保底 → 城门 → 背景两层随分区锚点落（跨度拉伸 + 行内推挤）。
## 纯静态纯函数：入参状态、出参结果；排布几何口径（MIN_GAP/WALL_MARGIN/GATE_DEF）
## 属主在本文件。

## 空档槽字面量属主在序列规划域（插入端）。街面的开合由成街规则的间距分布给
## （贴墙/窄巷/小院/院场），空档槽不再单出占格——它落在哪两栋楼之间，那对楼的
## 目标间距就以此为下限（创始人：较小概率随机出现、偶尔两格宽的刻意留白）
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetRules := preload("res://modules/world/scripts/map/city_gen_street.gd")
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
## 地块参数（侧院 widening x 间距；进深/退线/路缘开口在组装域消费）
const StreetPlot := preload("res://modules/world/scripts/map/city_gen_plot.gd")

## 相邻两件（画面宽口径）的保底间隙（格）：檐口不相压；「贴墙」落位即取本值
## （成街规则域的 StreetRules.ABUT_GAP 是同一个数，那边算贴建率要用）
const MIN_GAP := StreetRules.ABUT_GAP
const WALL_MARGIN := 3.0
const GATE_DEF := "gatehouse_w8"


## 档 → 聚落阶段（成街规则的街区性质按阶段取）：村 / 镇 / 城
static func stage_of_tier(tier: String) -> int:
	if tier in ["hamlet", "village"]:
		return 0
	return 1 if tier in ["townlet", "town", "burgh"] else 2


## 步骤 4：行政居中（当级行政槽，§二）+ 两侧序列按成街规则排序定距后从街心向外
## 排开（整格吸附 + 推挤保底）+ 城门。
## 返回 {"placements": Array[{def,x,w,zone,...}], "width_cells": int}。
## stage：聚落阶段（0 村 / 1 镇 / 2 城，见 stage_of_tier）；rng：间距抽样的随机源
## （种子驱动；未传时用固定种子——单测/工位直调仍确定）；meta：卡库元数据（卡 →
## cards.json 条目；层数/材质/开间以它为准，缺省只用推算表）。
static func _step_layout_front_row(prof: Dictionary, queues: Dictionary,
		widths: Dictionary, prop_fp: Dictionary, _prop_set: Dictionary,
		seq: Dictionary, clutter: Dictionary, stage: int = 1,
		rng: RandomNumberGenerator = null, meta: Dictionary = {}) -> Dictionary:
	if rng == null:
		# 未传随机源（单测/工位直调）：固定种子，保证确定性
		rng = RandomNumberGenerator.new()
		rng.seed = 20261126
	var admin: String = "guildhall_w12"
	for d: String in prof["admin"]:
		if widths.has(d):
			admin = d
			break
	var placements: Array = []   # {def,x,w,zone}
	var w_a := float(widths.get(admin, 12.0))
	placements.append({"def": admin, "x": 0.0, "w": w_a, "zone": "core", "g_center": 0.0})
	var attrs_of := func(card: String) -> Dictionary:
		return Cards.attrs(card, meta.get(card, {}))
	var plaza_of := func(card: String) -> bool:
		return Cards.is_plaza(card, meta.get(card, {}))
	for s: int in [-1, 1]:
		_place_side(placements, s, seq.get(s, PackedStringArray()), queues, widths, prop_fp,
				clutter, w_a, stage, rng, attrs_of, plaza_of)
		var w2 := float(widths.get(GATE_DEF, 10.5))
		var gate_edge := _outer_edge(placements, s) + MIN_GAP
		placements.append({"def": GATE_DEF, "x": s * (gate_edge + w2 * 0.5), "w": w2,
			"zone": "gate", "door": true, "g_center": MIN_GAP})
	_set_sorted_gaps(placements)

	# 城市中心 = 前排跨度中点（创始人 2026-09-15：出生点应在城市中心——
	# 分区非对称时行政槽自然偏于一侧属城区分布，出生点仍落跨度正中）
	var left := INF
	var right := -INF
	for p: Dictionary in placements:
		left = minf(left, float(p["x"]) - float(p["w"]) * 0.5)
		right = maxf(right, float(p["x"]) + float(p["w"]) * 0.5)
	var shift: float = (left + right) * 0.5
	for p: Dictionary in placements:
		p["x"] = float(p["x"]) - shift
	# 整格吸附（创始人 2026-09-15：建筑位置必须整格摆放——宽度本就是格
	# 整数倍）：中心取整，再从街心向两侧各自整格步进推开——间隙承诺 = 各自
	# 的目标间距与 MIN_GAP 取大，由取整上取兑现；最后把跨度中点回正（整数
	# 平移保持整格）
	for p: Dictionary in placements:
		p["x"] = float(roundi(float(p["x"])))
	_push_apart(placements)
	left = INF
	right = -INF
	for p: Dictionary in placements:
		left = minf(left, float(p["x"]) - float(p["w"]) * 0.5)
		right = maxf(right, float(p["x"]) + float(p["w"]) * 0.5)
	var mid_shift := (left + right) * 0.5
	if absf(mid_shift) >= 0.5:
		for p: Dictionary in placements:
			p["x"] = float(p["x"]) - roundf(mid_shift)
	left = INF
	right = -INF
	for p: Dictionary in placements:
		left = minf(left, float(p["x"]) - float(p["w"]) * 0.5)
		right = maxf(right, float(p["x"]) + float(p["w"]) * 0.5)
	var width_cells := int(round(right - left + WALL_MARGIN * 2.0))
	for p: Dictionary in placements:
		p.erase("g_center")
	return {"placements": placements, "width_cells": width_cells}


## 一侧的排布：拆出「楼」与「杂物组」→ 楼按成街规则排序定距 → 杂物贴楼摆 →
## 从街心（行政卡外沿）向外依次落位。每件记 g_center = 它与靠街心一侧邻件的
## 目标间距。groups[j] = 第 j 栋楼之前（靠街心一侧）的杂物，按位置槽归组，
## 不随楼的重排而动；blanks[j] = 第 j 栋楼之前的刻意留白下限（空档槽给的）。
static func _place_side(placements: Array, s: int, side_seq: PackedStringArray,
		queues: Dictionary, widths: Dictionary, prop_fp: Dictionary, clutter: Dictionary,
		w_a: float, stage: int, rng: RandomNumberGenerator, attrs_of: Callable,
		plaza_of: Callable) -> void:
	var blds: Array = []
	var groups: Array = [[]]
	var blanks: Array = [0.0]
	for d: String in side_seq:
		if d == SeqPlan.GAP_SLOT or d == SeqPlan.GAP_SLOT_WIDE:
			# 刻意留白（1 / 2 格，两侧各带保底间隙）= 这对楼的目标间距下限
			var bi := blds.size()
			blanks[bi] = maxf(float(blanks[bi]),
					(2.0 if d == SeqPlan.GAP_SLOT_WIDE else 1.0) + 2.0 * MIN_GAP)
			continue
		if clutter.has(d):
			# 杂物占格宽按真实地面占地（footprint[0]）向上取整（创始人 2026-09-15）
			var fpw: Array = prop_fp.get(d, [2.0, 1.5])
			(groups[groups.size() - 1] as Array).append({"def": d, "w": ceilf(float(fpw[0]))})
			continue
		var zone := "float"
		for z: String in queues:
			if d in queues[z]:
				zone = z
				break
		blds.append({"card": d, "w": float(widths.get(d, 8.0)), "zone": zone})
		groups.append([])
		blanks.append(0.0)
	# 末栋楼之后的杂物并进末栋楼之前那一组（留白之后不再有楼可贴）；整侧无楼时
	# 杂物全归首组、贴行政卡摆
	if not blds.is_empty():
		var tail: Array = groups.pop_back()
		(groups[groups.size() - 1] as Array).append_array(tail)
	var edge := w_a * 0.5
	if blds.is_empty():
		for c: Dictionary in groups[0]:
			edge += MIN_GAP
			_put(placements, s, edge, c, "clutter", {"clutter": true})
			edge += float(c["w"])
		return
	var ordered: Array = StreetRules.order(blds, attrs_of, str(placements[0]["def"]))
	var gs: Array = StreetRules.gaps(ordered, stage, rng, plaza_of)
	var g0: float = StreetRules.core_gap(rng, bool(plaza_of.call(str(placements[0]["def"]))),
			bool(plaza_of.call(str(ordered[0]["card"]))))
	for j in ordered.size():
		var g: float = g0 if j == 0 else float(gs[j - 1])
		g = maxf(g, float(blanks[mini(j, blanks.size() - 1)]))
		var need := MIN_GAP
		for c: Dictionary in groups[j]:
			need += float(c["w"]) + MIN_GAP
		# 留白与杂物都要的地方取大者；杂物贴楼脚摆，余下的留白空着
		edge += maxf(g, need)
		var b_edge := edge
		for k in range((groups[j] as Array).size() - 1, -1, -1):
			var c: Dictionary = groups[j][k]
			edge -= MIN_GAP + float(c["w"])
			_put(placements, s, edge, c, "clutter", {"clutter": true})
		# plot_rank = 本侧由内向外的座号（地块参数域按它取进深/退线/侧院；城门/杂物无座号）
		_put(placements, s, b_edge, ordered[j], str(ordered[j]["zone"]),
				{"g_center": g, "plot_rank": j, "plot_side": s})
		edge = b_edge + float(ordered[j]["w"])


## 落一件（x = 该件中心，按侧取符号；item 的卡名在 def 或 card 键上）；extra 并入条目
static func _put(placements: Array, s: int, inner_edge: float, item: Dictionary,
		zone: String, extra: Dictionary) -> void:
	var w := float(item["w"])
	var p := {"def": str(item.get("def", item.get("card"))),
		"x": s * (inner_edge + w * 0.5), "w": w, "zone": zone,
		"g_center": float(extra.get("g_center", MIN_GAP))}
	for k: String in extra:
		p[k] = extra[k]
	placements.append(p)


## 某侧最外一件的外沿（到街心的距离，正数）
static func _outer_edge(placements: Array, s: int) -> float:
	var best := 0.0
	for p: Dictionary in placements:
		if s * float(p["x"]) > 0.0:
			best = maxf(best, s * float(p["x"]) + float(p["w"]) * 0.5)
	return best


## 排序后每件的 gap_in = 它与排序里前一件（左邻）之间须保住的目标间距。
## g_center 的定义是「与靠街心一侧邻件的间距」：右半街（街心 → 外）的左邻就是
## 靠街心的那件，用本件的；左半街（外 → 街心）与行政卡，其左邻更靠外，
## 这一对的间距记在**左邻**的 g_center 上。
static func _set_sorted_gaps(placements: Array) -> void:
	placements.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	var n := placements.size()
	for i in n:
		var p: Dictionary = placements[i]
		if i == 0:
			p["gap_in"] = 0.0
		elif float(p["x"]) > 0.0:
			p["gap_in"] = float(p["g_center"])
		else:
			p["gap_in"] = float(placements[i - 1]["g_center"])


## 从街心向两侧各自整格步进推开：落位不小于「前一外沿 + 目标间距 + 侧院 + 半宽」的最小
## 整格（左半街取最大整格）。间隙承诺 = max(目标间距, MIN_GAP) + 本件侧院（地块参数域）。
static func _push_apart(placements: Array) -> void:
	var n := placements.size()
	var core_i := 0
	for i in n:
		if str(placements[i]["zone"]) == "core":
			core_i = i
	for i in range(core_i + 1, n):
		var prev: Dictionary = placements[i - 1]
		var side_gap := StreetPlot.side_gap_for(str(placements[i]["def"]),
				int(placements[i].get("plot_rank", -1)), int(placements[i].get("plot_side", 1)))
		var need: float = float(prev["x"]) + float(prev["w"]) * 0.5 \
				+ maxf(float(placements[i].get("gap_in", MIN_GAP)), MIN_GAP) + side_gap \
				+ float(placements[i]["w"]) * 0.5
		if float(placements[i]["x"]) < need:
			placements[i]["x"] = float(ceilf(need))
	for i in range(core_i - 1, -1, -1):
		var next: Dictionary = placements[i + 1]
		var side_gap2 := StreetPlot.side_gap_for(str(placements[i]["def"]),
				int(placements[i].get("plot_rank", -1)), int(placements[i].get("plot_side", -1)))
		var need2: float = float(next["x"]) - float(next["w"]) * 0.5 \
				- maxf(float(next.get("gap_in", MIN_GAP)), MIN_GAP) - side_gap2 \
				- float(placements[i]["w"]) * 0.5
		if float(placements[i]["x"]) > need2:
			placements[i]["x"] = float(floorf(need2))


## 步骤 5：背景两层随分区锚点落（行内推挤 + 跨度拉伸）。
## 返回 {"rows": {1/2: Array[{def,x,w}]}, "zone_anchor": {zone: x}}。
static func _step_background_rows(pools: Dictionary, widths: Dictionary,
		placements: Array, rng: RandomNumberGenerator) -> Dictionary:
	var zone_anchor: Dictionary = {}
	for p: Dictionary in placements:
		var zn: String = str(p["zone"])
		if zn == "core" or zn == "gate" or zn == "clutter" or zn == "gap":
			continue
		zone_anchor[zn] = (float(zone_anchor.get(zn, float(p["x"]))) + float(p["x"])) * 0.5
	var bg_rows := {1: [], 2: []}
	var bg_i := 0
	for p: Dictionary in placements:
		var zn2: String = str(p["zone"])
		if zn2 == "core" or zn2 == "gate" or zn2 == "clutter" or zn2 == "gap":
			continue
		var zpool: Array = pools.get(zn2, ["house_w8"])
		for k in 2:
			var d: String = str(zpool[(bg_i + k) % zpool.size()])
			bg_i += 1
			var row: int = 1 if bg_i % 2 == 0 else 2
			var anchor: float = float(zone_anchor.get(zn2, float(p["x"])))
			# w 先按 0.01 取整：装填链与产物 cells 同口径，间隙承诺不被取整
			# 缩水（raw 16.4375 直接进 cells 取整成 16.44，双侧 +0.0025 会把
			# 0.60 的标称间隙读成 0.59）
			bg_rows[row].append({"def": d, "x": anchor + rng.randf_range(-9.0, 9.0),
				"w": snappedf(float(widths.get(d, 8.0)), 0.01), "zone": zn2})
	# 背景跨度契约（创始人：后景只比前景短几格）——每排**适配装填**进
	# [front_lo+3, front_hi-3]，全程不出墙线：
	#   ① 预丢弃：Σ宽 + MIN_GAP×(n−1) 超目标跨度时丢最宽的非浮动卡（浮动卡=
	#     天际线地标，保唯一最高点）；② 中点缩放到目标跨度（天然更短则拉伸）；
	#   ③ 从左到右保距装填（预算已收敛，全数落位零溢出）。
	# 被丢的缝由渲染端 bg2/bg3 补缝兜底遮地平线。旧"拉伸+行内推挤"只会放大
	# 不会收缩：天然跨度超目标时既不压缩也不回拉，推挤级联把背景排顶出墙线
	# （实测 city 档背景右缘 +389 vs 墙线 +230）。
	var front_lo: float = INF
	var front_hi: float = -INF
	for p: Dictionary in placements:
		front_lo = minf(front_lo, float(p["x"]) - float(p["w"]) * 0.5)
		front_hi = maxf(front_hi, float(p["x"]) + float(p["w"]) * 0.5)
	var target_lo: float = front_lo + 3.0
	var target_hi: float = front_hi - 3.0
	for row: int in [1, 2]:
		var bs: Array = bg_rows[row]
		bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		if bs.is_empty() or target_hi - target_lo <= 1.0:
			continue
		var lo: float = float(bs[0]["x"]) - float(bs[0]["w"]) * 0.5
		var hi: float = float(bs[bs.size() - 1]["x"]) + float(bs[bs.size() - 1]["w"]) * 0.5
		# 预丢弃：Σ宽 + MIN_GAP×(n−1) 超目标跨度时丢最宽的**非浮动**卡
		# （浮动卡=教堂/法师塔等天际线地标，§16 唯一最高点，降权保护）——
		# 预算收敛后装填阶段零溢出，不再有二次丢弃
		var need: float = MIN_GAP * float(bs.size() - 1)
		for b: Dictionary in bs:
			need += float(b["w"])
		while need > target_hi - target_lo and bs.size() > 1:
			var drop_i := 0
			var drop_score := -INF
			for i in bs.size():
				var score: float = float(bs[i]["w"]) \
						- (1000.0 if str(bs[i].get("zone", "")) == "float" else 0.0)
				if score > drop_score:
					drop_score = score
					drop_i = i
			need -= float(bs[drop_i]["w"]) + MIN_GAP
			bs.remove_at(drop_i)
			lo = float(bs[0]["x"]) - float(bs[0]["w"]) * 0.5
			hi = float(bs[bs.size() - 1]["x"]) + float(bs[bs.size() - 1]["w"]) * 0.5
		if hi - lo > 1.0:
			var k: float = (target_hi - target_lo) / (hi - lo)
			var mid: float = (lo + hi) * 0.5
			for b: Dictionary in bs:
				b["x"] = mid + (float(b["x"]) - mid) * k
		# 期望位置快照（缩放后的分布意图，供剩余空间摊开比例用）
		var want: Array = []
		for b: Dictionary in bs:
			want.append(float(b["x"]))
		# 链式紧凑装填（从目标左界起，间隙恰 MIN_GAP）——预算已收敛，必然全落；
		# 剩余空间按期望位置的归一化比例摊开（t 随 x 序单调 → 摊开量单调 →
		# 间隙只增不减，零重叠），整排铺满 [target_lo, target_hi]
		var xs: Array = []
		var prev_right := -INF
		for i in bs.size():
			var bw: float = float(bs[i]["w"])
			var x: float = target_lo + bw * 0.5 if i == 0 \
					else prev_right + MIN_GAP + bw * 0.5
			xs.append(x)
			prev_right = x + bw * 0.5
		var leftover: float = target_hi - prev_right
		# 摊开比例归一化到**本排期望首尾**（不是目标区间）：末卡 t=1 → 剩余空间
		# 全摊完，末卡右缘恰落 target_hi，整排铺满目标跨度（跨度契约达标）
		var w0: float = float(want[0])
		var wspan: float = float(want[want.size() - 1]) - w0
		for i in bs.size():
			if leftover > 0.0 and wspan > 0.001:
				var t: float = clampf((float(want[i]) - w0) / wspan, 0.0, 1.0)
				bs[i]["x"] = xs[i] + leftover * t
			else:
				bs[i]["x"] = xs[i]
	return {"rows": bg_rows, "zone_anchor": zone_anchor}
