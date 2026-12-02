extends RefCounted
## 城市生成·街道排布域（city_gen 管线第 4~5 段，由 CityGen.generate 编排）。
## 职责：**需求 → 首尾相接的前排**（楼挨楼，间距恒 MIN_GAP）→ 跨度中点回正 → 城门
## 收两端 → 墙宽由跨度推出 → 背景两层随分区锚点落（跨度拉伸 + 行内推挤）。
##
## 创始人契约（不变量 #1/#2）：
##   · 建筑数量由需求决定，街长 = 需求楼排完的跨度 + 墙留边——没有「目标街宽」，
##     也没有装饰性空档；需求少街就短，需求多街就长；
##   · 前排首尾相接：x_{i+1} = x_i + (w_i + w_{i+1})/2 + MIN_GAP（w = 卡画面宽，格）。
##     合法空隙只有城门、显式通道（PASSAGE_SLOT，自带地面 / 路缘 / 读法）、施工 / 废墟；
##     本排布只产生城门，其余相邻楼间距一律 MIN_GAP；
##   · 中心广场不是 x 空隙：该段楼后退 + 楼前大铺装（mark_plaza），前排仍连续。
## 窄巷 / 小院 / 过街门洞等是特殊建筑或建筑的一部分（不变量 #14，后续批次），不在这里
## 当间距档生成。
##
## 纯静态纯函数：入参状态、出参结果；排布几何口径（MIN_GAP/WALL_MARGIN/GATE_DEF）
## 属主在本文件。

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")
const SeqTables := preload("res://modules/world/scripts/map/city_gen_seq_tables.gd")
const StreetRules := preload("res://modules/world/scripts/map/city_gen_street.gd")

## 相邻两件的保底间隙（格）：檐口不相压。属主在成街规则域（ABUT_GAP 是同一个数）
const MIN_GAP := StreetRules.ABUT_GAP
## 墙留边（格）：街宽 = 前排跨度 + 两侧各留这么多（城墙在楼外留出的台面 +
## 门楼卡与墙端角楼之间的空档；墙前留白由 hd2d 排布域同口径校验）
const WALL_MARGIN := 5.0
const GATE_DEF := "gatehouse_w8"

## 城市中心广场（创始人：#2 唯一合法的大空隙）——**不是 x 序列里的空档**：前排照样
## 首尾相接，广场是连续楼排**前方**的大铺装区 + 该段楼 setback 加大。窗口 = 街心
## ±PLAZA_HALF 格（城市中心，不挑楼的类型）；窗口内的楼后退 PLAZA_SETBACK 格，
## 铺装从路肩（z≈1.95）向路面伸到 PLAZA_FRONT_Z（盖住市集摊 / 井 / 喷泉位）。
## 后退量取非整档（2.25，退线循环档距 0.5）：广场段边界两栋的 z 不会因「0+2.25 =
## 2.5+0」这种整档相消而落到同一条线。
const PLAZA_HALF := 26.0
const PLAZA_PAD := 1.5
const PLAZA_SETBACK := 2.25
const PLAZA_FRONT_Z := 7.6


## 步骤 4：需求 → 前排落位。
## demand：街序的卡名列表（最左 → 最右）；未烘卡跳过（不上街也不静默留空——跨度只算
## 真正落位的楼）。返回 {"placements": [...], "width_cells": int, "plaza": {...}}。
## float_defs：该档浮动建筑卡名（不进分区池的地标；只影响背景锚点与筛选口径）。
static func _step_layout_front_row(demand: Array, widths: Dictionary,
		float_defs: Array = []) -> Dictionary:
	var placements: Array = []
	var cursor := 0.0   # 下一栋楼的左缘（街序构造；未平移前的坐标）
	for d_v: Variant in demand:
		var d := str(d_v)
		if d == SeqTables.PASSAGE_SLOT:
			# 显式通道是唯一允许留空的非城门空隙；当前没有「地面 / 路缘 / 读法」资产，
			# 不能退化成一块空白——显式拒绝并告警，等通道对象做齐再接。
			push_warning("[CityGen] 显式通道尚未实现（缺地面 / 路缘 / 读法），需求项跳过")
			continue
		if not widths.has(d):
			continue
		var w := float(widths[d])
		var zone := "float" if float_defs.has(d) else Cards.zone_of(Cards.family(d))
		placements.append({"def": d, "x": cursor + w * 0.5, "w": w, "zone": zone})
		cursor += w + MIN_GAP
	if placements.is_empty():
		return {"placements": [], "width_cells": int(round(WALL_MARGIN * 2.0)), "plaza": {}}

	# 城门收两端：与前排首 / 末楼同样首尾相接（间隙恰 MIN_GAP）
	var w_g := float(widths.get(GATE_DEF, 10.5))
	placements.insert(0, {"def": GATE_DEF, "x": -MIN_GAP - w_g * 0.5, "w": w_g,
		"zone": "gate", "door": true})
	placements.append({"def": GATE_DEF, "x": cursor + w_g * 0.5, "w": w_g,
		"zone": "gate", "door": true})

	# 城市中心 = 前排跨度中点（工人出生点 / 街心锚点都在原点）
	var left: float = -MIN_GAP - w_g
	var right: float = cursor + w_g
	var shift: float = (left + right) * 0.5
	for p: Dictionary in placements:
		p["x"] = float(p["x"]) - shift
	_assign_plots(placements)
	var width_cells := int(round(right - left + WALL_MARGIN * 2.0))
	return {"placements": placements, "width_cells": width_cells,
		"plaza": mark_plaza(placements)}


