extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 集成测试：完整版全流程通关链路（真 GameRoot，零玩法假件）。
##
## 覆盖「新游戏 → 立国 → 建军 → 出征 → 占领 → 终局」六拍：
##   ① 真 GameRoot 部落出身新开局：地图/玩家/聚落经济初始化，出身=tribal；
##   ② 立国：PlayerPolityService 把出生聚落 tile 归玩家政权（WorldState 账面 +
##      战略图归属表），玩家政权资本记录；
##   ③ 建军：真实常备军筹建（economy.api.start_org_task + 时间推进）→
##      economy.api.recruit_soldier 消耗库存武器 → 场景实体换装为士兵
##      （is_villager=false / faction 0 / weapon_mount 有武器）；
##   ④ 出征：从真账面挑一个「有 map_id 且守军非零」的 AI 敌城，经
##      EventBus.conquest_requested 走生产入口（旅行 → 守军落阵 → 接敌）；
##   ⑤ 占领：battle_settled 收束 → BattleOutcomeSink 易手 + territory_captured →
##      占领反哺（归附人口/铜币入库）；
##   ⑥ 终局：脚本把玩家城数推到 ≥80%（测试授权捷径）→ world_unified 解锁 +
##      统合世界终局面板挂上 ModalOverlay。
##
## 测试授权捷径仅限「资源/时间」（直给库存、直接推进经济小时、直接改账面归属），
## 招募/出征/战斗/结算/易手/反哺/终局全部走真实 API 与真 GameRoot。
##
## 运行：
##   godot --headless --path stick-world res://tests/integration/test_full_campaign.tscn -- --fresh-start
##
## 退出码：0 全部通过，1 有失败（失败原因为中文，逐条落在汇总里）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
@warning_ignore("shadowed_global_identifier")
const TestHelpers := preload("res://tests/core/test_helpers.gd")
const GameRootScene := preload("res://modules/world/scenes/game_root.tscn")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

## GameRoot boot 上限（真 HD-2D 主街 + 经济/战略图装配）
const BOOT_TIMEOUT := 45.0
## 出征旅行 + 守军落阵 + 开战上限
const ARRIVE_TIMEOUT := 60.0
## 战斗收敛上限（墙钟秒；测试内 TimeManager ×2 + Engine.time_scale ×2）
const SETTLE_TIMEOUT := 150.0
## 招募人数（全部村民入伍：8 兵 + 玩家 vs 最弱敌城 2 守；
## 守军兵种为 440HP 矛士，需成建制兵力才可决胜）
const RECRUIT_COUNT := 8
## 征募武器优先级里矛士最强（440HP）：直给铁矛让 QA 军队具备真实战斗力
const QA_WEAPON_GOODS := "iron_spear"
const QA_WEAPON_TYPE := 1
## 已注册可进入的 L1 聚落地图（GameRoot._register_default_maps 的 8 城邦）
const REGISTERED_L1_MAPS: Array[String] = [
	"l1_settlement_00", "l1_settlement_01", "l1_settlement_02", "l1_settlement_03",
	"l1_settlement_04", "l1_settlement_05", "l1_settlement_06", "l1_settlement_07",
]

var _runner: TestRunner
var _game_root: Node = null
var _api: Node = null
var _milestones: Array[String] = []
var _battle_started: Array[String] = []
var _battle_settled: Array = []
var _captures: Array = []
var _target := {}
var _coin_before := 0.0
var _city_count_before := 0


func _ready() -> void:
	# headless 双倍速：战斗/旅行墙钟减半，游戏时间语义不变
	if DisplayServer.get_name() == "headless":
		Engine.time_scale = 2.0
	_runner = TestRunner.new()
	_connect_milestone_signals()
	_flow_async()


## 里程碑信号采集（全程证据；失败时按捕获序列给中文原因）
func _connect_milestone_signals() -> void:
	EventBus.battle_started.connect(func(battle_id: String) -> void:
		_battle_started.append(battle_id)
		_milestones.append("battle_started:%s" % battle_id)
		# 生产默认战斗自动暂停；测试恢复并提速，否则 BattleInstance/AI 冻结不收束
		TimeManager.resume()
		TimeManager.set_speed(TimeManager.Speed.X2))
	EventBus.battle_settled.connect(func(battle_id: String, summary: Dictionary) -> void:
		_battle_settled.append({"id": battle_id, "summary": summary})
		_milestones.append("battle_settled:%s result=%d" % [
				battle_id, int(summary.get("result", -1))]))
	EventBus.territory_captured.connect(func(sid: String, from_faction: String, to_faction: String) -> void:
		_captures.append({"sid": sid, "from": from_faction, "to": to_faction})
		_milestones.append("territory_captured:%s %s→%s" % [sid, from_faction, to_faction]))


