class_name WorldWarLedger extends RefCounted
## 战争账本 —— AI 政权开战判定链（W7）+ 离屏账面对推拉锯（W8）。
## 完整版蓝图 §3.4 离屏战争 / 12-游戏AI系统.md §2.4 W7/W8（WorldBox 逆向批次，
## 已裁决采纳）；扩张语义见 10-扩张系统.md §二/§五（碎 → 合）。
##
## ── 定位与边界 ──
##   账面对推层：AI 对 AI 的战争按日推进（战力/损耗/进度/易手），玩家在场的
##   战场是真实战斗（BattleInstance 全套，C2 线）——本层不做出征/玩家战斗，
##   玩家 FOCUS 焦点城（玩家在场）不进账面火力；玩家离屏 LEDGER 城可被 AI 攻击
##   （战争对称），但玩家政权不由账本代为宣战。
##   占领≠吞并：只改 tile/城归属（owner_state_id），不做附庸/民心/第三方归属链；
##   无反扑计时器、无控制度渐进（蓝图 §七砍除表）；无外交——记仇用确定性
##   hash 休战表示，不引入关系系统。
##
## ── runtime 账（不进存档）──
##   wars/休战表/邻接缓存全部运行时状态，不新增 WorldState 存档域；
##   读档或新开局后战争重置（世界账面城数据仍在，战争从零重新酝酿）。
##   桥节点（WorldLedgerSetup.Bridge）监听 game_loaded/new_run_started 调 reset()。
##
## ── W7 开战判定（三重闸 + 目标选择，日脉冲驱动）──
##   ①实力门槛：攻方接壤城战力 > 目标城战力 × GATE_COEFF（战力 = garrison 总和
##     × 人口/财富修正，见 world_war_ledger_combat.gd）；
##   ②够得着：目标必须在预计算邻接表内（每城 K 近邻对称边表，一次性 O(n²)
##     建表后每日只走边——1036 城无每日 O(n²)）；
##   ③内政余量：攻方政权人口/财富达阈值才开战（不能打到破产）。
##   目标选择 = 打得过 + 够得着 + 记仇冷却内全体过滤后取最近（anchor 距离，
##   同距取 settlement_id 序——确定性无随机）。
##
## ── W8 离屏拉锯（战争按日推进）──
##   攻方战力 = 目标城邻接中攻方城（FOCUS 除外）garrison 总和 × 修正；
##   守方战力 = 目标城 garrison × 修正。progress 日推进 = PROGRESS_RATE ×
##   (攻−守)/(攻+守)——守方更强时回拉。兰切斯特线性律损耗：双方按对方兵力
##   等比例扣账面 garrison（不低于 0）、目标城人口/财富少量损耗、攻方接壤城
##   少量军费。progress ≥ 1.0 = 攻方占领（owner 改攻方、garrison 归零由
##   WorldLedger 自然补员、tile 归属写回战略图、发 territory_captured）；
##   ≤ −1.0 或攻方接壤兵力耗尽 = 攻方放弃。守方最后一城失守 = 政权除名
##   （factions 移除，涉其战争就地终结）——政权数递减由此涌现（玩家政权
##   保留 id 豁免除名：个体/成政权语义归 M5 出身线，不归战争域）。
##
## ── FOCUS 城真实守城（本账本只做判定与登记，战斗归 world/combat）──
##   目标 = 玩家所有 FOCUS 城 ∧ player_present_settlement_id = 目标城时，战争
##   status 置 "real" 并发 focus_defense_requested：不再走账面日推进/损耗（防
##   与实体战斗双算同一场），由 world FocusDefenseService 在当前场景开真实守城战。
##   收场经 focus_defense_resolved 回流：captured（sink 已写归属，账本只收场）/
##   defended（守方守住，账本收场）/ deferred·aborted（未开战/中途取消 → 清 real
##   登记：玩家仍在该城则次日重试；已离图则按账面推进，即离屏退化为账本结算）。真实登记超过
##   REAL_WAR_TIMEOUT_DAYS 无收场：玩家仍在城重发请求（不静默丢城），已离开降回
##   账面推进。玩家不在目标城：FOCUS 城与 LEDGER 城同样按账面推进（战争对称）。
##
## ── 确定性 ──
##   同 run_seed 同轨迹：零 randi、遍历一律排序键、休战天数用
##   hash(pair+日序+seed) 抖动（Godot String hash 跨进程稳定）。
##
## ── 每日次序（advance_day 内固定）──
##   拉锯推进（含易手/放弃/灭国清算）→ 开战判定（新战争次日开打）。
##   生产接线：WorldLedgerSetup.Bridge 同一 world_day_advanced 脉冲先推
##   WorldLedger（补员/成长）再推本账本——守军补员先于当日战争结算。

