extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：玩家主街选卡（city_gen_cards.card_for_runtime）——候选限档位选池 / 层数起伏 /
## 邻楼回避分级 / 行政族例外。
##
## 覆盖：
##   ① 候选限档位选池：house 只抽 townlet 池内的住屋卡；sawmill 只落 barn_w12；
##      warehouse 池内无本族卡时退回全库功能卡与单块壳体卡（组合卡不上街）；
##   ② 层数起伏：同一座楼 hash(instance_id)%2 加一层，外观层数不降；
##   ③ 行政族：hall 不吃选池、层数不抖、本族有恰好层数只在本族挑（town_hall 1 层 → 议事小屋）；
##   ④ 邻楼回避分级：构造四张卡覆盖 同卡 / 同材质同层 / 同材质异层 / 都不同 四档，
##      取最高的非空档（都不同那档）；
##   ⑤ pool 空 = 改前口径：不限选池、不限跨族（全库含组合卡）；夹具里每个层数只有一张卡，
##      改前改后走同一条路径，钉住逐张结果。
##
## 夹具：卡宽表与元数据都是构造的（只含功能卡名与单块壳体卡，不含 `_c_` 组合卡），
## 不依赖组合卡子模块是否检出；池子取自 city_gen_seq.ZONE_POOLS["townlet"]（真实档位选池）。
## batch 准入：纯逻辑（全静态纯函数，零 autoload 触碰）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")

var _runner: TestRunner
var _pool: Array = []


func _ready() -> void:
	_runner = TestRunner.new()
	_pool = _townlet_pool()
	_runner.add_test("选池: house 只抽 townlet 池内的住屋卡", _test_house_pool)
	_runner.add_test("选池: sawmill 落 barn_w12", _test_sawmill_pool)
	_runner.add_test("选池: warehouse 退回全库功能卡（组合卡不上街）", _test_warehouse_fallback)
	_runner.add_test("行政族: hall 不吃选池、层数不抖、本族恰好层数", _test_hall)
	_runner.add_test("回避分级: 取最高的非空档（同卡/同材质同层/同材质或同层）", _test_avoid_tiers)
	_runner.add_test("pool 空 = 改前口径（house / smithy / town_hall 钉值）", _test_pool_empty_legacy)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────── 夹具 ────────────────────────────

## townlet 档六区选池合并去重（真实档位选池——本套件只验证选卡上限，不验证池内容）
static func _townlet_pool() -> Array:
	var pools: Dictionary = SeqPlan.ZONE_POOLS["townlet"]
	var out: Array = []
	for zone: String in pools:
		for c: String in pools[zone]:
			if not out.has(c):
				out.append(c)
	return out


## 主夹具：townlet 池内相关的功能卡 + 池外的旧功能卡（验选池过滤）。
## meta 条目与 cards.json 同构（floors / material / cells）；只用功能卡与单块壳体卡。
static func _fixture() -> Dictionary:
	return {
		"widths": {
			"house_w8": 5.0, "house_w16": 8.6,
			"cottage_w6": 3.8, "cottage_w8": 5.0,
			"townhouse_w12": 6.9, "rowhouse_w12": 6.9,
			"shell_wood_f1_w20": 10.3, "shell_wood_f2_w24": 11.9,
			"barn_w12": 6.9, "shelter_w6": 3.8,
			"smithy1_w8": 5.0, "shell_wood_f2_w18_door_forge": 9.4,
			"warehouse_w16": 8.6, "shell_stone_f2_w24_gate": 11.9,
			"shell_wood_f2_w18_gate": 9.4,
			"council_hall_w8": 5.0, "town_hall_w12": 6.9, "guildhall_w12": 6.9,
		},
		"meta": {
			"house_w8": {"floors": 1, "material": "thatch", "cells": 8},
			"house_w16": {"floors": 1, "material": "thatch", "cells": 16},
			"cottage_w6": {"floors": 1, "material": "thatch", "cells": 6},
			"cottage_w8": {"floors": 1, "material": "thatch", "cells": 8},
			"townhouse_w12": {"floors": 2, "material": "brick", "cells": 12},
			"rowhouse_w12": {"floors": 3, "material": "brick", "cells": 12},
			"shell_wood_f1_w20": {"floors": 1, "material": "wood", "cells": 20},
			"shell_wood_f2_w24": {"floors": 2, "material": "wood", "cells": 24},
			"barn_w12": {"floors": 1, "material": "wood", "cells": 12},
			"shelter_w6": {"floors": 1, "material": "thatch", "cells": 6},
			"smithy1_w8": {"floors": 1, "material": "thatch", "cells": 8},
			"shell_wood_f2_w18_door_forge": {"floors": 2, "material": "wood", "cells": 18},
			"warehouse_w16": {"floors": 1, "material": "brick", "cells": 16},
			"shell_stone_f2_w24_gate": {"floors": 2, "material": "stone", "cells": 24},
			"shell_wood_f2_w18_gate": {"floors": 2, "material": "wood", "cells": 18},
			"council_hall_w8": {"floors": 1, "material": "wood", "cells": 8},
			"town_hall_w12": {"floors": 2, "material": "brick", "cells": 12},
			"guildhall_w12": {"floors": 2, "material": "brick", "cells": 12},
		},
	}