func _flow_async() -> void:
	SaveManager.set_auto_save_enabled(false)
	WorldState.player_origin = "tribal"

	if not await _stage_boot_new_game():
		return _finish(false)
	if not await _stage_recruit():
		return _finish(false)
	if not await _stage_pick_target():
		return _finish(false)
	if not await _stage_conquest():
		return _finish(false)
	if not await _stage_victory():
		return _finish(false)
	_finish(_runner.all_passed())


# ─────────────────────────── ① 新游戏 + 立国 ────────────────────────────

func _stage_boot_new_game() -> bool:
	_runner.begin_test("新游戏: 真 GameRoot 部落出身开局 + 聚落经济初始化")
	_game_root = GameRootScene.instantiate()
	add_child(_game_root)
	var booted: bool = await TestHelpers.await_condition(
			func() -> bool: return _game_root.get("_boot_world_phase") == false,
			BOOT_TIMEOUT, "GameRoot boot 完成")
	_runner.assert_true(booted, "GameRoot 应在 %.0fs 内完成 boot（地图/系统装配）" % BOOT_TIMEOUT)
	if not booted:
		_runner.end_test()
		return false
	var api_ready: bool = await TestHelpers.await_condition(
			func() -> bool:
				_api = get_tree().get_first_node_in_group("economy_api")
				return _api != null and _api.is_initialized(),
			BOOT_TIMEOUT, "EconomyAPI 初始化")
	_runner.assert_true(api_ready, "经济内核应在新开局可玩（is_initialized）")
	if not api_ready:
		_runner.end_test()
		return false
	var map: Node2D = _game_root.get_current_map()
	_runner.assert_not_null(map, "当前场景图已加载")
	_runner.assert_not_null(_game_root.get_player_entity(), "玩家实体已生成")
	_runner.assert_equal(String(_api.get_origin()), "tribal", "出身 = 部落首领（tribal）")
	_runner.assert_gt(float(_api.get_population()), 0.0, "聚落人口 > 0")
	_runner.assert_equal(int(_api.get_buildings().get("town_hall", []).size()), 1,
			"部落开局预置市政厅 1 座")
	_runner.assert_equal(int(_api.get_buildings().get("warehouse", []).size()), 1,
			"部落开局预置仓库 1 座")
	# 立国：出生聚落 tile 归玩家政权（PlayerPolityService 生产接线）
	var map_api: Node = _strategic_map_api()
	_runner.assert_not_null(map_api, "战略图 Api 已装配（出征/归属查询数据源）")
	var home_sid := ""
	if map_api != null and map_api.has_method("get_player_settlement"):
		home_sid = String(map_api.get_player_settlement())
	_runner.assert_true(not home_sid.is_empty(), "战略图能报出生聚落 id")
	if not home_sid.is_empty():
		var claimed: bool = await TestHelpers.await_condition(
				func() -> bool:
					var c: Variant = WorldState.cities.get(home_sid, null)
					return c != null and str(c.owner_state_id) == "player",
				10.0, "出生聚落归玩家政权")
		_runner.assert_true(claimed, "立国：出生聚落 %s 应归玩家政权" % home_sid)
		if claimed:
			var city: Variant = WorldState.cities[home_sid]
			_milestones.append("立国:%s tile=%s" % [home_sid, String(city.tile_key)])
	var player_cities: Array = WorldState.get_faction_cities("player")
	_runner.assert_gt(float(player_cities.size()), 0.0, "玩家政权名下至少 1 城")
	_runner.assert_equal(String(WorldState.factions["player"].capital_settlement_id), home_sid,
			"玩家政权首都记录 = 出生聚落")
	_runner.end_test()
	return _runner.all_passed()


# ─────────────────────────── ② 建军（真实招募）────────────────────────────

