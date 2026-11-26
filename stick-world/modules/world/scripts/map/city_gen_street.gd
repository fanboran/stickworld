extends RefCounted
## 城市生成·成街规则域（《建筑规制与模块化拼接》19 §八）——前排的**选池额度**、
## **排序**与**间距**。
##
## 输入一侧（从街心向外）的楼序列，每项 {card, w（画面宽，格）, zone}；输出重排后的
## 序列与每对相邻楼之间的间距（格）。
##   · 排序的硬约束：相邻楼不同卡（19 §九「相邻不得同材质同层数同开间数」——整卡
##     口径下不同卡是它的充分条件）。雷同判定穿过塔类卡（Cards.SEE_THROUGH）：审计
##     工位把城防与塔类摘出前排序列后再比相邻，隔着一座塔的两栋同卡照样算雷同。
##   · 同卡全排 ≤ CARD_COPIES_MAX 张由选卡处保证（city_gen_seq 的区队列 / 浮动 /
##     2 层补额共用一份额度）——一屏内同卡 ≤ 2 随之成立，这里只管排序。
##   · 软目标：相邻层数差 ≤ 1（§8.2 约七成）、相邻不同时同材质同层数同开间、不同宽
##     （§8.1 贴墙不得同宽同层同材质）。
## 间距按街区性质给贴建率带与四档构成（§8.1），同性质的一段内按贴建率校正。
## 纯静态纯函数；随机数显式传入（种子驱动，确定性契约）。

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")

## 同一张卡全排（两侧合计）至多几张：一屏 80 格摆得下四五栋楼，两张同卡无论怎么排
## 都不会在一屏里出现三次。选池三处（区队列 / 浮动建筑 / 2 层补额）共用这一个额度
const CARD_COPIES_MAX := 2

## 街区性质 → {cover: 贴建率带, mix: 间距档构成（份额）}
## 商业街 85~95%：贴墙为主，少量窄巷 ｜ 一般街区 60~80%：贴墙约半，窄巷与小院 ｜
## 工坊区 50~70%：院场为主 ｜ 村缘/外缘 30~50%：院子、菜地
const NATURE := {
	"commercial": {"cover": [0.85, 0.95], "mix": {"贴": 0.75, "窄巷": 0.25}},
	"general": {"cover": [0.60, 0.80], "mix": {"贴": 0.45, "窄巷": 0.20, "小院": 0.35}},
	"workshop": {"cover": [0.50, 0.70],
		"mix": {"贴": 0.35, "窄巷": 0.15, "小院": 0.15, "开阔": 0.35}},
	"edge": {"cover": [0.30, 0.50], "mix": {"贴": 0.05, "窄巷": 0.05, "小院": 0.30, "开阔": 0.60}},
}
## 由密到疏；两栋楼分属不同性质时取疏的一侧（功能区交界处街面打开）
const NATURE_KEYS: Array = ["commercial", "general", "workshop", "edge"]
## 「贴墙」落位时的保底间隙（格）：檐口不相压——排布域的 MIN_GAP 取本值（贴建率
## 校正按它算每处的占地）
const ABUT_GAP := 0.6
## 各间距档的宽（格；1 格 = 0.42 米）：贴 = 檐口相接（落位时取 ABUT_GAP）；窄巷 0.5~1.3 米
## （§8.1 的 1~2 米窄巷按审计工位的档界压到 3 格内）；小院 3~6 米；院场 8~15 米
const GAP_RANGE := {"贴": [0.0, 0.0], "窄巷": [1.2, 3.0], "小院": [7.2, 14.0], "开阔": [19.0, 35.0]}
## 公建退界（§8.1）：落进体量级区间的 S4/S5 公建两侧留 20~30 米广场
const PLAZA_RANGE := [48.0, 72.0]


