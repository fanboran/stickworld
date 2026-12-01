extends RefCounted
## 城市生成·地块插槽域（city_gen 的横切只读域，街具落位与测试共用）。
##
## 街具不再按「固定 z 带 + 全局互斥登记表」落位，而是**挂在地块插槽上**：
##   · 每栋前排楼按地块给出门口两侧 / 墙钩 / 楼脚 / 院角插槽；
##   · 市集楼额外出市集面（front）/ 广场（square）/ 喷泉位；
##   · 相邻地块之间与街口额外出路缘插槽（灯 / 路标 / 里程碑）；
## 每槽有类型、容量（本版全 1）与允许挂的类别（工位件 / 旗 / 椅 / 摊 / 井 /
## 喷泉 / 杂物 / 灯 / 街口件），落位端先占槽、再做 AABB 兜底。
##
## 门脸避让升级为**门格 → 路缘的通行走廊**：按每栋地块算一条走廊，宽度取门口
## 路缘开口（curb_cut）或门前短径 1.6 格，纵深从楼脚到路缘开口外沿（含 0.3 米级
## 浅支路）或门前短径尽头；走廊内不放任何道具。
##
## 本域只读：入参是归一化楼条目（见 city_gen_dress._front_buildings / from_plan），
## 输出 {slots, corridors}。纯静态纯函数，零状态。

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")

## 街具纵深（格）：台面带功能件贴楼脚；路面带两档（远缘 / 近缘，同带不同深）
const Z_PLAT := 1.55
const Z_ROAD_FAR := 5.8
const Z_ROAD_NEAR := 7.0
## 市集面 / 广场 / 喷泉位的纵深（格，路面带）
const Z_FRONT := 4.6
const Z_FRONT2 := 5.6
const Z_SQUARE := 5.2
const Z_FOUNTAIN := 5.4
## 门格走廊保底宽（格，无路缘开口时的门前短径宽）
const DOOR_PATH_W := 1.6
## 走廊两侧余量（格）：走廊是行走净宽，道具贴边再留一点
const CORRIDOR_PAD := 0.15
## 走廊起点两侧外扩（格）：贴楼脚一侧留一点，不把贴墙件算进走廊
const CORRIDOR_BACK := 0.1
## 门前短径尽头（格，与 hd2d_ground._add_door_path 的 road_to 同口径）
const DOOR_PATH_TO := 3.4
## 路缘线（格，与 hd2d_ground.BAND_SIDEWALK.y 同口径）：浅支路从这条线往外
const CURB_Z := 1.96
## 槽容量：本版所有槽一槽一件
const SLOT_CAP := 1
## 街口 / 路缘槽离楼外沿的距离（格）
const CURB_OFF := 1.6
## 墙钩 / 门侧 / 楼脚离走廊边的距离（格）
const SIDE_OFF := 1.25
## 市集面两档横向偏移（格，从走廊边起算）：近档放桌 / 果篮，远档放摊
const FRONT_OFF := [3.6, 6.4]
## 广场井 / 长椅位横向偏移（格，从楼中心起算）：井旁对置
const SQUARE_OFF := [4.3, -4.3, 9.0, -9.0]
## 喷泉位横向偏移（格，从走廊边起算）：近位被井/椅占了就试远位
const FOUNTAIN_OFF := [9.0, 12.5]
## 平台件允许超出楼画面宽的余量（格）：楼脚件可稍微探出墙边
const FRONTAGE_EXTRA := 1.2


