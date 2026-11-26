extends Node
## city_variety_audit.gd —— 城市街景「体量与多样性」审计工装（tests/dev，headless）。
##
## 量什么（每条街 = CityGen plan 的前排，按 x 排序、不含两端城门楼）：
##   栋数 / 平均宽度（米，名义档宽与画面宽各一） / 宽度分布 / 层数分布 / 功能种类数 /
##   沿街覆盖率（Σ画面宽 ÷ 街长）/ 相邻间距分布 / 同一张卡最大重复次数 /
##   最长「同宽同层」连续段 / 一屏（80 格）内单卡最多出现次数与不同卡占比下限。
## 数字只读 plan 与卡库元数据，不渲染——给「建筑规制与模块化拼接」设计当现状基线，
## 也给选池/摆街改动当回归尺。
##
## 跑法::
##   godot --headless --path stick-world res://tests/dev/city_variety_audit.tscn -- \
##     [--ingame] [--tiers=all|town,city] [--seeds=11,22,33] [--out=<json>] [--detail]
##   --ingame  游戏内真实可达的街：map_id → 档（Hd2dStreetMap.SETTLEMENT_TIERS，
##             主街/村B 用壳场景默认 townlet）+ 种子 hash("city:"+map_id)，与进图同源
##   --detail  逐街打印分布明细
##   --gen=<生成器脚本路径>  换一版 CityGen 来量（须暴露 static generate(tier, seed,
##             props)）；对照不同提交/分支的现状时用，缺省 = 在役生成器
## 缺省只跑 --ingame。

const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")
const SeqPlan := preload("res://modules/world/scripts/map/city_gen_seq.gd")
const StreetMap := preload("res://modules/world/scripts/map/hd2d_street_map.gd")

## 比例锚：1 格（32px）≈ 0.42 米（《写实PBR规范》§8.7 换算锚）
const M_PER_CELL := 0.42
## 一屏视宽（格）：zoom 1.0 下 1920×1080 ≈ 80 格
const SCREEN_CELLS := 80.0
const GATE_CARD := "gatehouse_w8"

## 各管线 def 的层数：墙高 ÷ 标准层高 205px 四舍五入（墙高取
## `tools/blender_buildings/city_layout.py` 的 `DEFS.wall_h`）。不在该表的按装配器：
## rowhouse 三层（ROWHOUSE_TIERS.storeys）、cathedral_w8 小礼拜堂一层 / w16 教堂两层、
## abbey 两层。店种立面变体卡（shop_*）同载体 shop 一层。
const FLOORS_BY_DEF := {
	"cottage": 1, "house": 1, "townhouse": 2, "rowhouse": 3, "tavern": 2, "bakery": 2,
	"shop": 1, "guildhall": 2, "hayloft": 2, "smithy1": 1, "smithy2": 1, "smithy3": 1,
	"smithy4": 1, "tower": 2, "gatehouse": 1, "shelter": 1, "barn": 1, "stable": 1,
	"windmill": 1, "mage_tower": 3, "alchemy": 1, "library": 2, "barracks": 2,
	"warehouse": 1, "council_hall": 1, "town_hall": 2, "governor_palace": 3,
	"imperial_palace": 3, "belfry": 2, "mint": 2, "waystation": 1, "inn_post": 2,
	"coach_house": 1, "academy": 2, "observatory": 2, "flower_shop": 1,
}
const FLOORS_BY_CARD := {"cathedral_w8": 1, "cathedral_w16": 2, "abbey_w24": 2}

var _detail := false
## 在役生成器（--gen= 可换）
var _gen: GDScript = CityGen


func _ready() -> void:
	var jobs: Array = []
	var tiers: Array = []
	var seeds: Array[int] = []
	var out_path := ""
	for a: String in OS.get_cmdline_user_args():
		if a == "--ingame":
			for mid: String in StreetMap.DIRECT_LAYOUT_MAP_IDS:
				jobs.append({"label": mid, "tier": "townlet", "seed": hash("city:" + mid)})
			for mid: String in StreetMap.SETTLEMENT_TIERS:
				jobs.append({"label": mid, "tier": str(StreetMap.SETTLEMENT_TIERS[mid]),
					"seed": hash("city:" + mid)})
		elif a.begins_with("--tiers="):
			var v: String = a.get_slice("=", 1)
			tiers = SeqPlan.TIERS.keys() if v == "all" else v.split(",")
		elif a.begins_with("--seeds="):
			for s: String in a.get_slice("=", 1).split(","):
				seeds.append(int(s))
		elif a.begins_with("--out="):
			out_path = a.get_slice("=", 1)
		elif a == "--detail":
			_detail = true
		elif a.begins_with("--gen="):
			_gen = load(a.get_slice("=", 1))
	if not tiers.is_empty():
		if seeds.is_empty():
			seeds = [11, 22, 33]
		for t: String in tiers:
			for s: int in seeds:
				jobs.append({"label": "%s/s%d" % [t, s], "tier": t, "seed": s})
	if jobs.is_empty():
		print("[audit] 没有可量的街（给 --ingame 或 --tiers=）")
		get_tree().quit(1)
		return

	var props: Dictionary = CityGen.prop_names()
	var meta: Dictionary = {}
	for c: Variant in CityGen._read_meta("proto25d/cards.json"):
		meta[str(c["card"])] = c
	var streets: Array = []
	for j: Dictionary in jobs:
		var plan: Dictionary = _gen.generate(str(j["tier"]), int(j["seed"]), props)
		var rec: Dictionary = _measure(plan, meta)
		rec["label"] = str(j["label"])
		rec["tier"] = str(j["tier"])
		rec["seed"] = int(j["seed"])
		streets.append(rec)
	_print_table(streets)
	if _detail:
		for r: Dictionary in streets:
			print("  %s: %s" % [r["label"], JSON.stringify({
				"widths": r["width_hist"], "floors": r["floor_hist"], "gaps": r["gap_hist"]})])
	if not out_path.is_empty():
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"m_per_cell": M_PER_CELL, "streets": streets}, "  "))
		f.close()
		print("[audit] JSON -> %s" % out_path)
	get_tree().quit(0)


