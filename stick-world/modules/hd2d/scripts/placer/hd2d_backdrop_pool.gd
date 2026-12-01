extends RefCounted
## hd2d_backdrop_pool.gd —— 后景专用建筑池（纯静态，零场景依赖）。
##
## 为什么要有它：现行背景三层从全量前排卡池抽卡，于是后景会与前排同卡同尺度，
## 组合卡（宽 30~148 格、高 20~70 格）还会在后景批量复制。本池按 Stage 把“能进
## 后景的卡”筛出来：
##   · 排除组合卡（`_c_`）与带门/门洞的前排变体——它们是临街立面，不是剪影；
##   · bg1 只出中低层街屋 + 低频地标；bg2/horizon 只出更矮更简的住宅/壳体；
##   · 教堂/宫殿/法师塔/钟楼等地标只允许进 bg1，且由调用方控制“全城至多一个最高点”；
##   · 同 Stage 的 recent 窗口内不重复用同一张卡；窗口耗尽才放开重采样。
##
## 与 LOD 的关系（不是临时 hack）：本池是**选池接口**的第一阶段数据源。L1/L2/L3
## 资产烘出后，同一接口改为按 LOD 元数据筛选，卡名规则退化为 LOD 卡的标签来源。
## 契约见 docs/技术/架构/建筑管线/HD-2D纵深分层.md §五。
##
## 纯函数纪律：入参是卡名 + 卡元数据（cards.json 条目） + 显式 rng/recent，
## 不碰场景树、不读全局。单测 tests/unit/test_hd2d_backdrop_pool.gd 直接驱动。

## 卡 meta 的 units 是 32px/格记账（数据格式不随 24px 换轨变）
const S := 1.0 / 32.0
const STAGES: Array[String] = ["back_row_1", "back_row_2", "horizon"]

## 每 Stage 的画面高/宽上限（格）与允许的最高 rank
##   rank 0 = 住宅/农舍类简单剪影；1 = 无门洞的壳体；2 = 带招牌/附属物的店坊
const BANDS := {
	"back_row_1": {"max_h": 20.0, "max_w": 24.0, "max_rank": 2},
	"back_row_2": {"max_h": 15.0, "max_w": 20.0, "max_rank": 1},
	"horizon": {"max_h": 13.0, "max_w": 18.0, "max_rank": 1},
}
## 放宽档：严格档被“同屏前排同卡”排空时，仍不碰前排卡，只把高度/宽度/rank
## 放一档（更深层仍只到店坊级，不引进地标）。这是“宁可换一张更粗的卡，也不
## 在同屏复用前排同卡”的兜底。
const BANDS_RELAXED := {
	"back_row_1": {"max_h": 24.0, "max_w": 28.0, "max_rank": 2},
	"back_row_2": {"max_h": 18.0, "max_w": 24.0, "max_rank": 2},
	"horizon": {"max_h": 16.0, "max_w": 22.0, "max_rank": 2},
}

## 地标：只允许低频进 bg1，且绕过 bg1 的高度带（要当唯一最高点）
const LANDMARK_DEFS: Array[String] = [
	"cathedral", "mage_tower", "imperial_palace", "governor_palace",
	"town_hall", "guildhall", "library", "academy", "abbey", "mint",
	"barracks", "tower", "belfry", "observatory",
]
## 地标兜底上限（防误收超大卡；组合卡已在更前面被排除）
const LANDMARK_MAX_H := 40.0
const LANDMARK_MAX_W := 30.0

## 简单住宅/农舍类（rank 0）
const SIMPLE_DEFS: Array[String] = [
	"house", "cottage", "rowhouse", "townhouse", "shelter", "waystation",
	"barn", "stable", "hayloft",
]
## 带招牌/附属物的店坊（rank 2）
const SHOP_DEFS: Array[String] = [
	"shop", "shop_tailor", "shop_carpenter", "shop_apothecary", "shop_books",
	"shop_jeweller", "shop_weapons", "shop_butchery", "flower_shop",
	"smithy1", "smithy2", "smithy3", "smithy4", "bakery", "tavern", "inn_post",
	"alchemy", "windmill", "coach_house", "warehouse",
]
## 前排专用/非建筑：门洞变体、门楼、露天摊
const FRONT_ONLY_HINTS: Array[String] = ["_door_", "_gate", "gatehouse", "open_stall", "_stall"]

