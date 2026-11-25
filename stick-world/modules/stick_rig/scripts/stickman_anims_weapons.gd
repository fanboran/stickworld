extends RefCounted
## 新武器动画身份子域 —— 战斗线新增武器（AXE/HAMMER/HALBERD/CROSSBOW/SLING）
## 的攻击/站姿动画占位表（stickman_anims.gd 在册棘轮基线内不增长，新条目只进本文件）。
##
## 占位策略：形近复用既有真数据动画——斧/锤过顶劈砸形近镐挥（Miner-Attack1）、
## 戟长柄横扫形近矛刺（Spearton-Attack1）、弩平射/投石索甩石形近放箭段
## （Archidon-Draw 释放段）。专属动画资产转译后在本表替换。
##
## 消费：stickman_anims.anim_for_weapon / idle_for_weapon 的表未命中回落——
## 基表（0~5 既有武器）优先，本表只接 7~11 新武器段；零回引（不 preload
## stickman_anims，避免循环）。

## 新武器类型 -> 攻击动画名（键 = StickRigAPI.WeaponType 枚举值）
const ATTACK_ANIM: Dictionary = {
	7: "attack_pickaxe",       # AXE：斧劈（过顶劈砍形近镐挥）
	8: "attack_pickaxe",       # HAMMER：锤砸（过顶砸击形近镐挥）
	9: "attack_spear",         # HALBERD：戟扫（长柄横扫形近矛刺）
	10: "attack_bow_release",  # CROSSBOW：弩击（平射形近放箭段）
	11: "attack_bow_release",  # SLING：甩石（投掷形近放箭段）
}

## 新武器类型 -> 持械站姿动画名（占位站姿，形近复用）
const IDLE_ANIM: Dictionary = {
	7: "idle_pickaxe",         # AXE：持斧（形近持镐）
	8: "idle_pickaxe",         # HAMMER：持锤（形近持镐）
	9: "idle_spear",           # HALBERD：持戟（形近持矛）
	10: "idle_bow",            # CROSSBOW：持弩（形近持弓）
	11: "idle_bow",            # SLING：持索（形近持弓）
}


## 攻击动画查表（未知类型回落通用剑攻——与基表回落语义一致）
static func attack_for(weapon_type: int) -> String:
	return ATTACK_ANIM.get(weapon_type, "attack")


## 站姿动画查表（未知类型回落持剑——与基表回落语义一致）
static func idle_for(weapon_type: int) -> String:
	return IDLE_ANIM.get(weapon_type, "idle")
