extends RefCounted
## hd2d_backdrop_layout.gd —— 后景排布子域（摆街域的背景三层：选卡/落位/补缝/基线）。
##
## 为什么拆出来：背景排布从“全量前排卡池 + 主题段池”改为“专用 BackdropPool +
## normal/landmark/horizon 三条带 + recent 窗口避重”，逻辑量与选池规则都长到可以
## 独立成域；hd2d_street_placer 只留前排求解与道具/自然物入口，行数不再膨胀。
##
## 职责：
##   · 布局驱动 bg1=plan row1、bg2=plan row2 整排消费；换卡时保留原槽 x 与槽宽，
##     只从本 Stage 的专用池取“放得进槽”的卡（不整街重排、不重叠）；
##   · 每排保留 1~2 个地标槽：从 curated 高剪影名单选（可高出本层普通带），
##     全后景同卡唯一、数量受配额控制；优先放在街心附近且能高过同屏遮挡物的槽；
##   · 手摆主街 bg1 自由铺、bg2/bg3 吸前层墙体露空 + 补大洞（GapFill 纯函数）；手摆
##     bg1/bg2 各在街心注入一个地标峰值，其余仍走普通带；
##   · 每层结束把实测卡底 z 的中位数写回 w._bg_base_z（地面远端/墙远端/云对齐用）；
##   · spawn_bg_for_front 入口：前排加建时只补 bg1 主天际线一张，仍走专用池。
##
## 与 LOD 的关系：本域消费 hd2d_backdrop_pool 的选池接口。L1/L2/L3 资产烘出后，
## 同一接口换成 LOD 元数据筛选，本域的落位/补缝/基线逻辑不变。
##
## 约定：p = 摆街域（hd2d_street_placer）回引；组件间经 p.w 访宿主属模块内部自由域。

const GapFill := preload("res://modules/hd2d/scripts/placer/hd2d_gap_fill.gd")
const BackdropPool := preload("res://modules/hd2d/scripts/placer/hd2d_backdrop_pool.gd")
const Hd2dStageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Hd2dAtmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")

## recent 窗口（每 Stage 最近若干张普通卡）：近似一屏的楼数，防止同屏同卡；
## 窗口耗尽由 BackdropPool 放开重采样，街道再长也不会无卡可用。地标不进此窗口。
const RECENT_WINDOW := 10
## 地标峰间距（格）：两座地标不贴在一起，保证各自有独立的天际线轮廓
const LANDMARK_MIN_SPACING := 24.0
## “可辨高剪影”余量（格）：地标要高出同屏遮挡物至少这么多，才算真正露出头
const LANDMARK_PEEK_MARGIN := 1.0
## 手摆模式的中心地标槽宽（格）：只用来筛“放得下”的地标，不限制实际占位
const HAND_LANDMARK_SLOT_W := 30.0
## 同屏判定半径（格）：±40 = zoom 1 的一屏（80 格）；后景选卡避开该范围内前排同卡
const VIEW_HALF_CELLS := 40.0
## 墙前留白（格）：任何建筑卡的**完整画面区间**与墙体内侧面之间至少留这么多。
## 卡中心夹在 ±_bg_hi 不够——8 格宽的卡中心放在 91 会伸到 95，正好压进墙里。
## 创始人 2026-12-02：建筑不得与城墙穿模（此问题已存在月余）。
const WALL_CLEARANCE := 2.2

var p: RefCounted = null   # 摆街域回引
var _rng := RandomNumberGenerator.new()
var _recent := {"back_row_1": [], "back_row_2": [], "horizon": []}
## 全后景地标唯一性账（卡名）：bg1/bg2 共用，任何地标同城只出现一次
var _landmark_used_cards: Array[String] = []
## 每 Stage 地标数量账（上限见 BackdropPool.LANDMARK_QUOTA）
var _landmark_counts := {"back_row_1": 0, "back_row_2": 0}
var _bg_lo := -93.0
var _bg_hi := 93.0


