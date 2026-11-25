extends Node
## 集成测试：占领全消费端同步（C4）+ 战争情报（M3）——
## 战斗结算易手 → L1 数据/染色/邻包/tooltip/政权列表/详情聚合/战争标记全链即时知情。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_occupation_sync.tscn
##
## 退出码：0 全部通过，1 有失败
##
## 与 test_capture_pipeline（管线断言到归属表为止）互补：本套件断言归属表**之后**
## 的全部消费端——出生包/当前包 tile 数据、渲染器玩家染色集与政治 mesh、邻包
## 懒装载对齐、换包对齐、tooltip 静态兜底、政权列表/详情面板账面聚合、战争标记
## 层与易手摘要、出征情报（人口/档位/距离）。战斗链路复用 capture pipeline 的
## 真实链（真 autoload + 真 BattleInstance + sink 生产反查）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptSink := preload("res://modules/combat/scripts/battle/battle_outcome_sink.gd")
const ScriptContext := preload("res://modules/combat/scripts/battle/battle_context.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptFaction := preload("res://core/entities/faction_state.gd")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")
const WorldMapApiScript := preload("res://modules/world_map/api.gd")
const ControllerScript := preload("res://modules/world_map/scripts/strategic_map_controller.gd")

const L1_JSON := "res://config/strategic_map/l1_world.json"
const SM_BASE := "res://config/strategic_map"
const ATK := "player"  # 攻方 = 玩家政权：染色过滤/面板置顶断言直接有效
## 邻省探针（出生省 #69 的邻省之一，l1_packs 有包）
const PROBE_NEIGHBOR := 18

var _runner: TestRunner
var _content: Node = null
var _api: Node = null
var _renderer: MapRenderer = null
var _controller: Node = null

## 测试注册的账面键（finally 清理，防顺序敏感残留）
var _registered_cities: Array[String] = []
var _registered_factions: Array[String] = []


## 组装根替身（sink 生产反查 GameRoot 的 _strategic_map 属性）
class FakeWorldRoot extends Node:
	var _strategic_map: Node = null


## 阵亡标记单位（守方全灭触发攻方胜收束）
class DeadMarker extends Node:
	func is_dead() -> bool:
		return true


func _ready() -> void:
	_runner = TestRunner.new()
	_run_sync()


func _run_sync() -> void:
	var suite := true
	suite = _setup_world() and suite
	suite = _test_capture_full_sync() and suite
	suite = _test_neighbor_pack_align() and suite
	suite = _test_swap_align_and_war_markers() and suite
	suite = _test_attack_intel() and suite
	suite = _test_world_truth_sync() and suite
	_cleanup()
	_runner.end_test()
	var summary := _runner.summary()
	print(summary)
	TestRunner.finish_process(self, 0 if suite else 1)


# ─────────────────────────── 装配与账面 ──────────────────────────────────

## 目标城（出生包内一枚非玩家聚落）
var _target_tile := ""
var _target_sid := ""
var _target_owner := ""
## 战争标记探针城（出生包内另一枚聚落）
var _probe_tile := ""
var _probe_sid := ""
## 邻省探针城块（邻省 18 包内，邻包对齐/换包对齐共用）
var _nb_probe_tile := ""


func _setup_world() -> bool:
	_runner.begin_test("装配: 真 L1 包 + api/渲染器/控制器 + 守方账面")
	# ── 战略图替身（sink 生产反查链：_strategic_map → Content/Api）──
	# Content 挂控制器脚本（真实场景同构：strategic_map.tscn 的 Content = Node2D 即控制器）
	_content = Node2D.new()
	_content.name = "Content"
	_content.set_script(ControllerScript)
	_api = Node.new()
	_api.set_script(WorldMapApiScript)
	_api.name = "Api"
	_renderer = MapRenderer.new()
	_renderer.name = "MapRenderer"
	_content.add_child(_api)
	_content.add_child(_renderer)
	var sm := Node.new()
	sm.name = "StrategicMap"
	sm.add_child(_content)
	var world_root := FakeWorldRoot.new()
	world_root.name = "WorldRoot"
	add_child(world_root)
	add_child(sm)
	world_root._strategic_map = sm
	_controller = _content  # 控制器即 Content 本体（同真实场景）
	# 结算消费端（生产装配：真 autoload 账面 + 祖先链反查染色入口）
	var sink: Node = ScriptSink.new()
	sink.name = "BattleOutcomeSink"
	world_root.add_child(sink)
	# 真 L1 数据（出生包 bin）+ 非玩家目标城/战争探针城各一
	_api.initialize(L1_JSON, SM_BASE)
	var data: L1WorldData = _api.get_data()
	_runner.assert_true(_api.is_initialized(), "api.initialize 装载出生 L1 数据")
	for tile in data.tiles:
		if tile.settlement == null:
			continue
		if _target_sid.is_empty() and not tile.settlement.map_id.is_empty() \
				and tile.owner_state_id != "player":
			_target_tile = tile.tile_id
			_target_sid = tile.settlement.settlement_id
			_target_owner = tile.owner_state_id
		elif _probe_sid.is_empty() and tile.settlement.settlement_id != _target_sid:
			_probe_tile = tile.tile_id
			_probe_sid = tile.settlement.settlement_id
	_runner.assert_true(not _target_sid.is_empty() and not _probe_sid.is_empty(),
			"出生包内找到目标城/探针城（%s / %s）" % [_target_tile, _probe_tile])
	# ── 世界账面：守方政权 + 玩家政权壳 + 目标城 + 探针城（守方所有）──
	_register_faction(_target_owner)
	_register_faction("player")
	var city: RefCounted = ScriptCity.new()
	city.settlement_id = _target_sid
	city.tile_key = _target_tile
	city.owner_state_id = _target_owner
	city.population = 321
	city.garrison = {"stm_spear_001": 6, "stm_sword_001": 3, "stm_bow_001": 1}
	WorldState.register_city(city)
	_registered_cities.append(_target_sid)
	var probe_city: RefCounted = ScriptCity.new()
	probe_city.settlement_id = _probe_sid
	probe_city.tile_key = _probe_tile
	probe_city.owner_state_id = _target_owner
	probe_city.population = 88
	probe_city.garrison = {"stm_spear_001": 3}
	WorldState.register_city(probe_city)
	_registered_cities.append(_probe_sid)
	_runner.assert_equal(_api.get_intel().owner_of(_target_tile), "",
			"开局归属表无易手记录（累积表口径）")
	_runner.assert_equal(_find_tile(data, _target_tile).owner_state_id, _target_owner,
			"开局包静态归属 = 目标城原政权")
	_runner.end_test()
	return true


func _register_faction(fid: String) -> void:
	WorldState.unregister_faction(fid)
	var f: RefCounted = ScriptFaction.new()
	f.state_id = fid
	if fid == "player":
		f.name = "玩家政权"
	WorldState.register_faction(f)
	_registered_factions.append(fid)


# ─────────────────────────── C4 全消费端同步 ──────────────────────────────

var _owner_events: Array = []
var _capture_events: Array = []


func _test_capture_full_sync() -> bool:
	_runner.begin_test("C4: 结算易手 → L1 数据/染色/tooltip/政权面板/详情聚合全链")
	EventBus.territory_captured.connect(_on_captured)
	EventBus.territory_owner_changed.connect(_on_owner_changed)
	# ── 真战斗链（同 test_capture_pipeline）：守方全灭 → 攻方胜 → 易手 ──
	var ctx: RefCounted = ScriptContext.new()
	ctx.attacker_faction_id = ATK
	ctx.defender_faction_id = _target_owner
	ctx.target_settlement_id = _target_sid
	ctx.target_tile_key = _target_tile
	ctx.is_player_attacker = true
	var bi: Node = ScriptInstance.new()
	bi.name = "BattleInstance"
	add_child(bi)
	bi.setup(null, NodePath(), ctx)
	for i in 2:
		var atk := Node.new()
		bi.add_child(atk)
		bi.add_unit(atk, ScriptInstance.FACTION_ATTACKER)
	var def_unit := DeadMarker.new()
	bi.add_child(def_unit)
	bi.add_unit(def_unit, ScriptInstance.FACTION_DEFENDER)
	bi.on_unit_died(def_unit)
	bi.duration_limit = 5.0
	bi._duration = 10.0
	bi.start()
	bi._check_victory()
	# ── 消费端逐环断言 ──
	var data: L1WorldData = _api.get_data()
	var tile := _find_tile(data, _target_tile)
	_runner.assert_equal(String(WorldState.cities[_target_sid].owner_state_id), ATK,
			"账面城归属易手攻方")
	_runner.assert_equal(_api.get_intel().owner_of(_target_tile), ATK,
			"归属累积表/查表钩子写易手 tile")
	_runner.assert_true(tile != null and tile.owner_state_id == ATK,
			"L1 包数据 tile.owner_state_id 已改写（tooltip 静态兜底随真值）")
	_runner.assert_true(_renderer._owned_tiles.has(_target_tile),
			"渲染器玩家染色集含易手 tile（逐格玩家疆域色）")
	_runner.assert_true(_renderer._tiles_mesh != null,
			"政治色 mesh 已重烘（易手后染色就绪）")
	_runner.assert_true(tile_fill_is_player(_target_tile),
			"tile_fill_color 玩家已占地块取玩家疆域色")
	# from = ""（归属表初见此 tile，包静态归属不进表）；to = 玩家
	_runner.assert_equal(_owner_events, [[_target_tile, "", ATK]],
			"EventBus.territory_owner_changed 广播（from→to 快照）")
	_runner.assert_equal(_capture_events, [[_target_sid, _target_owner, ATK]],
			"EventBus.territory_captured 广播（编年史/摘要数据源）")
	# tooltip（账面真值 + 静态兜底双源都指向新主）
	var tooltip := SettlementTooltip.new()
	add_child(tooltip)
	tooltip.update_for_tile(tile)
	_runner.assert_true(tooltip.visible and tooltip._owner_label.text.contains("玩家政权"),
			"tooltip 归属行即时易主（%s）" % tooltip._owner_label.text)
	tooltip.queue_free()
	# 政权列表（玩家置顶 + 账面聚合含易手城）
	var panel := ProvinceStatesPanel.new()
	add_child(panel)
	panel.set_data(_api.get_data())
	var entries := panel.entries()
	var player_row: Dictionary = entries[0] if not entries.is_empty() else {}
	_runner.assert_true(bool(player_row.get("is_player", false))
			and int(player_row.get("n_cities", 0)) >= 1,
			"政权列表玩家置顶且城数≥1（聚合 %s）" % WorldStateView.faction_stats_line(player_row))
	panel.queue_free()
	# 政权详情（城市清单含易手城）
	var detail := FactionDetailPanel.new()
	add_child(detail)
	detail.open_faction(ATK, _api.get_data())
	_runner.assert_true(detail.is_open() and detail.city_row_count() >= 1,
			"政权详情打开且名下城市清单含易手城")
	_runner.assert_true(detail._stats_label.text.contains("1"),
			"详情聚合实力行已更新（%s）" % detail._stats_label.text)
	detail.close()
	detail.queue_free()
	# 易手摘要（战争情报环形）
	var caps: Array = _api.get_intel().capture_rows()
	_runner.assert_true(not caps.is_empty()
			and str(caps[caps.size() - 1].get("settlement_id")) == _target_sid,
			"最近易手摘要收录本次占领")
	EventBus.territory_captured.disconnect(_on_captured)
	EventBus.territory_owner_changed.disconnect(_on_owner_changed)
	_runner.end_test()
	return _runner.all_passed()


func _on_captured(sid: String, from_f: String, to_f: String) -> void:
	_capture_events.append([sid, from_f, to_f])


func _on_owner_changed(tile_key: String, from_o: String, to_o: String) -> void:
	_owner_events.append([tile_key, from_o, to_o])


func _find_tile(data: L1WorldData, tile_id: String) -> L1TileDef:
	for tile in data.tiles:
		if tile.tile_id == tile_id:
			return tile
	return null


func tile_fill_is_player(tile_id: String) -> bool:
	for tile in _renderer._data.tiles:
		if tile.tile_id == tile_id:
			return _renderer.tile_fill_color(tile) == MapTokens.L1_PLAYER_TERRITORY_COLOR
	return false


# ─────────────────────────── 邻包与换包对齐 ──────────────────────────────

func _test_neighbor_pack_align() -> bool:
	_runner.begin_test("C4 邻包: 易手先于装载 → 邻包懒装载按归属表对齐")
	# 探针邻省任取一城块 id（shapes_only 轻量读取）
	var probe_base := "%s/l1_packs/l1_%03d" % [SM_BASE, PROBE_NEIGHBOR]
	var probe_path := L1WorldData.probe_data_file(probe_base)
	_runner.assert_true(not probe_path.is_empty(), "邻省 %d 包在盘" % PROBE_NEIGHBOR)
	var probe_data := L1WorldData.load_from(probe_path, probe_base, true)
	var probe_tile := ""
	for tile in probe_data.tiles:
		if tile.settlement != null:
			probe_tile = tile.tile_id
			break
	_runner.assert_true(not probe_tile.is_empty(), "邻省探针城块定位（%s）" % probe_tile)
	# 易手发生在邻包装载之前（先 set_tile_owner，后 pump）
	_nb_probe_tile = probe_tile
	_api.set_tile_owner(probe_tile, ATK)
	# 分帧装载（headless 无 _process，手动 pump 至该邻省就绪）
	var guard := 0
	while not _renderer._nb_loaded.has(PROBE_NEIGHBOR) and guard < 6:
		_renderer._nb().pump()
		guard += 1
	var pack: Dictionary = {}
	for p in _renderer._nb_packs:
		if int(p.get("label", 0)) == PROBE_NEIGHBOR:
			pack = p
	_runner.assert_true(not pack.is_empty(), "邻省 %d 已装载" % PROBE_NEIGHBOR)
	var nb_tile: L1TileDef = null
	var pack_data: L1WorldData = pack.get("data")
	if pack_data != null:
		for tile in pack_data.tiles:
			if tile.tile_id == probe_tile:
				nb_tile = tile
	_runner.assert_true(nb_tile != null and nb_tile.owner_state_id == ATK,
			"邻包懒装载按归属表对齐（陈旧快照防复发）")
	_runner.assert_true(pack.get("mesh") != null, "邻省填充 mesh 就绪")
	# 运行中易手 → 邻包 mesh 就地重建
	var next_owner := _target_owner
	_api.set_tile_owner(probe_tile, next_owner)
	for p in _renderer._nb_packs:
		if int(p.get("label", 0)) == PROBE_NEIGHBOR:
			var hit := false
			for tile in (p.get("data") as L1WorldData).tiles:
				if tile.tile_id == probe_tile and tile.owner_state_id == next_owner:
					hit = true
			_runner.assert_true(hit, "邻包运行中易手就地改写（含 mesh 重烘）")
	_api.set_tile_owner(probe_tile, "")  # 归还无主（清理探针染色影响）
	_runner.end_test()
	return true


func _test_swap_align_and_war_markers() -> bool:
	_runner.begin_test("C4/M3: 换包对齐 + 战争标记层即时知情")
	# 换包对齐：api.open_l1 载入邻省包 → 归属表写入的城块随包生效
	_api.set_tile_owner(_nb_probe_tile, ATK)
	var opened: bool = _api.open_l1(PROBE_NEIGHBOR)
	var swap_data: L1WorldData = _api.get_data()
	_runner.assert_true(opened and int(_api.get_current_l1_label()) == PROBE_NEIGHBOR,
			"api.open_l1 打开邻省包（label=%d）" % _api.get_current_l1_label())
	var swap_tile := _find_tile(swap_data, _nb_probe_tile)
	_runner.assert_true(swap_tile != null, "换包后可定位探针城块（%s）" % _nb_probe_tile)
	_runner.assert_true(swap_tile != null and swap_tile.owner_state_id == ATK,
			"api.open_l1 换包快照按归属表对齐（on_data_swapped）")
	_api.open_l1(69)  # 回出生包（后续探针基于出生数据）
	# 战争标记：开战登记 → 标记层有标记（探针城在出生包内）→ 收场撤标
	EventBus.war_started.emit("pair_test", _probe_sid, _target_owner, "fac_neighbor")
	var rows: Array = _api.get_intel().war_rows()
	_runner.assert_equal(rows.size(), 1, "情报中枢战争登记 1 场")
	var layer_markers: Array = _controller._war_layer._markers
	_runner.assert_true(layer_markers.size() == 1
			and str(layer_markers[0].get("target")) == _probe_sid,
			"战争标记层即时出标记（目标 %s）" % _probe_sid)
	_runner.assert_gt(float(_api.get_intel().war_markers()[0].get("color").a), 0.0,
			"标记携带攻方图色（PoliticalLut 同源）")
	EventBus.war_ended.emit("pair_test", _probe_sid, _target_owner, "fac_neighbor", "captured")
	_runner.assert_true(_api.get_intel().war_rows().is_empty()
			and _controller._war_layer._markers.is_empty(),
			"战争收场即撤登记与标记（无悬空）")
	_api.set_tile_owner(_probe_tile, "")
	_runner.end_test()
	return true


# ─────────────────────────── 出征情报与对账 ──────────────────────────────

func _test_attack_intel() -> bool:
	_runner.begin_test("出征情报: 敌城守军/人口/档位/战形/距离")
	var city: CityState = WorldState.cities.get(_probe_sid) as CityState
	if city != null:
		city.owner_state_id = _target_owner  # 归守方 → 敌城（非玩家所有即出征区）
	var info: Dictionary = _api.get_intel().attack_info(_probe_sid)
	_runner.assert_true(bool(info.get("enemy", false)), "守方所有 → 敌城")
	_runner.assert_equal(int(info.get("garrison", -1)), 3, "守军合计（账面真值）")
	_runner.assert_equal(int(info.get("population", -1)), 88, "目标城人口入情报")
	_runner.assert_true(int(info.get("level", 0)) >= 1
			and not str(info.get("level_name", "")).is_empty(), "档位与档名入情报")
	_runner.assert_true(float(info.get("dist_px", -1.0)) > 0.0,
			"玩家所在聚落 → 目标城距离入情报（%.0f）" % float(info.get("dist_px", -1.0)))
	_runner.assert_true(not str(info.get("shape_label", "")).is_empty()
			and not str(info.get("loot", "")).is_empty(), "战形/预计战利在列")
	# 玩家自城不出征区
	var captured_tile := _find_tile(_api.get_data(), _target_tile)
	var captured_info: Dictionary = _api.get_intel().attack_info(_target_sid)
	_runner.assert_true(not bool(captured_info.get("enemy", true)) and captured_tile != null,
			"玩家政权之城不出征区（enemy=false）")
	_runner.end_test()
	return true


func _test_world_truth_sync() -> bool:
	_runner.begin_test("C4 对账: 世界账面真值批量同步（读档/新开局路径）")
	# 模拟「战略图关闭期间」账面已易手：归属表清空 + 账面城改主 → 对账拉齐
	_api._tile_owners.erase(_target_tile)
	_api.get_intel().sync_from_world()
	_runner.assert_equal(_api.get_intel().owner_of(_target_tile), ATK,
			"sync_from_world 按账面真值补齐归属表")
	var tile := _find_tile(_api.get_data(), _target_tile)
	_runner.assert_true(tile != null and tile.owner_state_id == ATK,
			"对账后 L1 数据随真值改写")
	_runner.end_test()
	return true


func _cleanup() -> void:
	for sid in _registered_cities:
		WorldState.unregister_city(sid)
	for fid in _registered_factions:
		WorldState.unregister_faction(fid)
