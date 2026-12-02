extends RefCounted
## 城市生成·成街规则域（《建筑规制与模块化拼接》19 §八）——前排的**选池额度**与
## **排序**。
##
## 输入一侧（从街心向外）的楼序列，每项 {card, w（画面宽，格）, zone}；输出重排后的
## 序列。间距不由本域给：前排楼首尾相接，相邻楼间距恒为保底间隙（city_gen_layout 的
## MIN_GAP = 本文件的 ABUT_GAP）——摆街规则不再产生装饰性开间（创始人：大街不要有
## 空白的地方）。
##   · 排序的硬约束：相邻楼不同卡（19 §九「相邻不得同材质同层数同开间数」——整卡
##     口径下不同卡是它的充分条件）。雷同判定穿过塔类卡（Cards.SEE_THROUGH）：审计
##     工位把城防与塔类摘出前排序列后再比相邻，隔着一座塔的两栋同卡照样算雷同。
##   · 同卡单区 ≤ CARD_COPIES_MAX 张由选卡处保证（city_gen_seq 的区队列共用一份额度）
##     ——一屏内同卡 ≤ 2 随之成立，这里只管排序。
##   · 软目标：相邻层数差 ≤ 1（§8.2 约七成）、相邻不同时同材质同层数同开间、不同宽
##     （§8.1 贴墙不得同宽同层同材质）。
## 纯静态纯函数；随机数显式传入（种子驱动，确定性契约）。

const Cards := preload("res://modules/world/scripts/map/city_gen_cards.gd")

## 同一张卡每区至多几张：一屏 80 格摆得下四五栋楼，两张同卡无论怎么排
## 都不会在一屏里出现三次。区队列共用这一个额度
const CARD_COPIES_MAX := 2

## 「贴墙」落位时的保底间隙（格）：檐口不相压——排布域的 MIN_GAP 取本值。
## 前排每一对相邻楼都取本值（首尾相接），不再有「窄巷 / 小院 / 院场」的装饰性开间。
const ABUT_GAP := 0.6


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


## 收尾修复：把雷同对里的一张与别的楼对调。同卡每区 ≤ 2 张时，相撞的两张必是这张卡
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
