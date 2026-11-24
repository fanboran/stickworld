extends RefCounted
## 战形装配 —— 据点类型决定战形（完整版蓝图 §3.1）：营地=野战列阵、
## 要塞=城墙攻坚、城镇=巷战推进。
##
## 职责（战斗线「攻城战」批次；演练场/生产 BattleDirector 共用的装配入口）：
## - form_of：据点类型 → 战形参数（阵位/结构清单/器械清单/阶段语义）
## - deploy：把战形落到战场（结构实例化 + battle 登记；士兵出生由调用方按
##   阵位表排——编队几何归 formation 域，本文件只管攻城侧的空间结构）
##
## 三种战形（02-战斗 §一-B 承载表 + 蓝图 §3.1）：
##   camp     营地   野战列阵——无结构，双方对冲（现状遭遇战即此战形）
##   fortress 要塞   城墙攻坚——城墙段+城门列阵，攻方带冲车/攻城塔/云梯/
##                   投石车，破门后转巷战
##   town     城镇   巷战推进——城内建筑群（掩体/可破坏），双方在街巷交错；
##                   亦可作要塞破城后的"城内战场扩入"布景

## 城门/墙段间距（px）：墙段连续排布，城门嵌中
const WALL_SEG_HALF: float = 40.0

## 战形参数表（按据点类型）：
##   structures  结构清单 [kind, x_offset（相对墙线 x）]，offset 单位=格（32px）
##   engines     攻方器械 [kind, x_offset]
##   phase0      初始攻防阶段（siege_battle.PHASE_*；野战无阶段）
##   street_houses  破门/巷战阶段城内房屋 [x_offset,...]
const FORMS: Dictionary = {
	"camp": {
		"name_zh": "野战列阵",
		"structures": [],
		"engines": [],
		"phase0": "",
		"street_houses": [],
	},
	"fortress": {
		"name_zh": "城墙攻坚",
		# 墙线：城门居中，两侧各 3 段墙（±1~3 格）
		"structures": [
			["gate", 0], ["wall", 1], ["wall", 2], ["wall", 3],
			["wall", -1], ["wall", -2], ["wall", -3],
		],
		# 攻方器械：冲车直取城门，攻城塔/云梯攀两侧墙，投石车后排压制
		"engines": [
			["ram", -4], ["tower", -6], ["ladder", -7], ["catapult", -9],
		],
		"phase0": "wall",
		"street_houses": [2, -2, 5],
	},
	"town": {
		"name_zh": "巷战推进",
		"structures": [],
		"engines": [],
		"phase0": "street",
		"street_houses": [1, 3, -2, -4, 6],
	},
}


## 据点类型 → 战形参数（未知类型回落野战）
static func form_of(stronghold_type: String) -> Dictionary:
	return FORMS.get(stronghold_type, FORMS["camp"])


## 把战形落到战场：实例化结构并登记进战斗实例。
## map = 战场地图（结构挂其场景树）；battle = BattleInstance；
## line_x = 墙线/街心 x（世界坐标）；band_top/band_bottom = 行走带；
## attacker_faction = 攻方阵营（器械归攻方，其余结构归守方）。
## 返回结构实例列表（演练场分镜/测试断言消费）。
static func deploy(map: Node2D, battle: Node, form: Dictionary, line_x: float,
		band_top: float, band_bottom: float, attacker_faction: int) -> Array:
	var ScriptStructure := preload("res://modules/combat/scripts/siege/siege_structure.gd")
	var out: Array = []
	var defender_faction: int = 3 - attacker_faction
	var entries: Array = []
	for e in form.get("structures", []):
		entries.append([e[0], e[1], defender_faction])
	for e in form.get("engines", []):
		entries.append([e[0], e[1], attacker_faction])
	# 落位宿主：地图的 BuildingHost（2D 建筑宿主层 z=2，管线预期位置；
	# 挂 map 根/EntityHost 会破坏 hd2d billboard 合成——实测所有角色失影）
	var host: Node = map.get_node_or_null("BuildingHost")
	if host == null:
		host = map
	for entry in entries:
		var kind: String = entry[0]
		var x: float = line_x + float(entry[1]) * 32.0
		var s: Node = ScriptStructure.make(kind, entry[2], x, band_top, band_bottom, battle)
		host.add_child(s)
		if battle != null and battle.has_method("register_siege_structure"):
			battle.register_siege_structure(s)
		out.append(s)
	# 城内房屋（巷战掩体/可破坏；归属守方——破城后攻方要逐屋清）
	for off in form.get("street_houses", []):
		var x2: float = line_x + float(off) * 32.0
		var h: Node = ScriptStructure.make("house", defender_faction, x2,
				band_top, band_bottom, battle)
		host.add_child(h)
		if battle != null and battle.has_method("register_siege_structure"):
			battle.register_siege_structure(h)
		out.append(h)
	# 巷战开局（城镇战形）：无城门可破，阶段直接街巷
	if battle != null and battle.has_method("get_siege") and battle.get_siege() != null:
		var phase0: String = str(form.get("phase0", ""))
		if phase0 == "street":
			battle.get_siege().phase = phase0
	return out
