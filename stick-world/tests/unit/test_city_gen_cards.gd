extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：CityGen 卡属性域（city_gen_cards）的归族用例——组合卡按配方名归族。
##
## 组合卡卡名形如 `shell_<材质段>_c_<配方>_v<变体>_w<格>_<开口>`：材质段可为混材
## `<底料>-<顶料>`；配方名自 `_c_` 到 `_v` 之间（town_hall 自带下划线，不能按下划线切）。
## 归族口径（本套件验收线）：
##   · 铁匠铺按材质定档（混材取底料）——沿用单块壳卡的「茅草 1 / 木 2 / 石 3 / 砖 4」；
##   · 客栈配方 inn 借驿站族 inn_post（体量区间表 / 物化映射 / 仓储语义都挂在它名下）；
##   · 乱石配方 `rubble_<原型>` 回到原型族（乱石锻炉 = 石造锻炉 smithy3）；
##   · 其余配方名就是族名。
## 另锁三件事：既有归族不回归；family_cards 能从对应族反查到组合卡；chapel 补进
## 体量区间与分区后，四张 chapel 卡的面宽落在 25~60 米区间内。
##
## batch 准入：纯逻辑（CityGen 全静态纯函数读盘元数据），零 autoload 触碰。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
@warning_ignore("shadowed_global_identifier")
const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("归族: 十五个配方各一张真实组合卡", _test_combo_recipes)
	_runner.add_test("归族: 铁匠铺按材质定档（混材取底料）", _test_combo_smithy_material)
	_runner.add_test("归族: 既有功能卡与单块壳体卡不回归", _test_legacy_families)
	_runner.add_test("归族: 乱石配方回原型族、乱石锻炉归石造锻炉", _test_rubble_families)
	_runner.add_test("卡库: family_cards 在组合卡族里捞得到卡", _test_family_cards)
	_runner.add_test("补表: chapel 体量区间 / 分区 / 卡宽合规", _test_chapel_tables)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 用例 ────────────────────────────

## 十五个配方各一张真实卡名（cards.json）：覆盖混材段与含下划线的配方名。
func _test_combo_recipes() -> void:
	var cases := {
		"shell_thatch_c_cottage_v5_w18_door_win": "cottage",
		"shell_stone-wood_c_house_v6_w21_door_win": "house",       # 混材段整段归族
		"shell_brick-wood_c_shop_v8_w30_door_win": "shop",         # 混材段 + 店面
		"shell_brick_c_tavern_v3_w35_door_win": "tavern",
		"shell_brick_c_bakery_v5_w36_door_win": "bakery",
		"shell_wood_c_smithy_v0_w31_door_forge": "smithy2",        # 木造 = 第二档
		"shell_wood_c_warehouse_v1_w35_gate": "warehouse",
		"shell_thatch_c_barn_v16_w32_gate": "barn",
		"shell_brick_c_guildhall_v4_w35_door_win": "guildhall",
		"shell_brick_c_inn_v10_w32_door_win": "inn_post",          # 配方别名借驿站族
		"shell_stone_c_town_hall_v0_w88_door_win": "town_hall",    # 配方名自带下划线
		"shell_stone_c_academy_v0_w75_door_win": "academy",
		"shell_stone_c_barracks_v2_w73_gate": "barracks",
		"shell_stone_c_chapel_v0_w64_door_win": "chapel",
		"shell_stone_c_cathedral_v0_w144_door_win": "cathedral",
		"shell_rubble_c_rubble_house_v4_w21_door_win": "house",           # 乱石民居回原型族
		"shell_rubble_c_rubble_town_hall_v13_w85_door_win": "town_hall",   # 乱石市政厅
		"shell_rubble_c_rubble_warehouse_v4_w35_gate": "warehouse",
		"shell_rubble_c_rubble_shop_v18_w21_door_win": "shop",           # 乱石店面
		"shell_rubble_c_rubble_tavern_v4_w31_door_win": "tavern",       # 乱石酒馆
		"shell_rubble_c_rubble_bakery_v2_w31_door_win": "bakery",       # 乱石面包房
		"shell_rubble_c_rubble_inn_v12_w32_door_win": "inn_post",       # 乱石客栈：别名回 inn，再借驿站族
		"shell_brick_c_brick_house_stepped_v0_w24_door_win": "house",       # 阶梯山墙民居回民居族
		"shell_brick_c_brick_guildhall_stepped_v0_w35_door_win": "guildhall",  # 阶梯山墙行会堂回行会族
	}
	for card: String in cases:
		_runner.assert_equal(Cards.family(card), str(cases[card]), "配方归族: " + card)