## 实力门槛系数：攻方战力须 > 守方战力 × 本系数（1.2 = 两成优势才动手）
const GATE_COEFF := 1.2

## 进度日推进满速率：攻守分差占合力比例 × 本系数（守方归零时 = 满速率）
const PROGRESS_RATE := 0.15

## 兰切斯特线性律损耗系数：各日损失 = 对方兵力 × 本系数（取整）
const ATTRITION_COEFF := 0.12

## 休战（记仇冷却）：战争结束起算 BASE 天 + hash 抖动 JITTER 天。
## 同政权对（不分攻守方向）休战期内互不开战——无外交系统，记仇即休战
const TRUCE_DAYS_BASE := 240
const TRUCE_DAYS_JITTER := 180

## 单政权同时作为攻方的战争上限（多线作战有度；守方不受限）
const MAX_WARS_PER_ATTACKER := 2

## 开战内政余量闸（攻方政权聚合口径）：人口/财富任一不达阈值不开战
const MIN_FACTION_POP := 120
const MIN_FACTION_WEALTH := 180

## 战时日常损耗（少量，蓝图 §3.3 惩罚来自模拟本身）：目标城人口 -1/日
## （下限 1——归零即死城，WorldLedger 无再生路径）、目标城财富 -3/日、
## 攻方每接壤城军费 -2/日（下限 0）
const TARGET_POP_LOSS_DAY := 1
const TARGET_WEALTH_LOSS_DAY := 3
const STAGING_WEALTH_LOSS_DAY := 2

## 玩家政权保留 id（与 WorldState.PLAYER_FACTION_ID / world_map api
## PLAYER_OWNER_ID 同源多字面量；core 内不跨文件取 autoload 常量的既有约定）
const PLAYER_FACTION_ID := "player"

# ─────────────────────────────── 运行时账 ────────────────────────────────

## 进行中的战争：{pair_key: war}。war = {pair_key, attacker, defender,
## target_city(聚落 id), start_day, progress(float), status}（status 恒
## "active"——终局战争移出本表，历史经 stats 计数）。runtime 不进存档。
var wars: Dictionary = {}

## 计数账（观测/测试/千日报告）：started/captured/defended/abandoned/eliminated
var stats: Dictionary = {"started": 0, "captured": 0, "defended": 0, "abandoned": 0, "eliminated": 0}

## 玩家当前所在聚落（world 侧 map_loaded 经 Bridge.set_player_present 写入；
## 空 = 不在任何聚落/不确定）。真实守城判定与玩家离屏降级的唯一依据，runtime 不存档。
var player_present_settlement_id: String = ""

## 内部日序号（advance_day 次数；休战/开战日序基准。runtime，读档归零）
var day: int = 0

## 本局种子（advance_day 每日自 ws.run_seed 写入，供休战抖动取用）
var _run_seed_last: int = 0

## 休战表：{truce_key: 休战截止日（含）}。truce_key = 两政权 id 排序拼接。
var _truce_until: Dictionary = {}

## 邻接缓存：{settlement_id: Array[String]}（对称边表）+ 建表时城数。
## 城数变化（复种点入场）时惰性重建——1036 城一次性建表后每日只走边。
var _adj: Dictionary = {}
var _adj_city_count: int = -1

## 归属染色入口注入（(tile_key, owner_id) -> void）。无效时沿 host 祖先链
## 鸭子反查 _strategic_map → world_map api.set_tile_owner（同
## BattleOutcomeSink 口径）；测试注入 fake，不依赖场景树。
var tile_owner_setter: Callable = Callable()

## 鸭子反查起点（装配桥节点；测试可不设，注入 setter 即可）
var host: Node = null


## 清空战争账（读档/新开局：战争从零重新酝酿，城账面不动）
func reset() -> void:
	wars.clear()
	_truce_until.clear()
	stats = {"started": 0, "captured": 0, "defended": 0, "abandoned": 0, "eliminated": 0}
	day = 0