## 排序：各分区段内重排（段 = 序列里连续同分区的楼；浮动建筑自成单元素段，段序 =
## 分区在街上的次序，不动），使相邻楼不同卡，并尽量层数差 ≤ 1、不与邻楼同材质
## 同层数同开间、不同宽。
## items: [{card, zone, w, ...}]；attrs_of: (card) → Cards.attrs；prev_card = 街心侧邻楼
## （行政卡）。段内排不开的雷同对（整段只剩同卡、或单栋段撞上前一段的尾楼）交给
## _repair 对调——正常走到这里的只有跨区共用的卡（如 rowhouse 同时在市场带与居住带）
static func order(items: Array, attrs_of: Callable, prev_card: String = "") -> Array:
	var out: Array = []
	var last := Cards.neighbor_key(prev_card)
	var last_attrs: Dictionary = attrs_of.call(prev_card) if last != "" else {}
	var i := 0
	while i < items.size():
		var zone := str(items[i].get("zone", "living"))
		var j := i + 1
		if zone != "float":
			while j < items.size() and str(items[j].get("zone", "living")) == zone:
				j += 1
		var pool: Array = items.slice(i, j)
		while not pool.is_empty():
			var k := _pick(pool, last, last_attrs, attrs_of)
			if k < 0:
				k = 0   # 整段只剩与邻楼同卡：先照放，由 _repair 换开
			var it: Dictionary = pool[k]
			pool.remove_at(k)
			out.append(it)
			var key := Cards.neighbor_key(str(it["card"]))
			if key != "":
				last = key
				last_attrs = attrs_of.call(key)
		i = j
	return _repair(out)


## 从 pool 里挑下一栋：先排除与邻楼同卡的；池内余量多的卡先出（同卡两张必被隔开，
## 也是「排得开」的保序）；余量相同再看软目标——层数差小、不与邻楼「三同」、不同宽；
## 同分取先出现者。pool 里只剩与邻楼同卡的 → 返回 -1
static func _pick(pool: Array, last: String, last_attrs: Dictionary,
		attrs_of: Callable) -> int:
	var left: Dictionary = {}
	for it: Dictionary in pool:
		var c := str(it["card"])
		left[c] = int(left.get(c, 0)) + 1
	var best := -1
	var best_left := 0
	var best_score := INF
	for k in pool.size():
		var card: String = str(pool[k]["card"])
		if card == last:
			continue
		var n_left: int = int(left[card])
		var a: Dictionary = attrs_of.call(card)
		var score := float(k) * 0.01
		if not last_attrs.is_empty():
			score += absf(float(a["floors"]) - float(last_attrs["floors"])) \
					+ (6.0 if Cards.twins(last_attrs, a) else 0.0) \
					+ (1.0 if int(a["nominal"]) == int(last_attrs["nominal"]) else 0.0)
		if n_left > best_left or (n_left == best_left and score < best_score):
			best_left = n_left
			best_score = score
			best = k
	return best


## 收尾修复：把雷同对里的一张与别的楼对调。同卡全排 ≤ 2 张时，相撞的两张必是这张卡
## 在全排的全部——换走一张后它两侧只能是异卡。只接受让雷同对数减少的对调；优先在
## 尾楼自己那一段里换（保住分区块的完整），换不开再往后段的楼找。排不开的极端情形
## （整侧只有两栋同卡）无解，原样交出并告警
static func _repair(out: Array) -> Array:
	var guard: int = out.size() * 2 + 4
	var i := _first_dup(out)
	while i >= 0 and guard > 0:
		guard -= 1
		var p := i - 1   # 尾楼：它那一段的起点
		var lo := p
		while lo > 0 and str(out[lo - 1].get("zone", "")) == str(out[p].get("zone", "")) \
				and str(out[p].get("zone", "")) != "float":
			lo -= 1
		var pairs: Array = []
		for q in range(p - 1, lo - 1, -1):
			pairs.append([p, q])
			pairs.append([i, q])
		for q in range(i + 1, out.size()):
			pairs.append([i, q])
			pairs.append([p, q])
		var before := dup_pairs(out)
		var hit := false
		for pr: Array in pairs:
			var tmp: Variant = out[pr[0]]
			out[pr[0]] = out[pr[1]]
			out[pr[1]] = tmp
			if dup_pairs(out) < before:
				hit = true
				break
			tmp = out[pr[0]]
			out[pr[0]] = out[pr[1]]
			out[pr[1]] = tmp
		if not hit:
			push_warning("[CityGen] 成街规则：前排相邻同卡排不开（%s）"
					% str(out[i].get("card", "")))
			break
		i = _first_dup(out)
	return out


