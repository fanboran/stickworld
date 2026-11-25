class_name ItemContainer
extends RefCounted
## 列表制物品容器 —— items 域的统一库存抽象。
##
## 一切库存场景（玩家背包 / 尸体遗物 / 载具货舱 / 未来工坊仓库）都是本类的
## 实例；区域仓储（村仓）经 RegionStorage 桥接经济层，同以本类为物品语义出口。
##
## 容量语义（创始人裁决，docs/设计/系统/14-背包与装备系统.md §2.2）：
##   **无总格数/总数量限制，唯一上限 = 每类物品的 max_stack**（条目即堆）。
##   超出上限的部分 add 返回余量，由来源处理。容器级可用 stack_overrides
##   覆盖单类上限（如村仓大宗仓储放大石料上限）。
##
## 条目键 = (def_id, qual)：同 def 不同品质（普通/精良/上乘）是**不同条目**，
## 各自独立参与合并/上限/序列化（品质三档，见 ItemQuality）。品质只属于装备，
## 非装备物品 qual 一律归一到 1，不会产生品质分条。

signal contents_changed

## 条目表：def_id(StringName) → {qual(int) → count(int)}
var _items: Dictionary = {}

## 单类堆叠上限覆盖（def_id → cap；缺省回落 def.max_stack）
var stack_overrides: Dictionary = {}


## 放入物品。返回**放不下的余量**（0 = 全放入；上限 = 该 (def, qual) 的有效堆叠上限）。
func add(def_id: StringName, count: int = 1, qual: int = ItemQuality.NORMAL) -> int:
	if def_id == &"" or count <= 0:
		return count
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null:
		return count
	var q: int = ItemQuality.of_def(def, qual)
	var cap: int = stack_cap(def_id)
	var bucket: Dictionary = _items.get(def_id, {})
	var cur: int = int(bucket.get(q, 0))
	var room: int = maxi(0, cap - cur)
	var take: int = mini(room, count)
	if take > 0:
		bucket[q] = cur + take
		_items[def_id] = bucket
		contents_changed.emit()
	return count - take


## 移除物品。qual > 0 = 指定品质精确扣；qual = 0 = 任意品质（从普通到上乘依次扣，
## 优先消耗低品质，保住玩家的上乘装备）。数量不足则整体失败（不动条目）。
func remove(def_id: StringName, count: int = 1, qual: int = 0) -> bool:
	if count <= 0:
		return true
	if not _items.has(def_id):
		return false
	if count_of(def_id, qual) < count:
		return false
	var bucket: Dictionary = _items[def_id]
	if qual > 0:
		var q: int = ItemQuality.normalize(qual)
		var left: int = int(bucket.get(q, 0)) - count
		if left > 0:
			bucket[q] = left
		else:
			bucket.erase(q)
	else:
		var left_to_remove: int = count
		for q in _sorted_quals(bucket):
			if left_to_remove <= 0:
				break
			var have: int = int(bucket.get(q, 0))
			var take: int = mini(have, left_to_remove)
			left_to_remove -= take
			if have - take > 0:
				bucket[q] = have - take
			else:
				bucket.erase(q)
	if bucket.is_empty():
		_items.erase(def_id)
	contents_changed.emit()
	return true


## 当前持有量（qual = 0 汇总全部品质；> 0 只数指定品质）
func count_of(def_id: StringName, qual: int = 0) -> int:
	if not _items.has(def_id):
		return 0
	var bucket: Dictionary = _items[def_id]
	if qual > 0:
		return int(bucket.get(ItemQuality.normalize(qual), 0))
	var total: int = 0
	for q in bucket:
		total += int(bucket[q])
	return total


## 是否持有至少 count 件（qual 语义同 count_of）
func has_item(def_id: StringName, count: int = 1, qual: int = 0) -> bool:
	return count_of(def_id, qual) >= count


## 还能收进多少（对 (def_id, qual) 的剩余容量）
func room_for(def_id: StringName, qual: int = ItemQuality.NORMAL) -> int:
	var def: ItemDef = ItemDB.get_def(def_id)
	if def == null:
		return 0
	return maxi(0, stack_cap(def_id) - count_of(def_id, qual))


## 单类有效堆叠上限（override 优先，回落 def.max_stack；对每个品质档独立生效）
func stack_cap(def_id: StringName) -> int:
	if stack_overrides.has(def_id):
		return int(stack_overrides[def_id])
	var def: ItemDef = ItemDB.get_def(def_id)
	return def.max_stack if def != null else 0


## 全部条目（只读快照）：[{def_id, qual, count, def}]，
## 按 类别序→名称序→品质升序 排列（同 def 不同品质相邻，UI 列表直接分条消费）
func entries() -> Array:
	var out: Array = []
	for key in _items:
		var d: ItemDef = ItemDB.get_def(key)
		if d == null:
			continue
		var bucket: Dictionary = _items[key]
		for q in bucket:
			var n: int = int(bucket[q])
			if n <= 0:
				continue
			out.append({"def_id": key, "qual": int(q), "count": n, "def": d})
	out.sort_custom(func(a, b):
		if a["def"].category != b["def"].category:
			return a["def"].category < b["def"].category
		if a["def"].display_name != b["def"].display_name:
			return a["def"].display_name < b["def"].display_name
		return a["qual"] < b["qual"])
	return out


func is_empty() -> bool:
	return _items.is_empty()


## 总条目数（(def, qual) 组数——非总件数；列表制无总件数上限语义）
func entry_count() -> int:
	var n: int = 0
	for key in _items:
		n += (_items[key] as Dictionary).size()
	return n


func clear() -> void:
	if _items.is_empty():
		return
	_items.clear()
	contents_changed.emit()


# ─────────────────────────────── 序列化 ────────────────────────────────

## 序列化：{def_id: {qual: count}}。旧格式 {def_id: count} 由 from_dict 兼容。
func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for key in _items:
		var bucket: Dictionary = {}
		for q in _items[key]:
			bucket[str(int(q))] = int(_items[key][q])
		out[String(key)] = bucket
	return out


## 反序列化（兼容旧档平铺 {def_id: count}：缺品质字段按 1）。
func from_dict(d: Dictionary) -> void:
	_items.clear()
	for key in d:
		var def_id := StringName(String(key))
		var def: ItemDef = ItemDB.get_def(def_id)
		if def == null:
			continue
		var raw: Variant = d[key]
		if raw is Dictionary:
			for q_key in raw:
				var n: int = int(raw[q_key])
				if n > 0:
					_add_raw(def, def_id, int(str(q_key)), n)
		elif raw is int or raw is float:
			var n: int = int(raw)
			if n > 0:
				_add_raw(def, def_id, ItemQuality.NORMAL, n)
	contents_changed.emit()


## 反序列化内部：按 (def, qual) 累加（重复键安全）
func _add_raw(def: ItemDef, def_id: StringName, qual: int, count: int) -> void:
	var q: int = ItemQuality.of_def(def, qual)
	var bucket: Dictionary = _items.get(def_id, {})
	bucket[q] = int(bucket.get(q, 0)) + count
	_items[def_id] = bucket


## 品质档升序（普通→精良→上乘；remove 任意品质的扣减顺序）
func _sorted_quals(bucket: Dictionary) -> Array:
	var out: Array = []
	for q in bucket:
		out.append(int(q))
	out.sort()
	return out
