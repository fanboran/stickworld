extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：CityGen 八档全链不变量（规划表完整性 / 卡库元数据链 / 产物几何）。
##
## 与 test_city_gen.gd 分工：那套按 _step 域做细粒度单测（hamlet/burgh/city 取样），
## 本套按**八档 × 多 seed 的最终产物**做端到端不变量锁定——找的是"档位池被静默
## 吞掉/背景排越墙线/产物级修复级联"这类跨步骤才暴露的问题（P2c 验收线）：
##   1. 规划表完整性：TIERS ↔ ZONE_POOLS ↔ FLOAT_DEFS 键集一致、行政候选非空
##   2. 卡库元数据链：所有池/浮动/城门用卡都在 card_widths() 里（防元数据检索链
##      断链 → 高档池被"未烘过滤"静默清空——本批根因，capital/metropolis 曾连
##      总督府/帝国宫殿都生成不出来）
##   3. 产物几何（8 档 × 3 seed）：前排整格/零重叠/街宽内；背景两排零重叠/不越
##      街宽；街道两端是城门；行政槽在产物中
##   4. 街具插槽容量 / AABB 零穿模 / 门廊走廊为空 + 契约键（plan 结构）
##   5. 物化链：各档行政卡可物化为行政厅实体；池内映射表外的 def 均已显式登记
##      为纯视觉（选池换卡若换到映射表外，行政厅/工位宿主会被静默跳过）
##   6. 游戏内链路：进图实际生成的街只用三档、浮动名单不扩、前排栋数不超上限
##      （街的规模不由档位表/选池往上加）
##
## batch 准入：纯逻辑（CityGen 全静态纯函数读盘元数据），零 autoload 触碰。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")
const StreetSlots := preload("res://modules/world/scripts/map/city_gen_slots.gd")
const StreetProps := preload("res://modules/world/scripts/map/city_gen_props.gd")
## 卡属性查询层：壳体卡的 def 推导与 dress 组装同一套算法（family(完整卡名)）
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
## plan 物化的管线 def → 运行时 def 反查（物化层与它同口；未收录 = 纯视觉卡）
const _BuildingGenAPI := preload("res://modules/building_gen/api.gd")

const TIERS: Array[String] = ["hamlet", "village", "townlet", "town",
		"burgh", "city", "capital", "metropolis"]
const SEEDS: Array[int] = [11, 22, 33]

## 纯视觉管线 def：在选池里出现、但**按设计**不物化成实体的卡（店面/酒馆/教堂/
## 城防/驿站等暂无运行时实体的族）。选池里新出现的映射表外 def 必须在此显式登记
## ——要么它本就只做视觉，要么补 `building_gen/api.gd` 的 `_PIPELINE_DEF_MAP`；
## 两者都不做，就会重演"行政阶梯换 town_hall 后镇政厅悄悄失去实体"。
const VISUAL_ONLY_DEFS: Array[String] = [
	"abbey", "academy", "bakery", "belfry", "cathedral", "chapel", "coach_house", "flower_shop",
	"gatehouse", "library", "mage_tower", "mint", "observatory", "stable", "tavern",
	"tower", "waystation", "windmill",
	"shop", "shop_apothecary", "shop_books", "shop_butchery", "shop_carpenter",
	"shop_jeweller", "shop_tailor", "shop_weapons",
]