static func _floors(card: String, meta: Dictionary) -> int:
	return int(Cards.attrs(card, meta.get(card, {}))["floors"])


# ─────────────────────────── 用例 ────────────────────────────

## ① 限池：house 的候选族跨 house/townhouse/rowhouse/cottage，但只取池内卡。
## b003 的 hash 为偶（层数起伏 = 0）：1 层只抽池内 1 层卡；2 层只抽池内 2 层卡，层数不降。
func _test_house_pool() -> void:
	var fx := _fixture()
	var widths: Dictionary = fx["widths"]
	var meta: Dictionary = fx["meta"]
	# townlet 池的 house 候选族卡（含 rowhouse：house 场景家族的候选族之一）
	var allowed := ["shell_wood_f1_w20", "cottage_w6", "cottage_w8",
			"shell_wood_f2_w24", "townhouse_w12"]
	var c1 := Cards.card_for_runtime("house", "b003", 1, [], widths, meta, _pool)
	_runner.assert_true(c1 in allowed, "1 层 house 落池内 1 层住屋卡（实「%s」）" % c1)
	_runner.assert_true(_pool.has(c1), "选出的卡在 townlet 选池里（%s）" % c1)
	_runner.assert_false(c1 in ["house_w8", "house_w16"], "池外的旧功能卡不进候选（%s）" % c1)
	var c2 := Cards.card_for_runtime("house", "b003", 2, [], widths, meta, _pool)
	_runner.assert_true(_floors(c2, meta) >= _floors(c1, meta),
		"加一层后外观层数不降（%s f%d → %s f%d）" % [c1, _floors(c1, meta), c2, _floors(c2, meta)])
	_runner.assert_true(_pool.has(c2), "2 层结果同样来自选池（%s）" % c2)


## ② 限池：sawmill 的场景家族只对应谷仓族，池内只有 barn_w12。
func _test_sawmill_pool() -> void:
	var fx := _fixture()
	for fl: int in [1, 2]:
		_runner.assert_equal(Cards.card_for_runtime("sawmill", "b004", fl, [], fx["widths"],
				fx["meta"], _pool), "barn_w12", "sawmill %d 层在 townlet 池里只落 barn_w12" % fl)


## ③ 限池：warehouse 族在 townlet 池里一张都没有 → 退回全库功能卡与单块壳体卡，
## 组合卡（`_c_`）不在这条兜底路径上。
func _test_warehouse_fallback() -> void:
	var fx := _fixture()
	var widths: Dictionary = fx["widths"]
	var meta: Dictionary = fx["meta"]
	var pool_has_warehouse := false
	for c: String in _pool:
		if Cards.family(c) == "warehouse":
			pool_has_warehouse = true
	_runner.assert_false(pool_has_warehouse, "夹具前提：townlet 池内没有 warehouse 族的卡")
	var c := Cards.card_for_runtime("warehouse", "b003", 1, [], widths, meta, _pool)
	_runner.assert_false(c.contains("_c_"), "组合卡不从全库兜底上街（%s）" % c)
	_runner.assert_true(c in ["warehouse_w16", "shell_stone_f2_w24_gate",
			"shell_wood_f2_w18_gate"], "warehouse 退回全库功能卡与单块壳体卡（实「%s」）" % c)


## ④ 行政族：全卡库（不吃选池）、层数不随 instance_id 起伏；本族有恰好层数的卡时只在本族挑。
func _test_hall() -> void:
	var fx := _fixture()
	var widths: Dictionary = fx["widths"]
	var meta: Dictionary = fx["meta"]
	_runner.assert_equal(Cards.card_for_runtime("town_hall", "b001", 1, [], widths, meta, _pool),
			"council_hall_w8", "1 层行政厅 = 议事小屋（本族无 1 层卡 → 跨族最接近）")
	_runner.assert_equal(Cards.card_for_runtime("town_hall", "b002", 1, [], widths, meta, _pool),
			"council_hall_w8", "行政族层数不抖（奇数 hash 的座号同样落议事小屋）")
	_runner.assert_equal(Cards.card_for_runtime("town_hall", "b001", 1, [], widths, meta,
			["barn_w12"]), "council_hall_w8", "行政族不吃选池（池里只有谷仓也照样出议事小屋）")
	var c2 := Cards.card_for_runtime("town_hall", "b001", 2, [], widths, meta, _pool)
	_runner.assert_equal(Cards.family(c2), "town_hall", "2 层行政厅只在本族挑（实「%s」）" % c2)


