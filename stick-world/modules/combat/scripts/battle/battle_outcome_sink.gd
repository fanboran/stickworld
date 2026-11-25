class_name BattleOutcomeSink extends Node
## 战斗结算消费端 —— battle_settled → 双方账面扣减 → 胜方占领易手（征服外壳 C1）。
##
## 订阅 EventBus.battle_settled（BattleInstance._end 发射，battle_ended 之前），
## 读结算摘要与战斗账面语境（BattleContext），把战斗结果写回世界模型账面：
##   1. 守方城 garrison 按守方阵亡数等比扣减（下限 0；伤亡不看胜负——打赢也减员）；
##   1b. 攻方兵力账面来源存在（BattleContext.attacker_staging_ids 非空 = AI 守城
##      攻势）时，攻方阵亡数按 staging 城 garrison 等比扣回——AI 军队来自账面，
##      不扣就是凭空再生；玩家出征 staging 空 = 旧口径攻方不扣账面；
##   2. 守方战败（攻方胜）= 打赢即易手：city.owner_state_id ← 攻方政权 id，
##      并同步 world_map api 归属染色表（set_tile_owner 直调——归属染色管道的
##      预定接线入口，见世界模型整合档「保留（管道）」节）；
##   3. 攻方战败/平局 = 无归属变更，只扣减；
##   4. 实际易手时发 EventBus.territory_captured（叙事/情报类后续批次消费）。
##
## 边界语义（C1 范围）：
##   - 攻方军队不在 CityState.garrison 账面里（出征军队账面载体属后续批次），
##     攻方阵亡不扣账面——不编造不存在的账面；
##   - 无 context 的战斗（旧野战/演练场）= 无账面语境，静默跳过，零回归；
##   - 目标城不在 WorldState.cities（缺 CityState）= push_warning 跳过，不崩；
##   - 幂等：battle_id 去重，一场战斗只结算一次（重复 settled 广播/重放安全）。
##
## 可注入设计（测试不依赖 autoload）：cities_provider 换账面字典来源，
## tile_owner_setter 换染色入口；两者缺省走生产路径（WorldState.cities +
## GameRoot._strategic_map 反查，与 system_setup_strategic_map._region_distance
## 同款 Content/Api 鸭子反查）。本节点由 CombatApi.setup 装配挂在 CombatApi 下，
## 随 GameRoot 子树生灭——方法绑定的 EventBus 连接随释放自动断开，无跨局残留。
##
## 详见 docs/设计/完整版蓝图.md §3.2（打赢即易手）、§五质量底线（占领行）。

const ScriptBattleContext := preload("res://modules/combat/scripts/battle/battle_context.gd")
## 阵营槽位常量与 State 枚举真相源（FACTION_ATTACKER/DEFENDER、State.ATTACKER_WIN）
const ScriptBattleInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")
## 跨城 garrison 等比摊派（core 纯算法；AI 攻方 staging 阵亡扣回与离屏账本同口径）
const ScriptWarCombat := preload("res://core/entities/world_war_ledger_combat.gd")

## 玩家政权 id 保留字（与 WorldState.PLAYER_FACTION_ID / world_map api
## PLAYER_OWNER_ID 同源三字面量；core 内不跨文件取 autoload 常量的既有约定）
const PLAYER_FACTION_ID := "player"

# ─────────────────────────────── 运行时 ────────────────────────────────
## 已结算的战斗 id 表（幂等去重；一场战斗一个短字符串键，量级 = 局内战斗场次）
## 生命周期：随本节点（GameRoot 子树）生灭，读档/新开局不跨局残留。
var _settled_battles: Dictionary = {}

## 账面字典来源（无参 Callable，返回 {settlement_id: CityState}）。
## null = 生产路径读 WorldState.cities（结算时现取——start_new_run 会整体
## 换字典，装配期持引用会失效）；测试注入假字典来源。
var cities_provider: Callable = Callable()

## 归属染色入口（(tile_key: String, owner_id: String) -> void）。
## null/无效 = 生产路径结算时反查 GameRoot._strategic_map 的 world_map api。
var tile_owner_setter: Callable = Callable()


func _ready() -> void:
	# 方法绑定连接：本节点释放（随 GameRoot 子树）即自动断开，无跨局残留
	EventBus.battle_settled.connect(_on_battle_settled)