## 初始化：种子固定——同 seed 同城背景选卡一致；运行期加建走同一序列。
func setup(host: RefCounted) -> void:
	p = host
	_rng.seed = 20260914


## 重新生成前复位（relayout / 首次摆街）：最近窗口与地标占用清零。
func reset() -> void:
	_rng.seed = 20260914
	_recent = {"back_row_1": [], "back_row_2": [], "horizon": []}
	_landmark_used_cards.clear()
	_landmark_counts = {"back_row_1": 0, "back_row_2": 0}


func landmark_count(stage: String) -> int:
	return int(_landmark_counts.get(stage, 0))


func recent(stage: String) -> Array:
	return (_recent.get(stage, []) as Array).duplicate()


## 建筑卡完整画面可用的横向半宽（格）：墙线 − 半墙厚 − 留白。
## 前后排共用：卡中心 + 半宽不得超过它，否则卡缘压进墙体。
func wall_limit() -> float:
	return p.w._wall_x() - p.w.WALL_T * 0.5 - WALL_CLEARANCE


## 纯判据（单测入口）：给定墙线/墙厚/留白，卡的完整画面区间是否避开墙体。
## 两侧都要满足：卡的 |中心| + 半宽 ≤ 墙内侧面 − 留白。
static func card_clears_wall(wall_x: float, wall_t: float, x: float, cw: float) -> bool:
	var limit: float = wall_x - wall_t * 0.5 - WALL_CLEARANCE
	return absf(x) + cw * 0.5 <= limit + 0.0001


## 纯判据（单测入口）：卡的完整画面区间是否与两侧墙前留白带都不相交。
## 允许卡**整体在城外**（如墙外孤屋）：只禁跨墙/压墙，不禁出城。
static func card_misses_wall(wall_x: float, wall_t: float, x: float, cw: float) -> bool:
	var clear: float = wall_t * 0.5 + WALL_CLEARANCE
	var lo: float = wall_x - clear
	var hi: float = wall_x + clear
	var x0: float = x - cw * 0.5
	var x1: float = x + cw * 0.5
	# 东墙带 [lo, hi] 与西墙带 [-hi, -lo]
	if x1 > lo + 0.0001 and x0 < hi - 0.0001:
		return false
	if x1 > -hi + 0.0001 and x0 < -lo - 0.0001:
		return false
	return true


