extends RefCounted
## 城市生成·街具与组装域（city_gen 管线第 6~7 段，由 CityGen.generate 编排）。
## 职责：街具/道具落位（地块插槽制：先占槽、再 AABB 兜底）→ 前排/背景组装成
## layout_data 契约 → 产物级重叠修复。
## 纯静态纯函数：入参状态、出参结果；地块几何口径（FURNITURE_*/门脸/地面卡名单）
## 属主在本文件，插槽与落位算法在 city_gen_slots / city_gen_props。

## 间距口径属主在排布域（产物级修复沿用同一间隙承诺）
const StreetLayout := preload("res://modules/world/scripts/map/city_gen_layout.gd")
## 卡属性查询层（壳体卡的 def 归族走 family，见 _step_assemble）
const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
## 地块参数域（进深/退线/侧院/路缘开口；组装段按座号解析并写回条目）
const StreetPlot := preload("res://modules/world/scripts/map/city_gen_plot.gd")
## 地块插槽域（槽类型/容量/门格走廊/AABB）
const StreetSlots := preload("res://modules/world/scripts/map/city_gen_slots.gd")
## 街具落位域（先占插槽、再兜底检测）
const StreetProps := preload("res://modules/world/scripts/map/city_gen_props.gd")

## 有门脸的建筑（门前短径 + 门格走廊）：店面/工坊/行政阶梯/驿站族
const DOOR_DEFS := ["guildhall", "gatehouse", "shop", "tavern", "smithy1", "council_hall",
	"town_hall", "governor_palace", "imperial_palace", "inn_post", "coach_house",
	"shop_butchery", "shop_carpenter", "shop_tailor", "shop_weapons", "shop_books",
	"shop_jeweller", "shop_apothecary"]
const GROUND_DEFS := ["barn", "cottage"]

## 街具（2026-09-16 创始人定案：小件全撤、常识重摆）——**每件道具必须有
## 功能理由**：铁砧/磨刀石=铁匠工位（贴楼）、井=市集聚点、摊/桌/果篮=市集面、
## 旗帜=行政楼前（贴楼）、长椅=井旁对置（village 起）、喷泉=镇起广场位、
## 路标/里程碑=街口、灯=沿街照明、杂物堆=仓储/生产带楼脚件。
## 落位制：**先占地块插槽、再 AABB 兜底**（插槽与类别表见 city_gen_slots /
## city_gen_props）——道具挂在门口两侧 / 墙钩 / 楼脚 / 院角 / 路缘 / 市集面等
## 槽上；槽被占或放不下就跳过，不强行摆满（灯柱尤其）。
const FURNITURE_LAMP_EVERY := StreetProps.FURNITURE_LAMP_EVERY
const FURNITURE_LAMPS := StreetProps.FURNITURE_LAMPS
## 街具纵深（格）：台面带功能件 1.55 贴楼脚；路面带两档（远缘 / 近缘）
const FURNITURE_Z_PLAT := StreetSlots.Z_PLAT
const FURNITURE_Z_ROAD_FAR := StreetSlots.Z_ROAD_FAR
const FURNITURE_Z_ROAD_NEAR := StreetSlots.Z_ROAD_NEAR
## 楼脚杂物（仓储 / 生产两带每栋楼脚一件）：名单与档位街「杂物占格」段同源
const PLAT_CLUTTER := StreetProps.PLAT_CLUTTER
## 落地面卡（GROUND_DEFS：谷仓 / 村舍）的楼位 z：它们摆在 z=2.4 路面带（比台面带更靠前）；
## 台面楼的最终 z 在 _apply_plots 里按地块退线重写（本常量只作路面/台面分带判据）。
const GROUND_Z := 2.4


## 前排楼的落位 z（第 7 步出卡与主街楼脚杂物共用同一公式/常量——楼脚件按楼的真实落位
## z 决定自己摆在哪一带：路面楼要落到楼卡之前，见 _step_street_props 的杂物段）。
## 台面楼的 z 在 _apply_plots 里按地块退线重写（本函数给的是**分带判据**：路面楼取
## GROUND_Z；台面楼取旧式抖动值，只用于「台面/路面」两级分带，不作最终落位）。
static func building_z(card: String, x: float) -> float:
	var base: String = card.rsplit("_w", true, 1)[0]
	return GROUND_Z if base in GROUND_DEFS else 0.45 + fposmod(absf(x) * 0.618, 0.85)