## 雷同对数：序列里相邻（塔类卡不算邻楼）且同卡的对数
static func dup_pairs(out: Array) -> int:
	var n := 0
	var last := ""
	for it: Dictionary in out:
		var k := Cards.neighbor_key(str(it["card"]))
		if k == "":
			continue
		if k == last:
			n += 1
		last = k
	return n


## 第一处雷同里靠外那栋的下标；没有雷同返回 -1
static func _first_dup(out: Array) -> int:
	var last := ""
	for i in out.size():
		var k := Cards.neighbor_key(str(out[i]["card"]))
		if k == "":
			continue
		if k == last:
			return i
		last = k
	return -1


## 间距：给出重排后序列里每对相邻楼之间的目标间距（格，≥ 0；落位时「贴」取保底
## 间隙 ABUT_GAP，其余取本档宽）。返回长度 = items.size() − 1。
## stage：0 村（带院子的矮房）/ 1 镇（连续街墙）/ 2 城。
## plaza_of: (card) → 是否为退界留广场的 S4/S5 公建（它两侧的间距走广场档，所在的
## 段不做贴建率校正）。
static func gaps(items: Array, stage: int, rng: RandomNumberGenerator,
		plaza_of: Callable = Callable()) -> Array:
	var n := items.size()
	if n < 2:
		return []
	var plaza: Array = []
	for it: Variant in items:
		plaza.append(plaza_of.is_valid() and bool(plaza_of.call(str(it["card"]))))
	var out: Array = []
	var i := 0
	while i < n - 1:
		var nat: String = nature_of(str(items[i].get("zone", "living")),
				str(items[i + 1].get("zone", "living")), stage)
		var j := i + 1
		while j < n - 1 and nature_of(str(items[j].get("zone", "living")),
				str(items[j + 1].get("zone", "living")), stage) == nat:
			j += 1
		# 这一段：楼 i..j，间距 i..j−1
		var mix: Dictionary = NATURE[nat]["mix"]
		var cats: Array = []   # 各间距的档（广场 = ""）
		var vals: Array = []
		var width_sum := 0.0
		var has_plaza := false
		for k in range(i, j + 1):
			width_sum += float(items[k]["w"])
		for k in range(i, j):
			var cat := ""
			var r: Array = PLAZA_RANGE
			if not (plaza[k] or plaza[k + 1]):
				cat = _draw_category(mix, rng)
				r = GAP_RANGE[cat]
			else:
				has_plaza = true
			cats.append(cat)
			vals.append(lerpf(float(r[0]), float(r[1]), rng.randf()))
		if not has_plaza:
			_fit_cover(cats, vals, mix, width_sum, NATURE[nat]["cover"], rng)
		out.append_array(vals)
		i = j
	return out


## 贴建率校正：段内目标取带内（随种子浮动），靠**增减开间**去凑，不靠把某一处拉长
## ——开间的宽始终留在本档区间内（小院就是 3~6 米，不会为凑数撑成二十几米）。
## 太疏：先把各开间压回本档下限，还超就把最小的开间并成贴墙；
## 太密：先把各开间放到本档上限，还差就把贴墙改成开间（按本性质的份额抽档，余量
## 装不下一档就不开）。四档区间凑不满带时停在能到的最近一端。
static func _fit_cover(cats: Array, vals: Array, mix: Dictionary, width_sum: float,
		cover: Array, rng: RandomNumberGenerator) -> void:
	# 各处保底间隙之外，这一段还能开多少
	var budget := width_sum * (1.0 / lerpf(float(cover[0]), float(cover[1]), rng.randf()) - 1.0) 			- ABUT_GAP * float(cats.size())
	var open_sum := 0.0
	for v: Variant in vals:
		open_sum += float(v)
	if open_sum > budget:
		var slack := open_sum - budget
		for k: int in _by_margin(cats, vals, false):   # 能压的余量大的先压
			if slack <= 0.0:
				break
			var cut := minf(slack, float(vals[k]) - _lo(str(cats[k])))
			vals[k] = float(vals[k]) - cut
			slack -= cut
		var shut: Array = []
		for k in cats.size():
			if cats[k] != "贴":
				shut.append(k)
		shut.sort_custom(func(x, y): return float(vals[x]) < float(vals[y]))
		for k: int in shut:
			if slack <= 0.5:
				break
			slack -= float(vals[k])
			vals[k] = 0.0
			cats[k] = "贴"
	elif open_sum < budget:
		var room := budget - open_sum
		for k: int in _by_margin(cats, vals, true):   # 能涨的余量小的先放
			if room <= 0.0:
				break
			var add := minf(room, _hi(str(cats[k])) - float(vals[k]))
			vals[k] = float(vals[k]) + add
			room -= add
		var blank: Array = []
		for k in cats.size():
			if cats[k] == "贴":
				blank.append(k)
		_shuffle_rng(blank, rng)
		for k: int in blank:
			if room <= 0.5:
				break
			var c := _draw_open_category(mix, room, rng)
			if c == "":
				break
			cats[k] = c
			vals[k] = clampf(room, _lo(c), _hi(c))
			room -= float(vals[k])