## 游戏内各档前排栋数上限（不含两端城门楼）：回退"放开民居重复上限"后游戏内
## 逐街实测的最大值。C9（镇档起乱石砌为主流）换池后重测：town 20→21、city 27→28——
## 街宽不变，增多来自池里不同卡更多、去重落选更少（同口径的实测最大值）。
## 街长不靠选池/浮动名单/重复同名卡往上加——楼不够多样时宁可街短；街的规模最终由
## 聚落真实拥有的建筑决定。
const INGAME_FRONT_CAP := {"townlet": 18, "town": 21, "city": 28}
## 游戏内三档的浮动建筑名单（既有口径）：市政/科研/宗教/宫殿类的窗口首现不进
## 游戏内，体量等级定档后再接。
const INGAME_FLOATS := {
	"townlet": ["abbey_w24", "cathedral_w8", "mage_tower_w8", "tower_w6"],
	"town": ["cathedral_w16", "mage_tower_w8", "tower_w6"],
	"city": ["cathedral_w16", "mage_tower_w8", "tower_w6", "library_w12"],
}

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("规划表: 八档键集一致 + 行政候选非空 + 分区计数非负", _test_tier_tables)
	_runner.add_test("卡库: 池/浮动/城门用卡全部已烘（元数据链不断）", _test_pool_cards_baked)
	_runner.add_test("产物: 8 档 × 3 seed 前排整格/零重叠/街宽内", _test_front_geometry)
	_runner.add_test("产物: 8 档 × 3 seed 背景两排零重叠/不越街宽", _test_background_geometry)
	_runner.add_test("产物: 8 档 × 3 seed 城门在两端 + 行政槽存在", _test_gates_and_admin)
	_runner.add_test("物化: 各档行政槽可物化 + 池内映射表外 def 均已登记为纯视觉",
			_test_materializable)
	_runner.add_test("游戏内: 可达档 ⊆ 三档 + 浮动名单不扩 + 前排栋数不超上限",
			_test_ingame_chain)
	_runner.add_test("产物: 8 档 × 3 seed 街具插槽/AABB/走廊 + 契约键", _test_props_and_contract)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 用例 ────────────────────────────

func _test_tier_tables() -> void:
	var tier_keys: Array = SeqPlan.TIERS.keys()
	var pool_keys: Array = SeqPlan.ZONE_POOLS.keys()
	var float_keys: Array = SeqPlan.FLOAT_DEFS.keys()
	_runner.assert_equal(tier_keys.size(), TIERS.size(), "TIERS 恰八档")
	for t: String in TIERS:
		_runner.assert_true(SeqPlan.TIERS.has(t), "TIERS 含 " + t)
		_runner.assert_true(SeqPlan.ZONE_POOLS.has(t), "ZONE_POOLS 含 " + t)
		_runner.assert_true(SeqPlan.FLOAT_DEFS.has(t), "FLOAT_DEFS 含 " + t)
		_runner.assert_false((SeqPlan.TIERS[t]["admin"] as Array).is_empty(),
				"%s 行政候选非空" % t)
		for z: String in SeqPlan.TIERS[t]["zones"]:
			_runner.assert_true(SeqPlan.ZONE_POOLS[t].has(z), "%s 分区池含 %s" % [t, z])
	_runner.assert_equal(tier_keys.size(), pool_keys.size(), "TIERS/ZONE_POOLS 同档数")
	_runner.assert_equal(tier_keys.size(), float_keys.size(), "TIERS/FLOAT_DEFS 同档数")


## 元数据链锁：CityGen 的 widths/pools 消费必须覆盖全部布局用卡——
## 缺一张 = 该 def 在 _step_zone_queues 的 widths.has 过滤中被静默吞掉
func _test_pool_cards_baked() -> void:
	var widths: Dictionary = CityGen.card_widths()
	_runner.assert_gt(widths.size(), 40, "卡库宽度表规模正常（≥40 卡）")
	for t: String in TIERS:
		for z: String in SeqPlan.ZONE_POOLS[t]:
			for d: String in SeqPlan.ZONE_POOLS[t][z]:
				_runner.assert_true(widths.has(d), "%s/%s 池卡已烘: %s" % [t, z, d])
		for d: String in SeqPlan.FLOAT_DEFS[t]:
			_runner.assert_true(widths.has(d), "%s 浮动卡已烘: %s" % [t, d])
		for d: String in SeqPlan.TIERS[t]["admin"]:
			_runner.assert_true(widths.has(d), "%s 行政候选已烘: %s" % [t, d])
	_runner.assert_true(widths.has(StreetLayout.GATE_DEF),
			"城门卡已烘: " + StreetLayout.GATE_DEF)
	var prop_set: Dictionary = CityGen.prop_names()
	_runner.assert_gt(prop_set.size(), 20, "道具卡表规模正常（≥20 件）")