## 玩家位置下行注入（world FocusDefenseService.map_loaded → Bridge 转发）。
## 空串 = 不在任何聚落场景（战场/资源图/未装配），真实守城不触发。
func set_player_present(settlement_id: String) -> void:
	player_present_settlement_id = settlement_id


## 推进一个游戏日（生产入口：WorldLedgerSetup.Bridge 日脉冲调用；测试直驱）。
## ws 形参无类型注解：world_state.gd 未声明 class_name。
func advance_day(ws) -> void:
	day += 1
	_run_seed_last = int(ws.run_seed)
	var cities: Dictionary = ws.cities
	var factions: Dictionary = ws.factions
	_ensure_adjacency(cities)
	_progress_wars(cities, factions)
	_declare_wars(cities, factions)


## 进行中战争数（观测/断言用）
func active_war_count() -> int:
	return wars.size()


# ─────────────────────────────── W8 离屏拉锯 ──────────────────────────────

## 逐战争推进一日（键排序遍历——确定性）。快照迭代：本轮内易手/灭国可能
## 就地终结他场战争，快照键失主即已被清算，跳过。
func _progress_wars(cities: Dictionary, factions: Dictionary) -> void:
	var keys := wars.keys()
	keys.sort()
	for pair_key in keys:
		if not wars.has(pair_key):
			continue
		var war: Dictionary = wars[pair_key]
		var target: CityState = cities.get(war["target_city"])
		if target == null or not factions.has(war["attacker"]) \
				or not factions.has(war["defender"]):
			wars.erase(pair_key)
			continue
		# 真实守城登记：不参与账面日推进（防双算）。玩家离开目标图 → 降回账面；
		# 玩家仍在场但收场信号缺席（服务未装配/场景异常）→ 重发请求，不静默丢城。
		if str(war.get("status", WorldWarLedgerFocus.STATUS_LEDGER)) == WorldWarLedgerFocus.STATUS_REAL:
			if not WorldWarLedgerFocus.player_present(target, player_present_settlement_id):
				war["status"] = WorldWarLedgerFocus.STATUS_LEDGER
				war["progress"] = 0.0
			elif WorldWarLedgerFocus.real_timeout(war, day):
				war["real_since_day"] = day
				EventBus.focus_defense_requested.emit(str(target.settlement_id),
						str(war["attacker"]), str(war["defender"]),
						war.get("staging_ids", []))
				continue
			else:
				continue
		# 玩家回到目标 FOCUS 城：账面战争就地升级为真实守城战（不重宣、不重置日序）
		elif WorldWarLedgerFocus.player_present(target, player_present_settlement_id):
			_promote_to_real(cities, war, target)
			continue
		var staging := _staging_cities(cities, target, str(war["attacker"]))
		var att := WorldWarLedgerCombat.side_strength(staging)
		var def := WorldWarLedgerCombat.side_strength([target])
		# 兰切斯特线性律损耗：双方按对方兵力扣账面（不低于 0）
		WorldWarLedgerCombat.deduct_garrison_across(
				staging, roundi(ATTRITION_COEFF * float(int(def["units"]))))
		WorldWarLedgerCombat.deduct_garrison_across(
				[target], roundi(ATTRITION_COEFF * float(int(att["units"]))))
		# 战时民生损耗：目标城（战场）人口/财富 + 攻方接壤城军费
		target.population = maxi(1, target.population - TARGET_POP_LOSS_DAY)
		target.wealth = maxi(0, target.wealth - TARGET_WEALTH_LOSS_DAY)
		for c in staging:
			(c as CityState).wealth = maxi(0, (c as CityState).wealth - STAGING_WEALTH_LOSS_DAY)
		# 攻方接壤兵力耗尽 = 无力再战，按放弃收场（防双方归零僵局）
		if int(att["units"]) <= 0:
			_end_war(war, "abandoned")
			stats["abandoned"] += 1
			continue
		# progress 向攻方推进或守方回拉（分差占合力比例 × 满速率）
		var total := float(att["score"]) + float(def["score"])
		var delta := (float(att["score"]) - float(def["score"])) / maxf(total, 1.0)
		var progress := float(war["progress"]) + PROGRESS_RATE * delta
		war["progress"] = progress
		if progress >= 1.0:
			_capture(cities, factions, war, target)
		elif progress <= -1.0:
			_end_war(war, "abandoned")
			stats["abandoned"] += 1


