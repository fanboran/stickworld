extends Node
## 单元测试：WorldStateView 世界账面只读视图（世界模型整合 M2 观测与消费侧——
## 战略图 UI 消费 WorldState.cities/factions 的集中出口）。
##
## 覆盖：id 查找（城/政权/缺失 null）/ 归属显示名（玩家 id→「玩家政权」、注册
## 政权名、未知 id 兜底、空 id→无主）/ 单城聚合（garrison 求和、人口/档位）/
## 缺失回退（未知城 found=false、未绑定数据源全兜底不崩）/ 聚合行排序（玩家置顶、
## 人口降序、未注册 owner 行并入）/ top_factions 截断 / 世界总览 / 显示文本行。
## 纯数据层测试：假数据手工构造进 preload new() 的 WorldState 实例（unit 层
## 不碰 autoload，见 tests/batch_runner.gd 准入标准），WorldStateView.bind 注入。

signal test_done(code: int)

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptWS := preload("res://core/autoload/world_state.gd")

var _runner: TestRunner
var _ws = null  # WorldState 实例（preload new，无 autoload）
var _view: WorldStateView = null


func _ready() -> void:
	_seed_world()
	_view = WorldStateView.new().bind(_ws)
	_runner = TestRunner.new()
	_runner.add_test("world_state_view: id 查找（城/政权/缺失 null）", _test_lookup)
	_runner.add_test("world_state_view: 归属显示名（玩家/注册/未知/空）", _test_display_name)
	_runner.add_test("world_state_view: 单城聚合（garrison 求和/人口/档位/registered）", _test_city_summary)
	_runner.add_test("world_state_view: 缺失回退（未知城/未绑定数据源）", _test_missing_fallback)
	_runner.add_test("world_state_view: 聚合行排序（玩家置顶/人口降序/未注册并入）", _test_rows_sort)
	_runner.add_test("world_state_view: top_factions 截断 + 世界总览", _test_top_and_world)
	_runner.add_test("world_state_view: 显示文本行（城/政权/城市清单）", _test_display_lines)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
	_ws.free()


## 假世界：3 AI 政权（甲 2 城 / 乙 1 城 / 丙 0 城）+ 玩家壳 1 城 + 1 座无主城。
## 人口刻意的相对序：玩家 500 > 乙 300 > 甲甲 200/100（政权级甲合计 300 与乙同，
## 靠乙的单城人口更高排前？——乙政权人口 300，甲政权 200+100=300，同人口靠
## state_id 升序：state_jia < state_yi，甲在前。断言按此口径写）
func _seed_world() -> void:
	_ws = ScriptWS.new()
	var jia := FactionState.new()
	jia.state_id = "state_jia"
	jia.name = "甲国"
	jia.capital_settlement_id = "settlement_jia_a"
	_ws.register_faction(jia)
	var yi := FactionState.new()
	yi.state_id = "state_yi"
	yi.name = "乙国"
	yi.capital_settlement_id = "settlement_yi_cap"
	_ws.register_faction(yi)
	var bing := FactionState.new()
	bing.state_id = "state_bing"
	bing.name = "丙国"
	_ws.register_faction(bing)
	var player := FactionState.new()
	player.state_id = "player"
	player.name = "玩家政权"
	_ws.register_faction(player)
	# 甲国两城（200 + 100 = 300，守军 3+2 = 5）
	_add_city("settlement_jia_a", "state_jia", 200, 2, {"stm_spear_001": 2, "stm_sword_001": 1})
	_add_city("settlement_jia_b", "state_jia", 100, 1, {"stm_spear_001": 2})
	# 乙国一城（300，守军 4）
	_add_city("settlement_yi_cap", "state_yi", 300, 3, {"stm_spear_001": 2, "stm_bow_001": 2})
	# 玩家一城（500，守军 6）
	_add_city("settlement_player_1", "player", 500, 3, {"stm_spear_001": 4, "stm_sword_001": 2})
	# 无主城（owner 指向未注册 id，聚合行并入 registered=false）
	_add_city("settlement_wild", "state_ghost", 10, 1, {"stm_spear_001": 1})


func _add_city(settlement_id: String, owner: String, pop: int, level: int, garrison: Dictionary) -> void:
	var c := CityState.new()
	c.settlement_id = settlement_id
	c.tile_key = "city_x"
	c.owner_state_id = owner
	c.population = pop
	c.level = level
	c.garrison = garrison
	_ws.register_city(c)


func _test_lookup() -> void:
	_runner.assert_not_null(_view.get_city("settlement_jia_a"), "按 settlement_id 查到城")
	_runner.assert_equal(_view.get_city("settlement_jia_a").owner_state_id, "state_jia", "城字段保真")
	_runner.assert_null(_view.get_city("settlement_none"), "未知城返回 null")
	_runner.assert_not_null(_view.get_faction("state_yi"), "按 state_id 查到政权")
	_runner.assert_equal(_view.get_faction("state_yi").name, "乙国", "政权字段保真")
	_runner.assert_null(_view.get_faction("state_none"), "未知政权返回 null")
	_runner.assert_true(_view.has_world(), "已绑定数据源")