func _test_front_geometry() -> void:
	var props: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props)
			var wall: float = float(plan["width_cells"]) * 0.5
			var front: Array = []
			for b: Variant in plan["buildings"]:
				if int(b["row"]) == 0:
					front.append(b)
			_runner.assert_gt(front.size(), 4, "%s/%d 前排非退化" % [t, seed_v])
			front.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
			for i: int in front.size():
				var b: Dictionary = front[i]
				# 整格吸附（创始人：建筑位置必须整格摆放）
				_runner.assert_true(is_equal_approx(float(b["x"]), roundf(float(b["x"]))),
						"%s/%d 前排整格: %s@%s" % [t, seed_v, b["card"], b["x"]])
				_runner.assert_gt(float(b["cells"]), 0.0, "cells 为正")
				# 街宽内：前排不可能越墙线（width_cells 已含两侧墙留边）
				var l: float = float(b["x"]) - float(b["cells"]) * 0.5
				var r: float = float(b["x"]) + float(b["cells"]) * 0.5
				_runner.assert_true(l >= -wall and r <= wall,
						"%s/%d 前排街宽内: %s [%.1f,%.1f] ⊂ ±%.0f" % [
							t, seed_v, b["card"], l, r, wall])
				if i > 0:
					var gap: float = float(b["x"]) - float(front[i - 1]["x"]) \
							- (float(b["cells"]) + float(front[i - 1]["cells"])) * 0.5
					_runner.assert_true(gap >= StreetLayout.MIN_GAP - 0.02,
							"%s/%d 前排零重叠（间隙 %.3f）" % [t, seed_v, gap])


func _test_background_geometry() -> void:
	var props: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props)
			var wall: float = float(plan["width_cells"]) * 0.5
			var rows := {1: [], 2: []}
			for b: Variant in plan["buildings"]:
				var row: int = int(b["row"])
				if rows.has(row):
					rows[row].append(b)
			for row: int in [1, 2]:
				var bs: Array = rows[row]
				_runner.assert_gt(bs.size(), 3, "%s/%d bg%d 非退化" % [t, seed_v, row])
				bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
				var maxr := -INF
				for b: Variant in bs:
					maxr = maxf(maxr, float(b["x"]) + float(b["cells"]) * 0.5)
				var l: float = float(bs[0]["x"]) - float(bs[0]["cells"]) * 0.5
				_runner.assert_true(l >= -wall and maxr <= wall,
						"%s/%d bg%d 不出街宽: [%.1f,%.1f] ⊂ ±%.0f" % [
							t, seed_v, row, l, maxr, wall])
				for i: int in range(1, bs.size()):
					var gap: float = float(bs[i]["x"]) - float(bs[i - 1]["x"]) \
							- (float(bs[i]["cells"]) + float(bs[i - 1]["cells"])) * 0.5
					_runner.assert_true(gap >= StreetLayout.MIN_GAP - 0.03,
							"%s/%d bg%d 零重叠（间隙 %.3f）" % [t, seed_v, row, gap])


func _test_gates_and_admin() -> void:
	var props: Dictionary = CityGen.prop_names()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props)
			var front: Array = []
			for b: Variant in plan["buildings"]:
				if int(b["row"]) == 0:
					front.append(b)
			front.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
			_runner.assert_equal(str(front[0]["card"]), StreetLayout.GATE_DEF,
					"%s/%d 最左是城门" % [t, seed_v])
			_runner.assert_equal(str(front[front.size() - 1]["card"]), StreetLayout.GATE_DEF,
					"%s/%d 最右是城门" % [t, seed_v])
			# 行政槽：该档第一张已烘行政候选必在产物中
			var widths: Dictionary = CityGen.card_widths()
			var admin := ""
			for d: String in SeqPlan.TIERS[t]["admin"]:
				if widths.has(d):
					admin = d
					break
			var found := false
			for b: Variant in front:
				if str(b["card"]) == admin:
					found = true
					break
			_runner.assert_true(found, "%s/%d 行政槽在产物中: %s" % [t, seed_v, admin])


