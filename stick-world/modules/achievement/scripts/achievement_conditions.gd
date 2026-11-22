class_name AchievementConditions
extends RefCounted
## 成就条件评估器 —— cond id → 布尔判定的纯静态映射（无 autoload、无副作用）。
##
## 成就表（config/achievements/achievements.tres）每行带 cond + threshold；
## 评估上下文 ctx 由 AchievementService 从真实事件源组装（EventBus 计数 +
## WorldState 账面 + economy api 鸭型查询），本类只做纯判定，便于单测。
## 计数类语义一律"累计 ≥ threshold"；状态类（*_ready/standing_army/takeover/
## world_unified）threshold 恒为 1，语义"条件成立"。

## 已知条件 id → 语义说明（表校验用：未知 cond 的行装载即告警）
const KNOWN_CONDS: Dictionary = {
	"battle_wins": "累计战斗获胜次数",
	"captures": "累计占领敌方聚落次数",
	"takeover": "是否发生过接管参战（状态）",
	"standing_army": "常备军是否成军（状态）",
	"iron_swords": "库存铁剑数量",
	"population": "玩家政权账面人口",
	"forge_ready": "锻造坊是否开炉（状态）",
	"settlements_founded": "累计建立聚落次数",
	"buildings_built": "累计落成建筑次数",
	"cities_owned": "玩家政权控制城市数",
	"world_unified": "是否达成世界重归一统（状态）",
	"research_done": "科研院累计出新技术次数",
	"stamps": "已收集图章枚数",
}


## 评估一条条件；未知 cond 与缺 ctx 键一律判 false（服务端保证先过 KNOWN_CONDS 校验）。
static func evaluate(cond: String, threshold: int, ctx: Dictionary) -> bool:
	if not KNOWN_CONDS.has(cond):
		return false
	match cond:
		"takeover", "standing_army", "forge_ready", "world_unified":
			return bool(ctx.get(cond, false))
		_:
			return int(ctx.get(cond, 0)) >= maxi(1, threshold)
