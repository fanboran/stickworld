class_name BattleContext extends RefCounted
## 战斗上下文 —— 一场战斗的"攻方政权/守方政权/目标城"账面坐标（完整版蓝图 §3.2 征服循环 C1）。
##
## 战斗引擎内部只认 FACTION_ATTACKER(1)/FACTION_DEFENDER(2) 两个槽位；本类把槽位
## 映射到世界模型账面（WorldState.cities/factions 的政权 id），战斗结算时由
## BattleOutcomeSink 消费，完成守军扣减与"打赢即易手"的归属写回。
##
## 生产端：开战调用方（C2 出征入口批次接入；测试/工具直接构造）经
## BattleInstance.setup / BattleDirector.start_battle_at 的可选 context 参数注入。
## 不注入（默认 null）= 无账面语境的战斗（旧野战/演练场），结算只发战斗信号、
## 不动 WorldState 账面——旧调用路径零回归。
##
## id 口径：政权 id = WorldState.factions 键（worldgen 80 国表 id 或 "player"，
## 见 WorldState.PLAYER_FACTION_ID）；聚落/tile id 与 CityState.settlement_id /
## tile_key 同格式（world_contract_initializer 头注映射规律）。

## 攻方政权 id（FACTION_ATTACKER 槽位对应的账面政权；空串 = 无账面政权，如野怪）
var attacker_faction_id: String = ""

## 守方政权 id（FACTION_DEFENDER 槽位对应的账面政权）
var defender_faction_id: String = ""

## 目标城聚落 id（CityState.settlement_id；守方战败易手时写回其 owner_state_id）
var target_settlement_id: String = ""

## 目标城 tile 染色口径 id（CityState.tile_key；易手时同步 world_map api 归属染色表）
var target_tile_key: String = ""

## 攻方是否玩家政权（attacker_faction_id == "player" 的便捷读法；战斗横幅/叙事层用）
var is_player_attacker: bool = false

## 战形（C3 先行：field 野战 / street 巷战 / assault 攻坚；由目标城档位决定，
## 守军阵列间距与文案消费；城墙/掩体专属机制待战形批）
var battle_shape: String = "field"

## 战斗来源标记（"" = 旧野战/演练场；"conquest" = 玩家出征；"focus_defense" =
## AI 攻玩家在场 FOCUS 城的真实守城战）。消费端按来源做差异化收场，不靠猜。
var battle_source: String = ""

## 攻方兵力账面来源（AI 守城战的 staging 接壤城聚落 id 列表；空 = 攻方军队
## 不入账面——玩家出征既有口径）。BattleOutcomeSink 按攻方阵亡从这些城的
## garrison 等比扣回，与离屏账本互斥（真实战争期间账本不做日损耗，防双算）。
var attacker_staging_ids: Array = []


## 从城市实体推导守方侧字段（开战调用方便捷工厂：目标城即守方政权下的城）。
## city 为 CityState（无类型注解：core 实体类，combat 允许鸭子读）。
static func for_city(city, attacker_faction: String) -> BattleContext:
	var ctx := BattleContext.new()
	ctx.attacker_faction_id = attacker_faction
	ctx.defender_faction_id = str(city.owner_state_id)
	ctx.target_settlement_id = str(city.settlement_id)
	ctx.target_tile_key = str(city.tile_key)
	ctx.is_player_attacker = attacker_faction == "player"
	ctx.battle_source = "conquest"
	return ctx


## AI 攻玩家在场 FOCUS 城（真实守城）：攻方政权 = AI、守方 = 目标城现主（玩家），
## staging_ids = 攻方接壤城（兵力投影与阵亡扣账面来源）。
static func for_focus_defense(city, attacker_faction: String, staging_ids: Array) -> BattleContext:
	var ctx := for_city(city, attacker_faction)
	ctx.is_player_attacker = false
	ctx.battle_source = "focus_defense"
	ctx.attacker_staging_ids = staging_ids.duplicate()
	return ctx
