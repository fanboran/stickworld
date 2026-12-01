extends RefCounted
## 城市生成·街具落位域（先占地块插槽、再 AABB 兜底）。
##
## 每件道具都必须有功能理由，落位从「全局带扫描」改成两步：
##   ① **先占插槽**（插槽由 city_gen_slots 按地块给出）：铁砧/磨石=工坊门侧，
##      井/长椅=市集广场，摊/桌/果篮=市集面，旗帜=行政楼墙钩，杂物=仓储/生产
##      楼脚，灯/路标/里程碑=路缘与街口；
##   ② **兜底检测**：实际 AABB 与建筑体、门格走廊、已放道具、序列杂物段互不
##      重叠且留最小间距；插槽被占或放不下就跳过该件，不强行摆满。
##
## 插槽容量与允许类别属主在 city_gen_slots.SLOT_CAP / 各槽 allow 表。纯静态纯函数。

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
const StreetSlots := preload("res://modules/world/scripts/map/city_gen_slots.gd")

## 灯距（格）：同侧沿街两盏的最小间隔区间
const FURNITURE_LAMP_EVERY := Vector2(8.0, 12.0)
## 灯卡轮换（石柱 / 铁柱 / 灯笼兜底）
const FURNITURE_LAMPS := ["lamp_post_stone", "lamp_post_iron", "lantern"]
## 楼脚杂物（仓储 / 生产两带每栋楼脚一件；名单与档位街杂物占格段同源）
const PLAT_CLUTTER := {
	"storage": ["crate", "barrel", "sack_stack"],
	"production": ["haystack", "log_pile", "trough"],
}
## 道具间最小间距（格）：AABB 外再留一点空气，防贴边穿模
const PROP_MIN_GAP := 0.15


## 街具落位入口。buildings = city_gen_dress._front_buildings 归一化楼条目；
## clutter_at = 主街楼脚杂物清单；obstacles = 序列杂物占格 AABB（先入账，后放者避让）；
## cfg = {clutter, lamps, lamp_every}（口径常量由 dress 属主传入，避免两域互相引用）。
## 返回 props 数组：{card, x, z, plat, slot}（slot = 插槽 id，测试据此验容量）。
static func place(tier: String, pools: Dictionary, prop_fp: Dictionary,
		prop_set: Dictionary, buildings: Array, rng: RandomNumberGenerator,
		clutter_at: Array, obstacles: Array, cfg: Dictionary) -> Array:
	var model := StreetSlots.build(buildings)
	var ctx := {
		"buildings": buildings,
		"slots": model["slots"],
		"corridors": model["corridors"],
		"props": [],
		"aabbs": [],
		"used": {},
		"counts": {},
		"obstacles": obstacles,
		"fp": prop_fp,
		"set": prop_set,
	}
	# 顺序 = 功能主次：楼脚杂物 → 工坊工位 → 旗帜 → 街口件 → 市集（井/椅/摊/
	# 桌/果篮/喷泉）→ 灯；后放者 AABB 避让先放者。街口件先占外侧路缘槽（地标
	# 优先），灯是填充件、放不下就跳过，不把街口件挤没。
	_place_clutter(ctx, clutter_at, cfg)
	if pools.has("craft"):
		_place_craft(ctx)
	_place_banner(ctx)
	_place_signs(ctx)
	if pools.has("market"):
		_place_market(ctx, tier)
	_place_lamps(ctx, rng, cfg)
	var out: Array = ctx["props"]
	return out


## 道具实际占地半宽/半深：**地面 footprint**（不是含透视外扩的画面宽）——
## 防穿模看的是地面占格；画面宽会把招牌/摊布的透视外扩算成实体，导致空街口。
## 缺卡按 1.5×1.5 兜底。prop_set 保留在签名里（调用侧口径统一，本函数不用画面宽）。
static func prop_half(card: String, prop_fp: Dictionary, _prop_set: Dictionary) -> Vector2:
	var fw := 1.5
	var fd := 1.5
	var v: Variant = prop_fp.get(card, null)
	if v is Array:
		var a: Array = v
		if a.size() > 0:
			fw = maxf(float(a[0]), 0.6)
		if a.size() > 1:
			fd = maxf(float(a[1]), 0.6)
	return Vector2(fw * 0.5 + 0.05, fd * 0.5)


