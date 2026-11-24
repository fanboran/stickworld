class_name ItemTransfer
extends Object
## 容器间原子转移原语 —— items 域唯一的物品搬运语义。
##
## 翻包（尸体→玩家背包）、村仓存取（玩家背包↔区域仓储）、给 NPC 发装备等
## 一切"物品从 A 到 B"都走 move()；不存在绕过本类的直接条目操作。
## 原子性：按目标剩余容量与源持有量的最小值转移，不足部分留在源容器。
##
## 品质保真：条目键 = (def_id, qual)；qual > 0 时精确转移该品质档，qual = 0
## 时按品质升序逐档转移（普通先走，上乘留后）。转移过程不改写品质。

## 转移 count 件 (def_id, qual)：from → to。返回**未转移的余量**（0 = 全部转移）。
## qual = 0 = 任意品质档（从普通到上乘依次搬，各自受目标同档容量截断）。
static func move(from: ItemContainer, to: ItemContainer,
		def_id: StringName, count: int, qual: int = 0) -> int:
	if from == null or to == null or count <= 0:
		return count
	if qual > 0:
		return _move_one_qual(from, to, def_id, count, ItemQuality.normalize(qual))
	var remaining: int = count
	for e in from.entries():
		if remaining <= 0:
			break
		if e["def_id"] != def_id:
			continue
		var q: int = int(e.get("qual", ItemQuality.NORMAL))
		var take: int = mini(mini(remaining, int(e["count"])), to.room_for(def_id, q))
		if take <= 0:
			continue
		if from.remove(def_id, take, q):
			to.add(def_id, take, q)
			remaining -= take
	return remaining


## 整类转移（翻包"全部拿走"按钮）：搬空源容器里的 (def_id, qual)。
## qual = 0 = 该 def 全部品质档。
static func move_all(from: ItemContainer, to: ItemContainer,
		def_id: StringName, qual: int = 0) -> int:
	if from == null or to == null:
		return 0
	return move(from, to, def_id, from.count_of(def_id, qual), qual)


## 单品质档原子转移（move 的精确档分支）
static func _move_one_qual(from: ItemContainer, to: ItemContainer,
		def_id: StringName, count: int, qual: int) -> int:
	var take: int = mini(mini(count, from.count_of(def_id, qual)),
			to.room_for(def_id, qual))
	if take <= 0:
		return count
	if not from.remove(def_id, take, qual):
		return count
	to.add(def_id, take, qual)
	return count - take
