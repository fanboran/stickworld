extends RefCounted
## hd2d_stage_model.gd —— HD-2D 纵深分层的 Stage 模型（纯静态，零场景依赖）。
##
## 单一真相源：七个 Stage 的词汇、z 轴锚点/带宽、尺度系数、材质空气透视强度、LOD 档、
## 背景层 z 推导，以及“这张表是否自洽”的单调性校验。摆街（placer/layout/walls/clouds）
## 与后续 BackdropSolver 都从这里取层 z，不再各自写 `SKYLINE_Z - GAP * i` 的字面量。
##
## Stage 词汇（沿用设计口径）：
##   foreground / walk / transition / front_row / back_row_1 / back_row_2 / horizon
##
## 深度序（本作的几何事实，近 → 远）：
##   foreground → walk → front_row → transition → back_row_1 → back_row_2 → horizon
## 为什么 transition 在 front_row 之后：本作前排是临街的近排建筑，过渡带
## （绿篱/栅栏/树/路灯/花池）落在**前排楼脚与 bg1 之间**（z≈-2.2~-4.8），
## 是前后排之间的“后院/侧院”读法，不是在街道与前排之间。
##
## 尺度口径：scale 是“该 Stage 的资产相对自身基准卡”的缩放，不是跨资产类别的
## 统一距离缩放。前排/行走/前景=1.0；过渡带是道具类，0.92（0.90~0.95 档）；
## 背景三层是建筑类，0.94 > 0.86 > 0.78 严格递减。因此校验把
## “背景三层递减”和“过渡带落 0.90~0.95”分开查，不做跨类别的全局单调。
##
## 大气口径：atmos_mix 是材质级空气透视强度（0~1），按深度序非递减；
## fog 只允许 horizon 档（微雾边界见 docs/技术/架构/建筑管线/HD-2D纵深分层.md §六）。
##
## 视差口径：parallax 是"该 Stage 随相机横移的移动比例"（1.0 = 与世界同步，
## 0.2 = 远景只移动 20%）。正交相机没有天然视差，运行时按
## `parallax_shift_x(cam_x, stage)` 给纯视觉层加 x 偏移实现非匀速滚动；
## 只作用于背景/前景视觉层，碰撞、角色、建筑与地面逻辑一律按 factor 1.0 走。
## 近景可 >1.0（移动得比相机快），背景严格 <1.0 且按深度序递减。
##
## 本文件是 P0 契约的代码化；P1 只接线不改变现有渲染。当前消费方：parallax 由
## 野外多层背景（hd2d_wild_backdrop）消费，atmos_mix 由背景层装饰卡（hd2d_decor_cards）
## 消费；scale/fog 仍作为契约参数等待城市后景批与 P2/P3 接入。

## Stage 词汇表（设计口径顺序；深度序见 DEPTH_ORDER）
const STAGES: Array[String] = [
	"foreground", "walk", "transition", "front_row",
	"back_row_1", "back_row_2", "horizon",
]

## 深度序（近 → 远）：单调性校验按这个顺序走
const DEPTH_ORDER: Array[String] = [
	"foreground", "walk", "front_row", "transition",
	"back_row_1", "back_row_2", "horizon",
]

## 背景层数 / 层距（现行三层背景；P2 之前不变）
const BG_LAYERS := 3
const BG_LAYER_GAP := 3.5
## bg1 基线（前后景分界线，压屏幕下 1/3 线的世界锚）
const SKYLINE_Z := -6.73
## bg1 选卡的画面高上限（格）：排除塔楼/教堂/宫殿等“太抬高”卡（现行口径）
const BACK_ROW_1_MAX_H := 14.0
## 过渡带尺度允许区间（道具类，和前排不是同一尺度）
const TRANSITION_SCALE_MIN := 0.90
const TRANSITION_SCALE_MAX := 0.95
## horizon 微雾密度上限（只作用于 horizon 档；不是全局深雾）
const HORIZON_FOG_DENSITY_MAX := 0.18
## 视差系数允许区间：1.10 = 极近前景可略快于相机；0.0 = 完全钉在屏幕上
## （只对纯视觉背景层开放，交互层恒 1.0）
const PARALLAX_MIN := 0.0
const PARALLAX_MAX := 1.10

