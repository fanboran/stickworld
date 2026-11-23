extends RefCounted
## 一次性新手提示已读位（模块自有存档载荷，纯数据）。
##
## BeginnerTipsService 持一份；随 `world_state` 表的 `beginner_tips` 模块行往返
## （与 economy 的 settlement_economy 行同契约：无行 = 旧档空态）。
## 单测直接 new() 验证一次性语义与 JSON 往返，不依赖 autoload/场景树。

var seen: Dictionary = {}


## 是否已读（空 id 恒 false）。
func has(tip_id: String) -> bool:
	return not tip_id.is_empty() and seen.has(tip_id)


## 记一条已读；首次返回 true（调用方据此决定是否播报）。
func mark(tip_id: String) -> bool:
	if tip_id.is_empty() or seen.has(tip_id):
		return false
	seen[tip_id] = true
	return true


func clear() -> void:
	seen = {}


## 存档载荷：数组保证 JSON/DB 稳定（字典键序无关）。
func to_dict() -> Dictionary:
	return {"seen": seen.keys()}


func from_dict(data: Dictionary) -> void:
	seen = {}
	var rows: Variant = data.get("seen", [])
	if not (rows is Array):
		return
	for row: Variant in rows:
		var s := str(row)
		if not s.is_empty():
			seen[s] = true
