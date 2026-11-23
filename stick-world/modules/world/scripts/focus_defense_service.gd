class_name FocusDefenseService extends Node
## FOCUS 城真实守城战编排（world 组合根侧；AI 攻玩家在场城 → 当前场景接敌）。
##
## 链路（任务「AI 主动攻玩家在场 FOCUS 城」）：
##   WorldWarLedger 判定玩家所有 FOCUS 城 + 玩家当前在该聚落
##     → EventBus.focus_defense_requested(settlement, attacker, defender, staging_ids)
##     → 本服务校验（玩家确在当前图/无敌情/无进行中战斗）
##         → 攻方按 staging 城账面 garrison 投影、从地图左缘入场（faction 1）
##         → 守方 = 当前图我方单位（含玩家本人/随行）+ 目标城 garrison 投影
##           + 经济常备军投影（soldier=true 且无活实体的补刷，faction 2/0 归队）
##         → BattleDirector.start_battle_at(..., player_faction=DEFENDER, BattleContext)
##     → BattleInstance.battle_settled → BattleOutcomeSink 写回（守军扣减/易手/
##       攻方 staging 阵亡扣回）+ 本服务收场清理并广播 focus_defense_resolved
##     → WorldWarLedger 只收场自己的战争登记，不重写归属（防双算）。
##
## 边界语义：
##   - 玩家不在目标图 / 无当前图 / 战斗互斥 / 兵力投影为空 → 回 resolved("deferred")，
##     账本把战争降回账面推进（玩家离屏时退化为账本结算）；
##   - 同一时刻只允许一场 FOCUS 守城（_active 防重入；同目标重复请求静默忽略）；
##   - 离图（map_unloaded）/ 读档（game_loaded）：清活动登记；离图发 aborted 让
##     账本恢复账面推进（战斗未结算即中止，不残留 faction 态）。
##   - 战后清理：我方单位 faction 复原 0；攻方投影/守军投影实体释放（账面已结算）；
##     经济征募投影存活者保留为玩家单位、阵亡者从经济人口移除；玩家真身死亡惩罚
##     不在此处（PlayerDeathService 独立订阅死亡信号）。
##
## 可注入设计（测试不依赖 autoload/场景树，先例 ConquestLauncher）：
##   cities_provider / economy_provider / scene_loader / director / spawner_scene /
##   world_map_api / presence_override 全可换假件；缺省走生产路径。

## 跨模块类型契约出口（combat/api.gd 常量；audit_deps 只认 api.gd preload）
const CombatApi := preload("res://modules/combat/api.gd")
const ScriptContext := CombatApi.BATTLE_CONTEXT_SCRIPT
const ScriptInstance := CombatApi.BATTLE_INSTANCE_SCRIPT
const ScriptGarrisonSpawner := CombatApi.GARRISON_SPAWNER_SCRIPT
const ScriptCity := preload("res://core/entities/city_state.gd")
const UnitsApi := preload("res://modules/units/api.gd")
const PlanScript := preload("res://modules/world/scripts/focus_defense_plan.gd")
const ScriptSupport := preload("res://modules/world/scripts/focus_defense_support.gd")

## 玩家政权 id 保留字（WorldState.PLAYER_FACTION_ID / world_map PLAYER_OWNER_ID 同源）
const PLAYER_FACTION_ID := "player"
## 出生主街图（HD-2D 主街 = 出生聚落城内；该图不在战略图 settlement.map_id 表内）
const HOME_MAP_ID := "hd2d_street"
## 玩家不在聚落图时的空在场值
const NO_SETTLEMENT := ""

# ─────────────────────────────── 注入点 ────────────────────────────────
var cities_provider: Callable = Callable()
var economy_provider: Callable = Callable()
var scene_loader: Node = null
var director: Node = null
var spawner_scene: PackedScene = null
## 战略图 api（只 duck get_data；测试注入 RefCounted 假件，故无类型注解）
var world_map_api = null
## 测试/调试覆盖（非空 = 忽略 map_loaded 推导的在场聚落）
var presence_override: String = ""