## 道具类别（功能语义，与插槽 allow 表比对）
static func category(card: String) -> String:
	if card in ["anvil", "grindstone"]:
		return "work"
	if card == "banner":
		return "banner"
	if card in ["bench_wood", "bench_stone", "bench"]:
		return "bench"
	if card in ["market_stall", "market_table", "produce_baskets"]:
		return "stall"
	if card == "well":
		return "well"
	if card == "fountain_small":
		return "fountain"
	if card in ["crate", "barrel", "sack_stack", "haystack", "log_pile", "trough"]:
		return "clutter"
	if card in ["lamp_post_stone", "lamp_post_iron", "lantern"]:
		return "lamp"
	if card in ["signpost", "milestone"]:
		return "sign"
	if card in ["planter", "flower_box"]:
		return "planter"
	return ""


# ─────────────────────────── 先占插槽 + 兜底检测 ───────────────────────────

## 尝试把 card 放到 slot：插槽类别/容量 → 建筑体 → 门格走廊 → 楼面宽度 →
## 已放道具/序列杂物 AABB + 最小间距。全部通过才落位（slot id 记账）。
static func _try_slot(ctx: Dictionary, card: String, slot: Dictionary,
		cat: String = "", z_override: float = -INF) -> bool:
	var c := cat if cat != "" else category(card)
	var allow: Array = slot.get("allow", [])
	if not allow.has(c):
		return false
	var sid := str(slot.get("id", ""))
	var counts: Dictionary = ctx["counts"]
	if int(counts.get(sid, 0)) >= StreetSlots.slot_cap(str(slot.get("type", ""))):
		return false
	var half := prop_half(card, ctx["fp"], ctx["set"])
	var px := snappedf(float(slot.get("x", 0.0)), 0.1)
	var pz := snappedf(z_override if z_override != -INF else float(slot.get("z", 0.0)), 0.01)
	var a := StreetSlots.aabb(px, pz, half)
	# ① 门格 → 路缘走廊：任何道具都不进
	for c_v: Variant in ctx["corridors"]:
		if StreetSlots.overlap(a, StreetSlots.corridor_aabb(c_v), 0.0):
			return false
	# ② 建筑体：道具基线落进楼卡面之后（楼里）不合法（台面件贴楼脚、路面件在楼前）
	for b_v: Variant in ctx["buildings"]:
		if StreetSlots.facade_hit(px, pz, half.x, b_v):
			return false
	# ③ 台面槽限本楼面宽（楼脚件可稍探墙边，不能跑到邻楼脚下去）；院角槽不限
	if bool(slot.get("plat", false)) and str(slot.get("type", "")) != "yard":
		var oc := float(slot.get("owner_cells", 0.0))
		if oc > 0.0 and absf(px - float(slot.get("owner_x", 0.0))) + half.x \
				> oc * 0.5 + StreetSlots.FRONTAGE_EXTRA:
			return false
	# ④ 已放道具 / 序列杂物占格：AABB 不重叠且留最小间距
	for a_v: Variant in ctx["aabbs"]:
		if StreetSlots.overlap(a, a_v, PROP_MIN_GAP):
			return false
	for o_v: Variant in ctx["obstacles"]:
		var oa: Variant = (o_v as Dictionary).get("aabb", [])
		if oa is Array and (oa as Array).size() == 4 				and StreetSlots.overlap(a, oa, PROP_MIN_GAP):
			return false
	ctx["props"].append({"card": card, "x": px, "z": pz,
		"plat": bool(slot.get("plat", false)), "slot": sid})
	ctx["aabbs"].append(a)
	counts[sid] = int(counts.get(sid, 0)) + 1
	return true


## 某栋楼的某类插槽（按生成序）
static func _owner_slots(ctx: Dictionary, b: Dictionary, type: String) -> Array:
	var oid := StreetSlots.owner_id(b)
	var out: Array = []
	for s_v: Variant in ctx["slots"]:
		var s: Dictionary = s_v
		if str(s.get("type", "")) == type and str(s.get("owner", "")) == oid:
			out.append(s)
	return out


## 同分区楼按「靠街心 → 外」排序（街心厅 rank=-1 最先；同座号左先右后）
static func _zone_list(ctx: Dictionary, zone: String) -> Array:
	var out: Array = []
	for b_v: Variant in ctx["buildings"]:
		var b: Dictionary = b_v
		if bool(b.get("gate", false)):
			continue
		if Cards.zone_of(Cards.family(str(b.get("card", "")))) != zone:
			continue
		out.append(b)
	out.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
		var ra := int(a.get("plot_rank", -1))
		var rc := int(c.get("plot_rank", -1))
		if ra != rc:
			return ra < rc
		return int(a.get("plot_side", 0)) < int(c.get("plot_side", 0)))
	return out


