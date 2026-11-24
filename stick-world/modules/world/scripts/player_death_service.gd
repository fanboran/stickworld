class_name PlayerDeathService extends Node
## 玩家死亡语义编排（world 组合根侧）。
##
## 两种死亡，两条链路（units 死亡收口发不同信号，本服务是唯一消费端）：
##   1. 玩家真身（meta player_avatar=true）死亡 → `player_avatar_died`
##      → 惩罚：行囊每类散落 1/3、聚落公账铜币散落 30%（Plan 数值口径）
##      → 在本方聚落/出生点复活（当前图属我方就原地 spawn 点，否则回出生主街）
##      → 半血 + 虚弱 15 秒（StatusEffects.SLOW）→ UI 通知损失与复活地点。
##   2. 玩家接管的非真身单位死亡 → `user_controlled_unit_died`
##      → 退出接管（回到真身；真身不在则回探索模式）、无任何惩罚。
##
## 与存档/战斗的衔接：
##   - 死亡不结束进行中的战斗（战斗照常按 BattleInstance 收束）；
##   - 读档后 GameRoot 按 is_player 列恢复接管体；本服务在 map_loaded 时若图内
##     无真身标记，把当前接管体认定为真身（存档不新增字段的归一化口径）；
##   - game_loaded 清 pending/去重表，防跨局残留。
##
## 可注入设计（测试不依赖 autoload）：inventory_provider / economy_provider /
## scene_loader / player_query / uci_provider / ground_item_scene 全可换假件。

const PlanScript := preload("res://modules/world/scripts/player_death_plan.gd")
const ScriptEnv := preload("res://modules/world/scripts/player_death_env.gd")
const UnitsApi := preload("res://modules/units/api.gd")

const PLAYER_FACTION_ID := "player"
## 出生主街图（HD-2D 主街 = 出生聚落城内）
const HOME_MAP_ID := "hd2d_street"
## 旅行方式/进入方向本地常量（WorldAPI.TravelMode.WALK / EntrySide.LEFT 同值；
## world 组合根不跨模块取枚举的既有纪律，模块侧改动两处须同步）
const TRAVEL_MODE_WALK := 0
const ENTRY_SIDE_LEFT := 0

# ─────────────────────────────── 注入点 ────────────────────────────────
var inventory_provider: Callable = Callable()
var economy_provider: Callable = Callable()
## 账面城字典来源（测试注入；缺省 WorldState.cities 现值）
var cities_provider: Callable = Callable()
var scene_loader: Node = null
var player_query: Callable = Callable()
var uci_provider: Callable = Callable()
var ground_item_scene: PackedScene = null

# ─────────────────────────────── 运行时 ────────────────────────────────
var _root: Node = null
## 已处理死亡（instance_id -> true；信号重放/双链防御）
var _processed: Dictionary = {}
## 待复活（回出生主街跨图时挂起；map_loaded 落人后清）：{text}
var _pending_respawn: Dictionary = {}
## 跨图复活重试一次（map_loaded 早于 GameRoot spawn 的时序差兜底）
var _respawn_retry: bool = false
## 环境解析子域助手（RefCounted 持本服务回引；懒建）
var _env_obj: RefCounted = null


func _env() -> RefCounted:
	if _env_obj == null:
		_env_obj = ScriptEnv.new(self)
	return _env_obj


func setup(root_node: Node) -> void:
	_root = root_node
	if ground_item_scene == null:
		ground_item_scene = UnitsApi.GROUND_ITEM_SCENE
	if EventBus == null:
		return
	if not EventBus.player_avatar_died.is_connected(_on_avatar_died):
		EventBus.player_avatar_died.connect(_on_avatar_died)
	if not EventBus.user_controlled_unit_died.is_connected(_on_controlled_died):
		EventBus.user_controlled_unit_died.connect(_on_controlled_died)
	if not EventBus.map_loaded.is_connected(_on_map_loaded):
		EventBus.map_loaded.connect(_on_map_loaded)
	if not EventBus.game_loaded.is_connected(_on_game_loaded):
		EventBus.game_loaded.connect(_on_game_loaded)


# ─────────────────────────────── 真身死亡 ────────────────────────────────