## 账面战争升级为真实守城：登记 status/real_since_day/staging_ids 并发请求。
## 账本不直接开战（world 组合根负责场景布阵）；请求失败会经
## focus_defense_resolved("deferred") 回流，账本次日恢复账面推进。
func _promote_to_real(cities: Dictionary, war: Dictionary, target: CityState) -> void:
	var staging := _staging_cities(cities, target, str(war["attacker"]))
	var ids := WorldWarLedgerFocus.staging_ids_of(staging)
	war["status"] = WorldWarLedgerFocus.STATUS_REAL
	war["real_since_day"] = day
	war["staging_ids"] = ids
	war["progress"] = 0.0
	EventBus.focus_defense_requested.emit(str(target.settlement_id),
			str(war["attacker"]), str(war["defender"]), ids)


## FOCUS 守城收场（world FocusDefenseService → Bridge 转发）。只收场本账本的
## 战争登记，不写归属/不扣兵力（归属由 BattleOutcomeSink 先行落地、攻方阵亡由
## sink 按 staging 扣账面——本函数重复写即双算）。
func on_focus_defense_resolved(settlement_id: String, attacker_id: String, outcome: String) -> void:
	var action := WorldWarLedgerFocus.resolve_action(outcome)
	if action == "ignore":
		return
	var keys := wars.keys()
	keys.sort()
	for pk in keys:
		if not wars.has(pk):
			continue
		var war: Dictionary = wars[pk]
		if str(war["target_city"]) != settlement_id or str(war["attacker"]) != attacker_id:
			continue
		if action == "degrade":
			if str(war.get("status", "")) == WorldWarLedgerFocus.STATUS_REAL:
				war["status"] = WorldWarLedgerFocus.STATUS_LEDGER
				war["progress"] = 0.0
			return
		var captured := action == "end_captured"
		_end_war(war, "captured" if captured else "defended")
		stats["captured" if captured else "defended"] += 1
		return


## 攻方占领：打赢即易手（蓝图 §3.2）——owner 改攻方、garrison 归零（WorldLedger
## 自然补员）、tile 归属写回战略图（注入/鸭子反查，反查不到只跳过染色——
## 账面已易手）、发 territory_captured；随后守方灭国清算（最后一城失守即除名）。
func _capture(cities: Dictionary, factions: Dictionary, war: Dictionary,
		target: CityState) -> void:
	var from_faction := str(target.owner_state_id)
	var to_faction := str(war["attacker"])
	target.owner_state_id = to_faction
	target.garrison = {}
	var setter := _resolve_tile_owner_setter()
	if setter.is_valid():
		setter.call(str(target.tile_key), to_faction)
	EventBus.territory_captured.emit(str(target.settlement_id), from_faction, to_faction)
	_end_war(war, "captured")
	stats["captured"] += 1
	# 灭国清算：守方最后一城失守 = 政权除名（政权数递减的微观来源；玩家
	# 保留 id 豁免——玩家政权壳归 M5 出身线管辖），涉其战争就地终结
	# （亡国不复存在交战语义）
	if from_faction == PLAYER_FACTION_ID:
		return
	var remaining := 0
	for sid in cities:
		if (cities[sid] as CityState).owner_state_id == from_faction:
			remaining += 1
	if remaining == 0 and factions.has(from_faction):
		factions.erase(from_faction)
		stats["eliminated"] += 1
		var keys := wars.keys()
		keys.sort()
		for pk in keys:
			if not wars.has(pk):
				continue
			var other: Dictionary = wars[pk]
			if other["attacker"] == from_faction or other["defender"] == from_faction:
				_end_war(other, "void")  # 一方灭国，交战语义不复存在


## 战争收场：移出进行表 + 广播 war_ended（outcome 见 EventBus 目录）+
## 设记仇休战（同政权对、不分攻守方向）
func _end_war(war: Dictionary, outcome: String) -> void:
	var pair_key := str(war["pair_key"])
	wars.erase(pair_key)
	EventBus.war_ended.emit(pair_key, str(war["target_city"]), str(war["attacker"]),
			str(war["defender"]), outcome)
	var tkey := truce_key(str(war["attacker"]), str(war["defender"]))
	_truce_until[tkey] = day + truce_days(tkey, day, _run_seed_last)


