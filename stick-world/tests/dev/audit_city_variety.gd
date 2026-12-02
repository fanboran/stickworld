extends Node
## 城市多样性审计（headless）——把《19-建筑规制与模块化拼接》§十一 的指标逐档逐 seed 实测。
##
## 与游戏内宿主同一生成链（CityGen.generate），只算数不出图；改布局/选池/卡库后跑它看指标，
## 改造前后各出一份对照。入口：
##   godot --headless --path . res://tests/dev/audit_city_variety.tscn
##   godot --headless --path . res://tests/dev/audit_city_variety.tscn -- --tiers=hamlet,town --seeds=11,22
##   godot --headless --path . res://tests/dev/audit_city_variety.tscn -- --dups=1    # 另打印雷同对与一屏重复的是哪些卡
##
## 硬指标（退出码 = 四条的与）：
##   T1 平均面宽 ≥ 现状基线 × 2（创始人：建筑宽度起码翻一倍）
##   T2 公共/纪念类建筑落进各自体量级区间（19 §四）
##   T3 相邻建筑不同卡（19 §九：相邻不得同材质同层数同开间数——整卡口径下即不同卡）
##   T4 一屏（80 格）内同一张卡出现 ≤ 2 次
## 只报数不计退出码：贴建率与间距分布、最长同宽连续段、高度台阶、层数可知率。

const CityGen := preload("res://modules/world/scripts/map/city_gen.gd")

const DEFAULT_TIERS := "hamlet,village,townlet,town,burgh,city,capital,metropolis"
const DEFAULT_SEEDS := "11,22,33"
## 1 格 = 0.42 米（火柴人 4 格 = 1.70 米）
const M_PER_CELL := 0.42
## 「一屏」的世界宽（格）：默认缩放 1080p 可视宽 ≈ 80 格
const SCREEN_CELLS := 80.0
## 现状平均面宽基线（米；八档 × 三 seed 逐栋均值，改造前实测回填，只许上调实测不许下调基线）
## ——T1 的靶 = 本值 × 2
const BASELINE_AVG_W_M := 6.6

## 体量级区间（19 §四）：类型 → [级, 面宽下限 米, 面宽上限 米]
const SIZE_CLASS: Dictionary = {
	"shelter": [0, 3.0, 5.0], "waystation": [0, 3.0, 6.0],
	"cottage": [1, 7.0, 10.0], "hayloft": [1, 7.0, 10.0],
	"house": [2, 8.0, 13.0], "shop": [2, 8.0, 13.0], "rowhouse": [2, 8.0, 13.0],
	"townhouse": [2, 8.0, 13.0], "flower_shop": [2, 8.0, 13.0],
	"council_hall": [3, 13.0, 22.0], "smithy1": [3, 13.0, 22.0], "smithy2": [3, 13.0, 22.0],
	"smithy3": [3, 13.0, 22.0], "smithy4": [3, 13.0, 22.0], "bakery": [3, 13.0, 22.0],
	"tavern": [3, 13.0, 22.0], "inn_post": [3, 13.0, 22.0], "coach_house": [3, 13.0, 22.0],
	"warehouse": [3, 13.0, 22.0], "barn": [3, 13.0, 22.0], "granary": [3, 13.0, 22.0],
	"stable": [3, 13.0, 22.0], "windmill": [3, 13.0, 22.0], "guildhall": [3, 13.0, 22.0],
	"alchemy": [3, 13.0, 22.0],
	"town_hall": [4, 25.0, 60.0], "city_hall": [4, 25.0, 60.0], "academy": [4, 25.0, 60.0],
	"library": [4, 25.0, 60.0], "barracks": [4, 25.0, 60.0], "market_hall": [4, 25.0, 60.0],
	"cathedral": [4, 25.0, 60.0], "chapel": [4, 25.0, 60.0], "church": [4, 25.0, 60.0],
	"mint": [4, 25.0, 60.0],
	"observatory": [4, 25.0, 60.0], "theatre": [4, 25.0, 60.0], "bathhouse": [4, 25.0, 60.0],
	"governor_palace": [5, 60.0, 150.0], "imperial_palace": [5, 60.0, 150.0],
	"arena": [5, 60.0, 150.0],
}
## 城防与塔类：不以面宽论，不计入 T2
const UNRANGED: Array = ["gatehouse", "tower", "belfry", "mage_tower", "lighthouse", "dock"]


