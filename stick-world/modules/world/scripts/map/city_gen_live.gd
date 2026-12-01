extends RefCounted
## 城市生成·清单生成域（CityGen.generate_from_city 的各段）——玩家主街＝聚落经济清单的投影。
##
## 与档位生成的本质区别：街上每一栋都对应清单里一座真实建成的建筑，**不做同卡去重、不做
## 舍弃**。档位生成「同卡全排 ≤ 2 张、落选不补」是为了多样性与一屏不重复，楼是选池给的；
## 清单这边一栋楼就是玩家亲手建的一栋，舍弃＝玩家建了的楼街上没有。多样性改由选卡时的
## 选池上限（只从该档 ZONE_POOLS 的卡里挑，组合卡不上街）与邻楼回避分级兜
## （city_gen_cards.card_for_runtime：同卡 / 同材质同层 / 同材质或同层的候选依次排后）。
##
## 增量稳定（进图 / 重建 / 加楼都不挪已有楼）：街心（行政厅）钉在 x=0，两翼按清单序
## （下标 0 离街心最近）从街心向外逐栋贴着排——每栋的位置只由「内侧已排的楼」决定，与
## 外侧后来的楼无关。间距恒为贴墙保底间隙 MIN_GAP（楼挨着楼往外长），不走成街规则的
## 随机开间：那套按整段预算校正贴建率，段尾多一栋会改动段内每一处间距。
##
## 不走的前排步骤（都是凑街）：档位选池、浮动建筑、杂物占格（主街改按楼脚件摆：
## 仓储 / 生产带每栋楼脚一件，见 _step_props）、刻意留白、前排 2 层补额。
## 保留的布景只有背景两层（天际线剪影，复用 _step_background_rows）：它是这套街景的地平线
## 机制——bg1 整排是主天际线、bg2/bg3 吸缝补洞到地平线，缺了 bg1 后两层会悬空透天
## （实测穿帮）。剪影不是聚落的楼：不物化、不上小地图，跨度随前排真实楼收（「后景只比
## 前景短几格」的装填契约）——前排几栋它就几栋宽，街长出来的地方身后是空的。
## 复用的管线段：街具落位与组装（city_gen_dress）、卡属性查询（city_gen_cards）。
## 纯静态纯函数：入参状态、出参结果，rng 显式传参。

const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")
const StreetDress := preload("res://modules/world/scripts/map/city_gen_dress.gd")
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
## 地块参数（侧院 widening x 间距；进深/退线/路缘开口在组装域消费）
const StreetPlot := preload("res://modules/world/scripts/map/city_gen_plot.gd")

## 街宽下限（格）＝ city_gen_seq.TIERS.townlet.cells（townlet 档的名义街宽；单测钉两者相等）。
## 为什么要下限：街宽本来＝楼排完的自然跨度 + 墙留边，楼很少时两三栋只占三十来格——墙会
## 贴到楼脚，街窄成一条走廊，城门 / 野地窗 / 台面挤成一团，也没地方往外长。下限让开局的
## 小聚落也围出一圈城内空地（墙随楼长才外移；下限只在头几栋时生效）。
const MIN_WIDTH_CELLS := 112


## 步骤 A：清单条目 → 前排落位。
## left / right：经济清单的两翼，条目 {type, instance_id[, storeys]}，下标 0 离街心最近；
## hall：街心的行政厅（同构条目），空字典＝无厅（两翼仍从原点向外排）。
## pool：该档选池六区卡名合并去重（card_for_runtime 的候选上限；组合卡只从它上街）；
##       空＝不限（全库，档位街以前的选卡口径）。
## 返回 {"placements": [{def, x, w, zone, instance_id, econ_type, storeys, own}],
##       "zones": {分区: 该分区首栋的 x}, "width_cells": int}。
static func _step_place(left: Array, right: Array, hall: Dictionary,
		widths: Dictionary, meta: Dictionary, pool: Array = []) -> Dictionary:
	var placements: Array = []
	var zones: Dictionary = {}
	var hall_half := 0.0
	var hall_card := ""
	if not hall.is_empty():
		hall_card = Cards.card_for_runtime(str(hall.get("type", "town_hall")),
				str(hall.get("instance_id", "hall")), int(hall.get("storeys", 1)), [], widths, meta,
				pool)
		var hw := float(widths.get(hall_card, 12.0))
		hall_half = hw * 0.5
		placements.append(_entry(hall_card, 0.0, hw, "core", hall, widths))
		zones["core"] = 0.0
	var reach := hall_half   # 街心到最外一楼画面外沿（格）
	for wing: Array in [[-1, left], [1, right]]:
		var edge := hall_half   # 该翼已排到哪（距街心）
		var neighbor: Array = [hall_card] if hall_card != "" else []
		var wing_list: Array = wing[1]
		for rank in wing_list.size():
			var e_v: Variant = wing_list[rank]
			var e: Dictionary = e_v if e_v is Dictionary else {}
			var card := Cards.card_for_runtime(str(e.get("type", "")),
					str(e.get("instance_id", "")), int(e.get("storeys", 1)), neighbor, widths, meta,
					pool)
			var w := float(widths.get(card, 8.0))
			# 侧院（地块参数域）：本栋 inner 侧的窄院，贴墙段由 MIN_GAP + 侧院给出
			var side_gap := StreetPlot.side_gap_for(card, rank, int(wing[0]))
			# 中心吸附整格：向上取整——间隙只增不减，保底间隙与侧院都不会被取整吃掉
			var x := ceilf(edge + StreetLayout.MIN_GAP + side_gap + w * 0.5)
			edge = x + w * 0.5
			var zone := Cards.zone_of(Cards.family(card))
			if not zones.has(zone):
				zones[zone] = float(wing[0]) * x
			placements.append(_entry(card, float(wing[0]) * x, w, zone, e, widths, rank,
					int(wing[0])))
			neighbor = [card]   # 下一栋的内侧邻楼 = 这一栋
		reach = maxf(reach, edge)
	# 街宽：墙线到街心的距离取「下限半宽 / 左翼触达 / 右翼触达」里最大者，再加墙留边。
	# 两翼等长时即排布域口径「建筑排完的自然跨度 + 墙留边」；厅钉在原点而两翼不等长时，
	# 短的一侧城内留空（那是往后长的地方），长的一侧不能被截在墙外
	var half := maxi(int(MIN_WIDTH_CELLS * 0.5), ceili(reach + StreetLayout.WALL_MARGIN))
	return {"placements": placements, "zones": zones, "width_cells": half * 2}


