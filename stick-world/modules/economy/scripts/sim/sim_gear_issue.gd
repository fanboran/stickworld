class_name SimGearIssue
extends RefCounted
## 常备军征募的武器出库规则（征募子域助手；主文件 SettlementSim 只做编排与扣库）。
##
## 规则：把「当前有货（≥1）」的武器货物按 WEAPON_ISSUE_ORDER 排成一环，
## 第 n 个兵（n = 征募前在役士兵数，即本次之前已发出的号位）取环上第 n 项。
## 为什么不按全序表硬跳：全序表里的空档（某型没货）会把轮转卡成连续同型
## （矛 / 剑各 2 时四人会领成 矛剑剑矛），不是轮转的本意；在有货武器上取模
## 才能让玩家开的每条产线都按名字轮流入伍。只有一种武器有货时人人领它，
## 与旧口径（只发铁剑）兼容；新武器一经入库，后面的兵就会轮到它。
##
## 纯函数、零状态（n 由人口账在役数现算，不引入存档字段）；出库瞬间的
## 品质戳记与库存扣减仍在 SettlementSim.recruit_soldier（那里串品质台账）。

## 出库序表（货物 id，按玩家熟悉的兵器谱排序）：只收有产线的战斗武器，
## 盾 / 护甲 / 材料永不发到兵手里。新增武器货物时把 id 接进来即可，
## 领取规则本身不再改。
const WEAPON_ISSUE_ORDER: Array[String] = [
	"iron_spear", "wood_bow", "iron_sword", "iron_halberd",
	"iron_axe", "iron_hammer", "wood_crossbow", "rope_sling",
]


## 本轮该发的武器货物 id；库里一件武器都没有时返回空串（调用方报征募失败）。
static func pick_issue_weapon(state) -> String:
	var issuable: Array[String] = []
	for goods_id: String in WEAPON_ISSUE_ORDER:
		if state.stock(goods_id) >= 1.0:
			issuable.append(goods_id)
	if issuable.is_empty():
		return ""
	var soldier_slot: int = 0
	for p in state.people:
		if bool(p.get("soldier", false)):
			soldier_slot += 1
	return issuable[soldier_slot % issuable.size()]
