class_name RegionStorage
extends ItemContainer
## 区域仓储的物品容器视图 —— 经济台账（RegionStorageBackend 端口）的实时视图。
##
## 村仓 ContainerScreen 的数据源：把某区域的资源库存（经济层 float 台账）
## 呈现为 ItemContainer 语义（资源品 def 经 ItemsAPI.RESOURCE_BY_ITEM 映射），
## 存取转发给注入的 RegionStorageBackend——**经济层 float/供需/价格照旧**，
## 本类只做物品语义的读写视图（件数取整）。
##
## items 域零出向：本类不认识任何 L2 模块，账本绑定（resources ResourcesApi
## 适配）由 L2 消费方（units 交互层）在实例化时经端口注入。
##
## 注意：非资源品（武器/护甲/消耗品）不进区域仓储（个人口袋语义，
## 设计文档 10 §3.3 边界）——add/remove 对非映射物返回余量/失败。

const REGION_STACK_CAP: int = 999999  # 区域大宗仓储不设实质上限

var region_id: String = ""
var _backend: RegionStorageBackend = null  # 账本端口（类型化契约；null = 只读空视图）


func _init(p_region_id: String = "", p_backend: RegionStorageBackend = null) -> void:
	region_id = p_region_id
	_backend = p_backend


# ─────────────────────────────── ItemContainer 协议（ContainerScreen 消费）────

## 存入（玩家往村仓放资源品）：非资源品全量退回。资源无品质概念，qual 忽略。
func add(def_id: StringName, count: int = 1, _qual: int = ItemQuality.NORMAL) -> int:
	var res_id: StringName = ItemsAPI.resource_id_for(def_id)
	if res_id == &"" or count <= 0 or _backend == null:
		return count
	_backend.produce(String(res_id), float(count), region_id, "player_deposit")
	return 0


## 取出（玩家从村仓取资源品）：库存不足整体失败。资源恒为普通档，qual 忽略。
func remove(def_id: StringName, count: int = 1, _qual: int = 0) -> bool:
	var res_id: StringName = ItemsAPI.resource_id_for(def_id)
	if res_id == &"" or count <= 0 or _backend == null:
		return false
	if count_of(def_id) < count:
		return false
	var r: Dictionary = _backend.consume(String(res_id), float(count), region_id, "player_withdraw")
	return bool(r.get("ok", false))


## 当前存量（float 台账取整；非资源品 0）。资源无品质分档，qual 忽略。
func count_of(def_id: StringName, _qual: int = 0) -> int:
	var res_id: StringName = ItemsAPI.resource_id_for(def_id)
	if res_id == &"" or _backend == null:
		return 0
	return int(_backend.get_stock(String(res_id), region_id))


## 区域仓储不设实质上限（大宗语义）
func room_for(_def_id: StringName, _qual: int = ItemQuality.NORMAL) -> int:
	return REGION_STACK_CAP


func stack_cap(def_id: StringName) -> int:
	return REGION_STACK_CAP if ItemsAPI.resource_id_for(def_id) != &"" else 0


## 条目快照（ContainerScreen 左栏）：只列**有库存的资源品**
func entries() -> Array:
	var out: Array = []
	if _backend == null:
		return out
	for def_id in ItemsAPI.RESOURCE_BY_ITEM:
		var n: int = count_of(def_id)
		if n <= 0:
			continue
		var def: ItemDef = ItemDB.get_def(def_id)
		if def != null:
			out.append({"def_id": def_id, "qual": ItemQuality.NORMAL, "count": n, "def": def})
	return out


func is_empty() -> bool:
	return entries().is_empty()