func _on_avatar_died(entity: Variant) -> void:
	if not _valid(entity) or _is_processed(entity):
		return
	_mark_processed(entity)
	var pos: Vector2 = (entity as Node2D).global_position
	var controlled: bool = _env().controlling(entity)
	# 真身不随 user_controlled 存活：解除接管/允许尸体淡出（掉落由本服务接管）
	if (entity as Node).has_method("set_user_controlled"):
		(entity as Node).set_user_controlled(false)
	var items: Dictionary = _drop_inventory(entity, pos)
	var coin_lost: int = _drop_coins(pos)
	var map: Node2D = _env().current_map()
	var sid: String = _env().settlement_for_map(_env().current_map_id())
	if map != null and _env().is_friendly_settlement(sid):
		var place: String = _env().display_name(sid)
		var avatar := _spawn_avatar(map, _env().spawn_position(map), controlled)
		_notify("你倒下了", PlanScript.death_text(coin_lost, int(items["total"]), place), "warn")
		if avatar == null:
			_notify("复活失败", "未能生成新的身体，请读档或重开", "error")
		return
	# 不在本方聚落（敌城/战场/资源图）：回出生主街复活（GameRoot 正常 spawn 后由
	# map_loaded 认人 + 上虚弱）
	var home_name: String = _env().display_name(_env().home_settlement_id())
	_pending_respawn = {"text": PlanScript.death_text(coin_lost, int(items["total"]),
			home_name if not home_name.is_empty() else "出生地")}
	_notify("你倒下了", "%s；正在送回「%s」" % [
			"散落铜币 %d、行囊 %d 件" % [coin_lost, int(items["total"])], home_name], "warn")
	var loader: Node = _env().loader()
	if loader == null or not loader.has_method("travel_to_map") \
			or loader.travel_to_map(HOME_MAP_ID, TRAVEL_MODE_WALK, ENTRY_SIDE_LEFT) == null:
		# 旅行不可用兜底：就地在当前图 spawn 点复活（不把玩家卡在没有身体的状态）
		_pending_respawn = {}
		if map != null:
			_spawn_avatar(map, _env().spawn_position(map), controlled)


## 接管单位（非真身）死亡：退出接管、无惩罚
func _on_controlled_died(entity: Variant) -> void:
	if not _valid(entity) or _is_processed(entity):
		return
	_mark_processed(entity)
	if (entity as Node).has_method("set_user_controlled"):
		(entity as Node).set_user_controlled(false)
	var uci: Node = _env().uci()
	if uci != null and uci.has_method("get_user_controlled_entity") \
			and uci.get_user_controlled_entity() == entity:
		var avatar: Node2D = _env().find_avatar(_env().current_map())
		if avatar != null and uci.has_method("control"):
			uci.control(avatar)
		elif uci.has_method("release"):
			uci.release()
	_notify("接管单位阵亡", "你退出了接管（真身无惩罚）", "info")


# ─────────────────────────────── 复活 ────────────────────────────────

## 生成新真身：标记 meta、注入交互依赖、可选接管、上虚弱
func _spawn_avatar(map: Node2D, pos: Vector2, take_control: bool) -> Node2D:
	var scene := UnitsApi.STICKMAN_ENTITY_SCENE
	if scene == null or map == null:
		return null
	var avatar: Node2D = map.spawn_entity(scene, pos)
	if avatar == null:
		return null
	avatar.set_meta("player_avatar", true)
	avatar.set("is_villager", false)
	if avatar.has_method("set_faction"):
		avatar.set_faction(0)
	_env().inject_avatar_deps(avatar)
	if avatar.get("foot_offset") != null:
		avatar.global_position.y = pos.y - float(avatar.get("foot_offset"))
	if take_control:
		var uci: Node = _env().uci()
		if uci != null and uci.has_method("control"):
			uci.control(avatar)
		elif avatar.has_method("set_user_controlled"):
			avatar.set_user_controlled(true)
		if _root != null:
			var cam: Variant = _root.get("camera_rig")
			if cam != null and cam.has_method("set_follow_target"):
				cam.set_follow_target(avatar)
				if cam.has_method("snap_to_follow_target"):
					cam.snap_to_follow_target()
	_apply_weakness(avatar)
	return avatar


## 半血 + SLOW 虚弱（StatusEffects 自计时，不新增实体字段）
func _apply_weakness(avatar: Node) -> void:
	if avatar == null or not is_instance_valid(avatar):
		return
	var health: Variant = avatar.get("health_component")
	if health != null and "hp" in health and "max_hp" in health:
		health.hp = maxf(1.0, float(health.max_hp) * PlanScript.RESPAWN_HP_RATIO)
	if avatar.has_method("get_status_effects"):
		var se: Variant = avatar.get_status_effects()
		if se != null and se.has_method("apply"):
			se.apply(StatusEffects.Type.SLOW, PlanScript.WEAKNESS_SECONDS, 0.0, null)