## 中心广场（创始人：#2 唯一合法的大空隙）：以街心（x=0）为广场中心，±PLAZA_HALF
## 内的楼后退 PLAZA_SETBACK 格并带 plaza 标记；广场铺装范围 = 这些楼的 x 跨度 +
## PLAZA_PAD。返回 {} = 街心没有可后退的楼（空街）。**只改 setback / 铺装，不碰 x**
## ——前排仍是首尾相接的一整条（广场不是楼间空档）。城防与落地面楼（barn/cottage）
## 不参与后退。
static func mark_plaza(placements: Array) -> Dictionary:
	var lo := INF
	var hi := -INF
	var any := false
	for p: Dictionary in placements:
		if str(p["zone"]) == "gate" \
				or absf(float(p["x"])) > PLAZA_HALF:
			continue
		# 广场跨度按窗口内全部楼算（地面楼也算街面这一段），后退只给台面楼
		lo = minf(lo, float(p["x"]) - float(p["w"]) * 0.5)
		hi = maxf(hi, float(p["x"]) + float(p["w"]) * 0.5)
		var fam := Cards.family(str(p["def"]))
		if fam in ["barn", "cottage"]:
			continue   # 落地面楼留在路面带，不参与台面后退
		p["plaza"] = true
		p["plaza_setback"] = PLAZA_SETBACK
		any = true
	if not any:
		return {}
	return {"x0": snappedf(lo - PLAZA_PAD, 0.01), "x1": snappedf(hi + PLAZA_PAD, 0.01),
		"front_z": PLAZA_FRONT_Z}


## 地块座号：街心那栋 plot_rank=-1 / side=0（行政厅或跨度中点那栋），其余按街心向外
## 编座——同侧同一座号每次重建同一块地（地块参数域按座号取退线 / 进深 / 路缘开口）。
## 城门不占地块（城防锚点，组装域跳过）。
static func _assign_plots(placements: Array) -> void:
	var center := -1
	for i in placements.size():
		var p: Dictionary = placements[i]
		if str(p["zone"]) == "gate":
			continue
		var l: float = float(p["x"]) - float(p["w"]) * 0.5
		var r: float = float(p["x"]) + float(p["w"]) * 0.5
		if l <= 0.0 and r >= 0.0:
			center = i
			p["plot_rank"] = -1
			p["plot_side"] = 0
	for i in placements.size():
		if i == center:
			continue
		var p2: Dictionary = placements[i]
		if str(p2["zone"]) == "gate":
			continue
		p2["plot_side"] = 1 if float(p2["x"]) > 0.0 else -1
	for sd: int in [-1, 1]:
		var idx: Array = []
		for i in placements.size():
			var p3: Dictionary = placements[i]
			if int(p3.get("plot_side", 0)) == sd:
				idx.append(i)
		idx.sort_custom(func(a: int, b: int) -> bool:
			return absf(float(placements[a]["x"])) < absf(float(placements[b]["x"])))
		for rank in idx.size():
			placements[int(idx[rank])]["plot_rank"] = rank