## 背景三层总入口（布局驱动或手摆主街）。
## 布局：bg1=plan row1 整排；bg2=plan row2 整排（纵深错层）+ 补缝；bg3=补缝+补洞。
## 手摆：bg1/bg2 各在街心注入一个地标，bg1 其余自由铺、bg2/bg3 补缝+补洞。
func place() -> void:
	reset()
	var w: Node3D = p.w
	w._bg_span_x = 0.0   # 背景横向跨度账本按本次重算，不继承上一次布局
	var layout_mode: bool = not w._layout.is_empty()
	var row1_src: Array = []
	var row2_src: Array = []
	if layout_mode:
		# 背景跨度 = plan 后排实际跨度（街短背景也短；无后排退墙宽，空街 0）；
		# 不再固定 -93..93，否则短街会配出超大城背景。
		_bg_lo = INF
		_bg_hi = -INF
		for b: Variant in w._layout.get("buildings", []):
			var row := int(b.get("row", 0))
			if row == 1:
				row1_src.append(b)
				_bg_lo = minf(_bg_lo, float(b["x"]) - float(b.get("cells", 8.0)) * 0.5)
				_bg_hi = maxf(_bg_hi, float(b["x"]) + float(b.get("cells", 8.0)) * 0.5)
			elif row == 2:
				row2_src.append(b)
		if is_inf(_bg_lo):
			var half_w := float(w._layout.get("width_cells", 0)) * 0.5
			_bg_lo = -half_w
			_bg_hi = half_w
	else:
		var lim := wall_limit()
		_bg_lo = -lim
		_bg_hi = lim
	# 墙前留白夹紧：plan 跨度再大也不许把卡缘送进墙体（卡宽是整卡宽度，
	# 夹中心不够——创始人 2026-12-02 的建筑与城墙穿模就是这个口径漏洞）
	var wall_lim := wall_limit()
	_bg_lo = maxf(_bg_lo, -wall_lim)
	_bg_hi = minf(_bg_hi, wall_lim)
	if _bg_hi - _bg_lo < 1.0:
		_bg_lo = -wall_lim
		_bg_hi = wall_lim
	var wall_occ: Array = []   # 前面各层墙体占用（累计）——后层补缝的目标账本
	for li in w.BG_LAYERS:
		var lz: float = Hd2dStageModel.back_row_z(li)
		var stage: String = Hd2dStageModel.back_row_stage(li)
		var tint: Color = Hd2dAtmosphere.BG_TINTS[li]
		var occ: Array = []
		if li == 0 and layout_mode:
			_place_layout_row(row1_src, stage, lz, tint, occ, wall_occ)
		elif li == 1 and not row2_src.is_empty():
			_place_layout_row(row2_src, stage, lz, tint, occ, wall_occ)
			_fill_layer(occ, wall_occ, lz, tint, stage)
		elif li == 0:
			_inject_hand_landmark(stage, lz, tint, occ, wall_occ)
			_place_hand_bg1(stage, lz, tint, occ, wall_occ)
		elif li == 1:
			_inject_hand_landmark(stage, lz, tint, occ, wall_occ)
			_fill_layer(occ, wall_occ, lz, tint, stage)
		else:
			_fill_layer(occ, wall_occ, lz, tint, stage)
		w._bg_base_z[li] = p._median(p._bg_base_samples)
		p._bg_base_samples.clear()


## 布局后排整排：保留 plan 的 x 槽位，从专用池选一张放得进原槽宽的卡。
## 先给本排规划 1~2 个地标槽（街心优先 + 遮挡物可见性），其余槽走普通带。
func _place_layout_row(entries: Array, stage: String, lz: float, tint: Color,
		occ: Array, wall_occ: Array) -> void:
	var w: Node3D = p.w
	var planned := _plan_landmarks(entries, stage, wall_occ)
	for i in entries.size():
		var b: Variant = entries[i]
		var cx: float = float(b["x"])
		var card := str(planned.get(i, ""))
		if card == "":
			card = _pick_for_slot(stage, w.cards._cw(str(b["card"])), cx)
		if card == "":
			continue   # 槽里没有放得下的池内卡：留缝，由后层补缝接管，不硬塞重叠
		var cw: float = w.cards._cw(card)
		# 安全网：plan 槽位若贴墙，把卡整体往街心挪到完整画面避开墙体为止
		var lim := wall_limit()
		var max_cx: float = maxf(lim - cw * 0.5, 0.0)
		cx = clampf(cx, -max_cx, max_cx)
		p._spawn_bg_card(card, cx, lz, tint)
		_note(stage, card)
		occ.append([cx - cw * 0.5, cx + cw * 0.5])
		wall_occ.append(_wall_of(card, cx))