## 选卡权重：简单住宅优先，店坊次之，地标最低
const WEIGHT_BY_RANK := [4.0, 2.0, 1.0]
const LANDMARK_WEIGHT := 0.4
const DEFAULT_LANDMARK_CHANCE := 0.10


## 单卡分类：{ok, landmark, rank, h, w, def, front_only, composed}
static func classify(card: String, meta: Dictionary) -> Dictionary:
	var units: Array = meta.get("units", [])
	if units.size() < 2:
		return {"ok": false, "reason": "no_units"}
	var def := str(meta.get("def", ""))
	var h := float(units[1]) * S
	var w := float(units[0]) * S
	var composed := card.contains("_c_")
	var front_only := false
	for hint: String in FRONT_ONLY_HINTS:
		if card.contains(hint):
			front_only = true
			break
	var landmark := LANDMARK_DEFS.has(def)
	var rank := 2
	if landmark:
		rank = 3
	elif SIMPLE_DEFS.has(def):
		rank = 0
	elif def.begins_with("shell_"):
		rank = 1
	elif SHOP_DEFS.has(def):
		rank = 2
	return {
		"ok": not composed and not front_only,
		"landmark": landmark,
		"rank": rank,
		"h": h,
		"w": w,
		"def": def,
		"front_only": front_only,
		"composed": composed,
	}


static func height_cells(meta: Dictionary) -> float:
	var units: Array = meta.get("units", [])
	return float(units[1]) * S if units.size() >= 2 else 0.0


static func width_cells(meta: Dictionary) -> float:
	var units: Array = meta.get("units", [])
	return float(units[0]) * S if units.size() >= 2 else 0.0


static func is_landmark(card: String, meta: Dictionary) -> bool:
	return bool(classify(card, meta).get("landmark", false))


static func max_height(stage: String) -> float:
	return float((BANDS.get(stage, {}) as Dictionary).get("max_h", 0.0))


static func max_width(stage: String) -> float:
	return float((BANDS.get(stage, {}) as Dictionary).get("max_w", 0.0))


static func max_rank(stage: String) -> int:
	return int((BANDS.get(stage, {}) as Dictionary).get("max_rank", -1))


## 该卡能否进该 Stage。地标绕过高度带但要过地标上限；普通卡按高度/宽度/rank 筛。
## relaxed=true 用放宽档（严格档被同屏前排同卡排空时的兜底），地标规则不变。
static func allowed_for_stage(card: String, meta: Dictionary, stage: String,
		relaxed: bool = false) -> bool:
	var bands := BANDS_RELAXED if relaxed else BANDS
	if not bands.has(stage):
		return false
	var c := classify(card, meta)
	if not bool(c.get("ok", false)):
		return false
	if bool(c["landmark"]):
		return stage == "back_row_1" and float(c["h"]) <= LANDMARK_MAX_H \
				and float(c["w"]) <= LANDMARK_MAX_W
	var band: Dictionary = bands[stage]
	if float(c["h"]) > float(band["max_h"]) or float(c["w"]) > float(band["max_w"]):
		return false
	return int(c["rank"]) <= int(band["max_rank"])