## 单街度量。plan 前排条目含 card/x（中心，格）/cells（画面宽，格）/def。
func _measure(plan: Dictionary, meta: Dictionary) -> Dictionary:
	var bl: Array = []
	for b: Variant in plan["buildings"]:
		if int(b["row"]) == 0 and str(b["card"]) != GATE_CARD:
			bl.append(b)
	bl.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	var n := bl.size()
	var width_hist: Dictionary = {}
	var floor_hist: Dictionary = {}
	var gap_hist: Dictionary = {}
	var cards: Dictionary = {}
	var families: Dictionary = {}
	var floors: Array[int] = []
	var nominal: Array[int] = []
	var sum_nominal := 0.0
	var sum_pic := 0.0
	var sum_gap := 0.0
	for b: Variant in bl:
		var card: String = str(b["card"])
		var m: Dictionary = meta.get(card, {})
		var nom: int = int(m.get("cells", int(roundf(float(b["cells"])))))
		var def: String = str(b["def"])
		var fl: int = int(m.get("floors", 0))
		if fl == 0:
			fl = int(FLOORS_BY_CARD.get(card, FLOORS_BY_DEF.get(_family(def), 1)))
		nominal.append(nom)
		floors.append(fl)
		sum_nominal += float(nom)
		sum_pic += float(b["cells"])
		width_hist[nom] = int(width_hist.get(nom, 0)) + 1
		floor_hist[fl] = int(floor_hist.get(fl, 0)) + 1
		cards[card] = int(cards.get(card, 0)) + 1
		families[_family(def)] = true
	# 相邻间距（画面宽口径 = 檐口到檐口）：贴墙 <1 格 / 窄巷 1~3 格 / 院落 ≥3 格
	for i in range(1, n):
		var g: float = (float(bl[i]["x"]) - float(bl[i]["cells"]) * 0.5) \
			- (float(bl[i - 1]["x"]) + float(bl[i - 1]["cells"]) * 0.5)
		var k: String = "贴墙<1格" if g < 1.0 else ("窄巷1~3格" if g < 3.0 else "院落≥3格")
		gap_hist[k] = int(gap_hist.get(k, 0)) + 1
		sum_gap += g
	var max_repeat := 0
	for c: Variant in cards:
		max_repeat = maxi(max_repeat, int(cards[c]))
	# 最长「同宽同层」连续段
	var run := 1
	var longest := 1 if n > 0 else 0
	for i in range(1, n):
		run = run + 1 if nominal[i] == nominal[i - 1] and floors[i] == floors[i - 1] else 1
		longest = maxi(longest, run)
	# 一屏（80 格）滑窗：窗左沿取每栋楼的左沿，统计窗内单卡最多出现次数与不同卡占比
	var max_card_in_screen := 0
	var min_distinct_share := 1.0
	for i in n:
		var left: float = float(bl[i]["x"]) - float(bl[i]["cells"]) * 0.5
		var in_win: Dictionary = {}
		var cnt := 0
		for j in range(i, n):
			if float(bl[j]["x"]) + float(bl[j]["cells"]) * 0.5 > left + SCREEN_CELLS:
				break
			var cj: String = str(bl[j]["card"])
			in_win[cj] = int(in_win.get(cj, 0)) + 1
			cnt += 1
		if cnt > 0:
			for cj: Variant in in_win:
				max_card_in_screen = maxi(max_card_in_screen, int(in_win[cj]))
			min_distinct_share = minf(min_distinct_share, float(in_win.size()) / float(cnt))
	var street: float = float(plan["width_cells"])
	var pitch: float = (float(bl[n - 1]["x"]) - float(bl[0]["x"])) / float(maxi(n - 1, 1)) if n > 1 else 0.0
	return {
		"n": n, "street_cells": street,
		"avg_nominal_m": (sum_nominal / n if n > 0 else 0.0) * M_PER_CELL,
		"max_nominal_m": (float(nominal.max()) if n > 0 else 0.0) * M_PER_CELL,
		"avg_pic_m": (sum_pic / n if n > 0 else 0.0) * M_PER_CELL,
		"avg_pitch_m": pitch * M_PER_CELL,
		"coverage": (sum_pic / street if street > 0.0 else 0.0),
		"avg_gap_m": (sum_gap / (n - 1) if n > 1 else 0.0) * M_PER_CELL,
		"kinds": families.size(), "distinct_cards": cards.size(),
		"max_repeat": max_repeat, "longest_same_run": longest,
		"max_card_in_screen": max_card_in_screen,
		"min_distinct_share_in_screen": min_distinct_share,
		"width_hist": width_hist, "floor_hist": floor_hist, "gap_hist": gap_hist,
	}