# ─────────────────────────────── W7 开战判定 ──────────────────────────────

## 逐政权扫描候选目标（政权 id / 城 id 全排序——确定性）。
## 每政权每日最多缔结一场新战争（且受攻方并发上限约束）；候选按 anchor
## 最近取一（同距取 settlement_id 序）。
func _declare_wars(cities: Dictionary, factions: Dictionary) -> void:
	# 单遍分桶：{owner: [sid]} + 政权人口/财富聚合（内政余量闸每日每政权一次，
	# 不在候选循环里反复全表扫描）
	var by_owner: Dictionary = {}
	var pop_by: Dictionary = {}
	var wealth_by: Dictionary = {}
	for sid in cities:
		var c := cities[sid] as CityState
		if c == null or c.sim_tier != CityState.SimTier.LEDGER:
			continue
		if not by_owner.has(c.owner_state_id):
			by_owner[c.owner_state_id] = []
			pop_by[c.owner_state_id] = 0
			wealth_by[c.owner_state_id] = 0
		(by_owner[c.owner_state_id] as Array).append(str(sid))
		pop_by[c.owner_state_id] = int(pop_by[c.owner_state_id]) + maxi(0, c.population)
		wealth_by[c.owner_state_id] = int(wealth_by[c.owner_state_id]) + maxi(0, c.wealth)
	# 进行中火力/交战对/休战对的一次性快照（避免逐候选扫 wars 表）
	var busy_targets: Dictionary = {}
	var busy_pairs: Dictionary = {}
	for pk in wars:
		var w: Dictionary = wars[pk]
		busy_targets[str(w["target_city"])] = true
		busy_pairs["%s>%s" % [str(w["attacker"]), str(w["defender"])]] = true
		busy_pairs["%s>%s" % [str(w["defender"]), str(w["attacker"])]] = true
	var fids := factions.keys()
	fids.sort()
	for fid in fids:
		var faction_id := str(fid)
		# 玩家是唯一非 AI 政权：不由账本替玩家宣战/开火（玩家出征走 C2 真实战斗）
		if faction_id == PLAYER_FACTION_ID:
			continue
		if _attacker_war_count(faction_id) >= MAX_WARS_PER_ATTACKER:
			continue
		# ③内政余量：政权人口/财富达阈值（不能打到破产；0 城政权无桶自然跳过）
		if int(pop_by.get(faction_id, 0)) < MIN_FACTION_POP \
				or int(wealth_by.get(faction_id, 0)) < MIN_FACTION_WEALTH:
			continue
		var best_sid := ""
		var best_d := 0.0
		var home_ids: Array = (by_owner.get(faction_id, []) as Array)
		home_ids.sort()
		for sid in home_ids:
			var home := cities[sid] as CityState
			for tid in (_adj.get(sid, []) as Array):
				var t := cities.get(tid) as CityState
				if t == null:
					continue
				# 目标资格：LEDGER 城恒可攻；玩家所有 FOCUS 城可攻（玩家在场则
				# 升级真实守城、离屏则账面推进）；非玩家 FOCUS 城不进账面火力
				if not WorldWarLedgerFocus.target_eligible(t):
					continue
				var defender_id := str(t.owner_state_id)
				if defender_id == faction_id or defender_id.is_empty():
					continue
				if not factions.has(defender_id):
					continue
				if busy_targets.has(str(tid)) \
						or busy_pairs.has("%s>%s" % [faction_id, defender_id]):
					continue
				var until := int(_truce_until.get(truce_key(faction_id, defender_id), -1))
				if day <= until:
					continue
				# ①实力门槛：攻方接壤战力 > 目标城战力 × 系数
				var staging := _staging_cities(cities, t, faction_id)
				if staging.is_empty():
					continue
				var att := WorldWarLedgerCombat.side_strength(staging)
				var def := WorldWarLedgerCombat.side_strength([t])
				if float(att["score"]) <= float(def["score"]) * GATE_COEFF:
					continue
				# 目标选择：打得过 + 够得着 + 冷却外 → 取最近（同距取 id 序）
				var d := home.anchor.distance_squared_to(t.anchor)
				if best_sid.is_empty() or d < best_d \
						or (d == best_d and str(tid) < best_sid):
					best_sid = str(tid)
					best_d = d
		if best_sid.is_empty():
			continue
		var target: CityState = cities[best_sid]
		var pair := "%s>%s" % [faction_id, str(target.owner_state_id)]
		var real := WorldWarLedgerFocus.player_present(target, player_present_settlement_id)
		var staging_ids: Array = []
		if real:
			staging_ids = WorldWarLedgerFocus.staging_ids_of(
					_staging_cities(cities, target, faction_id))
		wars[pair] = {
			"pair_key": pair,
			"attacker": faction_id,
			"defender": str(target.owner_state_id),
			"target_city": best_sid,
			"start_day": day,
			"progress": 0.0,
			"status": WorldWarLedgerFocus.STATUS_REAL if real else WorldWarLedgerFocus.STATUS_LEDGER,
			"real_since_day": day,
			"staging_ids": staging_ids,
		}
		# 战略图战争情报（M3）消费端经 EventBus 知情「哪里在打」（war_marker_layer 等）
		EventBus.war_started.emit(pair, best_sid, faction_id, str(target.owner_state_id))
		# 玩家在场 FOCUS 城：同日请 world 在当前场景开真实守城战（不等次日）
		if real:
			EventBus.focus_defense_requested.emit(best_sid, faction_id,
					str(target.owner_state_id), staging_ids)
		stats["started"] += 1


