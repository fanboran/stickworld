extends RefCounted
## hd2d_backdrop_layout.gd —— 后景排布子域（摆街域的背景三层：选卡/落位/补缝/基线）。
##
## 为什么拆出来：背景排布从“全量前排卡池 + 主题段池”改为“专用 BackdropPool +
## 每 Stage 高度带 + recent 窗口避重”，逻辑量与选池规则都长到可以独立成域；
## hd2d_street_placer 只留前排求解与道具/自然物入口，行数不再膨胀。
##
## 职责：
##   · 布局驱动 bg1=plan row1、bg2=plan row2 整排消费；换卡时保留原槽 x 与槽宽，
##     只从本 Stage 的专用池取“放得进槽”的卡（不整街重排、不重叠）；
##   · 手摆主街 bg1 自由铺、bg2/bg3 吸前层墙体露空 + 补大洞（GapFill 纯函数）；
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

## recent 窗口（每 Stage 最近若干张）：近似一屏的楼数，防止同屏同卡；
## 窗口耗尽由 BackdropPool 放开重采样，街道再长也不会无卡可用。
const RECENT_WINDOW := 10
## 手摆 bg1 的地标概率（布局模式按 plan 原卡是否地标决定，不随机注入）
const HAND_LANDMARK_CHANCE := 0.10

var p: RefCounted = null   # 摆街域回引
var _rng := RandomNumberGenerator.new()
var _recent := {"back_row_1": [], "back_row_2": [], "horizon": []}
var _landmark_used := false
## 同屏判定半径（格）：±40 = zoom 1 的一屏（80 格）；后景选卡避开该范围内前排同卡
const VIEW_HALF_CELLS := 40.0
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
	_landmark_used = false


func landmark_used() -> bool:
	return _landmark_used


func recent(stage: String) -> Array:
	return (_recent.get(stage, []) as Array).duplicate()


## 背景三层总入口（布局驱动或手摆主街）。
## 布局：bg1=plan row1 整排；bg2=plan row2 整排（纵深错层）+ 补缝；bg3=补缝+补洞。
## 手摆：bg1 主题段自由铺退役，改专用池自由铺；bg2/bg3 补缝+补洞。
func place() -> void:
	reset()
	var w: Node3D = p.w
	w._bg_span_x = 0.0   # 背景横向跨度账本按本次重算，不继承上一次布局
	var layout_mode: bool = not w._layout.is_empty()
	var row2_src: Array = []
	if layout_mode:
		# 背景跨度 = plan 后排实际跨度（街短背景也短；无后排退墙宽，空街 0）；
		# 不再固定 -93..93，否则短街会配出超大城背景。
		_bg_lo = INF
		_bg_hi = -INF
		for b: Variant in w._layout.get("buildings", []):
			if int(b.get("row", 0)) == 2:
				row2_src.append(b)
				continue
			if int(b.get("row", 0)) >= 1:
				_bg_lo = minf(_bg_lo, float(b["x"]) - float(b.get("cells", 8.0)) * 0.5)
				_bg_hi = maxf(_bg_hi, float(b["x"]) + float(b.get("cells", 8.0)) * 0.5)
		if is_inf(_bg_lo):
			var half_w := float(w._layout.get("width_cells", 0)) * 0.5
			_bg_lo = -half_w
			_bg_hi = half_w
	else:
		_bg_lo = -93.0
		_bg_hi = 93.0
	var wall_occ: Array = []   # 前面各层墙体占用（累计）——后层补缝的目标账本
	for li in w.BG_LAYERS:
		var lz: float = Hd2dStageModel.back_row_z(li)
		var stage: String = Hd2dStageModel.back_row_stage(li)
		var tint: Color = Hd2dAtmosphere.BG_TINTS[li]
		var occ: Array = []
		if li == 0 and layout_mode:
			_place_layout_row(w._layout.get("buildings", []), false, stage, lz, tint, occ, wall_occ)
		elif li == 1 and not row2_src.is_empty():
			_place_layout_row(row2_src, true, stage, lz, tint, occ, wall_occ)
			_fill_layer(occ, wall_occ, lz, tint, stage)
		elif li == 0:
			_place_hand_bg1(stage, lz, tint, occ, wall_occ)
		else:
			_fill_layer(occ, wall_occ, lz, tint, stage)
		w._bg_base_z[li] = p._median(p._bg_base_samples)
		p._bg_base_samples.clear()