# ─────────────────────────────── 运行时 ────────────────────────────────
var _root: Node = null
var _present_settlement_id: String = NO_SETTLEMENT
## 活动守城战（{} = 无）。字段：battle_id/settlement_id/attacker/map_id/
## player_units/spawned_attackers/spawned_defenders/spawned_levy/levy_people
var _active: Dictionary = {}
## 投影/清理子域助手（RefCounted 持本服务回引；懒建）
var _support_obj: RefCounted = null


func _support() -> RefCounted:
	if _support_obj == null:
		_support_obj = ScriptSupport.new(self)
	return _support_obj


func setup(root_node: Node) -> void:
	_root = root_node
	if spawner_scene == null:
		spawner_scene = UnitsApi.STICKMAN_ENTITY_SCENE
	if EventBus == null:
		return
	if not EventBus.focus_defense_requested.is_connected(_on_focus_defense_requested):
		EventBus.focus_defense_requested.connect(_on_focus_defense_requested)
	if not EventBus.battle_settled.is_connected(_on_battle_settled):
		EventBus.battle_settled.connect(_on_battle_settled)
	if not EventBus.game_loaded.is_connected(_on_game_loaded):
		EventBus.game_loaded.connect(_on_game_loaded)
	if not EventBus.map_loaded.is_connected(_on_map_loaded):
		EventBus.map_loaded.connect(_on_map_loaded)
	if not EventBus.map_unloaded.is_connected(_on_map_unloaded):
		EventBus.map_unloaded.connect(_on_map_unloaded)


# ─────────────────────────────── 在场聚落维护 ────────────────────────────────

## map_loaded → 玩家当前所在聚落（world 语义的 "FOCUS 城玩家在场" 唯一依据）。
## 出生主街图（hd2d_street）归入玩家 FOCUS 出生城；战场/资源图无聚落 = 空。
func _on_map_loaded(map_id: String, _map_type: int) -> void:
	var sid := resolve_settlement_for_map(map_id)
	_set_present(sid)


## 地图 id → 聚落 id（暴露给测试；无命中返回空串）
func resolve_settlement_for_map(map_id: String) -> String:
	if map_id.is_empty():
		return NO_SETTLEMENT
	if map_id == HOME_MAP_ID:
		return _home_settlement_id()
	var api: Variant = _map_api()
	if api == null or not api.has_method("get_data"):
		return NO_SETTLEMENT
	var data: Variant = api.get_data()
	if data == null or not ("tiles" in data):
		return NO_SETTLEMENT
	for tile in data.tiles:
		var s: Variant = tile.get("settlement")
		if s != null and str(s.map_id) == map_id:
			return str(s.settlement_id)
	return NO_SETTLEMENT


## 当前玩家在场聚落（测试/诊断）
func get_present_settlement_id() -> String:
	return presence_override if not presence_override.is_empty() else _present_settlement_id


## 是否正有一场 FOCUS 守城战（防重入/测试断言）
func has_active_defense() -> bool:
	return not _active.is_empty()


func _set_present(sid: String) -> void:
	_present_settlement_id = sid
	if _root == null:
		return
	var bridge: Node = _root.get_node_or_null("WorldDayPulseBridge")
	if bridge != null and bridge.has_method("set_player_present"):
		bridge.set_player_present(sid)


## 玩家 FOCUS 出生城（玩家所有的 FOCUS 城；无则回战略图出生聚落）
func _home_settlement_id() -> String:
	var cities := _resolve_cities()
	for sid in cities:
		var c: Variant = cities[sid]
		if c != null and int(c.sim_tier) == ScriptCity.SimTier.FOCUS \
				and str(c.owner_state_id) == PLAYER_FACTION_ID:
			return str(sid)
	var api: Variant = _map_api()
	if api != null and api.has_method("get_data"):
		var data: Variant = api.get_data()
		if data != null and "spawn_settlement_id" in data:
			return str(data.spawn_settlement_id)
	return NO_SETTLEMENT


# ─────────────────────────────── 请求 → 布阵开战 ────────────────────────────────

