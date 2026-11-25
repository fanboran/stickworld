extends RefCounted
## 战形装配 —— 据点类型决定战形（完整版蓝图 §3.1）：营地=野战列阵、
## 要塞=城墙攻坚、城镇=巷战推进。
##
## 职责（战斗线「攻城战」批次；演练场/生产 BattleDirector 共用的装配入口）：
## - form_of：据点类型 → 战形参数（结构清单/器械清单/民居卡/阶段语义）
## - deploy：把战形落到战场（结构实例化 + battle 登记；士兵出生由调用方按
##   阵位表排——编队几何归 formation 域，本文件只管攻城侧的空间结构）
##
## 三种战形（02-战斗 §一-B 承载表 + 蓝图 §3.1）：
##   camp     营地   野战列阵——无结构，双方对冲（现状遭遇战即此战形）
##   fortress 要塞   城墙攻坚——z 向城墙线（门洞居中）+ 攻方冲车/攻城塔/云梯/
##                   投石车，破门后转巷战（城内民居卡纵深）
##   town     城镇   巷战推进——城内建筑群（民居/商铺卡掩体，可破坏），双方
##                   在街巷交错；亦可作要塞破城后的"城内战场扩入"布景
##
## 条目格式（数组，test_siege_structures 断言 e[0]=kind）：
##   structures/engines：[kind, x_off 格（32px/格，相对墙线）, z 格（24px/格，
##     相对 band_top）, z0, z1]——z0/z1 仅 wall 用（墙段 z 向跨度），缺省 ±3 格
##   street_houses：[卡名, x_off 格, z 格]（民居/商铺烘卡，kind 落 "house"）

## 城门洞 z 跨度（格）：门楼两侧墙段让开的洞带
const GATE_Z0 := 29.5
const GATE_Z1 := 34.5

## 战形参数表（按据点类型）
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
		# 墙线（x=0）纵贯可视纵深（uz 1.25 档可视 z ≈ −27~+27；地平线 z 0 钉
		# 屏中线）：墙 z 4~26 从地平线附近一直延伸到屏底缘——"贯穿"观感；
		# 门洞居中带（z 20~25），近端末一座端头段收边。z 大 = 近 = 屏下。
		"structures": [
			["wall", 0, 9.0, 4.0, 14.0],
			["wall", 0, 18.0, 14.0, 22.0],
			["gate", 0, 24.0, 22.0, 26.0],
			["wall", 0, 25.5, 22.0, 26.0],
			["wall", 0, 24.5, 26.0, 26.0],
			["wall_end", 0, 25.0, 24.0, 26.0],
		],
		# 攻方器械：全部列在墙线左侧城外近端（z 20~26，屏幕下方）成两排——
		# 冲车/云梯贴前，攻城塔/投石车靠后
		"engines": [
			["ram", -4, 24.0],
			["ladder", -2, 20.0],
			["ladder", -2, 25.5],
			["tower", -8, 23.0],
			["catapult", -14, 24.5],
		],
		"phase0": "wall",
		# 城内纵深（民居/商铺卡；x 正 = 城内侧，z 6~14 屏中上带）
		"street_houses": [
			["house_w8", 2.5, 7.0],
			["shop_w8", 4.5, 11.0],
			["townhouse_w12", 6.5, 15.0],
		],
	},
	"town": {
		"name_zh": "巷战推进",
		"structures": [],
		"engines": [],
		"phase0": "street",
		"street_houses": [
			["house_w8", 1.0, 7.0],
			["shop_w8", 3.2, 12.0],
			["cottage_w6", -2.0, 9.0],
			["townhouse_w12", -4.5, 16.0],
			["rowhouse_w12", 6.0, 20.0],
		],
	},
}


## 据点类型 → 战形参数（未知类型回落野战）
static func form_of(stronghold_type: String) -> Dictionary:
	return FORMS.get(stronghold_type, FORMS["camp"])


## 把战形落到战场：实例化结构并登记进战斗实例。
## map = 战场地图（结构挂其 BuildingHost；落卡经 map._hd）；battle = BattleInstance；
## line_x = 墙线/街心 x（世界坐标）；band_top/band_bottom = 行走带；
## attacker_faction = 攻方阵营（器械归攻方，其余结构归守方）。
## 返回结构实例列表（演练场分镜/测试断言消费）。
static func deploy(map: Node2D, battle: Node, form: Dictionary, line_x: float,
		band_top: float, band_bottom: float, attacker_faction: int) -> Array:
	var ScriptStructure := preload("res://modules/combat/scripts/siege/siege_structure.gd")
	var out: Array = []
	var defender_faction: int = 3 - attacker_faction
	# 落位宿主：地图的 BuildingHost（2D 建筑宿主层 z=2，管线预期位置；
	# 挂 map 根/EntityHost 会破坏 hd2d billboard 合成——实测所有角色失影）
	var host: Node = map.get_node_or_null("BuildingHost")
	if host == null:
		host = map
	var entries: Array = []
	for e in form.get("structures", []):
		entries.append([e[0], float(e[1]), float(e[2]), e, defender_faction])
	for e in form.get("engines", []):
		entries.append([e[0], float(e[1]), float(e[2]), e, attacker_faction])
	for entry in entries:
		var kind: String = entry[0]
		var x: float = line_x + entry[1] * 32.0
		var y: float = band_top + entry[2] * 24.0
		var s: Node = ScriptStructure.make(kind, entry[4], x, band_top, band_bottom, battle)
		s.map_ref = map
		host.add_child(s)
		s.position = Vector2(x, y)
		# 墙段 z 向跨度（视觉面；缺省锚点 ±3 格）
		if kind == "wall" and entry[3].size() >= 5:
			s.vis_z0_px = band_top + float(entry[3][3]) * 24.0
			s.vis_z1_px = band_top + float(entry[3][4]) * 24.0
		if battle != null and battle.has_method("register_siege_structure"):
			battle.register_siege_structure(s)
		out.append(s)
	# 城内房屋（巷战掩体/可破坏；民居/商铺烘卡，归属守方——破城后攻方逐屋清）
	for e in form.get("street_houses", []):
		var x2: float = line_x + float(e[1]) * 32.0
		var y2: float = band_top + float(e[2]) * 24.0
		var h: Node = ScriptStructure.make("house", defender_faction, x2,
				band_top, band_bottom, battle)
		h.map_ref = map
		h.house_card = str(e[0])
		host.add_child(h)
		h.position = Vector2(x2, y2)
		if battle != null and battle.has_method("register_siege_structure"):
			battle.register_siege_structure(h)
		out.append(h)
	# 巷战开局（城镇战形）：无城门可破，阶段直接街巷
	if battle != null and battle.has_method("get_siege") and battle.get_siege() != null:
		var phase0: String = str(form.get("phase0", ""))
		if phase0 == "street":
			battle.get_siege().phase = phase0
	return out