## 布局后排整排：保留 plan 的 x 槽位，从专用池选一张放得进原槽宽的卡。
## bg1 的 plan 地标（含组合地标）保留唯一最高点：只第一张强制抽地标，其余降为普通卡。
func _place_layout_row(src: Array, row2: bool, stage: String, lz: float, tint: Color,
		occ: Array, wall_occ: Array) -> void:
	var w: Node3D = p.w
	for b: Variant in src:
		if row2 and int(b.get("row", 0)) != 2:
			continue
		if not row2 and int(b.get("row", 0)) != 1:
			continue
		var orig := str(b["card"])
		var cx: float = float(b["x"])
		var slot_w: float = w.cards._cw(orig)
		var want_landmark: bool = (not row2) and (not _landmark_used) \
				and BackdropPool.is_landmark(orig, w._cards.get(orig, {}))
		var chance: float = 1.0 if want_landmark else 0.0
		var card: String = _pick_for_slot(stage, slot_w, want_landmark, chance, cx)
		if card == "":
			continue   # 槽里没有放得下的池内卡：留缝，由后层补缝接管，不硬塞重叠
		p._spawn_bg_card(card, cx, lz, tint)
		_note(stage, card)
		var cw: float = w.cards._cw(card)
		occ.append([cx - cw * 0.5, cx + cw * 0.5])
		wall_occ.append(_wall_of(card, cx))


## 手摆主街 bg1：专用池自由铺，卡间 1.2~2.6 格缝；地标低频（全街至多一张）。
func _place_hand_bg1(stage: String, lz: float, tint: Color, occ: Array, wall_occ: Array) -> void:
	var gx: float = _bg_lo
	while gx < _bg_hi:
		var card: String = _pick_for_slot(stage, 999.0, not _landmark_used,
				HAND_LANDMARK_CHANCE, gx)
		if card == "":
			break
		var cw: float = p.w.cards._cw(card)
		p._spawn_bg_card(card, gx + cw * 0.5, lz, tint)
		_note(stage, card)
		occ.append([gx, gx + cw])
		wall_occ.append(_wall_of(card, gx + cw * 0.5))
		gx += cw + _rng.randf_range(1.2, 2.6)


## 后层补缝：目标 = 前面各层墙体露空（带邻楼高），落位约束 = 本层画面空槽。
## 候选只来自本 Stage 专用池；补件落位后写回两本区间账。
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
			var card: String = _pick_for_slot(stage, room, false, 0.0, h0 + room * 0.5)
			if card == "":
				break
			var cw: float = w.cards._cw(card)
			p._spawn_bg_card(card, h0 + cw * 0.5, lz, tint)
			_note(stage, card)
			occ.append([h0, h0 + cw])
			h0 += cw + 0.6


## 前排加建时补背景楼：只补 bg1 主天际线一张，仍走专用池与 recent 窗口。
func spawn_for_front(fx: float) -> void:
	var card: String = _pick_for_slot("back_row_1", 999.0, not _landmark_used,
			HAND_LANDMARK_CHANCE, fx)
	if card == "":
		return
	p._spawn_bg_card(card, roundf(fx), Hd2dStageModel.back_row_z(0),
			Hd2dAtmosphere.BG_TINTS[0])
	_note("back_row_1", card)


## 从本 Stage 专用池选一张放得进 max_w 的卡；地标只在 allow_landmark 时参与。
func _pick_for_slot(stage: String, max_w: float, allow_landmark: bool,
		landmark_chance: float, at_x: float) -> String:
	var cards: Dictionary = p.w._cards
	var recent: Array = _recent.get(stage, [])
	# forbidden = 同屏前排同卡：任何回退都不放开（宁可空槽，也不在同屏复用前排卡）
	var forbidden: Array = _front_cards_near(at_x)
	var card := BackdropPool.slot_pick(stage, cards, _rng, recent, max_w,
			allow_landmark, landmark_chance, forbidden, false)
	if card == "" and allow_landmark:
		# 地标宽度放不进槽：退回普通池（不让地标挤掉整个槽）
		card = BackdropPool.slot_pick(stage, cards, _rng, recent, max_w, false, 0.0,
				forbidden, false)
	if card == "":
		# 严格档被同屏前排同卡排空：放宽高度/宽度/rank 一档，仍不碰前排卡
		card = BackdropPool.slot_pick(stage, cards, _rng, recent, max_w,
				allow_landmark, landmark_chance, forbidden, true)
	if card == "" and allow_landmark:
		card = BackdropPool.slot_pick(stage, cards, _rng, recent, max_w, false, 0.0,
				forbidden, true)
	return card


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


## 记一次落卡：recent 窗口 + 地标占用。卡名/元数据缺失时仍记 recent（防重复空卡）。
func _note(stage: String, card: String) -> void:
	var arr: Array = _recent.get(stage, [])
	arr.append(card)
	while arr.size() > RECENT_WINDOW:
		arr.pop_front()
	_recent[stage] = arr
	if BackdropPool.is_landmark(card, p.w._cards.get(card, {})):
		_landmark_used = true


## 墙体区间 [w0, w1, 画面高]（格）：补缝目标账本；cells 缺失按 8 格兜底。
func _wall_of(card: String, cx: float) -> Array:
	var meta: Dictionary = p.w._cards.get(card, {})
	var cells: float = float(meta.get("cells", 8.0))
	return [cx - cells * 0.5, cx + cells * 0.5, BackdropPool.height_cells(meta)]