# ─────────────────────────────── 判定助手 ────────────────────────────────

## 目标城邻接中攻方一侧的接壤城（FOCUS 除外——玩家在场之城不入账面战力）
func _staging_cities(cities: Dictionary, target: CityState, attacker_id: String) -> Array:
	var out: Array = []
	for tid in (_adj.get(target.settlement_id, []) as Array):
		var c := cities.get(tid) as CityState
		if c != null and c.owner_state_id == attacker_id \
				and c.sim_tier == CityState.SimTier.LEDGER:
			out.append(c)
	# 排序保证损耗摊派遍历序确定（邻接表已升序，此处兜底）
	out.sort_custom(func(a, b) -> bool:
		return (a as CityState).settlement_id < (b as CityState).settlement_id)
	return out


## 政权当前作为攻方的进行中战争数
func _attacker_war_count(faction_id: String) -> int:
	var n := 0
	for pk in wars:
		if str((wars[pk] as Dictionary)["attacker"]) == faction_id:
			n += 1
	return n


## 休战键（无向政权对：字典序拼接）
static func truce_key(a: String, b: String) -> String:
	return "%s|%s" % [a, b] if a < b else "%s|%s" % [b, a]


## 休战天数 = BASE + hash 抖动（确定性 hash——Godot String hash 跨进程稳定；
## 与本局种子/收场日挂钩，同 seed 同轨迹。位掩码去符号位防负哈希）
static func truce_days(tkey: String, end_day: int, run_seed: int) -> int:
	var h := hash("%s#%d#%d" % [tkey, end_day, run_seed])
	return TRUCE_DAYS_BASE + (h & 0x7FFFFFFF) % TRUCE_DAYS_JITTER


# ─────────────────────────────── 环境与注入 ────────────────────────────────

## 邻接惰性构建：城数变化（首次/复种点入场）才重建——每日只走边
func _ensure_adjacency(cities: Dictionary) -> void:
	if _adj_city_count == cities.size():
		return
	_adj = WorldWarLedgerCombat.build_adjacency(cities)
	_adj_city_count = cities.size()


## 归属染色入口解析（注入优先；鸭子反查沿 host 祖先链找 _strategic_map →
## Content/Api.set_tile_owner——同 BattleOutcomeSink 口径。反查不到返回空
## Callable：账面已易手，染色等战略图下次 refresh 读真值，不阻塞战争结算）
func _resolve_tile_owner_setter() -> Callable:
	if tile_owner_setter.is_valid():
		return tile_owner_setter
	var node := host
	while node != null:
		if "_strategic_map" in node:
			var sm: Node = node.get("_strategic_map")
			if sm != null:
				var content: Node = sm.get_node_or_null("Content")
				var api: Node = content.get_node_or_null("Api") if content != null else null
				if api != null and api.has_method("set_tile_owner"):
					return Callable(api, "set_tile_owner")
			return Callable()
		node = node.get_parent()
	return Callable()