## 结算入口（EventBus.battle_settled 载荷直通；单测/工装亦可直调）。
func _on_battle_settled(battle_id: String, summary: Dictionary) -> void:
	# 幂等：一场战斗只结算一次（BattleInstance._end 防御性只发一次，
	# 这里仍按 id 去重兜底——重放/双通道广播安全）
	if _settled_battles.has(battle_id):
		return
	_settled_battles[battle_id] = true
	var ctx: ScriptBattleContext = summary.get("context", null) as ScriptBattleContext
	if ctx == null:
		# 无账面语境（旧野战/演练场）：战斗只走战斗域信号，不动世界账面
		return
	var city: Variant = _resolve_cities().get(ctx.target_settlement_id)
	if city == null:
		push_warning("[BattleOutcomeSink] 目标城不在账面（跳过结算）: %s" % ctx.target_settlement_id)
		return
	# ── 1) 守方守军按阵亡等比扣减（伤亡不看胜负：打赢也减员）──
	var casualties: Dictionary = summary.get("casualties", {})
	var defender_dead: int = int(casualties.get(ScriptBattleInstance.FACTION_DEFENDER, 0))
	if defender_dead > 0:
		_deduct_garrison(city.garrison, defender_dead)
	# ── 1b) 攻方账面无来源 = 玩家出征/旧战斗（不扣）；有 staging = AI 军队，扣回 ──
	_deduct_attacker_staging(ctx, int(casualties.get(ScriptBattleInstance.FACTION_ATTACKER, 0)))
	# ── 2) 归属变更：守方战败（攻方胜）= 打赢即易手 ──
	var result: int = int(summary.get("result", 0))
	if result != ScriptBattleInstance.State.ATTACKER_WIN:
		return  # 攻方战败/同归平局：未拿下，无归属变更
	var from_faction: String = str(city.owner_state_id)
	var to_faction: String = ctx.attacker_faction_id
	if from_faction == to_faction:
		return  # 已是该政权领地（理论不可达，防御空转）
	city.owner_state_id = to_faction
	_sync_territory_color(str(city.tile_key), to_faction)
	EventBus.territory_captured.emit(str(city.settlement_id), from_faction, to_faction)


## 攻方阵亡按 staging 城账面摊派（AI 守城攻势专用；staging 空 = 零动作）。
## 只认攻方政权名下的 staging 城（防过期/易手后的错误扣减）；跨城摊派走
## WorldWarLedgerCombat 同款 Hamilton 口径，与离屏账本损耗不叠加（真实战争
## 期间账本 skip 日损耗——防双算）。
func _deduct_attacker_staging(ctx: ScriptBattleContext, attacker_dead: int) -> void:
	if attacker_dead <= 0 or ctx.attacker_staging_ids.is_empty():
		return
	var cities := _resolve_cities()
	var staging: Array = []
	for sid in ctx.attacker_staging_ids:
		var c: Variant = cities.get(str(sid))
		if c != null and str(c.owner_state_id) == ctx.attacker_faction_id:
			staging.append(c)
	if not staging.is_empty():
		ScriptWarCombat.deduct_garrison_across(staging, attacker_dead)


# ─────────────────────────────── 注入解析 ────────────────────────────────

## 账面城字典（注入优先，缺省读 WorldState.cities 现值）
func _resolve_cities() -> Dictionary:
	if cities_provider.is_valid():
		var got: Variant = cities_provider.call()
		return got if got is Dictionary else {}
	return WorldState.cities


## 归属染色入口（注入优先，缺省沿祖先链反查组装根 → 战略图 Content/Api）。
## 反查不到（战略图未装配/测试裸树）返回空 Callable——账面已易手，染色等
## 战略图下次 refresh（装配层刷新时读 WorldState 真值），不阻塞结算。
func _resolve_tile_owner_setter() -> Callable:
	if tile_owner_setter.is_valid():
		return tile_owner_setter
	var node: Node = get_parent()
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


## 同步 tile 归属染色（空 Callable = 战略图不在场，跳过）
func _sync_territory_color(tile_key: String, owner_id: String) -> void:
	var setter := _resolve_tile_owner_setter()
	if setter.is_valid():
		setter.call(tile_key, owner_id)


# ─────────────────────────────── 纯算法 ────────────────────────────────

## 守军账面等比扣减：{profile_id: int} 按现量占比摊派 losses，各兵种下限 0，
## 总扣减 = min(losses, 现有总兵力)。取整用最大余数法（Hamilton 名额分配）：
## 先按 floor 配额保底，余数名额按配额小数降序补——总扣减恒等于应扣数、
## 不超派、编成形状近似不变；同小数并列取现量大者（确定性，零随机）。
## garrison 原地修改（0 值键保留，账面形状不坍缩）；返回实际扣减数（单测断言用）。
static func _deduct_garrison(garrison: Dictionary, losses: int) -> int:
	if losses <= 0 or garrison.is_empty():
		return 0
	var total: int = 0
	for pid in garrison:
		total += maxi(0, int(garrison[pid]))
	var actual: int = mini(losses, total)
	if actual <= 0:
		return 0
	# 第一遍：floor 配额保底（钳该兵种现量）
	var shares: Dictionary = {}
	var remainders: Dictionary = {}
	var deducted: int = 0
	for pid in garrison:
		var cur: int = maxi(0, int(garrison[pid]))
		var quota: float = float(actual) * float(cur) / float(maxi(total, 1))
		var share: int = clampi(int(floor(quota)), 0, cur)
		shares[pid] = share
		remainders[pid] = quota - float(share)
		deducted += share
	# 第二遍：余数名额按小数降序补（并列取现量大者，再按键名兜底——确定性）
	var order: Array = garrison.keys()
	order.sort_custom(func(a, b) -> bool:
		var ra: float = float(remainders[a])
		var rb: float = float(remainders[b])
		if not is_equal_approx(ra, rb):
			return ra > rb
		var ca := maxi(0, int(garrison[a]))
		var cb := maxi(0, int(garrison[b]))
		if ca != cb:
			return ca > cb
		return str(a) < str(b))
	var to_hand_out: int = actual - deducted
	for i in range(mini(to_hand_out, order.size())):
		var pid: Variant = order[i]
		shares[pid] = clampi(int(shares[pid]) + 1, 0, maxi(0, int(garrison[pid])))
	for pid in shares:
		garrison[pid] = int(garrison[pid]) - int(shares[pid])
	return actual