## 铁匠铺按材质定档，混材取底料。只有木造组合铁匠卡已烘；其余材质按卡名形态验
## 归族（family 是纯字符串判定，不要求卡在库里）。
func _test_combo_smithy_material() -> void:
	var cases := {
		"shell_thatch_c_smithy_v0_w31_door_forge": "smithy1",
		"shell_wood_c_smithy_v0_w31_door_forge": "smithy2",
		"shell_stone_c_smithy_v0_w31_door_forge": "smithy3",
		"shell_brick_c_smithy_v0_w31_door_forge": "smithy4",
		"shell_stone-wood_c_smithy_v0_w31_door_forge": "smithy3",  # 混材取底料 stone
		"shell_brick-wood_c_smithy_v0_w31_door_forge": "smithy4",  # 混材取底料 brick
		"shell_rubble_c_rubble_smithy_v2_w35_door_forge": "smithy3",  # 乱石配方先回 smithy，再按材质 = 石造
	}
	for card: String in cases:
		_runner.assert_equal(Cards.family(card), str(cases[card]), "铁匠材质定档: " + card)


## 既有归族不回归：旧功能卡去 _wN；单块壳体卡仍按开口 + 材质（材质段没有 _c_）。
func _test_legacy_families() -> void:
	_runner.assert_equal(Cards.family("smithy2_w8"), "smithy2", "功能卡按 _wN 去尾")
	_runner.assert_equal(Cards.family("shell_wood_f2_w18_door_forge"), "smithy2",
			"单块木造壳卡按开口 + 材质 = 铁匠二档")
	_runner.assert_equal(Cards.family("shell_thatch_f1_w18"), "cottage",
			"单块茅草壳卡 = 小宅")
	_runner.assert_equal(Cards.family("shell_rubble_f2_w24"), "house", "单块乱石壳卡 = 民宅")
	_runner.assert_equal(Cards.family("shell_rubble_f1_w24_door_forge"), "smithy3",
			"单块乱石锻炉壳卡 = 石造锻炉")
	_runner.assert_equal(Cards.family("shell_rubble_f2_w24_gate"), "warehouse", "单块乱石大门壳卡 = 仓库")


## 乱石族：四个乱石配方各一张卡，归族后都落进有体量区间的原型族；family_cards 从原型族反查得到
## 乱石卡（选卡时乱石卡与原型族的卡同池）；真实卡库里有乱石卡时，逐张核归族结果。
func _test_rubble_families() -> void:
	var cards: Array = [
		"shell_rubble_c_rubble_house_v4_w21_door_win", "shell_rubble_c_rubble_smithy_v2_w35_door_forge",
		"shell_rubble_c_rubble_warehouse_v4_w35_gate", "shell_rubble_c_rubble_town_hall_v13_w85_door_win",
		"shell_rubble_f2_w24", "shell_rubble_f1_w24_door_forge", "shell_rubble_f2_w24_gate",
	]
	var widths: Dictionary = {}
	for card: String in cards:
		widths[card] = 24
		var fam: String = Cards.family(card)
		_runner.assert_true(Cards.SIZE_CLASS.has(fam), "乱石卡 %s 归进有体量区间的族（得到 %s）" % [card, fam])
	_runner.assert_equal(Cards.zone_of(Cards.family("shell_rubble_c_rubble_house_v4_w21_door_win")), "living",
			"乱石民居归居住分区")
	_runner.assert_equal(Cards.zone_of(Cards.family("shell_rubble_c_rubble_town_hall_v13_w85_door_win")), "core",
			"乱石市政厅归核心分区")
	_runner.assert_true(_has_card_with(Cards.family_cards("house", widths), "_c_rubble_house_"),
			"house 族里有乱石民居组合卡")
	_runner.assert_true(_has_card_with(Cards.family_cards("smithy3", widths), "shell_rubble_f1_w24_door_forge"),
			"smithy3 族里有乱石锻炉壳卡")
	_runner.assert_true(_has_card_with(Cards.family_cards("smithy3", widths), "_c_rubble_smithy_"),
			"smithy3 族里有乱石铁匠铺组合卡")
	_runner.assert_true(_has_card_with(Cards.family_cards("warehouse", widths), "_c_rubble_warehouse_"),
			"warehouse 族里有乱石仓库组合卡")
	_runner.assert_equal(Hd2dMinimapStyle.type_for("shell_rubble"), Hd2dMinimapStyle.TYPE_RESIDENTIAL,
			"小地图样式收录乱石壳卡")
	var real: Dictionary = CityGen.card_widths()
	var n_rubble: int = 0
	for card: Variant in real.keys():
		if str(card).contains("rubble"):
			n_rubble += 1
			var fam: String = Cards.family(str(card))
			_runner.assert_true(Cards.SIZE_CLASS.has(fam), "真实卡库：乱石卡 %s 归进有体量区间的族" % card)
	if _has_card_with(real.keys(), "_c_"):
		_runner.assert_true(n_rubble > 0, "真实卡库（组合卡已检出）：里面有乱石卡")


