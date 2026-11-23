class_name PlayerDeathPlan extends RefCounted
## 玩家死亡语义·纯计算子域（零节点/零状态/零随机，单测直调）。
##
## 惩罚口径（设计见 02-战斗系统 §六-死亡语义）：
##   - 真身死亡：行囊每类物品散落 1/3（向上取整至少 1 件），聚落公账铜币散落 30%
##     （下限 5、上限为现有存量）；在本方聚落/出生点复活，生命从半血开始并虚弱
##     15 秒（StatusEffects.SLOW）；接管单位死亡 = 退出接管、无任何惩罚。
##   - 纯数值规则集中在本文件，场景副作用（落物/复活/UI）在 PlayerDeathService。

## 每类物品散落比例分母（1/3；数量 1 也散落 1 件——死亡没有零损失）
const ITEM_DROP_DIVISOR := 3
## 铜币散落比例（30%）与下限
const COIN_DROP_RATIO := 0.3
const COIN_DROP_MIN := 5
## 复活虚弱时长（秒；StatusEffects SLOW 生效期）与复活生命比例
const WEAKNESS_SECONDS := 15.0
const RESPAWN_HP_RATIO := 0.5


## 某类物品散落件数（count<=0 → 0；否则 ceil(count/3) 至少 1）
static func item_drop_amount(count: int) -> int:
	if count <= 0:
		return 0
	return maxi(1, ceili(float(count) / float(ITEM_DROP_DIVISOR)))


## 铜币散落数（stock<=0 → 0；否则 max(下限, round(stock*0.3)) 且不超过现有存量）
static func coin_drop_amount(stock: float) -> int:
	if stock <= 0.0:
		return 0
	return mini(int(stock), maxi(COIN_DROP_MIN, roundi(stock * COIN_DROP_RATIO)))


## 死亡提示正文（掉落摘要 + 复活交代；空摘要走通用文案）
static func death_text(coin_lost: int, item_count: int, respawn_name: String) -> String:
	var parts: Array[String] = []
	if coin_lost > 0:
		parts.append("散落铜币 %d" % coin_lost)
	if item_count > 0:
		parts.append("掉落行囊 %d 件" % item_count)
	var loss := "、".join(parts) if not parts.is_empty() else "未损失财物"
	return "%s；你在「%s」醒来（虚弱 %d 秒）" % [loss, respawn_name,
			int(WEAKNESS_SECONDS)]