## 步骤 6：街具/道具落位（props 数组，layout_data 契约的 props 字段）。
## 落位算法在 city_gen_props：先占插槽（city_gen_slots 按地块给出），再 AABB 兜底。
## clutter_at：楼脚杂物清单（元素 {x, w, zone, iid, z, ground}），由主街清单生成整理
## （city_gen_live._step_props）；档位街不传（它的杂物走「杂物占格」段）。
static func _step_street_props(tier: String, pools: Dictionary, prop_fp: Dictionary,
		prop_set: Dictionary, placements: Array, _zone_anchor: Dictionary,
		_width_cells: int, rng: RandomNumberGenerator, clutter_at: Array = []) -> Array:
	var buildings := _front_buildings(placements)
	# 序列杂物占格段先入账（台面带；z 与第 7 步出卡公式同源）：插槽件 AABB 避让它们
	var obstacles: Array = []
	for p: Dictionary in placements:
		if not bool(p.get("clutter", false)):
			continue
		var fp0: Array = prop_fp.get(str(p["def"]), [2.0, 1.5])
		var cz0: float = clampf(0.42 + float(fp0[1]) * 0.45, 0.42, 1.75)
		obstacles.append({"aabb": StreetSlots.aabb(float(p["x"]), cz0,
			Vector2(float(p["w"]) * 0.5, maxf(float(fp0[1]), 1.5) * 0.5))})
	return StreetProps.place(tier, pools, prop_fp, prop_set, buildings, rng, clutter_at,
		obstacles, {"clutter": PLAT_CLUTTER, "lamps": FURNITURE_LAMPS,
			"lamp_every": FURNITURE_LAMP_EVERY})


## 排布条目 → 归一化楼条目（插槽域入口）：跳过杂物 / 空档槽；地块参数按
## StreetPlot 与排布同一把钥匙（卡名 + 座号 + 街侧）取，与 _apply_plots 写回一致。
## gate 只贡献门格走廊与街口槽；ground（barn/cottage）留路面带、不设路缘开口。
static func _front_buildings(placements: Array) -> Array:
	var out: Array = []
	for p: Dictionary in placements:
		if bool(p.get("clutter", false)) or bool(p.get("gap", false)):
			continue
		var card := str(p["def"])
		var base := card.rsplit("_w", true, 1)[0]
		var rank := int(p.get("plot_rank", -1))
		var side: int = 0 if rank < 0 else int(p.get("plot_side", 0))
		var ground := GROUND_DEFS.has(base)
		var gate := Cards.family(card) == "gatehouse"
		var z := 0.0
		var cut := false
		var cw := 0.0
		var spur := 0.0
		if gate:
			z = building_z(card, float(p["x"]))
		elif ground:
			z = GROUND_Z
		else:
			var plot := StreetPlot.plot_for(card, maxi(rank, 0), side)
			z = float(plot["z"])
			cut = bool(plot["curb_cut"])
			cw = float(plot["curb_w"])
			spur = float(plot["spur"])
		out.append({
			"card": card, "x": float(p["x"]), "cells": float(p["w"]), "z": z,
			"door": bool(p.get("door", false)) or base in DOOR_DEFS,
			"ground": ground, "gate": gate,
			"curb_cut": cut, "curb_w": cw, "spur": spur,
			"plot_rank": rank, "plot_side": side, "zone": str(p.get("zone", "")),
			"iid": str(p.get("instance_id", "")),
		})
	return out


## 步骤 7：组装（row0=前排，row1/2=背景两层）+ 产物级重叠修复。
## props 传入即接管：杂物占格件在此并入 props（与建筑同 Z 台面带出卡）。
static func _step_assemble(tier: String, seed_v: int, prop_fp: Dictionary,
		placements: Array, bg_rows: Dictionary, props: Array,
		width_cells: int) -> Dictionary:
	var buildings: Array = []
	for p: Dictionary in placements:
		var d: String = str(p["def"])
		if bool(p.get("gap", false)):
			continue   # 一格空位：只占格不出卡
		# 建筑间杂物：与建筑同 Z 带（台面带内，z 按卡自身 footprint 纵深推导——
		# 浅卡贴楼脚、深卡略靠前），占格坐标随排布来；occ_cells=占格宽，
		# 渲染端据此把杂物并进 F3 建筑辅助线（双黄线，与建筑同口径）
		if bool(p.get("clutter", false)):
			var fp: Array = prop_fp.get(d, [2.0, 1.5])
			var cz: float = clampf(0.42 + float(fp[1]) * 0.45, 0.42, 1.75)
			props.append({"card": d, "x": snappedf(float(p["x"]), 0.1),
				"z": snappedf(cz, 0.01), "plat": true, "occ_cells": float(p["w"])})
			continue
		var base: String = d.rsplit("_w", true, 1)[0]
		var z: float = building_z(d, float(p["x"]))
		# 壳体卡的功能由开口决定（door_win→cottage/house、door_forge→smithy1~4、
		# gate→warehouse、open_stall→shop）：物化/归族用的 def 取 family(完整卡名)
		# ——同张壳体卡在不同开口下是不同功能，def 不能只去 _wN（那样 door_forge
		# 与门+窗的同壳卡归成同一 def）。外观仍走 card 字段的完整卡名，不变壳。
		var def_f: String = Cards.family(d) if d.begins_with("shell_") else base
		buildings.append({"card": d, "def": def_f, "x": snappedf(float(p["x"]), 0.01),
			"cells": snappedf(float(p["w"]), 0.01), "row": 0,
			"door": bool(p.get("door", false)) or base in DOOR_DEFS, "z": snappedf(z, 0.01),
			"plot_rank": int(p.get("plot_rank", -1)), "plot_side": int(p.get("plot_side", 0))})
	for row: int in [1, 2]:
		for b: Dictionary in bg_rows[row]:
			var d2: String = str(b["def"])
			# 背景 x 向上取 0.01（不用 snappedf）：装填链的标称间隙恰为 MIN_GAP，
			# 向下取整会把间隙缩到 0.59（触发下游"零重叠保距"断言误报/修复级联）；
			# 向上取整间隙只增不减，右缘最多 +0.01 格
			# def 同前排口径：壳体卡按开口归族（背景排虽不物化，def 口径不分排）
			buildings.append({"card": d2,
				"def": Cards.family(d2) if d2.begins_with("shell_") else d2.rsplit("_w", true, 1)[0],
				"x": ceilf(float(b["x"]) * 100.0) / 100.0,
				"cells": snappedf(float(b["w"]), 0.01),
				"row": row, "door": false})
	var plan := {"cell_w": 32, "width_cells": width_cells, "tier": tier, "seed": seed_v,
		"buildings": buildings, "props": props, "trees": []}
	_apply_plots(buildings)
	_repair_rows(plan)
	return plan