## ⑤ 回避分级：want=3（b003 hash 偶）时四张拟选卡都在最接近档（2/4 层各距 1）。
## avoid = house_w8（木 2 层）把候选分成：同卡 0 ／ 同材质同层 1 ／ 同材质异层 2 ／ 都不同 3。
func _test_avoid_tiers() -> void:
	var widths := {"house_w8": 5.0, "townhouse_w12": 6.9, "cottage_w6": 3.8, "rowhouse_w12": 6.9}
	var meta := {
		"house_w8": {"floors": 2, "material": "wood", "cells": 8},
		"townhouse_w12": {"floors": 2, "material": "wood", "cells": 12},
		"cottage_w6": {"floors": 4, "material": "wood", "cells": 6},
		"rowhouse_w12": {"floors": 4, "material": "stone", "cells": 12},
	}
	var c := Cards.card_for_runtime("house", "b003", 3, ["house_w8"], widths, meta)
	_runner.assert_equal(c, "rowhouse_w12", "回避分级取最高非空档（都不同 → rowhouse_w12）")
	_runner.assert_not_equal(c, "house_w8", "不取第 0 档（同卡）")
	_runner.assert_not_equal(c, "townhouse_w12", "不取第 1 档（同材质同层）")
	_runner.assert_not_equal(c, "cottage_w6", "不取第 2 档（同材质异层）")
	# 把「都不同」那张也改成木 4 层：第 3 档空 → 退第 2 档（同材质），仍不碰第 0/1 档
	meta["rowhouse_w12"] = {"floors": 4, "material": "wood", "cells": 12}
	var c2 := Cards.card_for_runtime("house", "b003", 3, ["house_w8"], widths, meta)
	_runner.assert_true(c2 in ["cottage_w6", "rowhouse_w12"],
			"第 3 档空时退最高非空档（同材质异层，实「%s」）" % c2)
	_runner.assert_not_equal(c2, "house_w8", "第 0 档（同卡）始终不取")
	_runner.assert_not_equal(c2, "townhouse_w12", "第 1 档（同材质同层）始终不取")


## ⑥ pool 空 = 改前口径：不限选池、任何类型都先试本族（全库含组合卡）。
## 夹具里每个层数只有一张卡，新旧两条路径选出的卡逐张相同。
func _test_pool_empty_legacy() -> void:
	var widths := {"house_w8": 5.0, "cottage_w6": 3.8, "townhouse_w12": 6.9,
		"smithy1_w8": 5.0, "shell_wood_f2_w18_door_forge": 9.4,
		"council_hall_w8": 5.0, "town_hall_w12": 6.9, "guildhall_w12": 6.9}
	var meta := {
		"house_w8": {"floors": 1, "material": "thatch", "cells": 8},
		"cottage_w6": {"floors": 1, "material": "thatch", "cells": 6},
		"townhouse_w12": {"floors": 2, "material": "brick", "cells": 12},
		"smithy1_w8": {"floors": 1, "material": "thatch", "cells": 8},
		"shell_wood_f2_w18_door_forge": {"floors": 2, "material": "wood", "cells": 18},
		"council_hall_w8": {"floors": 1, "material": "wood", "cells": 8},
		"town_hall_w12": {"floors": 2, "material": "brick", "cells": 12},
		"guildhall_w12": {"floors": 2, "material": "brick", "cells": 12},
	}
	_runner.assert_equal(Cards.card_for_runtime("house", "b003", 1, [], widths, meta), "house_w8",
			"pool 空时 house 1 层 = 改前结果（本族恰好层数只在本族挑）")
	_runner.assert_equal(Cards.card_for_runtime("smithy", "b003", 1, [], widths, meta), "smithy1_w8",
			"pool 空时 smithy 1 层 = 改前结果（跨铁匠四档取最接近）")
	_runner.assert_equal(Cards.card_for_runtime("town_hall", "b003", 1, [], widths, meta),
			"council_hall_w8", "pool 空时 town_hall 1 层 = 改前结果（行政阶梯）")
