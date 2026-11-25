extends Node
## 集成测试：征服管线 C1 —— 战斗结算 → 双方账面扣减 → 打赢即易手 → 战略图染色。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_capture_pipeline.tscn
##
## 退出码：0 全部通过，1 有失败
##
## 与单测（test_battle_outcome_sink，注入假账面）互补：本套件走**生产路径**——
## 真 autoload WorldState 账面 + 真 BattleInstance.setup(context) + 结算信号经
## EventBus 广播 + sink 生产反查（GameRoot 侧 _strategic_map 属性 → world_map
## api 的 Content/Api 鸭子反查，与 system_setup_strategic_map._region_distance
## 同款）→ world_map api.set_tile_owner 归属累积表 → get_owned_tile_keys()。
## 不实例化 GameRoot（boot 重且与管线无关，装配挂接点由 test_battle_lifecycle
## 的 CombatApi 装配用例覆盖）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptSink := preload("res://modules/combat/scripts/battle/battle_outcome_sink.gd")
const ScriptContext := preload("res://modules/combat/scripts/battle/battle_context.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptFaction := preload("res://core/entities/faction_state.gd")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")
const WorldMapApiScript := preload("res://modules/world_map/api.gd")

const SID := "settlement_city_777"
const TILE := "city_777"
const ATK := "player"  # 攻方 = 玩家政权：get_owned_tile_keys 按 player 过滤，断言直接有效
const DEF := "fac_defender"

var _runner: TestRunner


## 组装根替身（模拟 GameRoot 的 _strategic_map 属性——sink 生产反查的挂钩点）
class FakeWorldRoot extends Node:
	var _strategic_map: Node = null


## 阵亡标记单位（守方全灭触发攻方胜收束）
class DeadMarker extends Node:
	func is_dead() -> bool:
		return true


func _ready() -> void:
	_runner = TestRunner.new()
	_run_pipeline()


func _run_pipeline() -> void:
	_runner.begin_test("管线: 结算→扣减→易手→染色→信号")
	var captured: Array = []
	var on_cap := func(settlement_id: String, from_faction: String, to_faction: String) -> void:
		captured.append({"sid": settlement_id, "from": from_faction, "to": to_faction})
	EventBus.territory_captured.connect(on_cap)
	# ── 世界账面：注册守方政权 + 目标城（真 autoload，注册前清同名残留）──
	WorldState.unregister_faction(DEF)
	WorldState.unregister_city(SID)
	var faction: RefCounted = ScriptFaction.new()
	faction.state_id = DEF
	WorldState.register_faction(faction)
	var city: RefCounted = ScriptCity.new()
	city.settlement_id = SID
	city.tile_key = TILE
	city.owner_state_id = DEF
	city.garrison = {"stm_spear_001": 6, "stm_sword_001": 3, "stm_bow_001": 1}
	WorldState.register_city(city)
	# ── 战略图替身：裸 world_map api（set_tile_owner/get_owned_tile_keys 无需
	#    initialize 即可用；refresh 时 _renderer null 安全回落）──
	var api := Node.new()
	api.set_script(WorldMapApiScript)
	api.name = "Api"
	var content := Node.new()
	content.name = "Content"
	content.add_child(api)
	var sm := Node.new()
	sm.name = "StrategicMap"
	sm.add_child(content)
	add_child(sm)
	var world_root := FakeWorldRoot.new()
	add_child(world_root)
	world_root._strategic_map = sm  # 生产反查挂钩点
	# ── sink 生产装配（无注入——cities 走 WorldState.cities，染色走祖先链反查）──
	var sink: Node = ScriptSink.new()
	sink.name = "BattleOutcomeSink"
	world_root.add_child(sink)
	# ── 真战斗：账面语境 + 守方全灭 → 攻方胜收束（_end 同步发 settled）──
	var ctx: RefCounted = ScriptContext.new()
	ctx.attacker_faction_id = ATK
	ctx.defender_faction_id = DEF
	ctx.target_settlement_id = SID
	ctx.target_tile_key = TILE
	ctx.is_player_attacker = true
	var bi: Node = ScriptInstance.new()
	bi.name = "BattleInstance"
	add_child(bi)
	bi.setup(null, NodePath(), ctx)
	for i in 2:
		var atk := Node.new()
		bi.add_child(atk)  # 挂战斗实例下，_end 释放随宿主清理
		bi.add_unit(atk, ScriptInstance.FACTION_ATTACKER)
	var def_unit := DeadMarker.new()
	bi.add_child(def_unit)
	bi.add_unit(def_unit, ScriptInstance.FACTION_DEFENDER)
	bi.on_unit_died(def_unit)  # 阵亡登记（生产链路 StickmanEntity._on_died 回调）
	bi.duration_limit = 5.0
	bi._duration = 10.0  # 相持超时语境（全灭判定先行命中，reason=annihilation）
	bi.start()
	bi._check_victory()  # 同步收束：_end → EventBus.battle_settled → sink 同步消费
	# ── 断言 ──
	_runner.assert_equal(String(WorldState.cities[SID].owner_state_id), ATK,
			"守方战败 → CityState.owner_state_id 易手攻方")
	_runner.assert_equal(str(api._tile_owners.get(TILE, "")), ATK,
			"world_map api 归属累积表写入 tile")
	_runner.assert_true(api.get_owned_tile_keys().has(TILE),
			"get_owned_tile_keys()（政治模式染色数据源）含易手 tile")
	_runner.assert_equal(int((bi.get_summary()["casualties"] as Dictionary).get(2, -1)), 1,
			"结算摘要守方阵亡数正确（扣减输入）")
	var total: int = 0
	for pid in city.garrison:
		total += int(city.garrison[pid])
	_runner.assert_lt(total, 10, "守军账面已按阵亡扣减（总量下降）")
	_runner.assert_equal(captured, [{"sid": SID, "from": DEF, "to": ATK}],
			"territory_captured 经 EventBus 广播")
	EventBus.territory_captured.disconnect(on_cap)
	# ── 清理 autoload 残留（本进程专属，防顺序敏感）──
	WorldState.unregister_city(SID)
	WorldState.unregister_faction(DEF)
	_runner.end_test()
	var summary := _runner.summary()
	print(summary)
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)