## Stage 定义。band = Vector2(近端 z, 远端 z)，近端 ≥ 远端；anchor_z 必须落在 band 内。
##   scale       该 Stage 资产相对自身基准卡的缩放
##   atmos_mix   材质级空气透视强度（0~1）
##   lod         0=L0 全量卡 / 1=L1 简化 / 2=L2 剪影 / 3=L3 天际线带
##   fog         是否允许该 Stage 使用微雾（仅 horizon 为 true）
##   parallax    该 Stage 随相机横移的比例（1.0 = 世界同步；越小越远）
const DEFS := {
	"foreground": {
		"anchor_z": 18.93, "band": Vector2(999.0, 16.0),
		"scale": 1.0, "atmos_mix": 0.0, "lod": 0, "fog": false,
		"parallax": 1.05,
	},
	"walk": {
		"anchor_z": 8.0, "band": Vector2(16.0, 2.4),
		"scale": 1.0, "atmos_mix": 0.0, "lod": 0, "fog": false,
		"parallax": 1.0,
	},
	"front_row": {
		"anchor_z": 0.6, "band": Vector2(2.4, -2.2),
		"scale": 1.0, "atmos_mix": 0.0, "lod": 0, "fog": false,
		"parallax": 1.0,
	},
	"transition": {
		"anchor_z": -3.5, "band": Vector2(-2.2, -4.8),
		"scale": 0.92, "atmos_mix": 0.0, "lod": 0, "fog": false,
		"parallax": 0.90,
	},
	"back_row_1": {
		"anchor_z": -6.73, "band": Vector2(-4.8, -8.48),
		"scale": 0.94, "atmos_mix": 0.18, "lod": 1, "fog": false,
		"parallax": 0.70,
	},
	"back_row_2": {
		"anchor_z": -10.23, "band": Vector2(-8.48, -11.98),
		"scale": 0.86, "atmos_mix": 0.34, "lod": 2, "fog": false,
		"parallax": 0.40,
	},
	"horizon": {
		"anchor_z": -13.73, "band": Vector2(-11.98, -999.0),
		"scale": 0.78, "atmos_mix": 0.50, "lod": 3, "fog": true,
		"parallax": 0.20,
	},
}

const LOD_NAMES: Array[String] = ["L0", "L1", "L2", "L3"]


## 第 li 层背景的基线 z（li=0 为 bg1；三层背景：bg1/bg2/bg3=horizon）
static func back_row_z(li: int) -> float:
	return SKYLINE_Z - BG_LAYER_GAP * float(li)


## 第 li 层背景对应的 Stage 名
static func back_row_stage(li: int) -> String:
	var i: int = 4 + clampi(li, 0, BG_LAYERS - 1)
	return DEPTH_ORDER[i]


## 取某 Stage 的完整定义（未知 Stage 返回空字典）
static func stage_def(stage: String) -> Dictionary:
	return DEFS.get(stage, {})


static func anchor_z(stage: String) -> float:
	return float(stage_def(stage).get("anchor_z", 0.0))


static func scale(stage: String) -> float:
	return float(stage_def(stage).get("scale", 1.0))


static func atmos_mix(stage: String) -> float:
	return float(stage_def(stage).get("atmos_mix", 0.0))


static func lod(stage: String) -> int:
	return int(stage_def(stage).get("lod", 0))


static func lod_name(stage: String) -> String:
	return LOD_NAMES[clampi(lod(stage), 0, LOD_NAMES.size() - 1)]


static func band(stage: String) -> Vector2:
	return stage_def(stage).get("band", Vector2.ZERO)


static func fog_allowed(stage: String) -> bool:
	return bool(stage_def(stage).get("fog", false))


static func parallax_factor(stage: String) -> float:
	return float(stage_def(stage).get("parallax", 1.0))


## 某层在该相机 x 处的视觉 x 偏移（格）：stage_x = cam_x × (1 − factor)。
## factor=1.0 → 0（与世界同步）；factor=0.2 → 相机横移 100 格时该层只被推 20 格
## （屏幕上表现为慢速滚动）。只给纯视觉层消费，碰撞/角色/建筑/地面不读本函数。
static func parallax_shift_x(cam_x: float, stage: String) -> float:
	return cam_x * (1.0 - parallax_factor(stage))


## 生产表自检：返回错误清单（空 = 通过）。BackdropSolver / 单测的守门入口。
static func validate() -> Array[String]:
	return validate_table(DEFS)