## 归一化楼条目（两处入口共用）：
##   {card, x, cells, z, door, ground, gate, curb_cut, curb_w, spur,
##    plot_rank, plot_side, zone, iid}
## 由 city_gen_dress._front_buildings（排布 → 插槽）或 from_plan（产物 → 测试）产出。
## 本函数只读这些键，缺省按 0/false 兜底。
static func build(buildings: Array) -> Dictionary:
	var slots: Array = []
	var corridors: Array = []
	var sides := {-1: [], 1: [], 0: []}
	var gates: Array = []
	for b_v: Variant in buildings:
		var b: Dictionary = b_v
		if bool(b.get("gate", false)):
			gates.append(b)
			corridors.append(_corridor_of(b))
			continue
		var rank := int(b.get("plot_rank", -1))
		var sd: int = 0 if rank < 0 else (1 if int(b.get("plot_side", 1)) > 0 else -1)
		(sides[sd] as Array).append(b)
		corridors.append(_corridor_of(b))
		_add_building_slots(slots, b)
	# 每侧：街心 → 外，相邻地块之间出路缘槽（灯 / 街口件）与院角槽
	for sd: int in [-1, 1]:
		var bs: Array = sides[sd]
		bs.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			return int(a.get("plot_rank", 0)) < int(c.get("plot_rank", 0)))
		var hall: Array = sides[0]
		if not hall.is_empty() and not bs.is_empty():
			_add_gap_slots(slots, hall[0], bs[0], sd)
		for i in bs.size():
			if i + 1 < bs.size():
				_add_gap_slots(slots, bs[i], bs[i + 1], sd)
			else:
				_add_end_slots(slots, bs[i], sd)
	# 城门内侧：街口件锚点（城门是城防锚点，不占左右侧座号，只贡献街口槽）
	for g_v: Variant in gates:
		var g: Dictionary = g_v
		var sgn: int = 1 if float(g.get("x", 0.0)) >= 0.0 else -1
		# 城门是街口锚点（不占左右侧座号）：槽的 owner_rank 记最高，街口件先试城门内侧，
		# 灯（按 rank 升序）最后补到这里
		var gs: Dictionary = g.duplicate()
		gs["plot_rank"] = 9999
		_add_curb_pair(slots, float(g["x"]) - float(sgn) * (float(g["cells"]) * 0.5 + CURB_OFF),
				gs, sgn, "gate")
	return {"slots": slots, "corridors": corridors}


## 只算走廊（测试用：产物 plan → 走廊，断言走廊内无道具）
static func corridors(buildings: Array) -> Array:
	var out: Array = []
	for b_v: Variant in buildings:
		out.append(_corridor_of(b_v))
	return out


## 产物 plan → 归一化楼条目（测试与验收工装用）：只取前排 row=0。
## 楼卡 / 落位 z / 地块字段全从产物读；gate/ground 按族与 z 判。
static func from_plan(plan: Dictionary) -> Array:
	var out: Array = []
	for b_v: Variant in plan.get("buildings", []):
		var b: Dictionary = b_v
		if int(b.get("row", 0)) != 0:
			continue
		var card := str(b.get("card", ""))
		var base := card.rsplit("_w", true, 1)[0]
		var z := float(b.get("z", 0.0))
		out.append({
			"card": card,
			"x": float(b.get("x", 0.0)),
			"cells": float(b.get("cells", 0.0)),
			"z": z,
			"door": bool(b.get("door", false)),
			"ground": z >= 2.0 or base in ["barn", "cottage"],
			"gate": Cards.family(card) == "gatehouse",
			"curb_cut": bool(b.get("curb_cut", false)),
			"curb_w": float(b.get("curb_w", 0.0)),
			"spur": float(b.get("spur", 0.0)),
			"plot_rank": int(b.get("plot_rank", -1)),
			"plot_side": int(b.get("plot_side", 0)),
			"zone": "",
			"iid": str(b.get("instance_id", "")),
		})
	return out


## 槽类型（从槽 id 取）：id = 「owner@x|type|tag」
static func slot_type(slot_id: String) -> String:
	var parts := slot_id.split("|")
	return str(parts[1]) if parts.size() > 1 else ""


## 槽容量（类型口径；本版全 1）
static func slot_cap(_type: String) -> int:
	return SLOT_CAP


## 走廊 → AABB（[x0,x1,z0,z1]；测试与落位端共用）
static func corridor_aabb(c: Dictionary) -> Array:
	return [float(c.get("x0", 0.0)), float(c.get("x1", 0.0)),
		float(c.get("z0", 0.0)), float(c.get("z1", 0.0))]


## AABB：返回 [x0, x1, z0, z1]
static func aabb(x: float, z: float, half: Vector2) -> Array:
	return [x - half.x, x + half.x, z - half.y, z + half.y]


## 两个 AABB 是否重叠（gap > 0 = 要求的最小间距，含边界外扩）
static func overlap(a: Array, b: Array, gap: float = 0.0) -> bool:
	return float(a[0]) < float(b[1]) + gap and float(b[0]) < float(a[1]) + gap \
			and float(a[2]) < float(b[3]) + gap and float(b[2]) < float(a[3]) + gap


