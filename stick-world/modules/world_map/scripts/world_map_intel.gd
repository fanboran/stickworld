class_name WorldMapIntel
extends RefCounted
## 战略图战争/归属情报中枢 —— 归属易手的全消费端同步（C4）+ 战争情报登记（M3）。
##
## 定位：world_map api 的子域助手（RefCounted 持 api 回引，同 _BlobLayer 先例），
## 归属累积表仍留在 api（_tile_owners，test_capture_pipeline 直接断言该表）；
## 本类负责「表写好之后」的三件事：
##   1. 易手落地：改写已加载 L1 数据的 tile.owner_state_id（当前包经渲染器 +
##      邻包 + 出生包），重烘政治染色 mesh，广播 EventBus.territory_owner_changed
##      ——L3 覆染层/政权列表/详情面板等消费端即时知情；
##   2. 世界账面对账：WorldState.cities（tile_key 同键）→ 归属表批量同步
##      （新开局/读档后战略图世界真值对齐，§8.3 关闭期间变更补账）；
##   3. 战争情报：订阅 EventBus.war_started/war_ended/territory_captured，
##      维护「哪里在打」战争登记与最近易手摘要，供战争标记层与情报面板消费。
##
## 数据源：api（归属表/L1 数据/settlement 反查）+ WorldStateView（政权/城账面，
## 只读）+ PoliticalLut（政权色，L3/L2/L1 图例同源）。零写世界账面。
##
## 生命周期：api.get_intel() 懒建并保活；api 节点随战略图场景释放时，
## 方法绑定的 EventBus 连接随 RefCounted 释放自动断开，无跨局残留。

## 战争情报变化（战争开/收、易手摘要追加）——L1 控制器订阅刷新标记层与面板
signal war_intel_changed

## 最近易手摘要容量（环形，量级 = 玩家回看需求；全量历史归编年史 world_chronicle）
const CAPTURE_LOG_CAP := 8

## 宿主 api（world_map/api.gd；归属表 _tile_owners 与 L1 数据的持有者）
var _api: Node = null

## 进行中的战争登记：{war_id(pair_key): {target, attacker, defender}}
## 数据源 = EventBus.war_started/war_ended（WorldWarLedger 广播；玩家在场的
## 真实战斗不经离屏账本，其易手走 capture_log 呈现）
var _active_wars: Dictionary = {}

## 最近易手摘要（环形）：[{settlement_id, from, to, text}]
var _capture_log: Array = []

## 世界账面只读视图（懒建，绑宿主 api 所在树 /root/WorldState）
var _view: WorldStateView = null


## 装配（api.get_intel 首建调用）：订阅战争/易手/开局信号并对账一次
func setup(api: Node) -> void:
	_api = api
	if EventBus != null:
		if not EventBus.war_started.is_connected(_on_war_started):
			EventBus.war_started.connect(_on_war_started)
		if not EventBus.war_ended.is_connected(_on_war_ended):
			EventBus.war_ended.connect(_on_war_ended)
		if not EventBus.territory_captured.is_connected(_on_territory_captured):
			EventBus.territory_captured.connect(_on_territory_captured)
	# 世界账面（re)build 后归属对账（新开局灌契约 / 读档恢复——账面可能已带
	# 易手结果，战略图包数据是静态快照，须拉齐）
	var ws := _world_state()
	if ws != null and ws.has_signal("new_run_started") \
			and not ws.new_run_started.is_connected(sync_from_world):
		ws.new_run_started.connect(sync_from_world)
	if EventBus != null and not EventBus.game_loaded.is_connected(sync_from_world):
		EventBus.game_loaded.connect(sync_from_world)
	sync_from_world()


## api.initialize 尾部钩子：归属染色刷新 +（setup 已做的）订阅不重复
func on_initialized() -> void:
	_api.refresh_territory_ownership()


# ─────────────────────────── 易手落地（C4 核心）────────────────────────────

