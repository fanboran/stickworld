class_name ItemStack
extends RefCounted
## 物品运行时堆（def_id + count + qual；背包与装备槽的最小存储单元）。
##
## 引用 ItemDef 的 id 而非对象本身——序列化只存 (id, count, qual)，ItemDB 查表
## 还原，存档体积极小且定义热改即时生效。
##
## qual（品质，1 普通 / 2 精良 / 3 上乘）是装备实例属性：同一 def 可并存不同
## 品质的堆；材料/消耗品/弹药恒为 1（ItemQuality.of_def 归一，见 ItemContainer）。
## 旧档缺 qual 字段默认 1（向前兼容）。

var def_id: StringName = &""
var count: int = 1
var qual: int = ItemQuality.NORMAL


func _init(p_def_id: StringName = &"", p_count: int = 1,
		p_qual: int = ItemQuality.NORMAL) -> void:
	def_id = p_def_id
	count = p_count
	qual = ItemQuality.normalize(p_qual)


func def() -> ItemDef:
	return ItemDB.get_def(def_id)


func is_empty() -> bool:
	return count <= 0 or def_id == &""


## 品质名（UI/tooltip 用；非装备恒"普通"）
func quality_name() -> String:
	return ItemQuality.name_of(qual)


## 与另一堆是否同物且可合并（同 def 且**同品质**；装备类 max_stack=1 永远不可）
func can_merge_with(other: ItemStack) -> bool:
	if other == null or is_empty() or other.is_empty():
		return false
	if def_id != other.def_id or qual != other.qual:
		return false
	return def() != null and def().max_stack > 1


## 还能吃进多少件（对同物 other）
func room_for(other: ItemStack) -> int:
	if not can_merge_with(other):
		return 0
	return maxi(0, def().max_stack - count)


func to_dict() -> Dictionary:
	return {"id": String(def_id), "count": count, "qual": qual}


static func from_dict(d: Dictionary) -> ItemStack:
	return ItemStack.new(StringName(str(d.get("id", ""))), int(d.get("count", 1)),
			int(d.get("qual", ItemQuality.NORMAL)))