func _stage_recruit() -> bool:
	_runner.begin_test("建军: 常备军筹建 → economy.recruit_soldier → 士兵实体换装")
	# 测试授权：直给武器/口粮库存（招募与筹建消耗都走真实 pay/add_stock）
	_api.state.add_stock(QA_WEAPON_GOODS, float(RECRUIT_COUNT + 2))
	_api.state.add_stock("iron_sword", 2.0)  # 常备军筹建成本（orgs.json cost）
	_api.state.add_stock("crops", 160.0)
	var root_id := String(_api.state.order[0]) if not _api.state.order.is_empty() else ""
	_runner.assert_true(not root_id.is_empty(), "聚落根组织存在")
	_runner.assert_true(bool(_api.start_org_task(root_id, "军事", "standing_army")),
			"根组织「军事」槽筹建常备军受理（经办人在编）")
	_api.advance(3.2)  # 筹建 3 游戏小时（测试时间捷径，规则走真 sim）
	var army: Dictionary = _api.state.first_org_of_template("standing_army")
	_runner.assert_true(not army.is_empty(), "常备军编制落成")
	if army.is_empty():
		_runner.end_test()
		return false
	_milestones.append("建军:常备军 %s 成立" % String(army.get("id", "")))
	# 等初始人口绑定场景实体（initial_content / SettlementBridge 生产接线）
	var bound: bool = await TestHelpers.await_condition(
			func() -> bool: return _count_bound_idle_persons() >= RECRUIT_COUNT,
			15.0, "待业人口绑定场景实体")
	_runner.assert_true(bound, "至少 %d 名待业人口已有场景实体（可应征）" % RECRUIT_COUNT)
	if not bound:
		_runner.end_test()
		return false
	var soldier_entities: Array = []
	for i in RECRUIT_COUNT:
		var result: Dictionary = _api.recruit_soldier()
		_runner.assert_true(bool(result.get("ok", false)),
				"第 %d 次征募成功%s" % [i + 1, "" if bool(result.get("ok", false))
						else "：%s" % String(result.get("reason", "未知原因"))])
		if not bool(result.get("ok", false)):
			continue
		var pid := String(result.get("person_id", ""))
		var person: Dictionary = _api.get_person(pid)
		_runner.assert_true(bool(person.get("soldier", false)), "人口 %s 标记为在役士兵" % pid)
		var entity: Node = _entity_of(person)
		_runner.assert_not_null(entity, "士兵 %s 的场景实体有效" % pid)
		if entity == null:
			continue
		_runner.assert_false(bool(entity.get("is_villager")), "士兵实体不再是村民")
		_runner.assert_equal(int(entity.get("faction_id")), 0, "士兵实体挂玩家阵营槽位 0")
		_runner.assert_true(entity.has_meta("economy_soldier"), "士兵实体带经济来源标记")
		var mount: Variant = entity.get("weapon_mount")
		_runner.assert_not_null(mount, "士兵实体有武器挂点")
		if mount != null and is_instance_valid(mount):
			_runner.assert_equal(int(mount.get("weapon_type")), QA_WEAPON_TYPE,
					"士兵实体换装铁矛（weapon_type %d）" % QA_WEAPON_TYPE)
		soldier_entities.append(entity)
	_runner.assert_equal(soldier_entities.size(), RECRUIT_COUNT, "全部 %d 名士兵换装完成" % RECRUIT_COUNT)
	# 编队：跨图携带靠编队快照（GameRoot travel 只带编队），士兵入班才能随军出征
	var formation: Node = _game_root.get_formation_system()
	_runner.assert_not_null(formation, "FormationSystem 已装配")
	var squad_id := ""
	if formation != null and formation.has_method("create_squad") and not soldier_entities.is_empty():
		squad_id = String(formation.create_squad(soldier_entities, "QA 远征队"))
	_runner.assert_true(not squad_id.is_empty(), "士兵班「QA 远征队」编成（跨图携带载体）")
	if not squad_id.is_empty():
		_runner.assert_equal(formation.get_squad_units(squad_id).size(), soldier_entities.size(),
				"班内成员数 = 换装士兵数")
		_milestones.append("建军:%d 名士兵换装并入班" % soldier_entities.size())
	_runner.end_test()
	return _runner.all_passed()


# ─────────────────────────── ③ 选真敌城 + 闸门校验 ────────────────────────────