## 道具是否落进建筑体（楼卡面之后/里面）：x 与楼画面宽相交且道具基线在楼脚之后。
## 台面件在楼脚之前（z ≥ 楼 z + 0.15）合法；路面件 z 远大于楼脚恒合法。
static func facade_hit(px: float, pz: float, half_w: float, b: Dictionary) -> bool:
	var bx := float(b.get("x", 0.0))
	var bc := float(b.get("cells", 0.0))
	var bz := float(b.get("z", 0.0))
	return px + half_w > bx - bc * 0.5 and px - half_w < bx + bc * 0.5 \
			and pz < bz + 0.15


## 门格 → 路缘的通行走廊：{x0,x1,z0,z1,owner}
static func _corridor_of(b: Dictionary) -> Dictionary:
	var cut := bool(b.get("curb_cut", false))
	var cw: float = float(b.get("curb_w", DOOR_PATH_W)) if cut else DOOR_PATH_W
	var half := maxf(cw, 1.2) * 0.5 + CORRIDOR_PAD
	var z1 := CURB_Z
	if cut:
		z1 = CURB_Z + float(b.get("spur", 0.0))
	elif bool(b.get("door", false)) or bool(b.get("ground", false)):
		z1 = DOOR_PATH_TO
	var x := float(b.get("x", 0.0))
	var z := float(b.get("z", 0.0))
	return {"x0": x - half, "x1": x + half, "z0": z - CORRIDOR_BACK, "z1": z1,
		"owner": owner_id(b)}


## 每栋楼的建筑插槽：台面楼给门侧 / 墙钩 / 楼脚；市集楼加市集面 / 广场 / 喷泉位；
## 路面楼（barn/cottage）只给楼脚件（楼自己已在路面带，没有台面门侧）。
static func _add_building_slots(slots: Array, b: Dictionary) -> void:
	var card := str(b.get("card", ""))
	var zone := Cards.zone_of(Cards.family(card))
	var x := float(b.get("x", 0.0))
	var cells := float(b.get("cells", 0.0))
	var z := float(b.get("z", 0.0))
	var cut := bool(b.get("curb_cut", false))
	var ch := (float(b.get("curb_w", DOOR_PATH_W)) if cut else DOOR_PATH_W) * 0.5
	var ground := bool(b.get("ground", false))
	if ground:
		for off: float in [ch + SIDE_OFF, ch + 2.75]:
			for lr: int in [-1, 1]:
				_add_slot(slots, b, "foot", x + float(lr) * off, z + 0.35, false,
					["clutter"], "%s%d" % ["LR"[0 if lr < 0 else 1], int(off * 10.0)])
		return
	if ["storage", "production"].has(zone):
		# 仓储 / 生产带：楼脚杂物位（远档给宽体量件，近档给小件）
		for off: float in [ch + SIDE_OFF, ch + 2.75]:
			for lr: int in [-1, 1]:
				_add_slot(slots, b, "foot", x + float(lr) * off, Z_PLAT, true,
					["clutter"], "%s%d" % ["LR"[0 if lr < 0 else 1], int(off * 10.0)])
	else:
		var allow := _door_side_allow(zone)
		if not allow.is_empty():
			for lr: int in [-1, 1]:
				_add_slot(slots, b, "door_side", x + float(lr) * (ch + SIDE_OFF),
					_plat_z(z), true, allow, "LR"[0 if lr < 0 else 1])
	# 墙钩：旗帜 / 贴墙件（所有台面楼都有，落不落由功能件决定）
	for lr: int in [-1, 1]:
		_add_slot(slots, b, "wall", x + float(lr) * (ch + 1.6),
			clampf(z + 0.25, 0.4, 1.5), true, ["banner"],
			"LR"[0 if lr < 0 else 1])
	if zone != "market":
		return
	# 市集面：两档纵深 × 两档横向偏移 × 两侧（摊 / 桌 / 果篮）
	for lr: int in [-1, 1]:
		for oi in FRONT_OFF.size():
			for zi: int in [0, 1]:
				_add_slot(slots, b, "front",
					x + float(lr) * (ch + float(FRONT_OFF[oi])),
					Z_FRONT if zi == 0 else Z_FRONT2, false, ["stall"],
					"%s%d%d" % ["LR"[0 if lr < 0 else 1], oi, zi])
	# 广场：井 / 长椅位（井旁对置；顺序 = 井优先近位，椅按距离补）
	for i in SQUARE_OFF.size():
		_add_slot(slots, b, "square", x + float(SQUARE_OFF[i]), Z_SQUARE, false,
			["well", "bench"], str(i))
	# 喷泉位：广场侧翼（镇起才落；近/远两档，井椅占了近位就用远位）
	for lr: int in [-1, 1]:
		for fi in FOUNTAIN_OFF.size():
			_add_slot(slots, b, "fountain", x + float(lr) * (ch + float(FOUNTAIN_OFF[fi])),
				Z_FOUNTAIN, false, ["fountain"],
				"%s%d" % ["LR"[0 if lr < 0 else 1], fi])


