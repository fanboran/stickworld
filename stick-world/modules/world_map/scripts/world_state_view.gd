class_name WorldStateView
extends RefCounted
## 世界账面只读视图 —— 战略图 UI 消费 WorldState.cities/factions 的集中出口
## （世界模型整合 M2 观测与消费侧，完整版蓝图 §3.4「活的账面世界」）。
##
## 职责集中：id 查找 / 聚合 / 排序 / 显示文本全部走本类，UI 层（聚落 tooltip /
## 政权列表 / 政权详情 / dev 观测台）不做散落的字典访问。**零写操作**——世界
## 演化的写回归世界模型战争线，本类只读；UI 每次刷新现查现显，账面 tick 推进
## 后下一次查询即见新值（不含本地缓存副本，防双真相源）。
##
## 数据源注入两路：
##   - 生产：`from_node(node)` 取 `/root/WorldState` autoload（场景树内 UI 用；
##     节点不在树中时绑定为空 → 全部查询按缺失回退，UI 不崩）
##   - 测试/工装：`bind(ws)` 注入 preload 脚本 new() 出的 WorldState 实例
##     （unit 层不碰 autoload，见 tests/batch_runner.gd 准入标准）
##
## 「玩家政权」：由 id == "player"（WorldState.PLAYER_FACTION_ID）判定，政权
## 记录缺失时也按此 id 显示「玩家政权」（start_new_run 常注册、防御兜底）。

## 玩家政权 id（与 WorldState.PLAYER_FACTION_ID 同语义双字面量；core 不依赖
## 模块、模块不引 core autoload 常量，先例：world_contract_initializer.gd）
const PLAYER_FACTION_ID := "player"

## 无主/未注册兜底显示名（空 id 与查无政权时）
const NO_FACTION_LABEL := "无主"

## 档位中文名（CityState.level / SettlementRef.Level 同形 1-5；权威口径见
## city_state.gd 头注——账面档位与玩家进城所见 SettlementRef.level 逐城一致）
const LEVEL_NAMES := {
	1: "聚落",
	2: "镇",
	3: "城市",
	4: "中心城市",
	5: "帝国首都",
}

## WorldState 实例（无类型注解：world_state.gd 无 class_name，autoload 以路径
## 注册；null = 未绑定，全部查询走缺失回退）
var _ws = null


## 注入 WorldState 实例（返回 self 便于链式构造）
func bind(ws) -> WorldStateView:
	_ws = ws
	return self


## 生产注入：从场景树任取节点，绑 /root/WorldState autoload（不在树中 = 空绑定）
static func from_node(node: Node) -> WorldStateView:
	var view := WorldStateView.new()
	if node != null and node.is_inside_tree():
		view.bind(node.get_node_or_null("/root/WorldState"))
	return view


## 是否已绑定数据源（未绑定 = 视图全兜底态；测试/调试读取）
func has_world() -> bool:
	return _ws != null


# ─────────────────────────────── id 查找 ────────────────────────────────

## 按 settlement_id 查城市账面（缺失返回 null，不崩）
func get_city(settlement_id: String) -> CityState:
	if _ws == null or settlement_id.is_empty():
		return null
	return _ws.cities.get(settlement_id) as CityState


## 按 state_id 查政权账面（缺失返回 null，不崩）
func get_faction(state_id: String) -> FactionState:
	if _ws == null or state_id.is_empty():
		return null
	return _ws.factions.get(state_id) as FactionState


## 城市域全表（{settlement_id: CityState}；战争情报对账等遍历消费端用）。
## **只读约定**：返回引用不设防（遍历/查值用，禁止经此写账面——写回走战争线）
func all_cities() -> Dictionary:
	return _cities()


## 归属政权显示名：注册政权用其 name；玩家 id 兜底「玩家政权」；未知 id 显示
## id 本身；空 id 显示「无主」
func faction_display_name(state_id: String) -> String:
	if state_id.is_empty():
		return NO_FACTION_LABEL
	var f := get_faction(state_id)
	if f != null and not f.name.is_empty():
		return f.name
	if state_id == PLAYER_FACTION_ID:
		return "玩家政权"
	return state_id


# ─────────────────────────────── 聚合查询 ────────────────────────────────

## 单城守军总数（garrison {profile_id: int} 数量求和；纯函数）
static func city_garrison_total(city: CityState) -> int:
	var total := 0
	for profile_id in city.garrison:
		total += int(city.garrison[profile_id])
	return total


## 单城账面摘要（tooltip 真值行数据源）：
##   found           城是否入账（WorldState.cities 命中）
##   owner_state_id / owner_name / owner_registered
##   population / level / garrison
## 未入账返回 found=false 的空摘要（调用方回退静态字段展示）
func city_summary(settlement_id: String) -> Dictionary:
	var out := {
		"found": false, "settlement_id": settlement_id,
		"owner_state_id": "", "owner_name": "", "owner_registered": false,
		"population": 0, "level": 0, "garrison": 0,
	}
	var c := get_city(settlement_id)
	if c == null:
		return out
	out["found"] = true
	out["owner_state_id"] = c.owner_state_id
	out["owner_name"] = faction_display_name(c.owner_state_id)
	out["owner_registered"] = get_faction(c.owner_state_id) != null
	out["population"] = int(c.population)
	out["level"] = c.level
	out["garrison"] = city_garrison_total(c)
	return out