## 前排地块参数（进深/退线/侧院/路缘开口）：按排布域给的 plot_rank（本侧由内向外
## 的座号）取 StreetPlot.plot_for——与排布/清单两处算 x 时同一把钥匙，记录值与实际
## 间隙/退线不会错位；街心厅（plot_rank=-1）按 side 0 的 0 号座取，不占左右侧座号。
## 进深共享组：与内侧邻楼族区间相交且哈希命中时继承其进深（同 plot 组）；随后按退线
## 重写台面楼 z。路面楼（GROUND_DEFS：barn/cottage）不参与退线，留在路面带 GROUND_Z，
## 也不设路缘开口（楼本身已在路面带上）。城门是城防锚点，跳过不参与。
static func _apply_plots(buildings: Array) -> void:
	var sides := {-1: [], 1: [], 0: []}
	for b_v: Variant in buildings:
		var b: Dictionary = b_v
		if int(b.get("row", 0)) != 0 or Cards.family(str(b["card"])) == "gatehouse":
			continue
		var rank := int(b.get("plot_rank", -1))
		var sd: int = 0 if rank < 0 else (1 if int(b.get("plot_side", 1)) > 0 else -1)
		(sides[sd] as Array).append(b)
	for sd: int in [-1, 1, 0]:
		var bs: Array = sides[sd]
		bs.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
			return int(a.get("plot_rank", 0)) < int(c.get("plot_rank", 0)))
		var prev_depth := 0.0
		var prev_range := Vector2.ZERO
		var group := -1
		for rank in bs.size():
			var b: Dictionary = bs[rank]
			var card := str(b["card"])
			var fam := Cards.family(card)
			var plot := StreetPlot.plot_for(card, maxi(int(b.get("plot_rank", rank)), 0), sd)
			var dr := StreetPlot.depth_range(fam)
			var join: bool = rank > 0 and group >= 0 and bool(plot["join_depth"]) \
					and StreetPlot.ranges_overlap(dr, prev_range)
			if join:
				plot["depth_m"] = prev_depth
				plot["depth"] = snappedf(prev_depth / StreetPlot.M_PER_CELL, 0.01)
			else:
				group += 1
			plot["plot_group"] = "%d:%d" % [sd, group]
			plot.erase("join_depth")
			if GROUND_DEFS.has(card.rsplit("_w", true, 1)[0]):
				plot["setback"] = 0.0
				plot["z"] = GROUND_Z
				plot["curb_cut"] = false
				plot["curb_w"] = 0.0
				plot["spur"] = 0.0
			for k: String in plot:
				b[k] = plot[k]
			prev_depth = float(plot["depth_m"])
			prev_range = dr


## 产物级修复：同排逐栋推挤，画面间隙保底（重叠不可能出现在产物里）；
## 推挤落点向上取整——前排已是整格吸附口径，修复不把中心拉回分数位
static func _repair_rows(plan: Dictionary) -> void:
	var rows: Dictionary = {}
	for b: Variant in plan["buildings"]:
		var row: int = int(b["row"])
		if not rows.has(row):
			rows[row] = []
		rows[row].append(b)
	for row: int in rows:
		var bs: Array = rows[row]
		bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		for i in range(1, bs.size()):
			var need: float = float(bs[i - 1]["x"]) + float(bs[i - 1]["cells"]) * 0.5 + StreetLayout.MIN_GAP + float(bs[i]["cells"]) * 0.5
			# 容差 0.02：只修真重叠——恰等于 MIN_GAP 的标称间隙经 snappedf(0.01)
			# 双侧取整最多缩水 0.02 格（视觉零差），无容差会误触发逐级 ceilf
			# 级联，把整排平移顶出目标跨度（实测 metropolis 档级联 +7.7 格越墙）
			if float(bs[i]["x"]) < need - 0.02:
				bs[i]["x"] = snappedf(ceilf(need), 0.01)