## 归属累积表已写入（api.set_tile_owner）后的落地：改写 L1 数据 → 重烘染色 →
## 广播 owner_changed（L3 覆染/面板刷新消费端）。渲染器缺失（测试裸 api）时
## 数据改写照做、染色跳过——账面真相不受视图装配影响。
func apply_capture(tile_key: String, from_owner: String, to_owner: String) -> void:
	var renderer: Node = _api.get("_renderer")
	if renderer != null and renderer.has_method("apply_tile_owner"):
		renderer.apply_tile_owner(tile_key, to_owner)
	var birth: L1WorldData = _api.get("_birth_data")
	var data: L1WorldData = _api.get("_data")
	# 出生包与当前包非同一实例时单独改写（渲染器只覆盖当前包与邻包）
	if birth != null and birth != data:
		mutate_tiles(birth, tile_key, to_owner)
	# 玩家疆域集合同步（丢城时须从玩家染色集合移除；内部幂等重烘）
	_api.refresh_territory_ownership()
	# 全量归属广播（L3 城块覆染层 / L1 政权面板刷新的知情入口）
	EventBus.territory_owner_changed.emit(tile_key, from_owner, to_owner)
	war_intel_changed.emit()


## 换包后运行时归属对齐（api.open_l1 切包调用）：新载包是生成期静态快照，
## 按归属累积表逐块改写（表空 = 无易手历史，零开销跳过）
func on_data_swapped(data: L1WorldData) -> void:
	if data == null or _api._tile_owners.is_empty():
		return
	for tk in _api._tile_owners:
		mutate_tiles(data, str(tk), str(_api._tile_owners[tk]))


## 地块当前运行时归属（""= 无易手记录；控制器注入渲染器 tile_owner_lookup 用）
func owner_of(tile_key: String) -> String:
	return str(_api._tile_owners.get(tile_key, ""))


## 世界账面归属对账：cities[].tile_key/owner_state_id 与归属表逐块比差，
## 有差**批量**落地（数据改写逐键、染色重烘一次收口——新开局灌契约即全量
## 1036 城进账，逐键走 apply_capture 的逐次重烘会拖垮 boot，实测 save 全链
## 套件 20s boot 超时即此）。start_new_run 灌契约 / game_loaded 恢复后调用。
## 槽参数兼容两种信号：game_loaded(slot_index) 带参、new_run_started() 无参。
## 声明成默认参数即可同时接两种——之前零参数版本在 game_loaded 上每次都报
## "Method expected 0 argument(s), but called with 1"（引擎错误级）。
func sync_from_world(_slot_index: int = 0) -> void:
	var view := _world_view()
	if not view.has_world():
		return
	var diffs: Array = []   # [[tile_key, to_owner], ...]
	var cities: Dictionary = view.all_cities()
	for sid in cities:
		var c: Variant = cities[sid]
		var tk := str(c.tile_key)
		var owner := str(c.owner_state_id)
		if tk.is_empty() or str(_api._tile_owners.get(tk, "")) == owner:
			continue
		diffs.append([tk, owner])
	if diffs.is_empty():
		return
	var birth: L1WorldData = _api.get("_birth_data")
	var data: L1WorldData = _api.get("_data")
	var renderer: Node = _api.get("_renderer")
	# 邻包在场（视图开着）→ 逐键走完整应用链（改写+重烘+邻包重建，低频路径）；
	# 常态（邻包未装载）→ 只批量改写数据，重烘交给末尾一次玩家集合刷新
	# （玩家集合无变化时 set_owned_tiles 幂等跳过——首次绘制本就惰性烘焙）
	var nb_loaded: bool = renderer != null \
			and not (renderer.get("_nb_packs") as Array).is_empty()
	for d in diffs:
		_api._tile_owners[d[0]] = d[1]
		mutate_tiles(data, d[0], d[1])
		if birth != null and birth != data:
			mutate_tiles(birth, d[0], d[1])
		if nb_loaded and renderer.has_method("apply_tile_owner"):
			renderer.apply_tile_owner(d[0], d[1])
		EventBus.territory_owner_changed.emit(d[0], "", d[1])
	_api.refresh_territory_ownership()
	war_intel_changed.emit()


