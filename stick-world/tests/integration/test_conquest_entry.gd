extends Node
## 集成测试：出征入口全链路（征服外壳 C2）——请求 → 旅行抵达 → 账面守军落阵
## → 接敌开战（带 BattleContext）→ 结算扣账（C1 生产入口）。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_conquest_entry.tscn -- --fresh-start
##
## 退出码：0 全部通过，1 有失败
##
## 与单测（test_conquest_launcher.gd）的分工：单测钉死闸门/防重入/取消语义
##（全假件）；本件用**真实 GameRoot + 真实 SceneLoader 旅行链 + 真实 GarrisonSpawner
## + 真实 BattleDirector/BattleInstance** 走一遍生产装配路径，验证：
##   - CombatApi.setup 自装配的 ConquestLauncher 在 GameRoot 子树内就位；
##   - travel_to_map 真链路（battlefield 卸载重载）后 EventBus.map_loaded 时序正确
##     （GameRoot 先 spawn 玩家，launcher 再落阵/收集/开战）；
##   - 守军按账面落阵（守方阵营 + garrison_unit 标记）；
##   - battle_settled 到达且目标城账面守军被扣减（C1 结算管线有生产入口）。
##
## 战斗不设胜负预设（玩家 1 人 vs 守军 2 人，攻守皆可胜）——断言只锚定
## 「结算发生 ∧ 账面扣减」，易手与否不在此件验收范围（C1 单测已钉死）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const ScriptStickmanEntity := preload("res://modules/units/scripts/stickman_entity.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptLauncher := preload("res://modules/combat/scripts/battle/conquest_launcher.gd")
const STICKMAN_SCENE: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")

## 开机图（GameRoot 注册表内、带 BattleAnchor；travel 链路对它卸载重载）
const BOOT_MAP_ID := "battlefield"
## 目标城聚落 id（塞进真账面 WorldState.cities 的靶城，指向 battlefield 图）
const TARGET_SETTLEMENT_ID := "settlement_conquest_target"

## 结算等待上限（秒）：40HP/默认 HP 互殴全灭判定的实测收敛窗口 + 余量
const SETTLE_TIMEOUT: float = 60.0

var _runner: TestRunner
var _game_root: Node = null
var _city: RefCounted = null
var _defender_owner := "fac_test"
var _settled: Array = []
var _settled_summaries: Array = []
var _started: Array = []


class FakeSettlementRef extends RefCounted:
	var map_id: String = ""
	var name: String = ""


func _ready() -> void:
	_runner = TestRunner.new()
	_flow_async()