## 某栋楼按 side_pref 优先（-1 左 / 1 右 / 0 不限）尝试一类插槽
static func _place_at(ctx: Dictionary, b: Dictionary, type: String, card: String,
		side_pref: int = 0) -> bool:
	var slots := _owner_slots(ctx, b, type)
	if slots.is_empty():
		return false
	slots.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
		var pa := 0 if side_pref != 0 and _tag_side(a) == side_pref else 1
		var pc := 0 if side_pref != 0 and _tag_side(c) == side_pref else 1
		if pa != pc:
			return pa < pc
		return int(a.get("order", 0)) < int(c.get("order", 0)))
	for s_v: Variant in slots:
		if _try_slot(ctx, card, s_v):
			return true
	return false


## 插槽 tag 的左右侧（L… / R…；其他为 0）
static func _tag_side(slot: Dictionary) -> int:
	var tag := str(slot.get("id", "")).split("|")[-1]
	if tag.begins_with("L"):
		return -1
	if tag.begins_with("R"):
		return 1
	return 0


# ─────────────────────────────── 功能件 ───────────────────────────────

## 楼脚杂物：仓储/生产带每栋一件。选卡与左右方向只吃 iid hash；选中卡放不下时
## 按名单轮换取下一张（不整栋空）；插槽被占/走廊挡/面宽不够就跳过，不强行。
static func _place_clutter(ctx: Dictionary, clutter_at: Array, cfg: Dictionary) -> void:
	var table: Dictionary = cfg.get("clutter", {})
	for c_v: Variant in clutter_at:
		var c: Dictionary = c_v
		var choices: Array = table.get(str(c.get("zone", "")), [])
		if choices.is_empty():
			continue
		var b := _find_building(ctx, str(c.get("iid", "")))
		if b.is_empty():
			continue
		var h := absi(hash(str(c.get("iid", ""))))
		var side2: int = 1 if (h / choices.size()) % 2 == 0 else -1
		for k in choices.size():
			var card := str(choices[(h + k) % choices.size()])
			if not ctx["set"].is_empty() and not (ctx["set"] as Dictionary).has(card):
				continue
			if _place_at(ctx, b, "foot", card, side2):
				break


## 工坊件：铁砧/磨石=铁匠工位（门侧）。铁砧先左、磨石先右；同楼另一侧或下一座工坊。
static func _place_craft(ctx: Dictionary) -> void:
	var craft := _zone_list(ctx, "craft")
	if craft.is_empty():
		return
	for pair: Array in [["anvil", -1], ["grindstone", 1]]:
		var card := str(pair[0])
		var pref := int(pair[1])
		for b_v: Variant in craft:
			if _place_at(ctx, b_v, "door_side", card, pref):
				break


## 市集件：井=广场聚点，长椅井旁对置（village 起），摊/桌/果篮=市集面（多楼展开），
## 喷泉=镇起广场侧翼（小聚落没有）。
static func _place_market(ctx: Dictionary, tier: String) -> void:
	var market := _zone_list(ctx, "market")
	if market.is_empty():
		return
	var well := {}
	for b_v: Variant in market:
		var slots := _owner_slots(ctx, b_v, "square")
		for s_v: Variant in slots:
			if _try_slot(ctx, "well", s_v):
				well = s_v
				break
		if not well.is_empty():
			break
	if not well.is_empty() and tier != "hamlet":
		var cand: Array = []
		for b_v2: Variant in market:
			for s_v2: Variant in _owner_slots(ctx, b_v2, "square"):
				if not (ctx["used"] as Dictionary).has(str(s_v2["id"])):
					cand.append(s_v2)
		var wx := float(well.get("x", 0.0))
		cand.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			return absf(float(a.get("x", 0.0)) - wx) < absf(float(c.get("x", 0.0)) - wx))
		for card: String in ["bench_wood", "bench_stone"]:
			for s_v3: Variant in cand:
				if _try_slot(ctx, card, s_v3):
					break
	for card2: String in ["market_stall", "market_table", "produce_baskets"]:
		for b_v3: Variant in market:
			if _place_at(ctx, b_v3, "front", card2):
				break
	if tier in ["townlet", "town", "burgh", "city", "capital", "metropolis"]:
		for b_v4: Variant in market:
			if _place_at(ctx, b_v4, "fountain", "fountain_small"):
				break