func _test_display_name() -> void:
	_runner.assert_equal(_view.faction_display_name("state_yi"), "乙国", "注册政权显示其名")
	_runner.assert_equal(_view.faction_display_name("player"), "玩家政权", "玩家 id 显示「玩家政权」")
	_runner.assert_equal(_view.faction_display_name("state_ghost"), "state_ghost",
			"未注册 id 兜底显示 id 本身")
	_runner.assert_equal(_view.faction_display_name(""), "无主", "空 id 显示「无主」")


func _test_city_summary() -> void:
	var s: Dictionary = _view.city_summary("settlement_jia_a")
	_runner.assert_true(bool(s["found"]), "入账城 found=true")
	_runner.assert_equal(int(s["population"]), 200, "账面人口直读")
	_runner.assert_equal(int(s["level"]), 2, "账面档位直读")
	_runner.assert_equal(int(s["garrison"]), 3, "守军按 garrison 值求和（2+1）")
	_runner.assert_equal(str(s["owner_name"]), "甲国", "归属政权名接真值")
	_runner.assert_true(bool(s["owner_registered"]), "归属政权在册")


func _test_missing_fallback() -> void:
	var s: Dictionary = _view.city_summary("settlement_none")
	_runner.assert_false(bool(s["found"]), "未知城 found=false（调用方回退静态字段）")
	_runner.assert_equal(int(s["garrison"]), 0, "缺失摘要守军 0")
	# 未绑定数据源：全兜底不崩
	var bare := WorldStateView.new()
	_runner.assert_false(bare.has_world(), "未绑定标记")
	_runner.assert_null(bare.get_city("settlement_jia_a"), "未绑定查城 null")
	_runner.assert_true(bare.faction_rows().is_empty(), "未绑定聚合行空")
	_runner.assert_equal(int(bare.world_summary()["n_cities"]), 0, "未绑定总览城数 0")


func _test_rows_sort() -> void:
	var rows: Array = _view.faction_rows()
	# 期望序：玩家（500）→ 甲国（300，state_id 小）→ 乙国（300，state_id 大）→
	# state_ghost（未注册并入，10 人口）→ 丙国（0 城垫底）
	var order: Array = []
	for r in rows:
		order.append(str(r["state_id"]))
	_runner.assert_equal(order, ["player", "state_jia", "state_yi", "state_ghost", "state_bing"],
			"玩家置顶 + 人口降序 + 同人口 state_id 升序（实测 %s）" % str(order))
	var ghost: Dictionary = rows[3]
	_runner.assert_false(bool(ghost["registered"]), "无主城归属并入未注册行")
	_runner.assert_equal(int(ghost["n_cities"]), 1, "未注册行城数聚合")
	var jia: Dictionary = rows[1]
	_runner.assert_equal(int(jia["n_cities"]), 2, "政权城数聚合")
	_runner.assert_equal(int(jia["population"]), 300, "政权人口聚合")
	_runner.assert_equal(int(jia["garrison"]), 5, "政权守军聚合")
	_runner.assert_true(bool(rows[0]["is_player"]), "玩家行 is_player 标记")
	_runner.assert_equal(int(rows[4]["population"]), 0, "0 城政权人口 0 垫底")


func _test_top_and_world() -> void:
	var top: Array = _view.top_factions(2)
	_runner.assert_equal(top.size(), 2, "top_factions 截断 N 行")
	_runner.assert_equal(str(top[0]["state_id"]), "player", "置顶仍是玩家")
	_runner.assert_equal(top.size(), mini(2, _view.faction_rows().size()), "不超过总行数")
	var w: Dictionary = _view.world_summary()
	_runner.assert_equal(int(w["n_factions"]), 4, "政权总数（含玩家壳，不含未注册）")
	_runner.assert_equal(int(w["n_cities"]), 5, "总城数")
	_runner.assert_equal(int(w["total_population"]), 1110, "总人口（200+100+300+500+10）")
	_runner.assert_equal(int(w["total_garrison"]), 16, "总守军（3+2+4+6+1）")


func _test_display_lines() -> void:
	var s: Dictionary = _view.city_summary("settlement_yi_cap")
	_runner.assert_equal(WorldStateView.city_stats_line(s), "人口 300 · 守军 4",
			"城市账面行文案（实测 %s）" % WorldStateView.city_stats_line(s))
	_runner.assert_equal(WorldStateView.faction_stats_line(_view.faction_summary("state_jia")),
			"城 2 · 人口 300 · 守军 5", "政权聚合行文案")
	_runner.assert_equal(WorldStateView.level_name(2), "镇", "档位中文名")
	_runner.assert_equal(WorldStateView.level_name(99), "?", "越界档位兜底")
	_runner.assert_true(WorldStateView.city_list_line("督苏", s).contains("T3 城市"),
			"城市清单行含档位段（实测 %s）" % WorldStateView.city_list_line("督苏", s))
	_runner.assert_true(WorldStateView.city_list_line("", s).begins_with("settlement_yi_cap"),
			"城市清单行空名回退 settlement_id")