## 地标槽规划：返回 {entries 下标: 地标卡名}。
## 第一轮只选“高过同屏遮挡物”的槽（真能露头），第二轮兜底仍保地标不空槽；
## 槽序优先街心（abs(x) 小），再按遮挡物低、x 小；used 保证全后景不重复。
func _plan_landmarks(entries: Array, stage: String, wall_occ: Array) -> Dictionary:
	var target := BackdropPool.landmark_slot_target(stage, entries.size())
	if target <= 0:
		return {}
	var slots: Array = []
	for i in entries.size():
		var b: Variant = entries[i]
		var x: float = float(b["x"])
		var slot_w: float = p.w.cards._cw(str(b["card"]))
		var occ_h := _occluder_height(x, slot_w, wall_occ)
		# 槽分：离街心越近越好，同时强烈偏好前排低矮处——地标要露出楼身，
		# 不能只露一个塔尖；遮挡高度按 4 倍计权，压过几十格的中心偏移。
		slots.append({"i": i, "x": x, "w": slot_w, "occ_h": occ_h,
			"score": absf(x) + occ_h * 4.0})
	slots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["score"]), float(b["score"])):
			return float(a["score"]) < float(b["score"])
		if not is_equal_approx(float(a["occ_h"]), float(b["occ_h"])):
			return float(a["occ_h"]) < float(b["occ_h"])
		return float(a["x"]) < float(b["x"]))
	var out := {}
	var used := _landmark_used_cards.duplicate()
	var chosen_xs: Array = []
	# 第一轮：地标必须高过遮挡物（可辨高剪影）
	for s: Dictionary in slots:
		if out.size() >= target:
			break
		if not _landmark_spaced(float(s["x"]), chosen_xs):
			continue
		var lm := _pick_landmark(stage, float(s["w"]), float(s["x"]), used,
				float(s["occ_h"]) + LANDMARK_PEEK_MARGIN)
		if lm == "":
			continue
		out[int(s["i"])] = lm
		used.append(lm)
		chosen_xs.append(float(s["x"]))
	# 第二轮：没有更高的卡可放时仍保地标（可能被前排部分遮挡），不让天际线全平
	for s: Dictionary in slots:
		if out.size() >= target:
			break
		if out.has(int(s["i"])) or not _landmark_spaced(float(s["x"]), chosen_xs):
			continue
		var lm2 := _pick_landmark(stage, float(s["w"]), float(s["x"]), used, 0.0)
		if lm2 == "":
			continue
		out[int(s["i"])] = lm2
		used.append(lm2)
		chosen_xs.append(float(s["x"]))
	return out


## 手摆模式：在街心注入一个地标峰值（bg1/bg2 各一个），其余自由铺/补缝。
func _inject_hand_landmark(stage: String, lz: float, tint: Color,
		occ: Array, wall_occ: Array) -> void:
	if BackdropPool.landmark_slot_target(stage, 1) <= 0:
		return
	var center := (_bg_lo + _bg_hi) * 0.5
	var slot_w: float = minf(HAND_LANDMARK_SLOT_W, 2.0 * wall_limit())
	var peek_h := _occluder_height(center, slot_w, wall_occ) + LANDMARK_PEEK_MARGIN
	var lm := _pick_landmark(stage, slot_w, center,
			_landmark_used_cards, peek_h)
	if lm == "":
		lm = _pick_landmark(stage, slot_w, center,
				_landmark_used_cards, 0.0)
	if lm == "":
		return
	var cw: float = p.w.cards._cw(lm)
	if cw > slot_w + 0.0001:
		return   # 地标比墙前可用跨度还宽：不摆，宁可空槽也不穿墙
	p._spawn_bg_card(lm, center, lz, tint)
	_note(stage, lm)
	occ.append([center - cw * 0.5, center + cw * 0.5])
	wall_occ.append(_wall_of(lm, center))


## 手摆主街 bg1：专用池自由铺，卡间 1.2~2.6 格缝；已注入的地标占位跳过。
func _place_hand_bg1(stage: String, lz: float, tint: Color, occ: Array, wall_occ: Array) -> void:
	var gx: float = _bg_lo
	while gx < _bg_hi:
		var skip_to := gx
		for iv: Variant in occ:
			var arr: Array = iv
			if float(arr[0]) <= gx + 0.01 and float(arr[1]) > gx + 0.01:
				skip_to = maxf(skip_to, float(arr[1]))
		if skip_to > gx:
			gx = skip_to + _rng.randf_range(1.2, 2.6)
			continue
		var room: float = _bg_hi - gx
		if room < 1.0:
			break
		# 按**剩余整段宽度**选卡：卡的完整画面必须放得进 [gx, _bg_hi]，
		# 不许中心进界、卡缘出界（墙前留白的最后一道闸）。
		var card: String = _pick_for_slot(stage, room, gx + room * 0.5)
		if card == "":
			break
		var cw: float = p.w.cards._cw(card)
		if cw > room + 0.0001:
			break   # 池里无更窄卡（防御：选池契约被破坏时宁可留缝）
		if _front_cards_near(gx + cw * 0.5).has(card):
			gx += cw + _rng.randf_range(1.2, 2.6)
			continue
		p._spawn_bg_card(card, gx + cw * 0.5, lz, tint)
		_note(stage, card)
		occ.append([gx, gx + cw])
		wall_occ.append(_wall_of(card, gx + cw * 0.5))
		gx += cw + _rng.randf_range(1.2, 2.6)


