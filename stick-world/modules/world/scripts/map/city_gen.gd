class_name CityGen
extends RefCounted
## 初始城市生成器（建筑池按 docs/设计/系统/19-建筑规制与模块化拼接.md §六 的**级别规则表**
## 取；前排排布是涌现式需求链，不再与 Blender 侧脚本同算法）。
##
## 语义（创始人 2026-09-15 裁决 + 2026-11-26 涌现口径）：
##   · **建筑数量由需求决定，街长 = 需求楼排完的跨度 + 墙留边**，不写死、不设目标
##     街宽（不变量 #1：城市规模是涌现的，有多少建筑城市就多长）；
##   · 前排**首尾相接**：相邻楼间距恒为保底间隙 MIN_GAP，没有装饰性空档（不变量 #2：
##     大街不要有空白的地方）；合法空隙只有城门、显式通道、施工 / 废墟；中心广场是
##     楼前大铺装（该段楼后退），不是 x 空隙；
##   · 需求 = `front_demand`（街序卡名列表）；缺省由 demand_for_tier 从档位池取
##     **功能建筑**（区队列 + 浮动地标 + 行政厅），不补装饰、不补空档；
##   · 构建入口可传显式需求（经济 / 人口需求表接同一个口；本批只留接口）；
##   · 背景两层（row1/row2）随分区锚点落，跨度跟前排真实楼走。
##
## 选池铁律（级别窗口表 §三）：铁匠 3 级封顶、草棚/干草棚村舍进城消亡、
## 花店 town 起（DRESS）、仓库 city 起——别把村舍摆进首都。
## 行政槽：默认需求必含当级行政建筑（§二），候选按优先级取第一张**已烘卡**
## （未烘自动降级，不阻塞生成）。
##
## 生成时机：宿主首次进入该城时按**确定性种子**生成（多局尽量一致）。
##
## 管线分域（generate 只做编排，各段实现在同目录的纯函数域文件）：
##   city_gen_seq.gd    第 1~3 段   档位配置 / 侧位配平 / 区队列 / 需求序列
##   city_gen_layout.gd 第 4~5 段   前排首尾相接排布（城门收两端 / 墙宽由跨度推出）/ 背景两层
##   city_gen_dress.gd  第 6~7 段   街具与组装（插槽落位 / 组装修复）
## 成街规则（19 §八）的排序属主在 city_gen_street.gd（间距不再由成街规则给）；
##   city_gen_cards.gd  卡属性查询层（层数/材质/开间/体量级，卡库元数据优先；经济清单 → 卡的反查）
##   city_gen_live.gd   清单生成（generate_from_city：主街＝聚落经济清单的投影，不做凑街）
##
## 两条生成入口：generate 按需求铺街（村B / NPC 聚落 / 出图工位）；generate_from_city 按
## 聚落真实拥有的建筑铺街（玩家主街——街上有几栋楼、什么楼由经济清单决定，19 §九）。

const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")
const StreetDress := preload("res://modules/world/scripts/map/city_gen_dress.gd")
const LiveGen := preload("res://modules/world/scripts/map/city_gen_live.gd")
## 烘卡元数据检索链经 Hd2dAPI 契约（temp 优先 → 随包镜像兜底；audit_deps 口径
## ——跨模块只认 api.gd，不写 hd2d 内部资源路径字符串）
const _Hd2dAPI := preload("res://modules/hd2d/api.gd")


## 读卡元数据 JSON 数组：入口是 Hd2dAPI.load_meta（与 3D 世界加载同一入口、同一检索序——默认随包镜像
## → 烘焙工作区，预览模式反过来；两份不一致的提示也在那里打）。全缺返回空数组——调用侧各自兜底。
static func _read_meta(rel: String) -> Array:
	return _Hd2dAPI.load_meta(rel)