## 步骤 5：背景两层随分区锚点落（行内推挤 + 跨度拉伸）。
## 返回 {"rows": {1/2: Array[{def,x,w}]}, "zone_anchor": {zone: x}}。
static func _step_background_rows(pools: Dictionary, widths: Dictionary,
		placements: Array, rng: RandomNumberGenerator) -> Dictionary:
	var zone_anchor: Dictionary = {}
	for p: Dictionary in placements:
		var zn: String = str(p["zone"])
		if zn == "core" or zn == "gate":
			continue
		zone_anchor[zn] = (float(zone_anchor.get(zn, float(p["x"]))) + float(p["x"])) * 0.5
	var bg_rows := {1: [], 2: []}
	var bg_i := 0
	for p: Dictionary in placements:
		var zn2: String = str(p["zone"])
		if zn2 == "core" or zn2 == "gate":
			continue
		var zpool: Array = pools.get(zn2, ["house_w8"])
		for k in 2:
			var d: String = str(zpool[(bg_i + k) % zpool.size()])
			bg_i += 1
			var row: int = 1 if bg_i % 2 == 0 else 2
			var anchor: float = float(zone_anchor.get(zn2, float(p["x"])))
			# w 先按 0.01 取整：装填链与产物 cells 同口径，间隙承诺不被取整
			# 缩水（raw 16.4375 直接进 cells 取整成 16.44，双侧 +0.0025 会把
			# 0.60 的标称间隙读成 0.59）
			bg_rows[row].append({"def": d, "x": anchor + rng.randf_range(-9.0, 9.0),
				"w": snappedf(float(widths.get(d, 8.0)), 0.01), "zone": zn2})
	# 背景跨度契约（创始人：后景只比前景短几格）——每排**适配装填**进
	# [front_lo+3, front_hi-3]，全程不出墙线：
	#   ① 预丢弃：Σ宽 + MIN_GAP×(n−1) 超目标跨度时丢最宽的非浮动卡（浮动卡=
	#     天际线地标，保唯一最高点）；② 中点缩放到目标跨度（天然更短则拉伸）；
	#   ③ 从左到右保距装填（预算已收敛，全数落位零溢出）。
	# 被丢的缝由渲染端 bg2/bg3 补缝兜底遮地平线。旧"拉伸+行内推挤"只会放大
	# 不会收缩：天然跨度超目标时既不压缩也不回拉，推挤级联把背景排顶出墙线
	# （实测 city 档背景右缘 +389 vs 墙线 +230）。
	var front_lo: float = INF
	var front_hi: float = -INF
	for p: Dictionary in placements:
		front_lo = minf(front_lo, float(p["x"]) - float(p["w"]) * 0.5)
		front_hi = maxf(front_hi, float(p["x"]) + float(p["w"]) * 0.5)
	var target_lo: float = front_lo + 3.0
	var target_hi: float = front_hi - 3.0
	for row: int in [1, 2]:
		var bs: Array = bg_rows[row]
		bs.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		if bs.is_empty() or target_hi - target_lo <= 1.0:
			continue
		var lo: float = float(bs[0]["x"]) - float(bs[0]["w"]) * 0.5
		var hi: float = float(bs[bs.size() - 1]["x"]) + float(bs[bs.size() - 1]["w"]) * 0.5
		# 预丢弃：Σ宽 + MIN_GAP×(n−1) 超目标跨度时丢最宽的**非浮动**卡
		# （浮动卡=教堂/法师塔等天际线地标，§16 唯一最高点，降权保护）——
		# 预算收敛后装填阶段零溢出，不再有二次丢弃
		var need: float = MIN_GAP * float(bs.size() - 1)
		for b: Dictionary in bs:
			need += float(b["w"])
		while need > target_hi - target_lo and bs.size() > 1:
			var drop_i := 0
			var drop_score := -INF
			for i in bs.size():
				var score: float = float(bs[i]["w"]) \
						- (1000.0 if str(bs[i].get("zone", "")) == "float" else 0.0)
				if score > drop_score:
					drop_score = score
					drop_i = i
			need -= float(bs[drop_i]["w"]) + MIN_GAP
			bs.remove_at(drop_i)
			lo = float(bs[0]["x"]) - float(bs[0]["w"]) * 0.5
			hi = float(bs[bs.size() - 1]["x"]) + float(bs[bs.size() - 1]["w"]) * 0.5
		if hi - lo > 1.0:
			var k: float = (target_hi - target_lo) / (hi - lo)
			var mid: float = (lo + hi) * 0.5
			for b: Dictionary in bs:
				b["x"] = mid + (float(b["x"]) - mid) * k
		# 期望位置快照（缩放后的分布意图，供剩余空间摊开比例用）
		var want: Array = []
		for b: Dictionary in bs:
			want.append(float(b["x"]))
		# 链式紧凑装填（从目标左界起，间隙恰 MIN_GAP）——预算已收敛，必然全落；
		# 剩余空间按期望位置的归一化比例摊开（t 随 x 序单调 → 摊开量单调 →
		# 间隙只增不减，零重叠），整排铺满 [target_lo, target_hi]
		var xs: Array = []
		var prev_right := -INF
		for i in bs.size():
			var bw: float = float(bs[i]["w"])
			var x: float = target_lo + bw * 0.5 if i == 0 \
					else prev_right + MIN_GAP + bw * 0.5
			xs.append(x)
			prev_right = x + bw * 0.5
		var leftover: float = target_hi - prev_right
		# 摊开比例归一化到**本排期望首尾**（不是目标区间）：末卡 t=1 → 剩余空间
		# 全摊完，末卡右缘恰落 target_hi，整排铺满目标跨度（跨度契约达标）
		var w0: float = float(want[0])
		var wspan: float = float(want[want.size() - 1]) - w0
		for i in bs.size():
			if leftover > 0.0 and wspan > 0.001:
				var t: float = clampf((float(want[i]) - w0) / wspan, 0.0, 1.0)
				bs[i]["x"] = xs[i] + leftover * t
			else:
				bs[i]["x"] = xs[i]
	return {"rows": bg_rows, "zone_anchor": zone_anchor}
