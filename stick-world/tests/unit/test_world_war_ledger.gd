extends Node
## 单元测试：战争账本（世界模型 W7/W8——AI 政权开战判定链 + 离屏拉锯易手）。
##
## 覆盖：三重闸（实力不足/够不着/内政余量不开战）+ 记仇休战（终战后同对
## 冷却内互不开战、期满复战）/ 优势方 progress 推进并扣 garrison /
## progress 满易手（owner/garrison/tile 染色回调/territory_captured/灭国除名）/
## 劣势方回拉与放弃（progress 回落、兵力耗尽收场）/ 玩家政权城与 FOCUS 城
## 豁免（账面火力不碰玩家在场语义）/ reset 幂等 / 战争账字段契约 /
## 确定性（同 seed 两次轨迹一致）/ 千日真源集成（193/1036 跑 1000 日纯账本：
## 城数不变、无悬空 owner、政权数递减 ≥10%）。
## 纯数据层测试：preload 脚本 new() 即用；EventBus 只用于 territory_captured
## 断言（既有套件先例，批跑环境 autoload 恒在）。纯账本驱动不推 WorldLedger
## （无补员/成长——战争消耗开局存量 garrison，语义自洽）。
## ⚠️ anchor 坐标避开 Vector2.ZERO——那是「未装载」哨兵，会被邻接构建排除
## （真实 centroid 永不为零，见 world_contract_initializer 头注）。

signal test_done(code: int)