## 物化链不变量：plan 前排条目经 `def` 反查运行时 def 才会物化成 Building 实体
## （工位/交互/注册表的宿主）。① 该档实际取用的行政卡必须能物化——行政厅是
## hall 家族唯一的确定性场景宿主；② 选池/浮动/行政候选里映射表外的 def 必须在
## VISUAL_ONLY_DEFS 里登记（静态全量检查，不靠 seed 取样）。
func _test_materializable() -> void:
	var widths: Dictionary = CityGen.card_widths()
	for t: String in TIERS:
		var admin := ""
		for d: String in SeqPlan.TIERS[t]["admin"]:
			if widths.has(d):
				admin = d
				break
		var admin_def: String = admin.rsplit("_w", true, 1)[0]
		_runner.assert_equal(_BuildingGenAPI.runtime_def_for_pipeline(admin_def), "grand_hall",
				"%s 行政卡 %s 可物化为行政厅实体" % [t, admin])
		var cards: Array = [StreetLayout.GATE_DEF]
		for z: Variant in SeqPlan.ZONE_POOLS[t]:
			cards.append_array(SeqPlan.ZONE_POOLS[t][z])
		cards.append_array(SeqPlan.FLOAT_DEFS[t])
		cards.append_array(SeqPlan.TIERS[t]["admin"])
		var stray: Array[String] = []
		for c: Variant in cards:
			# def 推导与 dress 组装同口径：壳体卡按开口归族（family 吃完整卡名），
			# 其余卡去 _wN——物化层拿到的就是这里算出的同一个 def
			var card: String = str(c)
			var def: String = Cards.family(card) if card.begins_with("shell_") \
					else card.rsplit("_w", true, 1)[0]
			if _BuildingGenAPI.runtime_def_for_pipeline(def).is_empty() \
					and not VISUAL_ONLY_DEFS.has(def) and not stray.has(def):
				stray.append(def)
		stray.sort()
		_runner.assert_true(stray.is_empty(),
				"%s 池内映射表外 def 均已登记为纯视觉: %s" % [t, ", ".join(stray)])


## 游戏内链路口径：进图实际生成的街（map_id → 档 + hash 种子，与
## Hd2dStreetMap._apply_hd_layout 同式）。① 可达的档只有三档——其余五档只有
## 出图工位用；② 三档的浮动名单不扩；③ 每条街的前排栋数不超过 INGAME_FRONT_CAP。
func _test_ingame_chain() -> void:
	var props: Dictionary = CityGen.prop_names()
	var streets: Array = []   # [map_id, tier]
	for mid: String in Hd2dStreetMap.DIRECT_LAYOUT_MAP_IDS:
		streets.append([mid, "townlet"])   # 壳场景默认档（主街/村B）
	for mid: String in Hd2dStreetMap.SETTLEMENT_TIERS:
		streets.append([mid, str(Hd2dStreetMap.SETTLEMENT_TIERS[mid])])
	_runner.assert_false(streets.is_empty(), "游戏内街清单非空")
	for s: Variant in streets:
		var tier := str(s[1])
		var cap: int = int(INGAME_FRONT_CAP.get(tier, 0))
		_runner.assert_true(cap > 0, "游戏内可达的档已登记上限: %s（%s）" % [tier, s[0]])
		var plan: Dictionary = CityGen.generate(tier, hash("city:" + str(s[0])), props)
		var n := 0
		for b: Variant in plan["buildings"]:
			if int(b["row"]) == 0 and str(b["card"]) != StreetLayout.GATE_DEF:
				n += 1
		_runner.assert_true(n <= cap, "%s（%s）前排 %d 栋 ≤ 上限 %d" % [s[0], tier, n, cap])
	for tier: String in INGAME_FLOATS:
		var cur: Array = (SeqPlan.FLOAT_DEFS[tier] as Array).duplicate()
		var want: Array = (INGAME_FLOATS[tier] as Array).duplicate()
		cur.sort()
		want.sort()
		_runner.assert_true(cur == want, "%s 浮动名单 = 游戏内既有口径（实 %s）" % [tier, cur])