## 数据包内地块归属改写（tile_id == tile_key；L1 tile_id 与 CityState.tile_key
## 同为 "city_%03d" 口径，见 world_contract_initializer 头注映射规律。
## 纯函数 static：intel 与渲染器共用，避免两处各写一份同语义循环）
static func mutate_tiles(data: L1WorldData, tile_key: String, owner: String) -> void:
	if data == null:
		return
	for tile in data.tiles:
		if tile.tile_id == tile_key:
			tile.owner_state_id = owner


# ─────────────────────────── 战争情报（M3）────────────────────────────────

func _on_war_started(war_id: String, target: String, attacker: String, defender: String) -> void:
	_active_wars[war_id] = {"target": target, "attacker": attacker, "defender": defender}
	war_intel_changed.emit()


func _on_war_ended(war_id: String, _target: String, _attacker: String,
		_defender: String, _outcome: String) -> void:
	if not _active_wars.has(war_id):
		return
	_active_wars.erase(war_id)
	war_intel_changed.emit()


## 易手摘要（EventBus.territory_captured：战斗结算与离屏占领两路都汇于此）
func _on_territory_captured(settlement_id: String, from_faction: String, to_faction: String) -> void:
	_capture_log.append({
		"settlement_id": settlement_id, "from": from_faction, "to": to_faction,
		"text": "%s：%s 夺自 %s" % [_settlement_name(settlement_id),
				faction_display(to_faction), faction_display(from_faction)],
	})
	if _capture_log.size() > CAPTURE_LOG_CAP:
		_capture_log.pop_front()
	war_intel_changed.emit()


## 进行中战争行（战争标记层/情报面板数据源）：
## [{war_id, target, target_name, attacker, attacker_name, attacker_color,
##   defender, defender_name}]
func war_rows() -> Array:
	var out: Array = []
	for war_id in _active_wars:
		var w: Dictionary = _active_wars[war_id]
		var target := str(w["target"])
		var attacker := str(w["attacker"])
		out.append({
			"war_id": str(war_id), "target": target,
			"target_name": _settlement_name(target),
			"attacker": attacker, "attacker_name": faction_display(attacker),
			"attacker_color": faction_color(attacker),
			"defender": str(w["defender"]), "defender_name": faction_display(str(w["defender"])),
		})
	# 攻方名排序（确定性；面板与测试的稳定行序）
	out.sort_custom(func(a, b) -> bool: return str(a["war_id"]) < str(b["war_id"]))
	return out


## 最近易手摘要行（环形快照；text 已格式化「新主 夺自 原主」）
func capture_rows() -> Array:
	return _capture_log.duplicate()


## 当前视图的战争标记（L1 地图坐标）：目标城在当前/出生包内的战争才出标记，
## 包外目标静默跳过（L3 世界视图另按 8192 锚点自标，见 l3_map_controller）
## [{pos: Vector2, color: Color(攻方色), target: settlement_id}]
func war_markers() -> Array:
	var out: Array = []
	for row in war_rows():
		var pos := _settlement_pos(str(row["target"]))
		if pos == Vector2.INF:
			continue
		out.append({"pos": pos, "color": faction_color(str(row["attacker"])),
				"target": str(row["target"])})
	return out


