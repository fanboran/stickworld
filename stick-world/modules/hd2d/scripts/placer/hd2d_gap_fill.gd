extends RefCounted
class_name Hd2dGapFill
## hd2d_gap_fill.gd —— HD-2D 摆街域的露空补位规划（纯函数，hd2d_street_placer 调用）。
##
## 职责：给后景层安排补件，遮住前层楼体之间能看穿到天的地方。纯静态纯函数：
## 两本区间账进、补件清单出，不碰场景树——单测 tests/unit/test_hd2d_street_placer.gd
## 直接驱动。

## 补件画面与槽壁（本层已有卡 / 前一枚补件）之间的贴紧间隔（格）：只为不重叠，
## ≈2px 低于可见阈值
const FILL_TUCK := 0.1
## 露空不足这个宽度（格）不补
const MIN_EXPOSED := 1.0
## 檐口高度宽容量（格）：后层比前层远一层（3.5 格纵深），正交俯视下同一视线在
## 后层要高 3.5·tan(俯角)≈1.7 格——补件檐口比邻楼低不到这个数时，缝里看不到天
const SKY_SLIT_TOL := 1.5


## 墙体账本的露空处（与摆街域 _gaps 同款口径：排序归并 + 0.5 格以下碎缝不记），
## 每条附带**两侧邻楼里较高的画面高**：[g0, g1, h]。账本条目为 [w0, w1, h]——
## 补位规划据此做檐口高度选卡。区间按左缘归并：右缘最靠外的区间即下一条露空的
## 左邻楼。
static func wall_gaps(ledger: Array, lo: float, hi: float) -> Array:
	var s := ledger.duplicate()
	s.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var out: Array = []
	var cur := lo
	var cur_h := 0.0
	for iv: Variant in s:
		if float(iv[0]) > cur + 0.5:
			out.append([cur, float(iv[0]), maxf(cur_h, float(iv[2]))])
		if float(iv[1]) > cur:
			cur = float(iv[1])
			cur_h = float(iv[2])
	if cur < hi - 0.5:
		out.append([cur, hi, cur_h])
	return out


## 露空补位规划：返回 [{card, x, x0, x1, w0, w1, h}]（x 升序；x0/x1 = 画面区间，
## w0/w1 = 墙体区间，h = 画面高）。
##
## 输入两本区间账（均须已排序、区间互不重叠）：
##   · exposed：前面各层**墙体**没盖住的露空处 [g0, g1] 或 [g0, g1, 邻楼高]——补件
##     要遮的目标。遮挡只认墙体：卡的画面宽含出檐（每侧 1.5 格上下），檐下透空，
##     画面相接 ≠ 墙体相接。调用方把补件的墙体区间记回这本账，后层据此接着补
##     本层檐下剩的空当。
##   · slots：本层**画面**空槽 [lo, hi]（本层已有卡之间的空当）。同 z 的卡面重叠
##     是硬伤——共面的两张卡在深度预通道里互相挤掉，读作一列透天的空洞——补件
##     的画面必须整段落进某个空槽，槽外的部分一概不许有。
##
## 逐槽处理：把落进槽内的露空处从左到右逐条补——每条选一张**画面放得进槽**的
## 卡，位置先求"墙体盖住整条露空"（可行域内夹到露空中心）；没有一张能整条盖住
## （露空比墙宽，或槽壁挡着）时取**墙体压住露空最多**的一张（墙左缘对齐露空
## 左缘）。放定后槽从左收窄，再处理下一条；压不住 MIN_EXPOSED 的不放——放一枚
## 够不到的补件只会占住本层、挤掉后面的位置。
##
## 檐口高度两轮选卡：露空带"邻楼高"时先只在**檐口不低于邻楼高 − SKY_SLIT_TOL**
## 的候选里选——前层两栋楼的画面缝上方，补件屋脊若比两侧邻楼矮，缝里会剩一条
## 竖直的天缝（大档后景高发，读作渲染瑕疵）；这一轮无解再放开高度限制。
##
## candidates(x) → 该 x 所在段的候选卡名（按优先序）；card_info(card) →
## [画面宽, 墙宽] 或 [画面宽, 墙宽, 画面高]（格；元数据缺失按 [8, 8] 兜底）。
## on_pick(card) 可选：每选中一枚补件回调一次，调用方据此把卡记进“本层已计划”
## 集合，让后续槽的 candidates 避重（一次规划整层时仍能同层不重样）。
static func plan_gap_fill(exposed: Array, slots: Array, candidates: Callable,
		card_info: Callable, on_pick: Callable = Callable()) -> Array:
	var out: Array = []
	for slot: Variant in slots:
		var lo: float = float(slot[0])
		var hi: float = float(slot[1])
		for g: Variant in exposed:
			# 露空夹到槽的剩余部分内（lo 会随本槽已放补件右移）
			var g0: float = maxf(float(g[0]), lo)
			var g1: float = minf(float(g[1]), hi)
			if g1 - g0 < MIN_EXPOSED:
				continue
			var cx: float = (g0 + g1) * 0.5
			var need_h: float = float(g[2]) if g.size() > 2 else 0.0
			var best: Dictionary = {}
			var best_cov := 0.0
			var passes: Array = [true, false] if need_h > 0.0 else [false]
			for strict: bool in passes:
				var settled := false
				for c: Variant in candidates.call(cx):
					var ci: Array = card_info.call(str(c))
					var pic: float = float(ci[0])
					var wall: float = float(ci[1])
					var h: float = float(ci[2]) if ci.size() > 2 else 0.0
					if strict and h < need_h - SKY_SLIT_TOL:
						continue
					var x_min: float = lo + FILL_TUCK + pic * 0.5   # 画面左缘落槽内
					var x_max: float = hi - FILL_TUCK - pic * 0.5   # 画面右缘落槽内
					if x_min > x_max:
						continue
					var full_lo: float = maxf(x_min, g1 - wall * 0.5)   # 墙体盖住整条
					var full_hi: float = minf(x_max, g0 + wall * 0.5)   # 露空的可行域
					var full := full_lo <= full_hi
					var x: float
					if full:
						x = clampf(cx, full_lo, full_hi)
					else:
						x = clampf(g0 + wall * 0.5, x_min, x_max)
					var cov: float = minf(x + wall * 0.5, g1) - maxf(x - wall * 0.5, g0)
					if cov > best_cov + 0.000001:
						best_cov = cov
						best = {"card": str(c), "x": x, "pic": pic, "wall": wall, "h": h}
					if full:
						settled = true   # 已能整条盖住：本轮候选序即优先序
						break
				if settled:
					break
			if best_cov < MIN_EXPOSED:
				continue
			var bx: float = float(best["x"])
			var pic2: float = float(best["pic"])
			var wall2: float = float(best["wall"])
			out.append({"card": str(best["card"]), "x": bx, "x0": bx - pic2 * 0.5,
				"x1": bx + pic2 * 0.5, "w0": bx - wall2 * 0.5, "w1": bx + wall2 * 0.5,
				"h": float(best["h"])})
			# 选卡回调：调用方把本枚补件记进“本层已计划”集合，后续候选据此避重
			# （plan_gap_fill 一次算完整层，纯函数本身不持有跨槽状态）。
			if on_pick.is_valid():
				on_pick.call(str(best["card"]))
			lo = bx + pic2 * 0.5
	return out