func _test_props_and_contract() -> void:
	var props_set: Dictionary = CityGen.prop_names()
	var prop_fp: Dictionary = CityGen.prop_footprints()
	for t: String in TIERS:
		for seed_v: int in SEEDS:
			var plan: Dictionary = CityGen.generate(t, seed_v, props_set)
			_runner.assert_equal(int(plan["cell_w"]), 32, "契约 cell_w=32")
			_runner.assert_equal(str(plan["tier"]), t, "契约 tier 回显")
			_runner.assert_equal(int(plan["seed"]), seed_v, "契约 seed 回显")
			_runner.assert_true((plan["trees"] as Array).is_empty(), "trees 空")
			_runner.assert_gt(int(plan["width_cells"]), 40, "width_cells 正常")
			var props: Array = plan["props"]
			_runner.assert_gt(props.size(), 3, "%s/%d 街具有产出" % [t, seed_v])
			var blds := StreetSlots.from_plan(plan)
			var cors := StreetSlots.corridors(blds)
			_runner.assert_gt(cors.size(), 3, "%s/%d 门格走廊存在" % [t, seed_v])
			var slot_count: Dictionary = {}
			var aabbs: Array = []
			for i: int in props.size():
				var a: Dictionary = props[i]
				var card := str(a["card"])
				_runner.assert_true(is_equal_approx(float(a["x"]), snappedf(float(a["x"]), 0.1)),
						"道具 %s x 吸附 0.1" % card)
				var aa := _prop_aabb(a, prop_fp, props_set)
				for c_v: Variant in cors:
					_runner.assert_false(StreetSlots.overlap(aa,
						StreetSlots.corridor_aabb(c_v), 0.0),
						"%s/%d 走廊为空: %s" % [t, seed_v, card])
				for b_v: Variant in blds:
					var b: Dictionary = b_v
					_runner.assert_false(StreetSlots.facade_hit(float(a["x"]),
						float(a["z"]), (float(aa[1]) - float(aa[0])) * 0.5, b),
						"%s/%d 不穿楼: %s" % [t, seed_v, card])
				if a.has("slot"):
					var sid := str(a["slot"])
					slot_count[sid] = int(slot_count.get(sid, 0)) + 1
					_runner.assert_true(int(slot_count[sid]) <= StreetSlots.slot_cap(
						StreetSlots.slot_type(sid)),
						"%s/%d 插槽不超容量: %s" % [t, seed_v, sid])
				for other: Variant in aabbs:
					_runner.assert_false(StreetSlots.overlap(aa, other, 0.0),
						"%s/%d 道具 AABB 零重叠: %s" % [t, seed_v, card])
				aabbs.append(aa)


## 道具 AABB（测试口径）：占格杂物 = occ_cells 宽 × footprint 纵深；插槽件 =
## StreetProps.prop_half（与落位端同函数、同 prop_set）。
func _prop_aabb(pr: Dictionary, prop_fp: Dictionary, prop_set: Dictionary) -> Array:
	var x := float(pr["x"])
	var z := float(pr["z"])
	var fp: Array = prop_fp.get(str(pr["card"]), [1.5, 1.5])
	var half_z := maxf(float(fp[1]), 0.6) * 0.5
	if pr.has("occ_cells"):
		return [x - float(pr["occ_cells"]) * 0.5, x + float(pr["occ_cells"]) * 0.5,
			z - half_z, z + half_z]
	return StreetSlots.aabb(x, z, StreetProps.prop_half(str(pr["card"]), prop_fp, prop_set))