const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptWS := preload("res://core/autoload/world_state.gd")
const ScriptInit := preload("res://core/entities/world_contract_initializer.gd")
const ScriptWar := preload("res://core/entities/world_war_ledger.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptFaction := preload("res://core/entities/faction_state.gd")

const RUN_SEED := 20261120
const N_STATES := 193
const N_CITIES := 1036

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("world_war: 实力门槛（不足不开战，达阈即开）", _test_strength_gate)
	_runner.add_test("world_war: 够得着闸（邻接外目标不构成候选）", _test_reach_gate)
	_runner.add_test("world_war: 内政余量闸（贫弱政权不开战）", _test_surplus_gate)
	_runner.add_test("world_war: 优势方推进——progress 上行 + 双方扣 garrison", _test_progress_attrition)
	_runner.add_test("world_war: progress 满易手——owner/染色/信号/灭国除名", _test_capture)
	_runner.add_test("world_war: 劣势方回拉与放弃", _test_regress_abandon)
	_runner.add_test("world_war: 记仇休战——冷却内不开战、期满复战", _test_truce)
	_runner.add_test("world_war: 玩家/非玩家焦点城豁免 + reset 幂等 + war 字段契约", _test_protection_and_reset)
	_runner.add_test("world_war: 玩家在场 FOCUS → 真实守城登记/收场，账本不双算", _test_focus_real_war)
	_runner.add_test("world_war: 玩家离屏 FOCUS → 退化为账面推进并可易手", _test_focus_ledger_degrade)
	_runner.add_test("world_war: 确定性（同 seed 两次轨迹一致）", _test_determinism)
	_runner.add_test("world_war: 千日真源集成（纯账本 193/1036 × 1000 日）", _test_real_world_1000d)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── 测试世界构造 ────────────────────────────────

## 造一座账面城（财富默认 pop×2 与初始化器 WEALTH_SEED_PER_POP 同口径）
func _city(sid: String, owner: String, anchor: Vector2, garrison: int,
		pop: int, tier: int = CityState.SimTier.LEDGER) -> CityState:
	var c: CityState = ScriptCity.new()
	c.settlement_id = sid
	c.tile_key = "city_" + sid.right(3)
	c.owner_state_id = owner
	c.population = pop
	c.pop_capacity = pop * 2
	c.wealth = maxi(1, pop * 2)
	c.anchor = anchor
	if garrison > 0:
		c.garrison = {"stm_spear_001": garrison}
	c.sim_tier = tier
	return c


## 造测试世界（政权壳先立，城灌入）
func _ws(cities: Array, faction_ids: Array) -> Node:
	var ws := ScriptWS.new()
	ws.run_seed = RUN_SEED
	for fid in faction_ids:
		var f: FactionState = ScriptFaction.new()
		f.state_id = str(fid)
		f.name = "政权" + str(fid)
		ws.factions[str(fid)] = f
	for c in cities:
		ws.cities[c.settlement_id] = c
	return ws


func _garrison_total(c: CityState) -> int:
	var total := 0
	for pid in c.garrison:
		total += int(c.garrison[pid])
	return total


func _free_ws(worlds: Array) -> void:
	for ws in worlds:
		ws.free()


# ─────────────────────────────── 用例 ───────────────────────────────

## ①实力门槛：3 兵攻 8 守不开战；补到 30 兵（> 8×1.2 修正后）次日开战
func _test_strength_gate() -> void:
	var a := _city("settlement_city_001", "atk", Vector2(1000, 1000), 3, 200)
	var b := _city("settlement_city_002", "def", Vector2(1012, 1000), 8, 62)
	var ws := _ws([a, b], ["atk", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	for i in range(5):
		war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 0, "实力不足不开战（3 vs 8×系数）")
	a.garrison = {"stm_spear_001": 30}
	war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 1, "达阈值次日开战（30 vs 8×1.2×修正）")
	_free_ws([ws])


## ②够得着：攻城 K 近邻被己方填充城占满、敌城 K 近邻被中立城占满——
## 攻敌之间无邻接边，永远不构成候选（中立/敌政权贫弱到过不了内政余量闸，
## 不会开别的战：墙 4 城合计 pop 100 < 120）
func _test_reach_gate() -> void:
	var cities: Array = [
		_city("settlement_city_010", "atk", Vector2(1000, 1000), 40, 300),
		_city("settlement_city_011", "atk", Vector2(1030, 1000), 3, 62),
		_city("settlement_city_012", "atk", Vector2(1000, 1030), 3, 62),
		_city("settlement_city_013", "atk", Vector2(970, 1000), 3, 62),
		_city("settlement_city_014", "atk", Vector2(1000, 970), 3, 62),
		_city("settlement_city_015", "mid", Vector2(1600, 990), 3, 25),
		_city("settlement_city_016", "mid", Vector2(1600, 1010), 3, 25),
		_city("settlement_city_017", "mid", Vector2(1610, 1000), 3, 25),
		_city("settlement_city_018", "mid", Vector2(1590, 1000), 3, 25),
		_city("settlement_city_019", "def", Vector2(1700, 1000), 4, 62),
	]
	var ws := _ws(cities, ["atk", "mid", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	for i in range(30):
		war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 0, "够不着不开战（无邻接边即无候选）")
	_runner.assert_equal(int(war.stats["started"]), 0, "零开战计数")
	_free_ws([ws])


## ③内政余量：政权人口/财富低于阈值不开战（1 村政权是猎物不是猎手）
func _test_surplus_gate() -> void:
	var a := _city("settlement_city_020", "atk", Vector2(2000, 2000), 30, 100)
	var b := _city("settlement_city_021", "def", Vector2(2012, 2000), 4, 62)
	var ws := _ws([a, b], ["atk", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	for i in range(10):
		war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 0, "贫弱政权不开战（pop 100 < 120 阈值）")
	a.population = 300
	a.wealth = 600
	war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 1, "余量达标后开战")
	_free_ws([ws])


## 优势方：war 正常缔结后 progress 日上行，双方 garrison 按兰切斯特线性律扣减
func _test_progress_attrition() -> void:
	var a1 := _city("settlement_city_030", "atk", Vector2(3000, 3000), 10, 200)
	var a2 := _city("settlement_city_031", "atk", Vector2(3005, 3003), 10, 200)
	var b := _city("settlement_city_032", "def", Vector2(3012, 3000), 8, 62)
	var ws := _ws([a1, a2, b], ["atk", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	war.advance_day(ws)  # 开战判定日
	_runner.assert_equal(war.active_war_count(), 1, "开战")
	var keys: Array = war.wars.keys()
	var w: Dictionary = war.wars[keys[0]]
	# war 字段契约（任务口径：pair_key/attacker/defender/target_city/start_day/progress/status）
	for field in ["pair_key", "attacker", "defender", "target_city", "start_day", "progress", "status"]:
		_runner.assert_true(w.has(field), "war 账含字段 %s" % field)
	_runner.assert_true(war.day >= 1, "日序号已推进")
	for i in range(5):
		war.advance_day(ws)
	_runner.assert_true(float(w["progress"]) > 0.0, "优势方 progress 上行")
	_runner.assert_true(float(w["progress"]) < 1.0, "5 日未至易手（速率合理）")
	_runner.assert_true(_garrison_total(b) < 8, "守方 garrison 被损耗")
	_runner.assert_true(_garrison_total(a1) + _garrison_total(a2) < 20, "攻方接壤城被损耗")
	_runner.assert_true(b.wealth < 124, "目标城战时财富损耗")
	_runner.assert_true(a1.population == 200, "攻方城人口不损耗（民生损耗只在战场）")
	_free_ws([ws])


## 易手：progress 满 → owner 改攻方 + garrison 归零 + 染色回调 + 信号 + 灭国除名
func _test_capture() -> void:
	var a1 := _city("settlement_city_040", "atk", Vector2(4000, 4000), 20, 300)
	var a2 := _city("settlement_city_041", "atk", Vector2(4005, 4003), 20, 300)
	var b := _city("settlement_city_042", "def", Vector2(4012, 4000), 6, 62)
	var ws := _ws([a1, a2, b], ["atk", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	var tiles: Array = []
	war.tile_owner_setter = func(tile_key: String, owner: String) -> void:
		tiles.append([tile_key, owner])
	var captured: Array = []
	var on_cap := func(sid: String, from_f: String, to_f: String) -> void:
		captured.append([sid, from_f, to_f])
	EventBus.territory_captured.connect(on_cap)
	# 先推一日（开战判定），战争在册后再推到收场
	var days := 1
	war.advance_day(ws)
	while war.active_war_count() > 0 and days < 200:
		war.advance_day(ws)
		days += 1
	EventBus.territory_captured.disconnect(on_cap)
	_runner.assert_true(days < 200, "优势战争有界收场")
	_runner.assert_equal(b.owner_state_id, "atk", "打赢即易手（owner 改攻方）")
	_runner.assert_equal(b.garrison, {}, "garrison 归零（WorldLedger 后续自然补员）")
	_runner.assert_equal(tiles, [["city_042", "atk"]], "tile 归属回调（注入 setter）")
	_runner.assert_equal(captured, [["settlement_city_042", "def", "atk"]],
			"territory_captured 载荷（聚落/原属/新属）")
	_runner.assert_equal(int(war.stats["captured"]), 1, "易手计数")
	_runner.assert_equal(int(war.stats["eliminated"]), 1, "最后一城失守灭国除名")
	_runner.assert_true(not ws.factions.has("def"), "守方政权移出 factions")
	_runner.assert_equal(ws.cities.size(), 3, "城数不变（占领≠吞并，不删城）")
	_free_ws([ws])


## 劣势方：white-box 播种一场守强攻弱的战争——progress 回拉、兵力耗尽按放弃收场
func _test_regress_abandon() -> void:
	var a1 := _city("settlement_city_050", "atk", Vector2(5000, 5000), 4, 200)
	var b := _city("settlement_city_051", "def", Vector2(5012, 5000), 12, 300)
	var ws := _ws([a1, b], ["atk", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	# 白盒播种：攻方孤军深入守军重镇（门外的正式缔结会被实力闸拦住，
	# 播种只造「已经打起来且局势逆转」的语境——回拉/放弃语义直测）
	war.wars["atk>def"] = {
		"pair_key": "atk>def", "attacker": "atk", "defender": "def",
		"target_city": "settlement_city_051", "start_day": 1,
		"progress": 0.5, "status": "active",
	}
	var last_progress := 0.6
	for i in range(30):
		war.advance_day(ws)
		if war.wars.has("atk>def"):
			var now_p := float((war.wars["atk>def"] as Dictionary)["progress"])
			_runner.assert_true(now_p < last_progress, "守强攻弱 progress 回拉（第 %d 日）" % i)
			last_progress = now_p
	_runner.assert_equal(war.active_war_count(), 0, "攻方兵力耗尽战争收场")
	_runner.assert_equal(int(war.stats["abandoned"]), 1, "按放弃计数（无易手）")
	_runner.assert_equal(int(war.stats["captured"]), 0, "未易手")
	_runner.assert_equal(b.owner_state_id, "def", "守方守住（owner 不变）")
	_runner.assert_true(_garrison_total(a1) < 4, "攻方损耗落地")
	_runner.assert_true(war._truce_until.has(WorldWarLedger.truce_key("atk", "def")),
			"收场设记仇休战")
	_free_ws([ws])


## 记仇休战：易手后同政权对冷却内互不开战（含反向），期满后可复战
func _test_truce() -> void:
	var a1 := _city("settlement_city_060", "atk", Vector2(6000, 6000), 30, 300)
	var b1 := _city("settlement_city_061", "def", Vector2(6012, 6000), 6, 62)
	var b2 := _city("settlement_city_062", "def", Vector2(6024, 6000), 6, 62)
	var ws := _ws([a1, b1, b2], ["atk", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	# 第一战：拿下 b1（灭国不发生——def 还有 b2）
	var days := 1
	war.advance_day(ws)
	while war.active_war_count() > 0 and days < 200:
		war.advance_day(ws)
		days += 1
	_runner.assert_equal(b1.owner_state_id, "atk", "前提：第一战易手")
	var truce_key := WorldWarLedger.truce_key("atk", "def")
	var truce_until := int(war._truce_until[truce_key])
	# 冷却内（收场次日 → 期满日）：同对不开战；冷却期满后复战开打
	for i in range(truce_until - war.day):
		war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 0, "休战期内不开战（记仇冷却）")
	_runner.assert_equal(b2.owner_state_id, "def", "休战期内无易手")
	while war.active_war_count() == 0 and war.day < truce_until + 30:
		war.advance_day(ws)
	_runner.assert_true(war.active_war_count() >= 1, "休战期满复战（对 b2）")
	var w: Dictionary = (war.wars.values()[0] as Dictionary)
	_runner.assert_equal(str(w["target_city"]), "settlement_city_062", "复战目标=剩余敌城")
	_free_ws([ws])


## 战争对称与账本卫生：玩家离屏 LEDGER 城可被 AI 攻占；FOCUS 城不进账面火力；
## 玩家政权不由账本代宣战；reset 清账幂等
func _test_protection_and_reset() -> void:
	# 玩家离屏城：AI 邻军更强 → 开战并最终易手（战争对称）
	var ai := _city("settlement_city_070", "ai", Vector2(7000, 7000), 40, 300)
	var pc := _city("settlement_city_071", "player", Vector2(7012, 7000), 2, 100)
	# 玩家在场 FOCUS 城（ai2）：攻方无 LEDGER 城 → 不进账面火力
	var focus := _city("settlement_city_072", "ai2", Vector2(7000, 7030), 40, 300, CityState.SimTier.FOCUS)
	var foe := _city("settlement_city_073", "def", Vector2(7012, 7030), 4, 62)
	var ws := _ws([ai, pc, focus, foe], ["ai", "player", "ai2", "def"])
	var war: WorldWarLedger = ScriptWar.new()
	for i in range(200):
		war.advance_day(ws)
		if pc.owner_state_id != "player":
			break
	_runner.assert_equal(pc.owner_state_id, "ai", "玩家离屏城可被 AI 攻占（战争对称）")
	_runner.assert_equal(focus.owner_state_id, "ai2", "FOCUS 城不被账面战争染指")
	# 玩家不会由账本代宣战：玩家无 LEDGER 城时不是攻方
	var player_war_attacker := false
	for w in war.wars.values():
		if str(w.get("attacker", "")) == "player":
			player_war_attacker = true
	_runner.assert_false(player_war_attacker, "玩家政权不由账本代宣战")
	# reset 幂等：清账后计数/战争/休战全归零
	war.wars["x>y"] = {"pair_key": "x>y", "attacker": "x", "defender": "y",
			"target_city": "s", "start_day": 1, "progress": 0.0, "status": "active"}
	war._truce_until["x|y"] = 99
	war.reset()
	_runner.assert_equal(war.active_war_count(), 0, "reset 清战争")
	_runner.assert_equal(int(war.day), 0, "reset 清日序")
	_runner.assert_true(war._truce_until.is_empty(), "reset 清休战")
	_runner.assert_equal(int(war.stats["started"]), 0, "reset 清计数")
	_free_ws([ws])


## 玩家在场 FOCUS：宣战即登记 status=real + focus_defense_requested（不日推进）；
## 守方守住 → war_ended(defended) 且账本不写归属/不扣兵（sink 已结算）；
## 攻方破城 → sink 已写 owner，账本只收场（不重复 territory_captured）。
func _test_focus_real_war() -> void:
	var atk := _city("settlement_city_090", "atk", Vector2(9000, 9000), 40, 400)
	var focus := _city("settlement_city_091", "player", Vector2(9012, 9000), 6, 300,
			CityState.SimTier.FOCUS)
	var ws := _ws([atk, focus], ["atk", "player"])
	var war: WorldWarLedger = ScriptWar.new()
	war.set_player_present("settlement_city_091")
	var requests: Array = []
	var on_req := func(sid: String, attacker: String, defender: String, staging: Array) -> void:
		requests.append({"sid": sid, "attacker": attacker, "defender": defender,
				"staging": staging})
	EventBus.focus_defense_requested.connect(on_req)
	war.advance_day(ws)
	_runner.assert_equal(war.active_war_count(), 1, "玩家在场 FOCUS 也会被宣战（不再账面免疫）")
	var w: Dictionary = war.wars.values()[0]
	_runner.assert_equal(str(w["status"]), "real", "登记为真实守城")
	_runner.assert_equal(int(w["progress"]), 0, "真实登记无账面进度")
	_runner.assert_equal(float(w["progress"]), 0.0, "真实登记进度为 0")
	_runner.assert_equal(requests.size(), 1, "宣战同日发真实守城请求")
	_runner.assert_equal(str(requests[0]["sid"]), "settlement_city_091", "请求目标城")
	_runner.assert_equal(requests[0]["staging"], ["settlement_city_090"], "请求带上攻方 staging")
	var pop0: int = focus.population
	var wealth0: int = focus.wealth
	var g0: Dictionary = atk.garrison.duplicate()
	for i in range(5):
		war.advance_day(ws)
	_runner.assert_equal(focus.owner_state_id, "player", "真实登记期间不被账本易手")
	_runner.assert_equal(float((war.wars.values()[0] as Dictionary)["progress"]), 0.0,
			"真实登记期间账本零推进（防双算）")
	_runner.assert_equal(focus.population, pop0, "真实登记期间不扣目标城人口")
	_runner.assert_equal(focus.wealth, wealth0, "真实登记期间不扣目标城财富")
	_runner.assert_equal(atk.garrison, g0, "真实登记期间不扣攻方兵力（阵亡归 sink）")
	_runner.assert_true(requests.size() >= 2, "超时无收场会重发请求（不静默丢城）")
	# 守方守住：账本只收场，不写归属/不广播 territory_captured
	var captured: Array = []
	var on_cap := func(sid: String, from: String, to: String) -> void:
		captured.append([sid, from, to])
	EventBus.territory_captured.connect(on_cap)
	war.on_focus_defense_resolved("settlement_city_091", "atk", "defended")
	_runner.assert_equal(war.active_war_count(), 0, "defended 收场")
	_runner.assert_equal(int(war.stats["defended"]), 1, "defended 计数")
	_runner.assert_equal(focus.owner_state_id, "player", "守住 → 归属不变")
	_runner.assert_equal(captured, [], "账本不重复广播易手")
	EventBus.territory_captured.disconnect(on_cap)
	EventBus.focus_defense_requested.disconnect(on_req)
	# 攻方破城：sink 已写 owner，账本收场不得二次写/二次广播
	var atk2 := _city("settlement_city_092", "atk", Vector2(9100, 9100), 40, 400)
	var focus2 := _city("settlement_city_093", "player", Vector2(9112, 9100), 6, 300,
			CityState.SimTier.FOCUS)
	var ws2 := _ws([atk2, focus2], ["atk", "player"])
	var war2: WorldWarLedger = ScriptWar.new()
	war2.set_player_present("settlement_city_093")
	war2.advance_day(ws2)
	focus2.owner_state_id = "atk"
	focus2.garrison = {"stm_spear_001": 0}
	var captured2: Array = []
	var on_cap2 := func(sid: String, from: String, to: String) -> void:
		captured2.append([sid, from, to])
	EventBus.territory_captured.connect(on_cap2)
	war2.on_focus_defense_resolved("settlement_city_093", "atk", "captured")
	_runner.assert_equal(war2.active_war_count(), 0, "captured 收场")
	_runner.assert_equal(int(war2.stats["captured"]), 1, "captured 计数")
	_runner.assert_equal(focus2.owner_state_id, "atk", "归属保持 sink 已写结果")
	_runner.assert_equal(captured2, [], "账本不重复广播易手（sink 已发）")
	EventBus.territory_captured.disconnect(on_cap2)
	_free_ws([ws, ws2])


## 玩家离屏 FOCUS：账本按 normal 日推进，可被 AI 攻占（玩家不在该图退化为账本）；
## 战斗中玩家回到该城 → 下一日就地升级真实守城（不重宣）；deferred 后离场恢复账面。
func _test_focus_ledger_degrade() -> void:
	var atk := _city("settlement_city_094", "atk", Vector2(9200, 9200), 40, 400)
	var focus := _city("settlement_city_095", "player", Vector2(9212, 9200), 2, 100,
			CityState.SimTier.FOCUS)
	var ws := _ws([atk, focus], ["atk", "player"])
	var war: WorldWarLedger = ScriptWar.new()
	war.advance_day(ws)  # 玩家不在场：FOCUS 按账面宣战
	_runner.assert_equal(war.active_war_count(), 1, "玩家离屏 FOCUS 可被账面宣战")
	_runner.assert_equal(str((war.wars.values()[0] as Dictionary)["status"]), "active",
			"离屏 = 账面推进模式")
	var days := 1
	while focus.owner_state_id == "player" and days < 200:
		war.advance_day(ws)
		days += 1
	_runner.assert_equal(focus.owner_state_id, "atk", "玩家不在该图 → 账本结算可易手")
	_free_ws([ws])
	# 玩家回到目标城：账面战争就地升级（不重宣），登记转 real 并发请求
	var atk2 := _city("settlement_city_096", "atk", Vector2(9300, 9300), 40, 400)
	var focus2 := _city("settlement_city_097", "player", Vector2(9312, 9300), 2, 100,
			CityState.SimTier.FOCUS)
	var ws2 := _ws([atk2, focus2], ["atk", "player"])
	var war2: WorldWarLedger = ScriptWar.new()
	war2.advance_day(ws2)
	var started := int(war2.stats["started"])
	var requested: Array = []
	var on_req := func(sid: String, _a: String, _d: String, _s: Array) -> void:
		requested.append(sid)
	EventBus.focus_defense_requested.connect(on_req)
	war2.set_player_present("settlement_city_097")
	war2.advance_day(ws2)
	_runner.assert_equal(int(war2.stats["started"]), started, "升级不重宣战争")
	_runner.assert_equal(str((war2.wars.values()[0] as Dictionary)["status"]), "real",
			"玩家回城 → 转真实守城")
	_runner.assert_equal(requested, ["settlement_city_097"], "升级发守城请求")
	# 服务开战失败回 deferred → 降回账面；玩家离场后账面推进
	war2.on_focus_defense_resolved("settlement_city_097", "atk", "deferred")
	_runner.assert_equal(str((war2.wars.values()[0] as Dictionary)["status"]), "active",
			"deferred 降回账面")
	war2.set_player_present("")
	war2.advance_day(ws2)
	_runner.assert_true(float((war2.wars.values()[0] as Dictionary)["progress"]) > 0.0,
			"离场后账面恢复推进")
	EventBus.focus_defense_requested.disconnect(on_req)
	_free_ws([ws2])


## 确定性：同 seed 同构世界两次推进，逐城归属/garrison + 战争账 + 计数全一致
func _test_determinism() -> void:
	var build := func() -> Array:
		var cities: Array = [
			_city("settlement_city_080", "atk", Vector2(8000, 8000), 30, 300),
			_city("settlement_city_081", "atk", Vector2(8006, 8004), 12, 200),
			_city("settlement_city_082", "def", Vector2(8012, 8000), 6, 62),
			_city("settlement_city_083", "def", Vector2(8018, 8002), 8, 80),
			_city("settlement_city_084", "def", Vector2(8030, 8000), 10, 150),
		]
		var ws := _ws(cities, ["atk", "def"])
		var war: WorldWarLedger = ScriptWar.new()
		return [ws, war]
	var ga: Array = build.call()
	var gb: Array = build.call()
	for i in range(150):
		(ga[1] as WorldWarLedger).advance_day(ga[0])
		(gb[1] as WorldWarLedger).advance_day(gb[0])
	var wa := ga[1] as WorldWarLedger
	var wb := gb[1] as WorldWarLedger
	_runner.assert_equal(int(wa.stats["captured"]), int(wb.stats["captured"]), "易手计数一致")
	_runner.assert_equal(int(wa.stats["started"]), int(wb.stats["started"]), "开战计数一致")
	_runner.assert_true(int(wa.stats["captured"]) >= 1, "轨迹含易手（非平凡可比）")
	var mismatch := 0
	for sid in (ga[0] as Node).cities:
		var ca: CityState = (ga[0] as Node).cities[sid]
		var cb: CityState = (gb[0] as Node).cities[sid]
		if ca.owner_state_id != cb.owner_state_id or ca.garrison != cb.garrison \
				or ca.population != cb.population or ca.wealth != cb.wealth:
			mismatch += 1
	_runner.assert_equal(mismatch, 0, "同 seed 逐城轨迹一致")
	_runner.assert_equal(wa.wars, wb.wars, "战争账一致")
	_runner.assert_equal(wa._truce_until, wb._truce_until, "休战表一致（hash 抖动确定性）")
	_free_ws([ga[0], gb[0]])


## 千日真源集成（W3/W4 验收门测试化）：193 政权 1036 城纯账本跑 1000 日——
## 城数不变、无悬空 owner、政权数递减 ≥10%、出生 FOCUS 城不被染指、无异常
func _test_real_world_1000d() -> void:
	var t0 := Time.get_ticks_msec()
	var contract: Dictionary = ScriptInit.build_initial_contract(RUN_SEED)
	var ws := ScriptWS.new()
	ws.run_seed = RUN_SEED
	ws.cities = contract["cities"]
	ws.factions = contract["factions"]
	var factions_before := ws.factions.size()
	_runner.assert_equal(ws.cities.size(), N_CITIES, "真源装载城数")
	_runner.assert_equal(factions_before, N_STATES, "真源装载政权数")
	var spawn := _find_spawn(ws)
	var spawn_owner := ""
	if not spawn.is_empty():
		spawn_owner = (ws.cities[spawn] as CityState).owner_state_id
	var war: WorldWarLedger = ScriptWar.new()
	# 玩家整局在出生城：FOCUS 目标只登记真实守城，不参与账面推进
	war.set_player_present(spawn)
	for i in range(1000):
		war.advance_day(ws)
	# 不变量：城数不变、无悬空 owner、FOCUS 城不被易手
	var dangling := 0
	var focus_captured := 0
	for sid in ws.cities:
		var c := ws.cities[sid] as CityState
		if not c.owner_state_id.is_empty() and not ws.factions.has(c.owner_state_id):
			dangling += 1
		if not spawn.is_empty() and sid == spawn and c.owner_state_id != spawn_owner:
			focus_captured += 1
	_runner.assert_equal(dangling, 0, "无悬空 owner（城归属均可解析到在册政权）")
	_runner.assert_equal(ws.cities.size(), N_CITIES, "千日城数不变（占领≠吞并）")
	_runner.assert_equal(focus_captured, 0, "出生 FOCUS 城不被账面战争易手")
	var factions_after := ws.factions.size()
	_runner.assert_true(factions_after <= factions_before * 90 / 100,
			"政权数递减 ≥10%%（%d → %d）" % [factions_before, factions_after])
	print("[world_war] 千日: 政权 %d → %d（-%d），城 %d，战争 %d 场/易手 %d/放弃 %d/灭国 %d，耗时 %d ms" % [
		factions_before, factions_after, factions_before - factions_after, ws.cities.size(),
		int(war.stats["started"]), int(war.stats["captured"]),
		int(war.stats["abandoned"]), int(war.stats["eliminated"]),
		Time.get_ticks_msec() - t0])
	_free_ws([ws])


## 出生聚落 id（FOCUS 档即出生城；契约构建器免疫扰动标记）
func _find_spawn(ws) -> String:
	for sid in ws.cities:
		if (ws.cities[sid] as CityState).sim_tier == CityState.SimTier.FOCUS:
			return str(sid)
	return ""
