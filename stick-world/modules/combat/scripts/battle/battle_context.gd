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


## 从城市实体推导守方侧字段（开战调用方便捷工厂：目标城即守方政权下的城）。
## city 为 CityState（无类型注解：core 实体类，combat 允许鸭子读）。
static func for_city(city, attacker_faction: String) -> BattleContext:
	var ctx := BattleContext.new()
	ctx.attacker_faction_id = attacker_faction
	ctx.defender_faction_id = str(city.owner_state_id)
	ctx.target_settlement_id = str(city.settlement_id)
	ctx.target_tile_key = str(city.tile_key)
	ctx.is_player_attacker = attacker_faction == "player"
	return ctx