func _stage_pick_target() -> bool:
	_runner.begin_test("出征: 从真账面选 AI 敌城 + can_attack 闸门放行")
	var map_api: Node = _strategic_map_api()
	var keys: Array = WorldState.cities.keys()
	keys.sort()
	var best: Dictionary = {}
	for sid_v in keys:
		var sid := String(sid_v)
		var city: Variant = WorldState.cities.get(sid, null)
		if city == null:
			continue
		if str(city.owner_state_id) == "player":
			continue
		var garrison := _garrison_total(city.garrison)
		if garrison <= 0:
			continue
		var sref: Variant = map_api.get_settlement_ref(sid) if map_api != null else null
		if sref == null:
			continue
		var map_id := str(sref.map_id)
		if map_id.is_empty() or not REGISTERED_L1_MAPS.has(map_id):
			continue
		if best.is_empty() or garrison < int(best.get("garrison", 999)):
			best = {"sid": sid, "city": city, "map_id": map_id, "garrison": garrison,
					"name": str(sref.name), "owner": str(city.owner_state_id)}
	_runner.assert_true(not best.is_empty(), "账面存在有 map_id/守军的 AI 敌城")
	if best.is_empty():
		_runner.end_test()
		return false
	_target = best
	_runner.assert_true(String(_target["owner"]) != "player", "目标城不归玩家")
	_runner.assert_true(int(_target["garrison"]) > 0, "目标城守军非零")
	_milestones.append("出征目标:%s(%s) 守军%d owner=%s" % [
			String(_target["sid"]), String(_target["name"]), int(_target["garrison"]),
			String(_target["owner"])])
	var launcher: Node = _conquest_launcher()
	_runner.assert_not_null(launcher, "ConquestLauncher 生产装配就位")
	var check: Dictionary = launcher.can_attack(String(_target["sid"])) if launcher != null else {}
	_runner.assert_true(bool(check.get("ok", false)), "can_attack 放行：%s" % str(check.get("reason", "")))
	_runner.assert_equal(int(check.get("garrison_total", 0)), int(_target["garrison"]),
			"情报守军合计与账面一致")
	_runner.assert_equal(String(check.get("map_id", "")), String(_target["map_id"]),
			"情报 map_id 与战略图一致")
	_runner.end_test()
	return _runner.all_passed()


# ─────────────────────────── ④⑤ 出征 → 战斗 → 占领反哺 ────────────────────────────

