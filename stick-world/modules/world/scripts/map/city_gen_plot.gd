extends RefCounted
## 城市生成·地块参数域（city_gen 的横切只读域，排布 / 清单 / 组装三处共用）。
##
## 每栋前排楼有一块 **plot（地块）**：前宽（沿用卡画面宽）、进深 `depth_m`、退线
## `setback`（z 方向，格）、侧院 `side_gap`（inner 侧，格）、门口路缘开口 `curb_cut`
## （开口宽 + 浅支路长）。参数只由「卡名 + 内到外座号 + 街道侧」哈希推出：同座楼每次
## 重建同一块地，加楼只动外侧 → 已有地块不挪（增量稳定契约，city_gen_live 同口径）。
##
## 三条多样性下限靠**座号序列**兑现（不靠抽签碰运气，测试可断言）：
##   · 退线：左右两侧各一条 8 座循环，任何相邻座退线不同、任一侧首三座两两不同
##     → 同街前排 z 至少有 3 个不同值（≥3 栋时成立），整条街面不再一条线；
##   · 进深：族深区间内按座号取 3 个档位（lo / 偏高 / 中），两侧错开一档 → 同族相邻
##     楼进深不同，同街至少 2 档；相邻楼允许结「同 plot 组」共享进深（组装域解析）；
##   · 路缘开口：每侧最靠街心的第一栋必出（街面读法锚点），其余按分区概率抽。
##
## 进深共享组只在组装域（city_gen_dress）按「与内侧邻楼同族区间相交 + 哈希」结组：
## 本域只给判定提示 `join_depth`，实际进深由组装域依组写回（本域无状态、不知道邻居）。
##
## 口径：1 格 = 0.42 米（与 city_gen_cards.M_PER_CELL 同源）。纯静态纯函数，零状态。

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")

## 格 → 米（与卡属性域同源；两边改一处须同步）
const M_PER_CELL := 0.42
## 贴路缘的建筑基线 z（格）：路缘石线 BAND_SIDEWALK.y=1.95 之内再留 0.6 格
const CURB_Z := 1.35
## 退线循环（格）：两侧错开；任一侧相邻两座不同、首三座两两不同（见文件头）
const SETBACK_CYCLE := {
	-1: [0.0, 1.5, 3.0, 0.5, 2.0, 1.0, 2.5, 1.0],
	1: [1.0, 2.5, 0.0, 1.5, 3.0, 0.5, 2.0, 3.0],
	0: [0.5, 2.0, 3.0, 1.0, 2.5, 0.0, 1.5, 2.5],
}
## 退线抖动（格，< 档距 0.5，不破坏退线档的区分）
const SETBACK_JITTER := 0.08
## 侧院（格）：多数贴墙，约三分之一留 0.5~1 格窄院
const SIDE_GAPS := [0.0, 0.0, 0.0, 0.0, 0.5, 1.0]
## 侧院上限（格）：live 排布「贴外墙」判据的上限，与 city_gen_live / 测试同源
const SIDE_GAP_MAX := 1.0
## 进深档位（族区间内的取点）：lo / 偏高 / 中——同族相邻座位错档
const DEPTH_TIER_T := [0.0, 0.85, 0.45]
## 相邻楼共享进深的概率（同 plot 组；两族进深区间须相交）
const JOIN_CHANCE := 0.4
## 族进深区间（米）：酒馆 / 仓库 / 谷仓深，作坊 / 店面浅；缺省按民居中档
const DEPTH_M := {
	"tavern": [9.0, 13.0], "warehouse": [10.0, 15.0], "barn": [9.0, 14.0],
	"stable": [8.0, 12.0], "inn_post": [8.0, 12.0], "coach_house": [9.0, 13.0],
	"guildhall": [10.0, 16.0], "town_hall": [12.0, 18.0], "council_hall": [10.0, 15.0],
	"market_hall": [10.0, 15.0], "theatre": [12.0, 18.0], "bathhouse": [10.0, 15.0],
	"academy": [12.0, 18.0], "library": [10.0, 16.0], "barracks": [10.0, 16.0],
	"mint": [10.0, 16.0], "cathedral": [14.0, 22.0], "abbey": [14.0, 20.0],
	"observatory": [8.0, 12.0], "governor_palace": [16.0, 24.0],
	"imperial_palace": [18.0, 26.0], "arena": [20.0, 30.0],
	"house": [6.0, 9.0], "cottage": [5.0, 7.5], "townhouse": [6.0, 9.0],
	"rowhouse": [6.0, 9.0], "hayloft": [6.0, 9.0], "shelter": [3.5, 5.5],
	"waystation": [5.0, 8.0], "shop": [5.5, 8.5], "flower_shop": [5.0, 7.5],
	"bakery": [6.0, 9.0], "alchemy": [4.0, 6.5], "windmill": [5.0, 8.0],
	"tower": [5.0, 8.0], "mage_tower": [5.0, 8.0], "belfry": [5.0, 8.0],
}
## 缺省族深区间（米）
const DEFAULT_DEPTH := [6.0, 9.0]
## 锻炉系（smithy1~4）归作坊浅档（米）
const SMITHY_DEPTH := [4.5, 7.0]
## 路缘开口宽度（格）与浅支路长（米，最浅 0.3 米级）
const CURB_CUT_W := [1.3, 2.6]
const SPUR_M := [0.35, 0.6, 0.95]
## 路缘开口概率（按分区；每侧首座恒出，不受本表限制）
const CURB_CHANCE := {"market": 0.55, "craft": 0.6, "production": 0.55,
	"storage": 0.5, "living": 0.22, "core": 0.5}
