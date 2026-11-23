class_name WorldWarLedgerFocus extends RefCounted
## 战争账本·FOCUS 真实守城子域（纯算法，零状态零随机）。
##
## 定位：把「AI 对玩家在场 FOCUS 城宣战」从账面战争升级为场景真实战斗的判定规则
## 集中在本文件，WorldWarLedger 只负责状态机与广播。规则本身不碰任何节点/场景：
##   - 目标资格：LEDGER 城恒可攻；FOCUS 城只有玩家所有时可攻（非玩家 FOCUS 不进
##     账面火力，避免玩家不在的 AI 城被误判为「玩家在场」）；
##   - 真实化条件：目标 = 玩家所有 FOCUS 城 ∧ 攻方登记的玩家在场聚落 = 目标城；
##   - 兵力投影：接壤攻方城 garrison 合并，按可注入上限确定性裁剪（同城账本结算
##     口径，攻方阵亡由 BattleOutcomeSink 从 staging 城扣回，避免与账本双算）；
##   - 超时降级：真实战争登记超过 REAL_WAR_TIMEOUT_DAYS 未收到收场（服务未装配/
##     场景异常），账本把战争降回账面推进——玩家不在该图时退化为账本结算。
##
## 与 WorldWarLedger 的分工：本文件只回答「怎么判 / 怎么裁 / 怎么收」，
## 战争字典的写入、EventBus 广播、休战/灭国清算全部留在账本主文件。

## 玩家政权保留 id（WorldState.PLAYER_FACTION_ID / world_map PLAYER_OWNER_ID 同源
## 多字面量；core 内不跨文件取 autoload 常量是既有约定）
const PLAYER_FACTION_ID := "player"

## 战争登记状态：active = 账面日推进（旧口径）；real = 等待/进行真实守城战
const STATUS_LEDGER := "active"
const STATUS_REAL := "real"

## 真实战争超时（账本日）：超过此天数仍无 focus_defense_resolved，降回账面推进。
## 口径：一场守城战斗通常远短于一日（游戏日 = 600 秒现实），留 3 日兜底服务缺席/
## 场景异常/玩家长时间离图，防战争登记永久卡死。
const REAL_WAR_TIMEOUT_DAYS := 3


## 是否焦点城（模拟分档语义；使用无类型注解的鸭子读，避免 core 内类型环）
static func is_focus(city) -> bool:
	return city != null and int(city.sim_tier) == CityState.SimTier.FOCUS


## 是否玩家所有的焦点城——只有这一种 FOCUS 参与「真实守城 / 玩家离屏账本」语义
static func is_player_focus(city) -> bool:
	return is_focus(city) and str(city.owner_state_id) == PLAYER_FACTION_ID


## 玩家是否正处在目标 FOCUS 城（present_settlement_id 由 world 侧 map_loaded 维护）
static func player_present(city, present_settlement_id: String) -> bool:
	return is_player_focus(city) \
			and not present_settlement_id.is_empty() \
			and str(city.settlement_id) == present_settlement_id


## 目标城可攻略资格：LEDGER 城恒可；FOCUS 城只有玩家所有时可（非玩家 FOCUS 豁免）
static func target_eligible(city) -> bool:
	if city == null:
		return false
	if int(city.sim_tier) == CityState.SimTier.LEDGER:
		return true
	return is_player_focus(city)


## 接壤攻方城 id 列表（升序；与账本 _staging_cities 同口径：LEDGER 城 + 攻方所有）
static func staging_ids_of(staging: Array) -> Array:
	var out: Array = []
	for c in staging:
		if c != null:
			out.append(str(c.settlement_id))
	out.sort()
	return out


## 攻方兵力投影：合并 staging 城 garrison，按 cap 确定性裁剪（cap <= 0 = 不裁）。
## 裁剪按兵种 id 升序轮转扣减——小兵种不会被一次性砍光，同输入同输出。
static func compose_attack_force(cities: Dictionary, staging_ids: Array, cap: int) -> Dictionary:
	var merged: Dictionary = {}
	var ids: Array = staging_ids.duplicate()
	ids.sort()
	for sid in ids:
		var c: Variant = cities.get(str(sid))
		if c == null:
			continue
		var garrison: Dictionary = c.garrison
		for pid in garrison:
			var n: int = maxi(0, int(garrison[pid]))
			if n <= 0:
				continue
			merged[pid] = int(merged.get(pid, 0)) + n
	if cap <= 0:
		return merged
	var total: int = 0
	for pid in merged:
		total += int(merged[pid])
	if total <= cap:
		return merged
	var keys: Array = merged.keys()
	keys.sort()
	var cursor: int = 0
	while total > cap:
		var key: Variant = keys[cursor % keys.size()]
		cursor += 1
		if int(merged[key]) <= 0:
			continue
		merged[key] = int(merged[key]) - 1
		total -= 1
	return merged


## 真实战争是否超时（无收场信号兜底）。day 为账本当前日序号。
## 超时后由账本决定：玩家仍在目标城 → 重发请求（不静默丢城）；玩家已离开 →
## 降回账面推进（玩家不在该图时退化为账本结算）。
static func real_timeout(war: Dictionary, day: int) -> bool:
	if str(war.get("status", STATUS_LEDGER)) != STATUS_REAL:
		return false
	return day - int(war.get("real_since_day", day)) >= REAL_WAR_TIMEOUT_DAYS


## 收场信号 → 账本动作。返回：
##   end_captured / end_defended = 收场该战争（归属写回由 sink 先行完成，账本不重写）
##   degrade = 未开战/中途取消，战争降回账面推进
##   ignore = 未知 outcome
static func resolve_action(outcome: String) -> String:
	match outcome:
		"captured":
			return "end_captured"
		"defended":
			return "end_defended"
		"deferred", "aborted":
			return "degrade"
		_:
			return "ignore"