## 卡元数据表（卡 → cards.json 条目）：成街规则排前后比「像不像」查它（层数/
## 材质/开间以卡库为准；旧功能卡没写这两项的，由 city_gen_cards 的推算表兜底）。
## 清单是功能卡 + 组合卡两份合并（Hd2dAPI.load_card_meta：卡名去重先到先留；
## 组合卡子模块没检出时只有功能卡）。
static func card_meta() -> Dictionary:
	var out: Dictionary = {}
	for c: Variant in _Hd2dAPI.load_card_meta():
		out[str(c["card"])] = c
	return out


## 道具卡宽表（格 = props.json units[0]/32；兼当"已烘卡名集合"用——
## has()/is_empty() 语义与卡名集合一致，值=卡画面宽供组内肩并肩排布）。
## 街具节奏里的未烘卡由调用侧过滤。
static func prop_names() -> Dictionary:
	var out: Dictionary = {}
	for c: Variant in _read_meta("proto_hd2d/props.json"):
		out[str(c["card"])] = float(c["units"][0]) / 32.0
	return out


## 卡画面宽表（格）：读合并卡清单（功能卡 + 组合卡；以随包镜像为准，预览模式才读烘焙工作区），
## 全缺才落硬编码近似表（=旧 26 def × w+2.0，只够老池兜底——正常以随包镜像为准）
static func card_widths() -> Dictionary:
	var out: Dictionary = {}
	for c: Variant in _Hd2dAPI.load_card_meta():
		var name: String = str(c["card"])
		out[name] = float(c["units"][0]) / 32.0
	if out.is_empty():   # 兜底：全按 8 格
		for d: String in ["guildhall", "shop", "bakery", "tavern", "smithy1", "smithy2",
				"smithy3", "smithy4", "house", "cottage", "hayloft", "rowhouse",
				"townhouse", "barn", "windmill", "stable", "warehouse", "alchemy",
				"library", "mage_tower", "barracks", "shelter", "tower", "cathedral",
				"council_hall", "gatehouse"]:
			for w: int in [4, 6, 8, 12, 16]:
				out["%s_w%d" % [d, w]] = float(w) + 2.0
	return out


## 道具卡占地表：props.json footprint = [宽格, 纵深格]——杂物占格宽按**真实
## 地面占地宽**（footprint[0]）向上取整（画面宽含透视外扩，按它取整小件
## 虚占格子），贴楼脚 z 落深按纵深分量（footprint[1]）推导。
static func prop_footprints() -> Dictionary:
	var out: Dictionary = {}
	for c: Variant in _read_meta("proto_hd2d/props.json"):
		var fp: Variant = c.get("footprint", [1.5, 1.5])
		var fpa: Array = fp if fp is Array else [1.5, 1.5]
		out[str(c["card"])] = [float(fpa[0]) if fpa.size() > 0 else 1.5,
				float(fpa[1]) if fpa.size() > 1 else 1.5]
	return out