func _stage_conquest() -> bool:
	_runner.begin_test("征服: conquest_requested → 旅行/落阵/接敌/结算/易手/反哺")
	var sid := String(_target["sid"])
	var city: Variant = _target["city"]
	_coin_before = float(_api.get_stocks().get("coin", 0.0))
	var newcomers_before := _count_people_named("归附者")
	_city_count_before = WorldState.get_faction_cities("player").size()
	EventBus.conquest_requested.emit(sid)
	var started: bool = await TestHelpers.await_condition(
			func() -> bool: return not _battle_started.is_empty(),
			ARRIVE_TIMEOUT, "出征旅行抵达并开战")
	_runner.assert_true(started, "出征应在 %.0fs 内抵达目标图并开战" % ARRIVE_TIMEOUT)
	if not started:
		_runner.end_test()
		return false
	# 跨图回绑（C6）：编队快照恢复的士兵与经济人口按 person 锚一一对应，
	# 聚落桥不得再补生一份（双实体 = 账实不符）。
	await get_tree().create_timer(0.4).timeout
	var dup := _duplicate_person_entities()
	_runner.assert_equal(dup, 0, "跨图后每名人口至多 1 个场景实体（重复 %d）" % dup)
	# 测试时间捷径：给活动战斗设结算上限（BattleInstance 既有规则——相持超时
	# 按剩余兵力多者胜），防 AI 追逃/地形阻挡导致长跑不收束；不改变胜负逻辑。
	var combat_api: Variant = _game_root.get("_combat_api")
	if combat_api != null and (combat_api as Node).has_method("get_active_battles"):
		var battles: Array = (combat_api as Node).call("get_active_battles")
		if not battles.is_empty():
			battles[0].set("duration_limit", 25.0)
	_runner.assert_equal(String(_game_root.get("scene_loader").get_current_map_id()),
			String(_target["map_id"]), "真实旅行链抵达目标聚落地图")
	var settled: bool = await TestHelpers.await_condition(
			func() -> bool: return not _battle_settled.is_empty(),
			SETTLE_TIMEOUT, "战斗收敛结算")
	_runner.assert_true(settled, "战斗应在 %.0fs 内收束（battle_settled）" % SETTLE_TIMEOUT)
	if not settled:
		_runner.end_test()
		return false
	var summary: Dictionary = _battle_settled[0].get("summary", {})
	_runner.assert_not_null(summary.get("context", null), "结算载荷带 BattleContext（C1 生产入口）")
	_runner.assert_equal(int(summary.get("result", -1)), ScriptInstance.State.ATTACKER_WIN,
			"攻方胜（成建制 %d 兵 vs %d 守）" % [RECRUIT_COUNT, int(_target["garrison"])])
	var captured: bool = await TestHelpers.await_condition(
			func() -> bool:
				for c in _captures:
					if String(c.get("sid", "")) == sid:
						return true
				return false,
			20.0, "territory_captured 命中目标城")
	_runner.assert_true(captured, "territory_captured 应广播目标城易手")
	var capture_row: Dictionary = {}
	for c in _captures:
		if String(c.get("sid", "")) == sid:
			capture_row = c
			break
	_runner.assert_equal(String(capture_row.get("from", "")), String(_target["owner"]),
			"易手来源政权 = 原守方")
	_runner.assert_equal(String(capture_row.get("to", "")), "player", "易手去向 = 玩家政权")
	_runner.assert_equal(str(city.owner_state_id), "player", "WorldState 账面归属已写回玩家")
	_runner.assert_equal(WorldState.get_faction_cities("player").size(), _city_count_before + 1,
			"玩家城数 +1")
	# 战报：玩家参战结算写入叙事档案（2026-11 QA 修复项钉死——此前 int 槽位与
	# 政权 id 比较恒不等，玩家战报从未生成且刷 String(int) SCRIPT ERROR）
	var battle_report := false
	for e in UIAPI.narrative_store().entries(UIAPI.NARRATIVE_REPORT):
		if String(e.title) == "战斗结算" and bool((e.meta as Dictionary).get("wins", false)):
			battle_report = true
			break
	_runner.assert_true(battle_report, "叙事档案收到「战斗结算/我方获胜」战报")
	# 占领反哺：C6 消费端同步入账（归附人口 + 铜币）
	var rewarded: bool = await TestHelpers.await_condition(
			func() -> bool:
				var coin := float(_api.get_stocks().get("coin", 0.0))
				return coin >= _coin_before + 20.0 and _count_people_named("归附者") >= newcomers_before + 2,
			15.0, "占领反哺入账")
	var coin_after := float(_api.get_stocks().get("coin", 0.0))
	var newcomers_after := _count_people_named("归附者")
	_runner.assert_true(rewarded, "占领反哺：铜币 +20 且归附者 +2（实得铜币 %.0f→%.0f，归附者 %d→%d）" % [
			_coin_before, coin_after, newcomers_before, newcomers_after])
	_runner.assert_gt(coin_after, _coin_before, "铜币实际增长")
	_milestones.append("占领:%s 易手 player，反哺铜币+%.0f 归附者+%d" % [
			sid, coin_after - _coin_before, newcomers_after - newcomers_before])
	_runner.end_test()
	return _runner.all_passed()


# ─────────────────────────── ⑥ 终局（城数 ≥80%）────────────────────────────