## map_loaded：跨图复活落人（GameRoot 已 spawn 玩家）或真身标记归一化
func _on_map_loaded(_map_id: String, _map_type: int) -> void:
	var map: Node2D = _env().current_map()
	if not _pending_respawn.is_empty():
		var player: Node2D = _env().player()
		if player != null:
			player.set_meta("player_avatar", true)
			_apply_weakness(player)
			_notify("复活", str(_pending_respawn.get("text", "")), "info")
			_pending_respawn = {}
			_respawn_retry = false
			return
		if not _respawn_retry:
			_respawn_retry = true
			call_deferred("_retry_pending_respawn")
		return
	# 读档归一化：图内无真身标记时，当前接管体即真身（存档不新增字段）
	if map != null and _env().find_avatar(map) == null:
		var player: Node2D = _env().player()
		if player != null:
			player.set_meta("player_avatar", true)


func _retry_pending_respawn() -> void:
	if _pending_respawn.is_empty():
		return
	var player: Node2D = _env().player()
	if player != null:
		player.set_meta("player_avatar", true)
		_apply_weakness(player)
		_notify("复活", str(_pending_respawn.get("text", "")), "info")
		_pending_respawn = {}
	_respawn_retry = false


func _on_game_loaded(_slot: int) -> void:
	_pending_respawn = {}
	_processed.clear()
	_respawn_retry = false


# ─────────────────────────────── 死亡惩罚 ────────────────────────────────

## 行囊散落（每类 1/3）：返回 {total 件数, kinds 类数}
func _drop_inventory(entity: Variant, pos: Vector2) -> Dictionary:
	var out := {"total": 0, "kinds": 0}
	var service: Node = _env().inventory_service()
	if service == null:
		return out
	var inv: Variant = service.get("inventory")
	if inv == null:
		return out
	var bag: ItemContainer = inv.bag
	if bag == null:
		return out
	var host: Node = _env().drop_host(entity)
	var entries: Array = bag.entries()
	# 按 def 汇总算掉落量（品质分条不重复计"每类"），再按品质升序逐档落地保真
	var totals: Dictionary = {}
	for entry in entries:
		var id: StringName = entry["def_id"]
		totals[id] = int(totals.get(id, 0)) + int(entry["count"])
	for def_id in totals:
		var amount := PlanScript.item_drop_amount(int(totals[def_id]))
		if amount <= 0:
			continue
		var remaining: int = amount
		for entry in entries:
			if remaining <= 0:
				break
			if entry["def_id"] != def_id:
				continue
			var q: int = int(entry.get("qual", ItemQuality.NORMAL))
			var take: int = mini(remaining, int(entry["count"]))
			if take <= 0 or not bag.remove(def_id, take, q):
				continue
			if _spawn_ground(def_id, take, pos, host, q):
				out["total"] = int(out["total"]) + take
				out["kinds"] = int(out["kinds"]) + 1
				remaining -= take
	return out


## 铜币散落（聚落公账 30%）：返回实际散落数
func _drop_coins(pos: Vector2) -> int:
	var economy: Node = _env().economy()
	if economy == null or not economy.has_method("is_initialized") or not economy.is_initialized():
		return 0
	var stock: float = float(economy.get_stocks().get("coin", 0.0)) \
			if economy.has_method("get_stocks") else 0.0
	var want := PlanScript.coin_drop_amount(stock)
	if want <= 0:
		return 0
	var lost := 0
	if economy.has_method("spend_stock"):
		lost = int(round(economy.spend_stock("coin", float(want))))
	# 过期装配（无 spend_stock）：不扣账也不凭空掉币，零动作
	if lost <= 0:
		return 0
	_spawn_ground(&"con_coin", lost, pos, _env().current_map())
	return lost


func _spawn_ground(def_id: StringName, count: int, pos: Vector2, host: Node,
		qual: int = ItemQuality.NORMAL) -> bool:
	if ground_item_scene == null or host == null:
		return false
	var drop: Node2D = ground_item_scene.instantiate() as Node2D
	if drop == null:
		return false
	host.add_child(drop)
	drop.global_position = pos + Vector2(randf_range(-26.0, 26.0), randf_range(-8.0, 8.0))
	if drop.has_method("setup"):
		drop.setup(def_id, count, qual)
	return true


func _valid(entity: Variant) -> bool:
	return entity is Node and is_instance_valid(entity)


func _is_processed(entity: Variant) -> bool:
	return _processed.has((entity as Node).get_instance_id())


func _mark_processed(entity: Variant) -> void:
	_processed[(entity as Node).get_instance_id()] = true


func _notify(title: String, body: String, level: String) -> void:
	if EventBus != null:
		EventBus.ui_notification.emit(title, body, level)