## 某政权名下城市列表（委托 WorldState.get_faction_cities；未绑定为空数组）
func cities_of(state_id: String) -> Array:
	if _ws == null:
		return []
	return _ws.get_faction_cities(state_id)


## 全政权聚合行（政权列表/详情/观测台共用数据源）。
## 行字段：state_id / name / is_player / n_cities / population / garrison /
## capital_settlement_id / registered（政权记录在册）。
## 未注册政权但有城（旧档 factions 域缺失等）也并入行内（registered=false）。
## 排序：玩家置顶 → 人口降序 → state_id 升序（确定性）。
func faction_rows() -> Array:
	var acc: Dictionary = {}
	for state_id in _factions():
		var f: FactionState = _factions()[state_id]
		var fid := str(state_id)
		acc[fid] = {
			"state_id": fid,
			"name": f.name,
			"is_player": fid == PLAYER_FACTION_ID,
			"n_cities": 0, "population": 0, "garrison": 0,
			"capital_settlement_id": f.capital_settlement_id,
			"registered": true,
		}
	# 单遍扫城聚合（政权数 × 城数的双层查询在千城量级下浪费，一次线性足够）
	for settlement_id in _cities():
		var c: CityState = _cities()[settlement_id]
		var oid := c.owner_state_id
		if oid.is_empty():
			continue
		if not acc.has(oid):
			acc[oid] = {
				"state_id": oid, "name": "", "is_player": oid == PLAYER_FACTION_ID,
				"n_cities": 0, "population": 0, "garrison": 0,
				"capital_settlement_id": "", "registered": false,
			}
		var row: Dictionary = acc[oid]
		row["n_cities"] = int(row["n_cities"]) + 1
		row["population"] = int(row["population"]) + int(c.population)
		row["garrison"] = int(row["garrison"]) + city_garrison_total(c)
	var rows: Array = acc.values()
	sort_faction_rows(rows)
	return rows


## 某政权聚合摘要（详情面板单行查询；未注册政权返回 registered=false 空行）
func faction_summary(state_id: String) -> Dictionary:
	for row in faction_rows():
		if str(row.get("state_id", "")) == state_id:
			return row
	return {
		"state_id": state_id, "name": "", "is_player": state_id == PLAYER_FACTION_ID,
		"n_cities": 0, "population": 0, "garrison": 0,
		"capital_settlement_id": "", "registered": false,
	}


## 人口前 N 政权（观测台用；排序口径同 faction_rows——玩家置顶 → 人口降序）
func top_factions(limit: int) -> Array:
	var rows := faction_rows()
	return rows.slice(0, maxi(limit, 0))


## 聚合行排序（就地）：玩家置顶 → 人口降序 → state_id 升序
static func sort_faction_rows(rows: Array) -> void:
	rows.sort_custom(_row_less)


static func _row_less(a: Dictionary, b: Dictionary) -> bool:
	var ap := bool(a.get("is_player", false))
	var bp := bool(b.get("is_player", false))
	if ap != bp:
		return ap
	var pa := int(a.get("population", 0))
	var pb := int(b.get("population", 0))
	if pa != pb:
		return pa > pb
	return str(a.get("state_id", "")) < str(b.get("state_id", ""))


## 世界总览（观测台数据源）：政权数 / 城数 / 总人口 / 总守军
func world_summary() -> Dictionary:
	var out := {"n_factions": _factions().size(), "n_cities": 0,
			"total_population": 0, "total_garrison": 0}
	for settlement_id in _cities():
		var c: CityState = _cities()[settlement_id]
		out["n_cities"] = int(out["n_cities"]) + 1
		out["total_population"] = int(out["total_population"]) + int(c.population)
		out["total_garrison"] = int(out["total_garrison"]) + city_garrison_total(c)
	return out


# ─────────────────────────────── 显示文本 ────────────────────────────────

## 档位中文名（越界回退「?」）
static func level_name(level: int) -> String:
	return String(LEVEL_NAMES.get(level, "?"))


## 城市账面行文案（tooltip 真值行）：「人口 332 · 守军 4」
static func city_stats_line(summary: Dictionary) -> String:
	return "人口 %d · 守军 %d" % [int(summary.get("population", 0)),
			int(summary.get("garrison", 0))]


## 政权聚合行文案（列表/详情/观测台共用）：「城 3 · 人口 1234 · 守军 12」
static func faction_stats_line(row: Dictionary) -> String:
	return "城 %d · 人口 %d · 守军 %d" % [int(row.get("n_cities", 0)),
			int(row.get("population", 0)), int(row.get("garrison", 0))]


## 城市列表行文案（详情面板城市清单）：「达拉集 · T2 镇 · 人口 332 · 守军 4」
## name 传空时回退 settlement_id
static func city_list_line(name: String, summary: Dictionary) -> String:
	var display := name if not name.is_empty() else str(summary.get("settlement_id", ""))
	var level := int(summary.get("level", 0))
	return "%s · T%d %s · %s" % [display, level, level_name(level),
			city_stats_line(summary)]


# ─────────────────────────────── 内部 ────────────────────────────────

## 两域容器兜底读取（未绑定返回空字典，遍历安全）
func _cities() -> Dictionary:
	return _ws.cities if _ws != null and _ws.cities != null else {}


func _factions() -> Dictionary:
	return _ws.factions if _ws != null and _ws.factions != null else {}
