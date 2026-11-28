class_name FocusDefensePlan extends RefCounted
## FOCUS 真实守城·纯计算子域（零节点/零状态/零随机）。
##
## 只回答「兵从哪来、站哪里、战后谁留谁走」这类可单测的规则：
##   - 攻方投影兵力 = 账本 staging garrison 合并后按上限裁剪（复用 core 纯算法）；
##   - 经济常备军投影的武器 id → WeaponMount 武器枚举（货物经 ItemsAPI 翻译成
##     ItemDef.weapon_type；world 侧不反向依赖 units 的枚举，只收整数）；
##   - 出生几何：攻方左缘 / 守方锚点或右缘，双方同深度带（复用出征入口口径）。
##
## 状态机与场景装配（spawn/开战/结算清理）在 FocusDefenseService 主文件。

## 跨模块只经 api.gd（items 域 L1 的货物↔条目唯一翻译表）
const ItemsAPI := preload("res://modules/items/api.gd")

## 攻方投影兵力上限（staging 可能多城合计 48；一屏战场以 20 为上限，
## 与观察场「一屏可见」口径一致，防卡顿与超长战斗）
const MAX_ATTACKERS := 20

## 守方账面守军投影上限（CityState.garrison 单城上限 12；留余量给经济征募与玩家）
const MAX_DEFENDERS := 20

## 攻方出生点距地图左缘内缩（px；与出征入口的右侧守军内缩对称）
const ATTACK_EDGE_INSET := 96.0

## 守军 fallback 布阵的右缘内缩距离（px；与 ConquestLauncher 同值）
const DEFENDER_EDGE_INSET := 300.0

## 攻方兵力投影（cities 为 WorldState.cities 同口径字典）
static func attacker_force(cities: Dictionary, staging_ids: Array, cap: int = MAX_ATTACKERS) -> Dictionary:
	return WorldWarLedgerFocus.compose_attack_force(cities, staging_ids, cap)


## 经济人口 weapon 字段 → 武器枚举（未知/空/非武器 = 剑 0，与 settlement_military_service
## 兜底一致）。翻译表归 ItemsAPI.weapon_type_for_goods（ItemDef.weapon_type 单一来源），
## 新增武器货物只补条目与货物映射，本函数不必再改。
static func weapon_type_for(weapon_id: String) -> int:
	var wt: int = ItemsAPI.weapon_type_for_goods(weapon_id)
	return wt if wt >= 0 else 0


## 攻方出生原点：左缘内缩、地面带垂直居中
static func attacker_origin(map: Node2D) -> Vector2:
	var ml: float = float(map.get("map_left")) if "map_left" in map else 0.0
	var gy: float = float(map.get("ground_y")) if "ground_y" in map else 810.0
	var gb: float = float(map.get("ground_bottom")) if "ground_bottom" in map else 1080.0
	return Vector2(ml + ATTACK_EDGE_INSET, (gy + gb) * 0.5)


## 守方原点：ConquestAnchor 优先（场景是布局唯一真相源），无锚点右缘内缩。
## y 与攻方同深度带（锚点可能在地图底缘，直接用其 y 会导致双方不同 lane
## 永远打不到——出征入口实测教训，此处同口径）。
static func defender_origin(map: Node2D, attackers: Array) -> Vector2:
	var origin: Vector2
	var anchor := map.get_node_or_null("ConquestAnchor") as Node2D
	if anchor != null:
		origin = anchor.global_position
	else:
		var mr: float = float(map.get("map_right")) if "map_right" in map else 8192.0
		var gy: float = float(map.get("ground_y")) if "ground_y" in map else 810.0
		var gb: float = float(map.get("ground_bottom")) if "ground_bottom" in map else 1080.0
		origin = Vector2(mr - DEFENDER_EDGE_INSET, (gy + gb) * 0.5)
	if not attackers.is_empty() and is_instance_valid(attackers[0]) and attackers[0] is Node2D:
		origin.y = (attackers[0] as Node2D).global_position.y
	return origin