static func _entry(card: String, x: float, w: float, zone: String, e: Dictionary,
		widths: Dictionary, rank: int = -1, side: int = 0) -> Dictionary:
	var type := str(e.get("type", ""))
	return {"def": card, "x": x, "w": w, "zone": zone, "plot_rank": rank, "plot_side": side,
		"instance_id": str(e.get("instance_id", "")), "econ_type": type,
		"storeys": maxi(1, int(e.get("storeys", 1))),
		"own": not Cards.runtime_uses_fallback(type, widths)}


## 步骤 B：背景剪影——复用 _step_background_rows（卡取档位池，按前排分区锚点落、适配
## 装填进前排跨度内）。只是地平线布景，不代表聚落拥有的楼；随机源独立于街具（各段
## 各一个 rng），前排多一栋不会连带改动已有街具的灯距。
static func _step_backdrop(tier: String, placements: Array, widths: Dictionary,
		rng: RandomNumberGenerator) -> Dictionary:
	var conf: Dictionary = SeqPlan.resolve_profile(tier)
	return StreetLayout._step_background_rows(conf["pools"], widths, placements, rng)


## 步骤 C：街具落位——复用档位生成的 _step_street_props（每件道具都有功能理由：旗帜在
## 行政楼前、铁砧磨石跟铁匠、灯沿街、路标里程碑守街口）。分区锚点只认该分区**首栋**
## （最靠街心）：清单往外长时已有街具不挪。空街不摆（灯与街口件都因楼而起）。
## 楼脚杂物（档位街走「杂物占格」随建筑序列整格排布，主街没有那一段）：仓储 / 生产带
## 每栋楼脚一件，按楼整理成 clutter_at 传下去——位置只由该楼的 x / 面宽 / 座号决定，
## 已有楼不挪 → 已有杂物不挪（加楼只增不改）。落位分带交给 dress：台面楼踩 1.55，
## 路面楼（GROUND_DEFS 的 barn / cottage，楼卡在 z=2.4）落到楼卡之前（z = 楼 z + 0.35）。
static func _step_props(tier: String, placed: Dictionary, prop_fp: Dictionary,
		prop_set: Dictionary, rng: RandomNumberGenerator) -> Array:
	var placements: Array = placed["placements"]
	if placements.is_empty():
		return []
	var pools: Dictionary = {}
	for zone: String in placed["zones"]:
		pools[zone] = []
	var clutter_at: Array = []
	for p: Dictionary in placements:
		var zone2 := str(p.get("zone", ""))
		if not StreetDress.PLAT_CLUTTER.has(zone2):
			continue
		# 只认真楼：占格空档与占格杂物件（档位街专用条目）不是楼，楼脚没处摆
		if bool(p.get("clutter", false)) or bool(p.get("gap", false)):
			continue
		# 楼的落位 z 与第 7 步出卡同源（街心厅 rank=-1 按座号 0 取；路面楼分带在 dress）：
		# 路面楼（GROUND_DEFS 的 barn / cottage）的楼脚件要落到楼卡之前，档里带上 z 与
		# ground 让 dress 分带
		var card := str(p["def"])
		var rank := int(p.get("plot_rank", -1))
		var sd := 0 if rank < 0 else int(p.get("plot_side", -1 if float(p["x"]) < 0.0 else 1))
		var plot := StreetPlot.plot_for(card, maxi(rank, 0), sd)
		var ground := StreetDress.GROUND_DEFS.has(card.rsplit("_w", true, 1)[0])
		clutter_at.append({"x": float(p["x"]), "w": float(p["w"]), "zone": zone2,
			"iid": str(p.get("instance_id", "")),
			"z": StreetDress.GROUND_Z if ground else float(plot["z"]),
			"ground": ground})
	return StreetDress._step_street_props(tier, pools, prop_fp, prop_set, placements,
			placed["zones"], int(placed["width_cells"]), rng, clutter_at)


## 步骤 D：组装——复用 _step_assemble，再把前排条目与落位一一对位回填经济身份。兜底
## 出卡的条目（own=false：外观借的别族的卡）def 改记经济类型本名：def 是物化与岗位归族
## 的输入，留着被借的族名会让训练场被当成兵营去配对。
static func _step_assemble(tier: String, seed_v: int, prop_fp: Dictionary,
		placed: Dictionary, bg_rows: Dictionary, props: Array) -> Dictionary:
	var placements: Array = placed["placements"]
	var plan := StreetDress._step_assemble(tier, seed_v, prop_fp, placements, bg_rows, props,
			int(placed["width_cells"]))
	for i in placements.size():
		var p: Dictionary = placements[i]
		var b: Dictionary = plan["buildings"][i]
		b["instance_id"] = p["instance_id"]
		b["econ_type"] = p["econ_type"]
		b["storeys"] = p["storeys"]
		if not bool(p["own"]):
			b["def"] = p["econ_type"]
	return plan
