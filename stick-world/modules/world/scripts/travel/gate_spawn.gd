extends RefCounted
## gate_spawn.gd —— 城门链落点解析（GameRoot map_loaded 编排的纯逻辑子域）。
##
## 输入：当前加载图 + 进图侧 + SceneLoader 的 spawn_hint。
## 输出：{} = 按图默认出生点；{"pos": Vector2} = 落对应城门内侧。
## 无城门图（战场/资源图）由地图侧 get_gate_spawn_point 返回 Vector2.INF，
## 这里折算成 {}，调用方无需判断 INF 语义。

static func resolve(map: Node, entry_side: int, spawn_hint: String) -> Dictionary:
	if spawn_hint != "gate" or map == null or not map.has_method("get_gate_spawn_point"):
		return {}
	var gp: Vector2 = map.get_gate_spawn_point(entry_side)
	if gp == Vector2.INF:
		return {}
	return {"pos": gp}