## 某 Stage 的候选卡（按 rank/高度/宽度/卡名确定性排序；recent 内的卡排除）。
## allow_landmark=false 时地标不出现；true 时地标进候选，由 pick 低频抽取。
static func candidates(stage: String, cards: Dictionary, recent: Array = [],
		allow_landmark: bool = false, forbidden: Array = [],
		relaxed: bool = false) -> Array[String]:
	var out: Array[String] = []
	for card: String in cards:
		if recent.has(card) or forbidden.has(card):
			continue
		var meta: Dictionary = cards[card]
		if not allowed_for_stage(card, meta, stage, relaxed):
			continue
		if bool(classify(card, meta)["landmark"]) and not allow_landmark:
			continue
		out.append(card)
	out.sort_custom(func(a: String, b: String) -> bool:
		var ca := classify(a, cards[a])
		var cb := classify(b, cards[b])
		if int(ca["rank"]) != int(cb["rank"]):
			return int(ca["rank"]) < int(cb["rank"])
		if not is_equal_approx(float(ca["h"]), float(cb["h"])):
			return float(ca["h"]) < float(cb["h"])
		if not is_equal_approx(float(ca["w"]), float(cb["w"])):
			return float(ca["w"]) < float(cb["w"])
		return a < b)
	return out


## 从候选里按权重抽一张。allow_landmark 时以 landmark_chance 概率抽地标。
## recent 耗尽时先放开 recent 重采样；仍无候选返回 ""。
static func pick(stage: String, cards: Dictionary, rng: RandomNumberGenerator,
		recent: Array = [], allow_landmark: bool = false,
		landmark_chance: float = DEFAULT_LANDMARK_CHANCE,
		forbidden: Array = [], relaxed: bool = false) -> String:
	var cs := candidates(stage, cards, recent, allow_landmark, forbidden, relaxed)
	if cs.is_empty() and not recent.is_empty():
		# recent 窗口耗尽：只放开 recent；forbidden（同屏前排同卡）永不放开
		cs = candidates(stage, cards, [], allow_landmark, forbidden, relaxed)
	if cs.is_empty():
		return ""
	return _pick_from(cs, cards, rng, allow_landmark, landmark_chance)


## 带宽度上限的选卡（布局 row1/row2 按原槽宽换卡、补缝按本层空槽宽）。
static func slot_pick(stage: String, cards: Dictionary, rng: RandomNumberGenerator,
		recent: Array, max_w: float, allow_landmark: bool = false,
		landmark_chance: float = DEFAULT_LANDMARK_CHANCE,
		forbidden: Array = [], relaxed: bool = false) -> String:
	var cs := candidates(stage, cards, recent, allow_landmark, forbidden, relaxed)
	cs = cs.filter(func(c: String) -> bool:
		return width_cells(cards[c]) <= max_w + 0.0001)
	if cs.is_empty() and not recent.is_empty():
		cs = candidates(stage, cards, [], allow_landmark, forbidden, relaxed).filter(
			func(c: String) -> bool: return width_cells(cards[c]) <= max_w + 0.0001)
	if cs.is_empty():
		return ""
	return _pick_from(cs, cards, rng, allow_landmark, landmark_chance)


## 候选集内选择：地标按 chance 单独抽，普通卡按 rank 权重抽。
static func _pick_from(cs: Array[String], cards: Dictionary, rng: RandomNumberGenerator,
		allow_landmark: bool, landmark_chance: float) -> String:
	var landmarks: Array[String] = []
	var normal: Array[String] = []
	for c: String in cs:
		if is_landmark(c, cards[c]):
			landmarks.append(c)
		else:
			normal.append(c)
	if allow_landmark and not landmarks.is_empty() and rng.randf() < landmark_chance:
		return landmarks[rng.randi_range(0, landmarks.size() - 1)]
	var pool: Array[String] = normal if not normal.is_empty() else landmarks
	if pool.is_empty():
		return ""
	var total := 0.0
	for c: String in pool:
		total += _weight(c, cards[c])
	var roll := rng.randf() * total
	for c: String in pool:
		roll -= _weight(c, cards[c])
		if roll <= 0.0:
			return c
	return pool[pool.size() - 1]


static func _weight(card: String, meta: Dictionary) -> float:
	var c := classify(card, meta)
	if bool(c["landmark"]):
		return LANDMARK_WEIGHT
	var rank := clampi(int(c["rank"]), 0, WEIGHT_BY_RANK.size() - 1)
	return float(WEIGHT_BY_RANK[rank])