func _on_focus_defense_requested(settlement_id: String, attacker: String,
		defender: String, staging_ids: Array) -> void:
	# 防重入：同目标/同攻方的重复请求静默忽略（而不发 deferred——否则账本会把
	# 正在打的战争降回账面推进，形成双算）；不同目标才回 deferred 让账本降级。
	if not _active.is_empty():
		if str(_active.get("settlement_id", "")) == settlement_id \
				and str(_active.get("attacker", "")) == attacker:
			return
		_resolve(settlement_id, attacker, "deferred")
		return
	if get_present_settlement_id() != settlement_id:
		_resolve(settlement_id, attacker, "deferred")
		return
	var map := _current_map()
	if map == null:
		_resolve(settlement_id, attacker, "deferred")
		return
	var city: Variant = _resolve_cities().get(settlement_id)
	if city == null or str(city.owner_state_id) != defender:
		_resolve(settlement_id, attacker, "deferred")
		return
	if _director() == null or not _director().has_method("start_battle_at"):
		_resolve(settlement_id, attacker, "deferred")
		return
	if _director().has_method("has_active_battle") and _director().has_active_battle():
		_resolve(settlement_id, attacker, "deferred")
		return
	var atk_force := PlanScript.attacker_force(_resolve_cities(), staging_ids)
	if atk_force.is_empty():
		_resolve(settlement_id, attacker, "deferred")
		return
	var scene := _spawner_scene()
	var atk_origin: Vector2 = PlanScript.attacker_origin(map)
	var attackers: Array = ScriptGarrisonSpawner.spawn(map, atk_force,
			atk_origin, {"faction_id": ScriptInstance.FACTION_ATTACKER,
			"columns": 8, "gap_x": 48.0, "max_units": PlanScript.MAX_ATTACKERS,
			"scene": scene})
	if attackers.is_empty():
		_resolve(settlement_id, attacker, "deferred")
		return
	var def_origin: Vector2 = PlanScript.defender_origin(map, attackers)
	var player_units: Array = _support().collect_player_units(map)
	# 守军投影：账面 garrison（受上限约束）落守方槽位
	var garrison := (city.garrison as Dictionary).duplicate()
	var spawned_defenders: Array = ScriptGarrisonSpawner.spawn(map, garrison,
			def_origin, {"faction_id": ScriptInstance.FACTION_DEFENDER,
			"columns": 8, "gap_x": 48.0, "max_units": PlanScript.MAX_DEFENDERS,
			"scene": scene})
	# 经济常备军投影：仅出生聚落（经济内核属母城）；无活实体者补刷
	var levy: Dictionary = _support().project_levy(settlement_id, map, def_origin)
	var defenders: Array = player_units + spawned_defenders + levy["units"]
	if defenders.is_empty():
		_support().free_units(attackers)
		_support().free_units(spawned_defenders)
		_resolve(settlement_id, attacker, "deferred")
		return
	var ctx: ScriptContext = ScriptContext.for_focus_defense(city, attacker, staging_ids)
	ctx.battle_shape = _battle_shape(city)
	var bi: Node = _director().start_battle_at(map, attackers, defenders,
			ScriptInstance.FACTION_DEFENDER, ctx)
	if bi == null:
		_support().free_units(attackers)
		_support().free_units(spawned_defenders)
		_support().free_units(levy["units"])
		_resolve(settlement_id, attacker, "deferred")
		return
	_active = {
		"battle_id": _battle_id_of(bi),
		"settlement_id": settlement_id,
		"attacker": attacker,
		"map_id": _current_map_id(),
		"player_units": player_units,
		"spawned_attackers": attackers,
		"spawned_defenders": spawned_defenders,
		"spawned_levy": levy["units"],
		"levy_people": levy["people"],
	}
	_notify("敌军来袭", "「%s」遭 %s 进攻：守军已列阵，战斗开始"
			% [_display_name(settlement_id), _faction_name(attacker)], "warn")


# ─────────────────────────────── 结算 / 取消 ────────────────────────────────

func _on_battle_settled(battle_id: String, summary: Dictionary) -> void:
	if _active.is_empty() or str(_active.get("battle_id", "")) != battle_id:
		return
	var act: Dictionary = _active
	_active = {}
	_support().cleanup_after_battle(act)
	var captured := int(summary.get("result", 0)) == ScriptInstance.State.ATTACKER_WIN
	var sid := str(act.get("settlement_id", ""))
	var attacker := str(act.get("attacker", ""))
	if captured:
		_notify("城破", "「%s」被 %s 攻占"
				% [_display_name(sid), _faction_name(attacker)], "error")
	else:
		_notify("守城成功", "「%s」击退 %s" % [_display_name(sid), _faction_name(attacker)], "good")
	_resolve(sid, attacker, "captured" if captured else "defended")