func _ready() -> void:
	var tiers := _arg("tiers", DEFAULT_TIERS).split(",")
	var seeds := _arg("seeds", DEFAULT_SEEDS).split(",")
	var meta := _card_meta()
	var prop_set: Dictionary = CityGen.prop_names()
	var sum_w := 0.0
	var sum_n := 0
	var fail: Array[String] = []
	var civic_ok := 0
	var civic_all := 0
	var dup_pairs := 0
	var max_screen_repeat := 0
	for tier: String in tiers:
		if tier.is_empty():
			continue
		for seed_s: String in seeds:
			if seed_s.is_empty():
				continue
			var plan: Dictionary = CityGen.generate(tier, int(seed_s), prop_set)
			var r := _audit(tier, int(seed_s), plan, meta)
			sum_w += float(r["avg_w"]) * float(r["n"])
			sum_n += int(r["n"])
			civic_ok += int(r["civic_ok"])
			civic_all += int(r["civic_all"])
			dup_pairs += int(r["dup_pairs"])
			max_screen_repeat = maxi(max_screen_repeat, int(r["screen_repeat"]))
	var avg := sum_w / maxf(float(sum_n), 1.0)
	print("\n[CITY] ══ 汇总 ══ %d 档 × %d seed，前排建筑 %d 栋，平均面宽 %.1f 米（基线 %s）"
			% [tiers.size(), seeds.size(), sum_n, avg,
			"%.1f" % BASELINE_AVG_W_M if BASELINE_AVG_W_M > 0.0 else "未回填——本次实测值即基线"])
	if BASELINE_AVG_W_M > 0.0:
		var t1 := avg >= BASELINE_AVG_W_M * 2.0
		if not t1:
			fail.append("T1")
		print("[CITY] T1 平均面宽 ≥ %.1f 米：%s（实测 %.1f）"
				% [BASELINE_AVG_W_M * 2.0, "PASS" if t1 else "FAIL", avg])
	var t2 := civic_all > 0 and civic_ok == civic_all
	if not t2:
		fail.append("T2")
	print("[CITY] T2 公共/作坊类落进体量级区间：%s（%d / %d）"
			% ["PASS" if t2 else "FAIL", civic_ok, civic_all])
	var t3 := dup_pairs == 0
	if not t3:
		fail.append("T3")
	print("[CITY] T3 相邻建筑不同卡：%s（雷同 %d 对）" % ["PASS" if t3 else "FAIL", dup_pairs])
	var t4 := max_screen_repeat <= 2
	if not t4:
		fail.append("T4")
	print("[CITY] T4 一屏内同卡 ≤ 2 次：%s（最多 %d 次）"
			% ["PASS" if t4 else "FAIL", max_screen_repeat])
	print("[CITY] %s %s" % ["PASS" if fail.is_empty() else "FAIL",
			"" if fail.is_empty() else "← " + ", ".join(fail)])
	get_tree().quit(0 if fail.is_empty() else 1)


## 单个 plan 的指标；返回汇总用的几个数
func _audit(tier: String, seed_v: int, plan: Dictionary, meta: Dictionary) -> Dictionary:
	var bs: Array = []
	for b: Variant in plan.get("buildings", []):
		if int(b.get("row", 0)) == 0 and not UNRANGED.has(str(b["def"])):
			bs.append(b)
	bs.sort_custom(func(a: Dictionary, c: Dictionary) -> bool: return float(a["x"]) < float(c["x"]))
	var n := bs.size()
	var sum_w := 0.0
	var hist: Dictionary = {}
	var cards: Dictionary = {}
	var left := INF
	var right := -INF
	var civic_ok := 0
	var civic_all := 0
	var viol: Dictionary = {}   # 卡 → [次数, 面宽米, 下限, 上限]
	var dup_pairs := 0
	var dups: Array[String] = []   # 诊断：雷同对「序号:卡名」（--dups=1 时打印）
	var run_best := 0
	var run := 0
	var prev_w := NAN
	var gaps := {"连续": 0, "断点": 0}
	var step_ok := 0
	var step_all := 0
	var floors_known := 0
	for i in n:
		var b: Dictionary = bs[i]
		var w: float = float(b["cells"])
		var wm: float = w * M_PER_CELL
		sum_w += wm
		hist[str(int(roundf(w)))] = int(hist.get(str(int(roundf(w))), 0)) + 1
		cards[b["card"]] = int(cards.get(b["card"], 0)) + 1
		left = minf(left, float(b["x"]) - w * 0.5)
		right = maxf(right, float(b["x"]) + w * 0.5)
		var cls: Variant = SIZE_CLASS.get(str(b["def"]))
		if cls != null:
			civic_all += 1
			if wm >= float(cls[1]) and wm <= float(cls[2]):
				civic_ok += 1
			else:
				var v: Array = viol.get(str(b["card"]), [0, wm, float(cls[1]), float(cls[2])])
				v[0] = int(v[0]) + 1
				viol[str(b["card"])] = v
		var m: Dictionary = meta.get(str(b["card"]), {})
		if m.has("floors"):
			floors_known += 1
		if i > 0:
			var p: Dictionary = bs[i - 1]
			if p["card"] == b["card"]:
				dup_pairs += 1
				dups.append("%d:%s" % [i, str(b["card"])])
			if m.has("floors") and meta.get(str(p["card"]), {}).has("floors"):
				step_all += 1
				if absf(int(m["floors"]) - int(meta[str(p["card"])]["floors"])) <= 1:
					step_ok += 1
		run = run + 1 if is_equal_approx(prev_w, w) else 1
		run_best = maxi(run_best, run)
		prev_w = w
	# 街墙连续：按**全部** row0（含城门 / 塔类）算相邻间隙，不被 UNRANGED 排除干扰
	var row_all: Array = []
	for b: Variant in plan.get("buildings", []):
		if int(b.get("row", 0)) == 0:
			row_all.append(b)
	row_all.sort_custom(func(a: Dictionary, c: Dictionary) -> bool:
		return float(a["x"]) < float(c["x"]))
	for i: int in range(1, row_all.size()):
		var gap: float = float(row_all[i]["x"]) - float(row_all[i - 1]["x"]) \
				- (float(row_all[i]["cells"]) + float(row_all[i - 1]["cells"])) * 0.5
		gaps["连续" if gap <= 0.75 else "断点"] += 1
	var span: float = right - left
	var top_card := ""
	var top_n := 0
	for c: Variant in cards:
		if int(cards[c]) > top_n:
			top_n = int(cards[c])
			top_card = str(c)
	print("\n[CITY] ══ %s seed %d ══ 前排建筑 %d 栋 | 跨度 %.0f 格（%.1f 米）| 平均面宽 %.1f 米（%.1f 格）"
			% [tier, seed_v, n, span, span * M_PER_CELL,
			sum_w / maxf(float(n), 1.0), sum_w / maxf(float(n), 1.0) / M_PER_CELL])
	print("[CITY]   面宽分布（格→栋数）：%s" % _fmt_hist(hist))
	print("[CITY]   类型 %d 种 | 最多重复 %s ×%d | 一屏内同卡最多 %d 次 | 最长同宽连续 %d 栋"
			% [cards.size(), top_card, top_n, int(_screen_repeat(bs)[0]), run_best])
	print("[CITY]   面宽占比 %.0f%% | 街墙：%s | 相邻雷同 %d 对 | 高度台阶合规 %.0f%%（层数可知 %d/%d）"
			% [100.0 * sum_w / M_PER_CELL / maxf(span, 0.01), _fmt_gaps(gaps), dup_pairs,
			100.0 * float(step_ok) / maxf(float(step_all), 1.0), floors_known, n])
	print("[CITY]   体量级合规 %d/%d%s" % [civic_ok, civic_all,
			"" if viol.is_empty() else " —— 越界：" + _fmt_viol(viol)])
	var rep: Array = _screen_repeat(bs)
	if _arg("dups", "0") == "1" and (not dups.is_empty() or int(rep[0]) > 2):
		print("[CITY]   雷同对（前排序号:卡名）：%s%s" % [
				"  ".join(dups) if not dups.is_empty() else "无",
				"" if int(rep[0]) <= 2
					else "  | 一屏重复最多 %s ×%d（窗自序号 %d 起）" % [rep[1], int(rep[0]), int(rep[2])]])
	return {"n": n, "avg_w": sum_w / maxf(float(n), 1.0), "civic_ok": civic_ok,
		"civic_all": civic_all, "dup_pairs": dup_pairs, "screen_repeat": int(rep[0])}