## 后层补缝：目标 = 前面各层墙体露空（带邻楼高），落位约束 = 本层画面空槽。
## 候选只来自本 Stage 普通带；补件落位后写回两本区间账。
func _fill_layer(occ: Array, wall_ledger: Array, lz: float, tint: Color, stage: String) -> void:
	var w: Node3D = p.w
	var planned: Array = []
	var candidates := func(_x: float) -> Array:
		var recent: Array = (_recent.get(stage, []) as Array) + planned
		var forbidden: Array = _front_cards_near(_x)
		var cs: Array = BackdropPool.candidates(stage, w._cards, recent, false, forbidden, false)
		if cs.is_empty():
			cs = BackdropPool.candidates(stage, w._cards, recent, false, forbidden, true)
		return cs
	var on_pick := func(card: String) -> void: planned.append(card)
	var card_info := func(c: String) -> Array:
		var v: float = w.cards._cw(c)
		var meta: Dictionary = w._cards.get(c, {})
		return [v if v >= 1.0 else 8.0, float(meta.get("cells", 8.0)),
			BackdropPool.height_cells(meta)]
	for f: Dictionary in GapFill.plan_gap_fill(GapFill.wall_gaps(wall_ledger, _bg_lo, _bg_hi),
			p._gaps(occ, _bg_lo, _bg_hi), candidates, card_info, on_pick):
		var card := str(f["card"])
		# 补件的最终 x 可能从缺口中心偏移：按最终位置再查一次同屏前排同卡，
		# 命中则宁可留缝（后层补缝/下一层接管），也不在同屏复用前排卡
		if _front_cards_near(float(f["x"])).has(card):
			continue
		p._spawn_bg_card(card, float(f["x"]), lz, tint)
		_note(stage, card)
		occ.append([f["x0"], f["x1"]])
		wall_ledger.append([f["w0"], f["w1"], f["h"]])
	# 补大洞（近贴 0.6 格缝）。阈值 9.8 = 库里最小画面宽 cottage_w6(9.1) + 0.6 缝。
	for g: Variant in p._gaps(occ, _bg_lo, _bg_hi):
		var h0: float = float(g[0])
		var h1: float = float(g[1])
		while h1 - h0 > 9.8:
			var room: float = h1 - h0 - 0.6
			var card: String = _pick_for_slot(stage, room, h0 + room * 0.5)
			if card == "":
				break
			var cw: float = w.cards._cw(card)
			# 最终落位与选卡时的 at_x 可能不同：再按最终位置查同屏前排同卡
			if _front_cards_near(h0 + cw * 0.5).has(card):
				h0 += cw + 0.6
				continue
			p._spawn_bg_card(card, h0 + cw * 0.5, lz, tint)
			_note(stage, card)
			occ.append([h0, h0 + cw])
			h0 += cw + 0.6


## 前排加建时补背景楼：只补 bg1 主天际线一张普通卡，仍走专用池与 recent 窗口。
## 地标槽只在初次生成时规划；玩家增量建造改天际线属 BackdropSolver 增量契约（P3）。
func spawn_for_front(fx: float) -> void:
	var lim := wall_limit()
	var room: float = 2.0 * maxf(lim - absf(fx), 0.0)
	if room < 1.0:
		return
	var card: String = _pick_for_slot("back_row_1", room, fx)
	if card == "":
		return
	var cw: float = p.w.cards._cw(card)
	var max_cx: float = maxf(lim - cw * 0.5, 0.0)
	var cx: float = clampf(roundf(fx), -max_cx, max_cx)
	p._spawn_bg_card(card, cx, Hd2dStageModel.back_row_z(0),
			Hd2dAtmosphere.BG_TINTS[0])
	_note("back_row_1", card)