## 离图：战斗实例随地图释放且不会 settled——按中止收场，账本恢复账面推进
func _on_map_unloaded(map_id: String) -> void:
	if _active.is_empty() or str(_active.get("map_id", "")) != map_id:
		return
	var act: Dictionary = _active
	_active = {}
	_support().cleanup_after_battle(act)
	_resolve(str(act.get("settlement_id", "")), str(act.get("attacker", "")), "aborted")


## 读档/新开局：活动登记与在场态清空（账本自身在 game_loaded 同步 reset）
func _on_game_loaded(_slot: int) -> void:
	_active = {}
	_present_settlement_id = NO_SETTLEMENT


func _resolve(settlement_id: String, attacker: String, outcome: String) -> void:
	if EventBus != null:
		EventBus.focus_defense_resolved.emit(settlement_id, attacker, outcome)


# ─────────────────────────────── 注入解析 ────────────────────────────────

func _resolve_cities() -> Dictionary:
	if cities_provider.is_valid():
		var got: Variant = cities_provider.call()
		return got if got is Dictionary else {}
	return WorldState.cities


func _resolve_economy() -> Node:
	if economy_provider.is_valid():
		var got: Variant = economy_provider.call()
		return got as Node if got is Node else null
	if _root == null or not _root.is_inside_tree():
		return null
	return _root.get_tree().get_first_node_in_group("economy_api")


func _loader() -> Node:
	if scene_loader != null:
		return scene_loader
	if _root == null:
		return null
	return _root.get("scene_loader")


func _current_map() -> Node2D:
	var loader := _loader()
	if loader != null and loader.has_method("get_current_map"):
		return loader.get_current_map()
	return null


func _current_map_id() -> String:
	var loader := _loader()
	if loader != null and loader.has_method("get_current_map_id"):
		return str(loader.get_current_map_id())
	return ""


func _director() -> Node:
	if director != null:
		return director
	if _root == null:
		return null
	return _root.get("battle_director")


func _spawner_scene() -> PackedScene:
	if spawner_scene != null:
		return spawner_scene
	spawner_scene = UnitsApi.STICKMAN_ENTITY_SCENE
	return spawner_scene


func _map_api():
	if world_map_api != null:
		return world_map_api
	if _root == null:
		return null
	var sm: Variant = _root.get("_strategic_map")
	if sm == null:
		return null
	var content: Node = (sm as Node).get_node_or_null("Content")
	return content.get_node_or_null("Api") if content != null else null


# ─────────────────────────────── 文案与形状 ────────────────────────────────

## 战形按目标城档位（与 ConquestLauncher._battle_shape 同口径）
func _battle_shape(city: Variant) -> String:
	var level := int(city.level) if "level" in city else 1
	if level >= 3:
		return "assault"
	if level == 2:
		return "street"
	return "field"


func _battle_id_of(bi: Node) -> String:
	if bi != null and bi.has_method("get_battle_id"):
		return str(bi.get_battle_id())
	return "battle_%d" % (bi.get_instance_id() if bi != null else 0)


func _display_name(settlement_id: String) -> String:
	var api: Variant = _map_api()
	if api != null and api.has_method("get_settlement_ref"):
		var sref: Variant = api.get_settlement_ref(settlement_id)
		if sref != null and not str(sref.name).is_empty():
			return str(sref.name)
	return settlement_id


## 政权显示名（账面 factions 名；玩家政权特判；查无回退 id）
func _faction_name(faction_id: String) -> String:
	if faction_id == PLAYER_FACTION_ID:
		return "我方"
	var f: Variant = WorldState.factions.get(faction_id)
	if f != null and not str(f.name).is_empty():
		return str(f.name)
	return faction_id


func _notify(title: String, body: String, level: String) -> void:
	if EventBus != null:
		EventBus.ui_notification.emit(title, body, level)
