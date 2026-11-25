class_name WorldWarLedgerCombat extends RefCounted
## 战争账本·纯算法子域 —— 邻接构建 / 战力合成 / 损耗扣减（W7/W8 世界域，
## 完整版蓝图 §3.4 离屏战争；批次出处 12-游戏AI系统.md §2.4 W7/W8）。
##
## 全静态零状态、零随机、零时钟——同输入同输出（确定性由主文件
## world_war_ledger.gd 的固定遍历序 + 日序号 hash 共同保证）。
## core 内不依赖任何模块：邻接只按 anchor 几何距离，战力只读 CityState 账面。

## 邻接出度：每城取 anchor 最近的 K 个城（对称化后为无向边表）。
## K 3~5 的量级依据：政权的城在空间上连片，边界城的 K 近邻足以覆盖接壤敌城；
## 内陆城近邻全是同政权——天然打不到远敌（「够得着」闸的几何实现）。
const K_NEIGHBORS := 4

## 战力的人口修正系数：mod = clamp(1 + pop×A + wealth×B, MIN, MAX)。
## 量级标定：村 pop 100/财 200 → 1.2；镇 pop 400/财 800 → 1.6；
## 城 pop 1000/财 2000 → 2.5 封顶前——人口财富是战争的纵深本钱。
const MOD_POP_PER := 0.001
const MOD_WEALTH_PER := 0.0005
const MOD_MIN := 0.5
const MOD_MAX := 3.0


## 构建 K 近邻邻接表（对称无向）：{settlement_id: Array[String]}（升序）。
## 一次 O(n²)（1036 城 ≈ 百万次距离，一次性毫秒级～亚秒级），之后每日只走边。
## anchor 为 ZERO（未装载哨兵）的城不参与；无 K 个候选时有多少收多少。
## 距离平方手写算术（避免 GDScript 方法调用开销——百万次调用差异可观）；
## 并列距离取 settlement_id 字典序小者（确定性无随机）。
static func build_adjacency(cities: Dictionary) -> Dictionary:
	var ids: Array = []
	for sid in cities:
		var c := cities[sid] as CityState
		if c != null and c.anchor != Vector2.ZERO:
			ids.append(str(sid))
	ids.sort()
	var adj: Dictionary = {}
	for sid in ids:
		adj[sid] = []
	var ax: Dictionary = {}
	var ay: Dictionary = {}
	for sid in ids:
		var c := cities[sid] as CityState
		ax[sid] = c.anchor.x
		ay[sid] = c.anchor.y
	for sid in ids:
		# 单城 K 近邻：维护至多 K+1 项的有序候选（距离升序、同距按 id 序），
		# 满员且新候选不优于队尾即提前继续——避免整表排序
		var best: Array = []  # [d2, id] 按序
		for tid in ids:
			if tid == sid:
				continue
			var dx: float = ax[sid] - ax[tid]
			var dy: float = ay[sid] - ay[tid]
			var d2: float = dx * dx + dy * dy
			if best.size() >= K_NEIGHBORS and d2 >= float(best[K_NEIGHBORS - 1][0]):
				continue
			var pos := best.size()
			while pos > 0 and (d2 < float(best[pos - 1][0])
					or (d2 == float(best[pos - 1][0]) and str(tid) < str(best[pos - 1][1]))):
				pos -= 1
			best.insert(pos, [d2, str(tid)])
			if best.size() > K_NEIGHBORS:
				best.resize(K_NEIGHBORS)
		for entry in best:
			adj[sid].append(str(entry[1]))
	# 对称化：A 的近邻含 B ⇒ B 的邻接也补 A（边界互见，攻防两侧同表）
	for sid in ids:
		for tid in (adj[sid] as Array):
			if not (adj[tid] as Array).has(sid):
				(adj[tid] as Array).append(sid)
	for sid in ids:
		(adj[sid] as Array).sort()
	return adj


## 战力修正系数（人口/财富纵深本钱；公式见常量注释）
static func strength_modifier(population: int, wealth: int) -> float:
	return clampf(1.0 + float(population) * MOD_POP_PER + float(wealth) * MOD_WEALTH_PER,
			MOD_MIN, MOD_MAX)


## 守军账面总兵力（{profile_id: int} 值求和；负值钳 0 防御）
static func garrison_total(garrison: Dictionary) -> int:
	var total := 0
	for pid in garrison:
		total += maxi(0, int(garrison[pid]))
	return total