## 从本 Stage 普通带选一张放得进 max_w 的卡；地标不走这里（见 _pick_landmark）。
func _pick_for_slot(stage: String, max_w: float, at_x: float) -> String:
	var cards: Dictionary = p.w._cards
	var recent: Array = _recent.get(stage, [])
	# forbidden = 同屏前排同卡：任何回退都不放开（宁可空槽，也不在同屏复用前排卡）
	var forbidden: Array = _front_cards_near(at_x)
	var card := BackdropPool.slot_pick(stage, cards, _rng, recent, max_w,
			false, 0.0, forbidden, false)
	if card == "":
		# 严格档被同屏前排同卡排空：放宽高度/宽度/rank 一档，仍不碰前排卡
		card = BackdropPool.slot_pick(stage, cards, _rng, recent, max_w,
				false, 0.0, forbidden, true)
	return card


## 地标选卡：used 保证全后景唯一，forbidden 仍排除同屏前排同卡。
func _pick_landmark(stage: String, max_w: float, at_x: float, used: Array,
		min_h: float) -> String:
	return BackdropPool.landmark_pick(stage, p.w._cards, _rng, used, max_w,
			_front_cards_near(at_x), min_h)


## 同屏遮挡物高度（格）：前排卡 + 已落位的前层墙体里，与该槽横向相交的最高者。
func _occluder_height(x: float, half_w: float, wall_occ: Array) -> float:
	var m := 0.0
	for e: Variant in p.w._front_occ:
		var arr: Array = e
		if float(arr[1]) >= x - half_w and float(arr[0]) <= x + half_w:
			m = maxf(m, BackdropPool.height_cells(p.w._cards.get(str(arr[2]), {})))
	for e: Variant in wall_occ:
		var arr2: Array = e
		if float(arr2[1]) >= x - half_w and float(arr2[0]) <= x + half_w:
			m = maxf(m, float(arr2[2]))
	return m


## 地标相互间距：与已选峰位太近的槽跳过，避免两峰贴成一团。
func _landmark_spaced(x: float, xs: Array) -> bool:
	for v: Variant in xs:
		if absf(x - float(v)) < LANDMARK_MIN_SPACING:
			return false
	return true


## 同屏前排卡：x 半径内与前排占用区间相交的卡名（后景不得在同屏复用之）
func _front_cards_near(x: float) -> Array:
	var out: Array = []
	for e: Variant in p.w._front_occ:
		var arr: Array = e
		if float(arr[1]) >= x - VIEW_HALF_CELLS and float(arr[0]) <= x + VIEW_HALF_CELLS:
			var c := str(arr[2])
			if not out.has(c):
				out.append(c)
	return out


## 记一次落卡：普通卡进 recent 窗口；地标进唯一性账与每层数量账，不进 recent。
func _note(stage: String, card: String) -> void:
	if BackdropPool.is_landmark(card, p.w._cards.get(card, {})):
		if not _landmark_used_cards.has(card):
			_landmark_used_cards.append(card)
		_landmark_counts[stage] = int(_landmark_counts.get(stage, 0)) + 1
		return
	var arr: Array = _recent.get(stage, [])
	arr.append(card)
	while arr.size() > RECENT_WINDOW:
		arr.pop_front()
	_recent[stage] = arr


## 墙体区间 [w0, w1, 画面高]（格）：补缝目标账本；cells 缺失按 8 格兜底。
func _wall_of(card: String, cx: float) -> Array:
	var meta: Dictionary = p.w._cards.get(card, {})
	var cells: float = float(meta.get("cells", 8.0))
	return [cx - cells * 0.5, cx + cells * 0.5, BackdropPool.height_cells(meta)]