## 任意表自检（单测用坏表验证校验真的能拦住）：除 DEFS 外不读别的状态。
static func validate_table(defs: Dictionary) -> Array[String]:
	var errs: Array[String] = []
	if DEPTH_ORDER.size() != 7:
		errs.append("DEPTH_ORDER 必须有 7 档（实际 %d）" % DEPTH_ORDER.size())
	for s: String in STAGES:
		if not defs.has(s):
			errs.append("缺 Stage 定义: " + s)
		if not DEPTH_ORDER.has(s):
			errs.append("Stage 不在深度序: " + s)
	for s: String in DEPTH_ORDER:
		if not defs.has(s):
			continue
		var d: Dictionary = defs[s]
		var b: Vector2 = d.get("band", Vector2.ZERO)
		var a: float = float(d.get("anchor_z", 0.0))
		if b.x < b.y:
			errs.append("%s band 近端 < 远端" % s)
		if a > b.x + 0.0001 or a < b.y - 0.0001:
			errs.append("%s anchor_z %.2f 不在 band [%.2f, %.2f] 内" % [s, a, b.y, b.x])
		var sc: float = float(d.get("scale", 0.0))
		if sc <= 0.0:
			errs.append("%s scale 必须 > 0" % s)
		var am: float = float(d.get("atmos_mix", 0.0))
		if am < 0.0 or am > 1.0:
			errs.append("%s atmos_mix 越界: %.2f" % [s, am])
		var ld: int = int(d.get("lod", -1))
		if ld < 0 or ld >= LOD_NAMES.size():
			errs.append("%s lod 越界: %d" % [s, ld])
		var px: float = float(d.get("parallax", 1.0))
		if px < PARALLAX_MIN or px > PARALLAX_MAX:
			errs.append("%s parallax 越界: %.2f" % [s, px])
		# 交互层必须与世界同步：只有纯视觉背景/前景层允许 != 1.0
		if s in ["walk", "front_row"] and not is_equal_approx(px, 1.0):
			errs.append("%s 是交互层，parallax 必须 = 1.0（实际 %.2f）" % [s, px])
	# 视差按深度序非递增：越远移动越少；前景必须比行走层快
	for i in DEPTH_ORDER.size() - 1:
		if not defs.has(DEPTH_ORDER[i]) or not defs.has(DEPTH_ORDER[i + 1]):
			continue
		var pa: float = float(defs[DEPTH_ORDER[i]].get("parallax", 1.0))
		var pb: float = float(defs[DEPTH_ORDER[i + 1]].get("parallax", 1.0))
		if pa < pb - 0.0001:
			errs.append("%s→%s parallax 递增破序（%.2f → %.2f）" % [
				DEPTH_ORDER[i], DEPTH_ORDER[i + 1], pa, pb])
	if defs.has("foreground") and defs.has("walk"):
		var pf: float = float(defs["foreground"].get("parallax", 1.0))
		var pw: float = float(defs["walk"].get("parallax", 1.0))
		if pf <= pw:
			errs.append("foreground parallax 必须 > walk（%.2f vs %.2f）" % [pf, pw])
	# 深度序：z 严格递减、atmos 非递减、LOD 非递减、band 首尾相接
	for i in DEPTH_ORDER.size() - 1:
		var sa: String = DEPTH_ORDER[i]
		var sb: String = DEPTH_ORDER[i + 1]
		if not defs.has(sa) or not defs.has(sb):
			continue
		var da: Dictionary = defs[sa]
		var db: Dictionary = defs[sb]
		if float(da["anchor_z"]) <= float(db["anchor_z"]):
			errs.append("%s→%s z 未严格递减" % [sa, sb])
		if float(da["atmos_mix"]) > float(db["atmos_mix"]) + 0.0001:
			errs.append("%s→%s atmos_mix 递增破序" % [sa, sb])
		if int(da["lod"]) > int(db["lod"]):
			errs.append("%s→%s LOD 递增破序" % [sa, sb])
		var ba: Vector2 = da["band"]
		var bb: Vector2 = db["band"]
		if absf(ba.y - bb.x) > 0.0001:
			errs.append("%s→%s band 不连续（%.2f vs %.2f）" % [sa, sb, ba.y, bb.x])
	# 背景三层尺度严格递减（建筑类同一尺度链）
	if defs.has("back_row_1") and defs.has("back_row_2") and defs.has("horizon"):
		var s1: float = float(defs["back_row_1"]["scale"])
		var s2: float = float(defs["back_row_2"]["scale"])
		var s3: float = float(defs["horizon"]["scale"])
		if not (s1 > s2 and s2 > s3):
			errs.append("背景三层尺度未严格递减: %.2f / %.2f / %.2f" % [s1, s2, s3])
		# 背景三层视差也严格递减：三层必须能读出"越远滚得越慢"
		var p1: float = float(defs["back_row_1"].get("parallax", 1.0))
		var p2: float = float(defs["back_row_2"].get("parallax", 1.0))
		var p3: float = float(defs["horizon"].get("parallax", 1.0))
		if not (p1 > p2 and p2 > p3):
			errs.append("背景三层视差未严格递减: %.2f / %.2f / %.2f" % [p1, p2, p3])
	# 过渡带尺度档（道具类，不与建筑链比较）
	if defs.has("transition"):
		var st: float = float(defs["transition"]["scale"])
		if st < TRANSITION_SCALE_MIN or st > TRANSITION_SCALE_MAX:
			errs.append("transition scale %.2f 不在 [%.2f, %.2f]" % [
				st, TRANSITION_SCALE_MIN, TRANSITION_SCALE_MAX])
	# horizon 微雾边界：只有 horizon 允许 fog，且密度上限有界
	if HORIZON_FOG_DENSITY_MAX <= 0.0 or HORIZON_FOG_DENSITY_MAX > 0.18:
		errs.append("horizon 微雾密度上限越界: %.2f" % HORIZON_FOG_DENSITY_MAX)
	for s: String in DEPTH_ORDER:
		if not defs.has(s):
			continue
		if bool(defs[s].get("fog", false)) and s != "horizon":
			errs.append("只有 horizon 允许微雾，%s 违规开启" % s)
	if not fog_allowed("horizon"):
		errs.append("horizon 必须允许微雾")
	# 背景层 z 与 Stage 锚点同源
	if BG_LAYERS != 3:
		errs.append("BG_LAYERS 必须为 3（现行三层背景）")
	for li in BG_LAYERS:
		var st: String = back_row_stage(li)
		if absf(back_row_z(li) - anchor_z(st)) > 0.0001:
			errs.append("bg%d z %.2f 与 %s 锚点不一致" % [li + 1, back_row_z(li), st])
	return errs