func _stage_victory() -> bool:
	_runner.begin_test("终局: 玩家城数推至 ≥80% → world_unified + 统合世界面板")
	var total := WorldState.cities.size()
	_runner.assert_gt(float(total), 0.0, "世界账面有城")
	var need := int(ceil(float(total) * 0.80))
	var owned := WorldState.get_faction_cities("player").size()
	var keys: Array = WorldState.cities.keys()
	keys.sort()
	for sid_v in keys:
		if owned >= need:
			break
		var sid := String(sid_v)
		var city: Variant = WorldState.cities.get(sid, null)
		if city == null or str(city.owner_state_id) == "player":
			continue
		city.owner_state_id = "player"
		owned += 1
	_runner.assert_true(owned >= need, "脚本推演后玩家控制 %d/%d 城（≥80%%=%d）" % [owned, total, need])
	# 日脉冲驱动终局判定（WorldVictoryService 生产接线；不直接调服务方法）
	EventBus.world_day_advanced.emit()
	var unlocked: bool = await TestHelpers.await_condition(
			func() -> bool: return WorldState.has_unlock("world_unified"),
			10.0, "world_unified 解锁")
	_runner.assert_true(unlocked, "≥80%% 城应解锁 world_unified")
	var ui_root: Variant = _game_root.get("ui_root")
	var slot: Control = null
	if ui_root is CanvasLayer and (ui_root as CanvasLayer).has_method("get_slot"):
		slot = (ui_root as CanvasLayer).get_slot("ModalOverlay")
	_runner.assert_not_null(slot, "UIRoot.ModalOverlay 槽存在")
	var panel: Node = null
	if slot != null:
		panel = slot.find_child("WorldVictoryPanel", true, false)
	var panel_ready: bool = await TestHelpers.await_condition(
			func() -> bool:
				if slot == null:
					return false
				panel = slot.find_child("WorldVictoryPanel", true, false)
				return panel != null and panel.visible,
			10.0, "统合世界面板可见")
	_runner.assert_true(panel_ready, "统合世界终局面板应挂到 ModalOverlay 并可见")
	if panel_ready:
		_milestones.append("终局:世界统一 %d/%d 城，面板=%s" % [owned, total, String(panel.name)])
	_runner.end_test()
	return _runner.all_passed()


# ─────────────────────────── 辅助 ────────────────────────────

## 战略图 world_map api（GameRoot._strategic_map → Content/Api；生产查询链）
func _strategic_map_api() -> Node:
	var sm: Variant = _game_root.get("_strategic_map") if _game_root != null else null
	if sm == null:
		return null
	var content: Node = (sm as Node).get_node_or_null("Content")
	return content.get_node_or_null("Api") if content != null else null


## 出征入口（CombatApi 自装配子节点）
func _conquest_launcher() -> Node:
	var combat_api: Variant = _game_root.get("_combat_api") if _game_root != null else null
	return (combat_api as Node).get_node_or_null("ConquestLauncher") if combat_api != null else null


## 有场景实体且未上岗/未入伍的待业人口数
func _count_bound_idle_persons() -> int:
	var n := 0
	for p in _api.get_people():
		if bool(p.get("soldier", false)):
			continue
		if not String(p.get("org_id", "")).is_empty():
			continue
		if _entity_of(p) != null:
			n += 1
	return n


## 当前地图上同一 economy_person_id 出现多次的个数（跨图双实体回归锚）
func _duplicate_person_entities() -> int:
	var map: Node2D = _game_root.get_current_map()
	if map == null or not map.has_method("get_entities"):
		return 0
	var seen: Dictionary = {}
	var dup: int = 0
	for e in map.get_entities():
		if e == null or not is_instance_valid(e) or not e.has_meta("economy_person_id"):
			continue
		var pid := String(e.get_meta("economy_person_id"))
		if pid.is_empty():
			continue
		if seen.has(pid):
			dup += 1
		seen[pid] = true
	return dup


## 人口条目的活实体（entity_id = instance_id，生产同款）
func _entity_of(person: Dictionary) -> Node:
	var eid := String(person.get("entity_id", ""))
	if eid.is_empty():
		return null
	var inst: Object = instance_from_id(int(eid))
	return inst as Node if inst != null and is_instance_valid(inst) else null


func _count_people_named(person_name: String) -> int:
	var n := 0
	for p in _api.get_people():
		if String(p.get("name", "")) == person_name:
			n += 1
	return n


static func _garrison_total(garrison: Dictionary) -> int:
	var n := 0
	for pid in garrison:
		n += maxi(0, int(garrison[pid]))
	return n


func _finish(passed: bool) -> void:
	print("[campaign] 里程碑序列：")
	for m in _milestones:
		print("  - %s" % m)
	_runner.cleanup_fixtures()
	if _game_root != null and is_instance_valid(_game_root):
		remove_child(_game_root)
		_game_root.free()
		_game_root = null
	TimeManager.resume()
	Engine.time_scale = 1.0
	SaveManager.set_auto_save_enabled(true)
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if passed and _runner.all_passed() else 1)