## 出征情报（TravelDialog.attack_info_fn 注入点；原控制器内联版迁入并补全）：
## 目标城账面敌情 {enemy, garrison, faction_name, level, level_name, shape,
## shape_label, loot, population, dist_px}——城入账且非玩家所有即敌城；
## 兵力/战斗互斥等完整校验归 ConquestLauncher，这里只喂展示文案。
func attack_info(settlement_id: String) -> Dictionary:
	var out := {"enemy": false, "garrison": 0, "faction_name": "",
		"level": 0, "level_name": "", "shape": "field", "shape_label": "野战",
		"loot": "归附者 2 名 + 军械/铁锭/药水/铜币20", "population": 0, "dist_px": -1.0}
	var summary: Dictionary = _world_view().city_summary(settlement_id)
	if not bool(summary.get("found", false)):
		return out
	var owner_id := str(summary.get("owner_state_id", ""))
	out["enemy"] = owner_id != WorldStateView.PLAYER_FACTION_ID
	out["garrison"] = int(summary.get("garrison", 0))
	out["faction_name"] = faction_display(owner_id)
	out["level"] = int(summary.get("level", 0))
	out["level_name"] = WorldStateView.level_name(int(out["level"]))
	out["population"] = int(summary.get("population", 0))
	var shape := "field"
	if int(out["level"]) >= 3:
		shape = "assault"
	elif int(out["level"]) == 2:
		shape = "street"
	out["shape"] = shape
	out["shape_label"] = {"field": "野战", "street": "巷战", "assault": "攻坚"}.get(shape, "野战")
	# 距离情报：玩家当前所在聚落 → 目标城直线距离（地图单位；解析失败保持 -1）
	if _api != null and _api.has_method("get_player_settlement") \
			and _api.has_method("region_distance"):
		var from_sid := str(_api.get_player_settlement())
		if not from_sid.is_empty():
			out["dist_px"] = _api.region_distance(from_sid, settlement_id)
	return out


# ─────────────────────────── 显示与解析 ────────────────────────────────────

## 政权显示名（账面政权名 / 玩家政权 / 无主兜底；走世界账面只读视图）
func faction_display(state_id: String) -> String:
	return _world_view().faction_display_name(state_id)


## 政权图色（PoliticalLut 查表——与 L2/L3 政治图同色源；玩家 id 不在生成端
## 政权表，回退玩家疆域色；LUT 缺失/未知 id 回退无主灰）
static func faction_color(state_id: String) -> Color:
	if state_id == WorldStateView.PLAYER_FACTION_ID:
		return MapTokens.L1_PLAYER_TERRITORY_COLOR
	var lut := PoliticalLut.load_shared()
	if lut != null:
		var c := lut.color_of(state_id)
		if c.a > 0.0:
			return c
	return MapTokens.L1_NEIGHBOR_COLOR


## 聚落显示名（当前包 → 出生包兜底；查无回退 settlement_id）
func _settlement_name(settlement_id: String) -> String:
	var sref := _settlement_ref_in(settlement_id)
	return sref.name if sref != null and not sref.name.is_empty() else settlement_id


## 聚落位置（当前包 → 出生包兜底；两包都查无返回 Vector2.INF）
func _settlement_pos(settlement_id: String) -> Vector2:
	var sref := _settlement_ref_in(settlement_id)
	return sref.position if sref != null else Vector2.INF


## 聚落引用（当前数据优先，出生包兜底——战争目标多在出生包外，跨包链路
## 与 api._region_world_position 同口径）
func _settlement_ref_in(settlement_id: String) -> SettlementRef:
	if _api == null:
		return null
	var sref: SettlementRef = _api.get_settlement_ref(settlement_id) \
			if _api.has_method("get_settlement_ref") else null
	if sref != null:
		return sref
	var birth: L1WorldData = _api.get("_birth_data")
	if birth == null:
		return null
	for tile in birth.tiles:
		if tile.settlement != null and tile.settlement.settlement_id == settlement_id:
			return tile.settlement
	return null


## 世界账面只读视图（懒建；绑宿主 api 所在树，api 不在树中 = 空绑定全兜底）
func _world_view() -> WorldStateView:
	if _view == null:
		_view = WorldStateView.from_node(_api as Node)
	return _view


## /root/WorldState（api 不在场景树时返回 null——测试裸 api 安全）
func _world_state() -> Node:
	if _api == null or not (_api is Node) or not (_api as Node).is_inside_tree():
		return null
	return (_api as Node).get_node_or_null("/root/WorldState")