## 功能族：店种立面变体（shop_books 等）归 shop
func _family(def: String) -> String:
	return "shop" if def.begins_with("shop_") else def


func _pct(x: float) -> String:
	return "%.0f%%" % (x * 100.0)


func _hist(h: Dictionary, unit: String) -> String:
	var keys: Array = h.keys()
	keys.sort()
	var parts: Array[String] = []
	for k: Variant in keys:
		parts.append("%s%s×%d" % [str(k), unit, int(h[k])])
	return " ".join(parts)


func _print_table(streets: Array) -> void:
	print("比例锚 1 格 = %.2f 米；一屏 = %d 格；间距按画面宽（檐口到檐口）计" % [
		M_PER_CELL, int(SCREEN_CELLS)])
	print("%-20s %4s %14s %8s %7s %5s %6s %22s %6s %6s %6s" % [
		"街", "栋数", "平均宽 名义/画面", "均间距", "覆盖", "种类", "单卡重", "间距分布", "同宽层", "屏内重", "屏内异"])
	for r: Dictionary in streets:
		print("%-20s %4d %6.1f/%-6.1f %8.1f %7s %5d %6d %22s %6d %6d %6s" % [
			r["label"], int(r["n"]), float(r["avg_nominal_m"]), float(r["avg_pic_m"]),
			float(r["avg_gap_m"]), _pct(float(r["coverage"])), int(r["kinds"]),
			int(r["max_repeat"]), _dist(_d(r["gap_hist"])), int(r["longest_same_run"]),
			int(r["max_card_in_screen"]), _pct(float(r["min_distinct_share_in_screen"]))])
	# 按档汇总（同档多条街取均值）
	var by_tier: Dictionary = {}
	for r: Dictionary in streets:
		if not by_tier.has(r["tier"]):
			by_tier[r["tier"]] = []
		(by_tier[r["tier"]] as Array).append(r)
	print("--- 按档汇总（均值）")
	for t: Variant in by_tier:
		var rs: Array = by_tier[t]
		var acc: Dictionary = {}
		var width_hist: Dictionary = {}
		var floor_hist: Dictionary = {}
		for r: Dictionary in rs:
			for k: String in ["n", "avg_nominal_m", "avg_pic_m", "avg_pitch_m", "coverage",
					"avg_gap_m", "kinds", "max_repeat", "longest_same_run",
					"max_card_in_screen"]:
				acc[k] = float(acc.get(k, 0.0)) + float(r[k])
			for hk: Variant in r["width_hist"]:
				width_hist[hk] = int(width_hist.get(hk, 0)) + int(r["width_hist"][hk])
			for hk: Variant in r["floor_hist"]:
				floor_hist[hk] = int(floor_hist.get(hk, 0)) + int(r["floor_hist"][hk])
		var m: float = float(rs.size())
		print("%-10s %d 条 | 栋数 %.1f | 名义宽 %.1f 米 画面宽 %.1f 米 | 均间距 %.1f 米 | 覆盖 %s | 种类 %.1f | 单卡重 %.1f | 同宽层连续 %.1f | 屏内单卡 %.1f" % [
			str(t), int(m), float(acc["n"]) / m, float(acc["avg_nominal_m"]) / m,
			float(acc["avg_pic_m"]) / m, float(acc["avg_gap_m"]) / m,
			_pct(float(acc["coverage"]) / m), float(acc["kinds"]) / m,
			float(acc["max_repeat"]) / m, float(acc["longest_same_run"]) / m,
			float(acc["max_card_in_screen"]) / m])
		print("           宽度分布(格): %s   层数分布: %s" % [
			_hist(width_hist, "格"), _hist(floor_hist, "层")])


## Variant → Dictionary（JSON 式字典取值后的显式定型）
func _d(v: Variant) -> Dictionary:
	return v as Dictionary


## 间距分布三档压成一行：贴/巷/院
func _dist(h: Dictionary) -> String:
	return "%d/%d/%d" % [int(h.get("贴墙<1格", 0)), int(h.get("窄巷1~3格", 0)),
		int(h.get("院落≥3格", 0))]