## 卡库反查。主体用构造的卡宽表（纯函数断言）——组合卡在独立的子模块里，没初始化的检出上
## 卡库里只有功能卡，断言不能依赖它；组合卡入库时再对真实卡库核一遍。
func _test_family_cards() -> void:
	var widths: Dictionary = {
		"shell_wood_c_smithy_v0_w31_door_forge": 31, "smithy2_w8": 8,
		"shell_brick_c_inn_v10_w32_door_win": 32, "inn_post_w12": 12,
		"shell_stone_c_chapel_v0_w64_door_win": 64,
	}
	_runner.assert_true(_has_card_with(Cards.family_cards("smithy2", widths), "_c_smithy_"),
			"smithy2 族里有组合铁匠卡")
	_runner.assert_true(_has_card_with(Cards.family_cards("inn_post", widths), "_c_inn_"),
			"inn_post 族里有组合客栈卡")
	_runner.assert_false(Cards.family_cards("chapel", widths).is_empty(),
			"chapel 族里有已烘卡")
	var real: Dictionary = CityGen.card_widths()
	if _has_card_with(real.keys(), "_c_"):
		_runner.assert_true(_has_card_with(Cards.family_cards("smithy2", real), "_c_smithy_"),
				"真实卡库：smithy2 族里有组合铁匠卡")
		_runner.assert_true(_has_card_with(Cards.family_cards("inn_post", real), "_c_inn_"),
				"真实卡库：inn_post 族里有组合客栈卡")
		_runner.assert_equal(Cards.family_cards("chapel", real).size(), 4, "真实卡库：四张 chapel 组合卡")


## chapel 补表：体量区间第 4 级 25~60 米、归核心分区；四张卡的面宽（画面宽口径）都合规
## （四张同为 64 格宽，units 取自清单）。
func _test_chapel_tables() -> void:
	var cls_v: Variant = Cards.SIZE_CLASS.get("chapel")
	_runner.assert_not_null(cls_v, "体量区间表收录 chapel")
	if cls_v != null:
		var cls: Array = cls_v
		_runner.assert_equal(int(cls[0]), 4, "chapel 体量级 = 4")
		_runner.assert_approx(float(cls[1]), 25.0, 0.001, "chapel 面宽下限 25 米")
		_runner.assert_approx(float(cls[2]), 60.0, 0.001, "chapel 面宽上限 60 米")
	_runner.assert_equal(Cards.zone_of("chapel"), "core", "chapel 归核心分区")
	_runner.assert_equal(Cards.zone_of("inn_post"), "production", "inn_post 归生产分区")
	var chapel_cards: Array = ["shell_stone_c_chapel_v0_w64_door_win", "shell_stone_c_chapel_v6_w64_door_win",
		"shell_stone_c_chapel_v13_w64_door_win", "shell_stone_c_chapel_v19_w64_door_win"]
	var m: Dictionary = {"units": [2184.0, 1156.792]}
	for card: String in chapel_cards:
		_runner.assert_true(Cards.size_ok(card, m),
				"chapel 卡面宽落进 25~60 米: %s（%.1f 米）" % [card, Cards.width_m(m)])
	_runner.assert_false(Cards.size_ok("shell_stone_c_chapel_v0_w64_door_win", {"units": [1900.0, 1000.0]}),
			"不足 25 米的 chapel 卡不合规")


# ─────────────────────────── 夹具 ────────────────────────────

## 名单里是否有卡名含子串
func _has_card_with(cards: Array, needle: String) -> bool:
	for c: Variant in cards:
		if str(c).contains(needle):
			return true
	return false