## 门侧槽允许的功能类别（按分区）：工坊=工位件，市集/行政=长椅，民居=长椅/花箱，
## 市政/核心=旗帜（墙钩另给）。仓储/生产走楼脚槽，不走门侧。
static func _door_side_allow(zone: String) -> Array:
	match zone:
		"craft":
			return ["work"]
		"market":
			return ["bench", "sign"]
		"core":
			return ["bench", "banner"]
		"living":
			return ["bench", "planter"]
		_:
			return []


## 相邻地块之间：路缘槽（远/近两档）+ 院角槽（缝够宽才给，给楼脚杂物/花箱）
static func _add_gap_slots(slots: Array, inner: Dictionary, next: Dictionary, sd: int) -> void:
	var e1: float = float(inner.get("x", 0.0)) + float(sd) * float(inner.get("cells", 0.0)) * 0.5
	var e2: float = float(next.get("x", 0.0)) - float(sd) * float(next.get("cells", 0.0)) * 0.5
	var gap: float = float(sd) * (e2 - e1)
	if gap < 0.8:
		return
	var cx := (e1 + e2) * 0.5
	_add_curb_pair(slots, cx, inner, sd, "gap")
	if gap >= 2.2:
		_add_slot(slots, inner, "yard", cx, Z_PLAT, true, ["clutter", "planter"],
			"yard@%.1f" % cx)


## 某侧最外楼之外：街口路缘槽（路标 / 里程碑 / 末盏灯）
static func _add_end_slots(slots: Array, last: Dictionary, sd: int) -> void:
	var ex: float = float(last.get("x", 0.0)) \
			+ float(sd) * (float(last.get("cells", 0.0)) * 0.5 + CURB_OFF)
	_add_curb_pair(slots, ex, last, sd, "end")


## 路缘槽一对：远缘 / 近缘（同 x 两档纵深；先占远缘，近缘做第二候选）
static func _add_curb_pair(slots: Array, x: float, owner: Dictionary, sd: int, tag: String) -> void:
	for zi: int in [0, 1]:
		_add_slot(slots, owner, "curb", x,
			Z_ROAD_FAR if zi == 0 else Z_ROAD_NEAR, false, ["lamp", "sign"],
			"%s@%.1f_%s" % [tag, x, "far" if zi == 0 else "near"], sd)


## 落一槽：owner 取实例 id（无实例 id 的档位街取「卡名@x」，同卡两栋也不撞）
static func _add_slot(slots: Array, owner: Dictionary, type: String, x: float, z: float,
		plat: bool, allow: Array, tag: String, side_override: int = 0) -> void:
	var rank := int(owner.get("plot_rank", -1))
	var sd: int = side_override if side_override != 0 else \
			(0 if rank < 0 else (1 if int(owner.get("plot_side", 1)) > 0 else -1))
	slots.append({
		"id": "%s|%s|%s" % [owner_id(owner), type, tag],
		"type": type, "x": x, "z": z, "plat": plat, "allow": allow,
		"owner": owner_id(owner), "owner_x": float(owner.get("x", 0.0)),
		"owner_cells": float(owner.get("cells", 0.0)),
		"owner_rank": rank, "owner_side": sd, "order": slots.size(),
	})


## 归一化楼条目的稳定标识：实例 id 优先，否则「卡名@x」
static func owner_id(b: Dictionary) -> String:
	var iid := str(b.get("iid", ""))
	if iid != "":
		return iid
	return "%s@%.1f" % [str(b.get("card", "")), float(b.get("x", 0.0))]


## 台面件纵深：贴楼脚但不超过台面带（1.55）
static func _plat_z(z: float) -> float:
	return clampf(z + 0.6, 0.55, Z_PLAT)