## 开间的下标，按还能压 / 还能涨的余量从大到小排
static func _by_margin(cats: Array, vals: Array, grow: bool) -> Array:
	var idx: Array = []
	for k in cats.size():
		if cats[k] != "贴":
			idx.append(k)
	idx.sort_custom(func(x, y): return _margin(cats, vals, int(x), grow) 			> _margin(cats, vals, int(y), grow))
	return idx


static func _margin(cats: Array, vals: Array, k: int, grow: bool) -> float:
	return _hi(str(cats[k])) - float(vals[k]) if grow else float(vals[k]) - _lo(str(cats[k]))


## 从本性质的开间档里按份额抽一档，只要下限装得进 room 的；一档都装不下返回 ""
static func _draw_open_category(mix: Dictionary, room: float,
		rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for c: Variant in mix:
		if c != "贴" and _lo(str(c)) <= room:
			total += float(mix[c])
	var r := rng.randf() * total
	for c: Variant in mix:
		if c != "贴" and _lo(str(c)) <= room:
			r -= float(mix[c])
			if r < 0.0:
				return str(c)
	return ""


static func _lo(cat: String) -> float:
	return float(GAP_RANGE[cat][0])


static func _hi(cat: String) -> float:
	return float(GAP_RANGE[cat][1])


## 种子驱动洗牌（Fisher–Yates）：不吃全局随机源，同种子结果一致
static func _shuffle_rng(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


## 行政卡与两侧首楼的间距：有合规的 S4/S5 公建则留广场，否则按商业街口径
## （贴墙为主，少量窄巷）。返回目标间距（格）。
static func core_gap(rng: RandomNumberGenerator, plaza_a: bool = false,
		plaza_b: bool = false) -> float:
	if plaza_a or plaza_b:
		return lerpf(PLAZA_RANGE[0], PLAZA_RANGE[1], rng.randf())
	var r: Array = GAP_RANGE[_draw_category(NATURE["commercial"]["mix"], rng)]
	return lerpf(float(r[0]), float(r[1]), rng.randf())


## 街区性质：按聚落阶段把分区映射到性质，两栋楼取疏的一侧
static func nature_of(zone_a: String, zone_b: String, stage: int) -> String:
	return str(NATURE_KEYS[maxi(_rank(zone_a, stage), _rank(zone_b, stage))])


## 分区 → 性质序：村里只有市场带算街区，其余是村缘；镇/城按商业街/一般街区/工坊区
static func _rank(zone: String, stage: int) -> int:
	if stage <= 0:
		match zone:
			"core", "market":
				return 1
			_:
				return 3
	match zone:
		"core", "market", "float":
			return 0
		"living":
			return 1
		_:
			return 2


## 按份额抽一档（「贴」等键名即档名）
static func _draw_category(mix: Dictionary, rng: RandomNumberGenerator) -> String:
	var r := rng.randf()
	var acc := 0.0
	var keys: Array = mix.keys()
	for k: Variant in keys:
		acc += float(mix[k])
		if r < acc:
			return str(k)
	return str(keys[keys.size() - 1])