func _flow_async() -> void:
	# ── 1. 真实 GameRoot 开机（battlefield 战场图）──
	var packed := load("res://modules/world/scenes/game_root.tscn") as PackedScene
	if packed == null:
		print("[FATAL] 无法加载 game_root.tscn")
		TestRunner.finish_process(self, 1)
		return
	_game_root = packed.instantiate()
	_game_root.set("boot_map_id_override", BOOT_MAP_ID)
	add_child(_game_root)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_boot_world_phase") == false,
			10.0, "GameRoot boot 完成")
	_runner.assert_true(booted, "GameRoot 应在 10s 内 boot 完成")
	if not booted:
		print(_runner.summary())
		TestRunner.finish_process(self, 1)
		return

	# ── 2. 出征入口就位（CombatApi.setup 自装配 + 组合根 scene 注入）──
	_runner.begin_test("装配: ConquestLauncher 挂 CombatApi 下")
	# CombatApi 的 api setup 是 call_deferred（核心系统步骤内）：等它落地再断言
	var api_ready: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_combat_api") != null,
			5.0, "CombatApi 装配")
	_runner.assert_true(api_ready, "CombatApi 应在 boot 后完成装配")
	var combat_api: Node = _game_root.get("_combat_api")
	var launcher: Node = combat_api.get_node_or_null("ConquestLauncher") if combat_api != null else null
	_runner.assert_not_null(launcher, "自装配 launcher 存在且随 GameRoot 子树")
	if launcher == null:
		print(_runner.summary())
		TestRunner.finish_process(self, 1)
		return
	_runner.assert_not_null(launcher.call("_loader"), "launcher 生产反查 scene_loader 可用")
	_runner.assert_true(launcher.has_method("can_attack"), "launcher 出征校验入口可用")
	_runner.end_test()

	# ── 3. 夹具：账面塞靶城（owner=真源政权）+ 指路注入 ──
	var factions: Dictionary = WorldState.factions
	# 首个非玩家真政权（玩家壳 start_new_run 先立，keys 可能含 "player"）
	for fid in factions:
		if str(fid) != "player":
			_defender_owner = str(fid)
			break
	_city = ScriptCity.new()
	_city.settlement_id = TARGET_SETTLEMENT_ID
	_city.tile_key = "city_conquest_target"
	_city.owner_state_id = _defender_owner
	_city.garrison = {"stm_spear_001": 2}
	WorldState.cities[TARGET_SETTLEMENT_ID] = _city
	launcher.set("settlement_ref_provider",
			func(_sid: String) -> Variant:
				var ref := FakeSettlementRef.new()
				ref.map_id = BOOT_MAP_ID
				ref.name = "靶城"
				return ref)

	# 补 3 名我方剑士：1v2 时守军可能零伤亡（结算/扣账断言需要至少一次守方伤亡）
	var cur_map: Node2D = _game_root.get("scene_loader").get_current_map()
	var player: Node2D = _game_root.get_player_entity()
	if cur_map != null and player != null:
		for i in 3:
			var ally: Node2D = cur_map.spawn_entity(STICKMAN_SCENE,
					player.global_position + Vector2(36.0 * float(i + 1), 0.0), "stm_sword_001")
			if ally != null:
				ally.set("faction_id", 0)
				ally.set("is_villager", false)

	# ── 4. 校验：can_attack 放行（图上玩家即兵力）──
	_runner.begin_test("校验: can_attack 放行真实目标")
	var check: Dictionary = launcher.call("can_attack", TARGET_SETTLEMENT_ID)
	_runner.assert_true(bool(check.get("ok", false)), "真实 GameRoot/账面下放行：%s" % str(check.get("reason", "")))
	_runner.assert_equal(int(check.get("garrison_total", 0)), 2, "情报带守军合计")
	_runner.end_test()

	# ── 5. 请求出征（走 UI 同链路 conquest_requested）→ 等抵达处理 ──
	_runner.begin_test("链路: 请求→旅行→落阵→接敌开战")
	EventBus.battle_started.connect(func(battle_id: String) -> void:
		_started.append(battle_id)
		# 生产默认战斗自动暂停（TimeManager 先于本处理器连接）；测试里恢复，
		# 否则 SceneTree.paused 冻结 BattleInstance/AI，战斗永远不收束。
		TimeManager.resume())
	EventBus.battle_settled.connect(func(battle_id: String, summary: Dictionary) -> void:
		_settled.append(battle_id)
		_settled_summaries.append(summary))
	EventBus.conquest_requested.emit(TARGET_SETTLEMENT_ID)
	# 请求受理：旅行可能同步完成并清 pending，故以「战报/抵达」为判据，不断言瞬间 pending
	# 抵达处理完成判据：pending 清空（request 置位 → 目标图 map_loaded 消费 → 清）
	var arrived: bool = await TestHelpers.await_condition(
			func() -> bool: return (launcher.get("_pending") as Dictionary).is_empty(),
			15.0, "出征抵达（旅行+落阵+开战）")
	_runner.assert_true(arrived, "出征应在 15s 内抵达并开战")
	_runner.assert_equal(_game_root.get("scene_loader").get_current_map_id(), BOOT_MAP_ID,
			"真实旅行链抵达目标图")
	# 守军落阵断言（战斗可能已在打，实体仍在场上或已入战斗清点）
	var map: Node2D = _game_root.get("scene_loader").get_current_map()
	var garrison_units := _count_garrison_units(map)
	_runner.assert_equal(garrison_units, 2, "守军按账面落阵（守方阵营+来源标记）")
	var battle_started: bool = await TestHelpers.await_condition(
			func() -> bool: return not _started.is_empty(),
			5.0, "battle_started 广播")
	_runner.assert_true(battle_started, "接敌开战广播 battle_started")
	# 收敛钉死：本件验收的是「结算管线」而非战术时长；给活动战斗设相持上限
	#（BattleInstance 既有规则：超时按剩余兵力判胜），防 AI 追逃/远距行军把
	# 60s 预算耗光产生假红（与 test_full_campaign 同口径）。
	if combat_api != null and combat_api.has_method("get_active_battles"):
		var battles: Array = combat_api.call("get_active_battles")
		if not battles.is_empty():
			battles[0].set("duration_limit", 25.0)
	_runner.end_test()

	# ── 6. 结算扣账（C1 生产入口）──
	_runner.begin_test("结算: battle_settled 到达且账面守军扣减")
	var settled: bool = await TestHelpers.await_condition(
			func() -> bool: return not _settled.is_empty(),
			SETTLE_TIMEOUT, "battle_settled 广播")
	_runner.assert_true(settled, "战斗应在 %ds 内收束结算" % int(SETTLE_TIMEOUT))
	var remaining: int = _garrison_total_of(_city)
	_runner.assert_true(not _settled_summaries.is_empty(), "结算摘要已捕获")
	var settle_summary: Dictionary = _settled_summaries[0] if not _settled_summaries.is_empty() else {}
	_runner.assert_not_null(settle_summary.get("context"), "结算载荷带 BattleContext（C1 生产入口）")
	# 1v2 时守军可能零伤亡（玩家先倒下）；C1 按守方阵亡等比扣减，0 伤亡=0 扣减
	var def_cas: int = int((settle_summary.get("casualties", {}) as Dictionary).get(2, 0))
	_runner.assert_equal(remaining, maxi(0, 2 - def_cas),
			"账面守军按守方阵亡扣减（阵亡 %d，余 %d/2）" % [def_cas, remaining])
	_runner.end_test()

	# 收尾断言打印 + 退出
	var summary := _runner.summary()
	print(summary)
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 图上守军实体计数（守方阵营 + garrison 来源标记，双判据）
func _count_garrison_units(map: Node2D) -> int:
	var n := 0
	if map == null:
		return 0
	for e in map.get_entities():
		if not is_instance_valid(e):
			continue
		var fid: Variant = e.get("faction_id")
		if fid != null and int(fid) == 2 and e.has_meta("garrison_unit"):
			n += 1
	return n


## CityState.garrison 合计
func _garrison_total_of(city: RefCounted) -> int:
	var n := 0
	for pid in (city.get("garrison") as Dictionary):
		n += maxi(0, int((city.get("garrison") as Dictionary)[pid]))
	return n