## 无临街门的族：不设门口路缘开口（城门 / 塔 / 风车不是沿街店面）
const NO_DOOR := ["gatehouse", "tower", "belfry", "mage_tower", "windmill", "observatory"]


## 族进深区间（米）；smithy1~4 与小族缺省走本函数的兜底，不在表里逐条抄
static func depth_range(fam: String) -> Vector2:
	var r: Variant = DEPTH_M.get(fam, null)
	if r is Array:
		return Vector2(float(r[0]), float(r[1]))
	if fam.begins_with("smithy"):
		return Vector2(float(SMITHY_DEPTH[0]), float(SMITHY_DEPTH[1]))
	return Vector2(float(DEFAULT_DEPTH[0]), float(DEFAULT_DEPTH[1]))


## 地块参数：rank = 本侧由内向外的座号（0 = 最靠街心），side = -1 左 / 1 右 / 0 街心。
## 返回 {depth_m, depth, setback, side_gap, curb_cut, curb_w, spur, join_depth, z}。
##   · depth_m 米、depth 格（0.01 吸附）；z = CURB_Z − setback − 抖动（格）；
##   · curb_w 格、spur 格（≥ 0.3 米）；join_depth = 组装域结组提示（见文件头）。
static func plot_for(card: String, rank: int, side: int) -> Dictionary:
	var fam := Cards.family(card)
	var r := maxi(rank, 0)
	var sd: int = -1 if side < 0 else (1 if side > 0 else 0)
	var cycle: Array = SETBACK_CYCLE[sd]
	var setback: float = float(cycle[r % cycle.size()])
	var jitter: float = _unit(card, r, sd, "z") * SETBACK_JITTER
	var dr := depth_range(fam)
	var tier_i: int = (r * 2 + (1 if sd > 0 else 0)) % DEPTH_TIER_T.size()
	var t: float = float(DEPTH_TIER_T[tier_i]) + (_unit(card, r, sd, "d") - 0.5) * 0.06
	var depth_m := snappedf(lerpf(dr.x, dr.y, clampf(t, 0.0, 1.0)), 0.1)
	var zone := Cards.zone_of(fam)
	var gap_i: int = mini(int(_unit(card, r, sd, "gap") * float(SIDE_GAPS.size())),
			SIDE_GAPS.size() - 1)
	var side_gap: float = float(SIDE_GAPS[gap_i])
	var door := not NO_DOOR.has(fam)
	var cut: bool = door and (r == 0 \
			or _unit(card, r, sd, "cut") < float(CURB_CHANCE.get(zone, 0.4)))
	var cut_w := 0.0
	var spur := 0.0
	if cut:
		cut_w = snappedf(lerpf(float(CURB_CUT_W[0]), float(CURB_CUT_W[1]),
				_unit(card, r, sd, "cw")), 0.1)
		var si: int = mini(int(_unit(card, r, sd, "sp") * float(SPUR_M.size())),
				SPUR_M.size() - 1)
		spur = snappedf(float(SPUR_M[si]) / M_PER_CELL, 0.01)
	return {
		"depth_m": depth_m,
		"depth": snappedf(depth_m / M_PER_CELL, 0.01),
		"setback": setback,
		"side_gap": side_gap,
		"curb_cut": cut,
		"curb_w": cut_w,
		"spur": spur,
		"join_depth": r > 0 and _unit(card, r, sd, "join") < JOIN_CHANCE,
		"z": snappedf(CURB_Z - setback - jitter, 0.01),
	}


## 侧院（格）：排布/清单两处排 x 用；rank < 0（街心 / 城门 / 杂物）不给侧院
static func side_gap_for(card: String, rank: int, side: int) -> float:
	if rank < 0:
		return 0.0
	return float(plot_for(card, rank, side)["side_gap"])


## 两族进深区间是否相交（共享进深的前提：作坊不跟仓库共享深地块）
static func ranges_overlap(a: Vector2, b: Vector2) -> bool:
	return a.x <= b.y + 0.001 and b.x <= a.y + 0.001


## 哈希取 [0,1) 单位量（卡名 + 座号 + 街侧 + 用途盐；不吃全局随机源）
static func _unit(card: String, rank: int, side: int, salt: String) -> float:
	return float(posmod(hash("%s|%d|%d|%s" % [card, rank, side, salt]), 10007)) / 10007.0