## 生成布局（tier ∈ 八档链，查 SeqPlan.TIERS；seed 确定性 → 多局尽量一致）。
## 返回 proto_hd2d 的 layout_data 契约（width_cells/buildings/props/trees）。
## front_demand：显式需求——按街序（最左 → 最右）的卡名列表；空 = 用 demand_for_tier
##   从档位池取默认需求（功能建筑，不补装饰 / 空档）。经济 / 人口需求表接这个口：
##   传进来的楼一栋不少、一栋不多，街长由它们排完的跨度决定。
## 编排顺序即管线域顺序；各段随机源独立按 seed 播种（同 seed 同 plan，确定性契约）；
## 段间共享中间态走局部 Dictionary 传递，无类级可变状态。
static func generate(tier: String, seed_v: int, prop_set: Dictionary = {},
		front_demand: Array = []) -> Dictionary:
	var widths := card_widths()
	var meta := card_meta()
	var prop_fp := prop_footprints()
	var conf: Dictionary = SeqPlan.resolve_profile(tier)
	var demand: Array = front_demand.duplicate()
	if demand.is_empty():
		demand = SeqPlan.demand_for_tier(tier, seed_v, widths, meta)
	# 4 需求 → 首尾相接的前排（城门收两端；街宽 = 跨度 + 墙留边）；5 背景两层随分区锚点落
	var front: Dictionary = StreetLayout._step_layout_front_row(demand, widths,
			SeqPlan.FLOAT_DEFS.get(tier, []))
	var bg_rng := RandomNumberGenerator.new()
	bg_rng.seed = seed_v
	var bg: Dictionary = StreetLayout._step_background_rows(conf["pools"], widths,
			front["placements"], bg_rng)
	# 6 街具/道具落位；7 组装 + 产物级重叠修复
	var prop_rng := RandomNumberGenerator.new()
	prop_rng.seed = seed_v ^ 0x5bd1e995
	var props: Array = StreetDress._step_street_props(tier, conf["pools"], prop_fp,
			prop_set, front["placements"], bg["zone_anchor"], int(front["width_cells"]), prop_rng)
	return StreetDress._step_assemble(tier, seed_v, prop_fp, front["placements"],
			bg["rows"], props, int(front["width_cells"]), front.get("plaza", {}))


## 该档默认需求（街序卡名列表）：功能建筑，不补装饰 / 空档；数量受 INGAME_FRONT_CAP
## 约束（上限不是目标）。供出图工位 / 测试 / 后续经济需求表对照。
static func demand_for_tier(tier: String, seed_v: int = 0) -> Array:
	return SeqPlan.demand_for_tier(tier, seed_v, card_widths(), card_meta())


## 该档选池：六区卡名合并去重（顺序＝ZONE_POOLS 分区的书写序，取卡只看成员资格）。
## 主街选卡的候选上限——组合卡只从这些卡里上街；背景剪影仍按分区各取各的池。
static func _pool_names(pools: Dictionary) -> Array:
	var out: Array = []
	for zone: String in pools:
		for c: Variant in pools[zone]:
			if not out.has(str(c)):
				out.append(str(c))
	return out


## 按聚落经济清单生成主街（19 §九 规模涌现：楼是建出来的，开局只有它真有的那几栋）。
## 输出与 generate 同一 layout_data 契约；前排条目另带经济身份 instance_id / econ_type /
## storeys（物化与对账用）。各段与口径（不做同卡去重 / 街宽下限 / 增量稳定）见 city_gen_live.gd。
##   left / right：EconomyAPI.get_city_layout() 的两翼，条目 {type, instance_id[, storeys]}，
##     下标 0 离街心最近（清单就是行政厅的两侧，厅本身不在里面——见 hall）；
##   hall：街心的行政厅（同构条目），空字典＝无厅，两翼从原点向外排；
##   tier：街具规则与 plan.tier 取的档（主街沿用宿主 city_tier，不决定楼数）；该档选池同时
##     是前排选卡的候选上限（楼仍全部上街，只是不抽池外的卡）。
static func generate_from_city(left: Array, right: Array, seed_v: int,
		prop_set: Dictionary = {}, hall: Dictionary = {}, tier: String = "townlet") -> Dictionary:
	var widths := card_widths()
	var meta := card_meta()
	var prop_fp := prop_footprints()
	var conf: Dictionary = SeqPlan.resolve_profile(tier)
	var placed: Dictionary = LiveGen._step_place(left, right, hall, widths, meta,
			_pool_names(conf["pools"]))
	var bg_rng := RandomNumberGenerator.new()
	bg_rng.seed = seed_v
	var bg: Dictionary = LiveGen._step_backdrop(tier, placed["placements"], widths, bg_rng)
	var prop_rng := RandomNumberGenerator.new()
	prop_rng.seed = seed_v ^ 0x5bd1e995
	var props: Array = LiveGen._step_props(tier, placed, prop_fp, prop_set, prop_rng)
	return LiveGen._step_assemble(tier, seed_v, prop_fp, placed, bg["rows"], props)