## 一侧战力合成：units = 城 garrison 总和；score = units × 人口/财富修正
## （修正按参战城合计口径——量级标定见常量注释；蓝图 W8「garrison 总和 ×
## 人口/财富修正」）。city_list: CityState 数组。
static func side_strength(city_list: Array) -> Dictionary:
	var units := 0
	var pop := 0
	var wealth := 0
	for c in city_list:
		var city := c as CityState
		units += garrison_total(city.garrison)
		pop += maxi(0, city.population)
		wealth += maxi(0, city.wealth)
	var mod := strength_modifier(pop, wealth)
	return {"units": units, "score": float(units) * mod}


## 跨城损耗扣减：按各城现量占比摊派 losses（Hamilton 最大余数法，同
## BattleOutcomeSink 口径——总扣减恒等于 min(losses, 现总量)、不超派、
## 同余数并列取现量大者再按 settlement_id 序兜底，确定性零随机）。
## 城内逐兵种再按占比摊派（floor 配额 + 余数按现量大者补）。
## city_list: CityState 数组；原地修改；返回实际扣减数（断言用）。
static func deduct_garrison_across(city_list: Array, losses: int) -> int:
	if losses <= 0 or city_list.is_empty():
		return 0
	var totals: Dictionary = {}
	var total := 0
	for c in city_list:
		var city := c as CityState
		var t := garrison_total(city.garrison)
		totals[city.settlement_id] = t
		total += t
	var actual := mini(losses, total)
	if actual <= 0:
		return 0
	# 第一遍：floor 配额保底
	var shares: Dictionary = {}
	var remainders: Dictionary = {}
	var assigned := 0
	for c in city_list:
		var city := c as CityState
		var cur := int(totals[city.settlement_id])
		var quota := float(actual) * float(cur) / float(maxi(total, 1))
		var share := clampi(int(floor(quota)), 0, cur)
		shares[city.settlement_id] = share
		remainders[city.settlement_id] = quota - float(share)
		assigned += share
	# 第二遍：余数名额按小数降序补（并列取现量大者，再按 id 序——确定性）
	var order: Array = []
	for c in city_list:
		order.append((c as CityState).settlement_id)
	order.sort_custom(func(a, b) -> bool:
		var ra := float(remainders[a])
		var rb := float(remainders[b])
		if not is_equal_approx(ra, rb):
			return ra > rb
		var ca := int(totals[a])
		var cb := int(totals[b])
		if ca != cb:
			return ca > cb
		return str(a) < str(b))
	var to_hand := actual - assigned
	for i in range(mini(to_hand, order.size())):
		shares[order[i]] = int(shares[order[i]]) + 1
	# 逐城落地（城内按兵种占比摊派）
	for c in city_list:
		var city := c as CityState
		var n := int(shares[city.settlement_id])
		if n > 0:
			_deduct_in_city(city.garrison, n)
	return actual


## 城内损耗：{profile_id: int} 按现量占比摊派 n（floor + 余数现量大者补），
## 各兵种下限 0；原地修改。
static func _deduct_in_city(garrison: Dictionary, n: int) -> void:
	var total := garrison_total(garrison)
	var actual := mini(n, total)
	if actual <= 0:
		return
	var shares: Dictionary = {}
	var remainders: Dictionary = {}
	var assigned := 0
	for pid in garrison:
		var cur := maxi(0, int(garrison[pid]))
		var quota := float(actual) * float(cur) / float(maxi(total, 1))
		var share := clampi(int(floor(quota)), 0, cur)
		shares[pid] = share
		remainders[pid] = quota - float(share)
		assigned += share
	var order: Array = garrison.keys()
	order.sort_custom(func(a, b) -> bool:
		var ra := float(remainders[a])
		var rb := float(remainders[b])
		if not is_equal_approx(ra, rb):
			return ra > rb
		var ca := maxi(0, int(garrison[a]))
		var cb := maxi(0, int(garrison[b]))
		if ca != cb:
			return ca > cb
		return str(a) < str(b))
	var to_hand := actual - assigned
	for i in range(mini(to_hand, order.size())):
		var pid: Variant = order[i]
		shares[pid] = int(shares[pid]) + 1
	for pid in shares:
		garrison[pid] = maxi(0, int(garrison[pid]) - int(shares[pid]))