## 越界清单（按卡汇总，多者在前，至多 6 项）：「卡 面宽m×次数 应 下限~上限」
func _fmt_viol(viol: Dictionary) -> String:
	var keys: Array = viol.keys()
	keys.sort_custom(func(a: String, c: String) -> bool: return int(viol[a][0]) > int(viol[c][0]))
	var parts: Array = []
	for k: String in keys.slice(0, 6):
		var v: Array = viol[k]
		parts.append("%s %.1fm×%d 应 %.0f~%.0f" % [k, v[1], v[0], v[2], v[3]])
	if keys.size() > 6:
		parts.append("…另 %d 种" % (keys.size() - 6))
	return "、".join(parts)


## 一屏宽度的滑窗内，同一张卡出现的最多次数；返回 [次数, 卡名, 窗左沿所在序号]（窗左沿取每栋楼的左缘）
func _screen_repeat(bs: Array) -> Array:
	var best: Array = [0, "", 0]
	for i in bs.size():
		var lo: float = float(bs[i]["x"]) - float(bs[i]["cells"]) * 0.5
		var cnt: Dictionary = {}
		for j in range(i, bs.size()):
			if float(bs[j]["x"]) - float(bs[j]["cells"]) * 0.5 >= lo + SCREEN_CELLS:
				break
			cnt[bs[j]["card"]] = int(cnt.get(bs[j]["card"], 0)) + 1
		for c: Variant in cnt:
			if int(cnt[c]) > int(best[0]):
				best = [int(cnt[c]), str(c), i]
	return best


## 卡元数据（card → 条目）：层数/材质等以卡库为准（功能卡 + 组合卡合并清单）
func _card_meta() -> Dictionary:
	return CityGen.card_meta()


func _fmt_hist(hist: Dictionary) -> String:
	var keys: Array = hist.keys()
	keys.sort_custom(func(a: String, c: String) -> bool: return int(a) < int(c))
	var parts: Array = []
	for k: String in keys:
		parts.append("%s格×%d" % [k, hist[k]])
	return "  ".join(parts)


func _fmt_gaps(gaps: Dictionary) -> String:
	var parts: Array = []
	for k: String in gaps:
		parts.append("%s %d" % [k, gaps[k]])
	return " / ".join(parts)


func _arg(key: String, default_v: String) -> String:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % key):
			return a.substr(key.length() + 3)
	return default_v