## 旗帜：行政楼墙钩（贴楼）
static func _place_banner(ctx: Dictionary) -> void:
	for b_v: Variant in _zone_list(ctx, "core"):
		if _place_at(ctx, b_v, "wall", "banner", -1):
			return


## 街灯：按翼从街心向外，每隔 8~12 格占一对路缘槽之一（远/近两档交替，石/铁柱
## 逐盏轮换）；槽被占或放不下就跳过这一盏，不强行摆满。
static func _place_lamps(ctx: Dictionary, rng: RandomNumberGenerator, cfg: Dictionary) -> void:
	var lamp_cards: PackedStringArray = []
	for d: String in cfg.get("lamps", FURNITURE_LAMPS):
		if d != "lantern" and ((ctx["set"] as Dictionary).is_empty()
				or (ctx["set"] as Dictionary).has(d)):
			lamp_cards.append(d)
	if lamp_cards.is_empty():
		lamp_cards.append("lantern")
	var every: Vector2 = cfg.get("lamp_every", FURNITURE_LAMP_EVERY)
	var period := rng.randf_range(every.x, every.y)
	for sd: int in [-1, 1]:
		var ss: Array = []
		for s_v: Variant in ctx["slots"]:
			var s: Dictionary = s_v
			if str(s.get("type", "")) == "curb" and int(s.get("owner_side", 0)) == sd:
				ss.append(s)
		ss.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			var ra := int(a.get("owner_rank", 0))
			var rc := int(c.get("owner_rank", 0))
			if ra != rc:
				return ra < rc
			return int(a.get("order", 0)) < int(c.get("order", 0)))
		var last_x := INF
		var li := 0
		var i := 0
		while i < ss.size():
			var x0 := float((ss[i] as Dictionary).get("x", 0.0))
			var pair: Array = []
			while i < ss.size() and absf(float((ss[i] as Dictionary).get("x", 0.0)) - x0) < 0.01:
				pair.append(ss[i])
				i += 1
			if last_x != INF and absf(x0 - last_x) < period:
				continue
			# 远/近两档交替；先试偏好档，再试另一档（同 x 两档只容得下一盏）
			var prefer_near := li % 2 == 1
			pair.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
				var na := absf(float(a.get("z", 0.0)) - StreetSlots.Z_ROAD_NEAR) < 0.1
				var nc := absf(float(c.get("z", 0.0)) - StreetSlots.Z_ROAD_NEAR) < 0.1
				if na != nc:
					return na if prefer_near else nc
				return int(a.get("order", 0)) < int(c.get("order", 0)))
			for s_v2: Variant in pair:
				if _try_slot(ctx, lamp_cards[li % lamp_cards.size()], s_v2, "lamp"):
					last_x = x0
					li += 1
					break


## 街口件：路标守左街口、里程碑守右街口；从最外路缘槽往内找第一个放得下的。
static func _place_signs(ctx: Dictionary) -> void:
	for pair: Array in [["signpost", -1], ["milestone", 1]]:
		var card := str(pair[0])
		var sd := int(pair[1])
		var ss: Array = []
		for s_v: Variant in ctx["slots"]:
			var s: Dictionary = s_v
			if str(s.get("type", "")) != "curb" or int(s.get("owner_side", 0)) != sd:
				continue
			ss.append(s)
		# 最外 → 内；同 x 先远缘后近缘
		ss.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			var ra := int(a.get("owner_rank", 0))
			var rc := int(c.get("owner_rank", 0))
			if ra != rc:
				return ra > rc
			var ax := float(sd) * float(a.get("x", 0.0))
			var cx := float(sd) * float(c.get("x", 0.0))
			if absf(ax - cx) > 0.01:
				return ax > cx
			var fa := absf(float(a.get("z", 0.0)) - StreetSlots.Z_ROAD_FAR) < 0.1
			var fc := absf(float(c.get("z", 0.0)) - StreetSlots.Z_ROAD_FAR) < 0.1
			return fa and not fc)
		for s_v2: Variant in ss:
			if _try_slot(ctx, card, s_v2):
				break


## 按 instance_id 找归一化楼条目（空字典 = 未找到）
static func _find_building(ctx: Dictionary, iid: String) -> Dictionary:
	if iid == "":
		return {}
	for b_v: Variant in ctx["buildings"]:
		var b: Dictionary = b_v
		if str(b.get("iid", "")) == iid:
			return b
	return {}
