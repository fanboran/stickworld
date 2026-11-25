class_name ConquestLauncher extends Node
## 出征入口（征服外壳 C2）—— 战略图选敌城 → 确认 → 旅行抵达 → 账面守军落阵 → 接敌开战。
##
## 完整版蓝图 §二征服循环的「选目标出征 → 行军抵达 → 接敌开战」三拍在本节点闭合：
##   request(settlement_id)
##     → can_attack 校验（目标在账面/非我方/有可进入地图/玩家有兵/守军非零/无进行中战斗）
##     → scene_loader.travel_to_map(target_map_id, WALK, LEFT) 出发（转场体验沿用既有旅行链路）
##     → EventBus.map_loaded 命中目标图：
##         GarrisonSpawner 按目标城账面守军（CityState.garrison）在地图右侧/
##         ConquestAnchor 附近列阵（守方槽位 FACTION_DEFENDER）→ 收集当前图我方
##         单位（faction_id==0，排除村民/阵亡）为攻方 → BattleContext.for_city
##         → battle_director.start_battle_at(map, 攻方, 守军, FACTION_ATTACKER, context)
##     → C1 BattleOutcomeSink 消费结算（守军扣减/打赢即易手），本节点不碰账面写回。
##
## 边界语义：
##   - 防重入：同一时刻只允许一个在途出征（_pending）；战斗激活时拒绝新出征。
##   - 目标图加载完成时校验全重做（等待期间读档/易手/兵力变化都可能导致取消）——
##     取消只发通知不开战，不残留守军实体（未 spawn 即取消）。
##   - 读档清理：EventBus.game_loaded 清 pending（读档换图会重发 map_loaded，
##     不清会在新世界误开旧目标之战）；回主菜单随 GameRoot 子树释放自然清空。
##   - 战形：C2 通用阵列（GarrisonSpawner 基础行列）；营地/要塞/城镇战形细分属 C3+。
##
## 可注入设计（测试不依赖 autoload/场景树，先例 BattleOutcomeSink）：
##   cities_provider / settlement_ref_provider 换账面与聚落查询来源，
##   scene_loader / director 直接换假件；缺省走生产路径（WorldState.cities +
##   祖先链反查 GameRoot 的 scene_loader / 战略图 Api，与 sink 染色反查同款鸭子协议）。
##   本节点由 CombatApi.setup 自装配挂在 CombatApi 下，随 GameRoot 子树生灭——
##   方法绑定的 EventBus 连接随释放自动断开，无跨局残留。
##
## 详见 docs/技术/架构/世界与战略图/出征与领地架构.md §六（C2 在役入口契约）。

const ScriptBattleContext := preload("res://modules/combat/scripts/battle/battle_context.gd")
## 阵营槽位常量真相源（FACTION_ATTACKER/DEFENDER；玩家出征 = 攻方槽位）
const ScriptBattleInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")
## 守军生成纯管道（账面编成 → 场景阵列；只刷军不开战）
const ScriptGarrisonSpawner := preload("res://modules/combat/scripts/battle/garrison_spawner.gd")
## 守军布阵锚点节点名（world 模块 ConquestAnchor，约定挂地图根级——跨模块只按
## 节点名 duck 查询取其位置，不 preload 其脚本：零静态依赖）
const CONQUEST_ANCHOR_NODE := "ConquestAnchor"

## 玩家政权 id 保留字（与 WorldState.PLAYER_FACTION_ID / world_map api
## PLAYER_OWNER_ID 同源多字面量；core 内不跨文件取 autoload 常量的既有约定）
const PLAYER_FACTION_ID := "player"

## 旅行方式/进入方向本地常量副本（WorldAPI.TravelMode.WALK / EntrySide.LEFT 同值；
## combat 不反向依赖 world 模块——battle_instance.gd 同款纪律，模块侧枚举改动时
## 两处须同步，语义：步行旅行 + 从地图左侧进入（守军右列迎击））
const TRAVEL_MODE_WALK := 0
const ENTRY_SIDE_LEFT := 0

## 守军 fallback 布阵的右缘内缩距离 px（避免贴图边界刷军）
const FALLBACK_ANCHOR_INSET := 300.0

# ─────────────────────────────── 注入点（测试换假件）────────────────────────────────
## 账面字典来源（无参 Callable，返回 {settlement_id: CityState}）。
## null = 生产路径读 WorldState.cities（现取现用，读档换字典安全）；测试注入假账面。
var cities_provider: Callable = Callable()

## 聚落引用查询（(settlement_id: String) -> SettlementRef，null = 未命中）。
## 用途：目标城 map_id（可进入判定）与显示名（通知文案）。null/无效 = 生产路径
## 沿祖先链反查 GameRoot._strategic_map 的 world_map api（get_settlement_ref）。
var settlement_ref_provider: Callable = Callable()

## 场景加载器（travel_to_map / get_current_map）。null = 生产路径沿祖先链反查
## GameRoot.scene_loader；测试注入假件（记录 travel 调用）。
var scene_loader: Node = null

## 战斗调度器（start_battle_at / has_active_battle）。null = 生产路径取宿主
## CombatApi._director（装配先于本节点 _ready，注入序安全）；测试注入假件。
var director: Node = null

## 守军实体场景（GarrisonSpawner opts.scene 透传）。null = 生产默认
##（UnitsApi.STICKMAN_ENTITY_SCENE，实体 _ready 拉兵种数值）；单测注入
## 空 PackedScene（假 map 自建 FakeUnit，不实例化真实兵种实体，同
## test_garrison_spawner 先例）。
var spawner_scene: PackedScene = null

# ─────────────────────────────── 运行时 ────────────────────────────────
## 在途出征（{} = 无；{settlement_id, map_id}）。只允许一个——防重入闸。
## 生命周期：随本节点（GameRoot 子树）生灭；读档经 game_loaded 显式清空。
var _pending: Dictionary = {}


func _ready() -> void:
	# 方法绑定连接：本节点释放（随 GameRoot 子树）即自动断开，无跨局残留
	EventBus.conquest_requested.connect(_on_conquest_requested)
	EventBus.map_loaded.connect(_on_target_map_loaded)
	EventBus.game_loaded.connect(_on_game_loaded)


# ─────────────────────────────── 出征校验 ────────────────────────────────

## EventBus.conquest_requested 转发（战略图 UI 请求 → request 主流程）
func _on_conquest_requested(settlement_id: String) -> void:
	request(settlement_id)


## 出征可用性判定（UI 情报展示与 request 共用同一权威口径）。
## 返回 {ok, reason(中文，空=可出征), city(CityState 或 null), map_id, garrison_total}。
## 检查序：目标城在账面 → 非玩家所有 → 有可进入地图 → 守军非零 → 玩家有兵 → 无进行中战斗。
func can_attack(settlement_id: String) -> Dictionary:
	var out := {"ok": false, "reason": "", "city": null, "map_id": "", "garrison_total": 0}
	var city: Variant = _resolve_cities().get(settlement_id)
	if city == null:
		out["reason"] = "目标城不在账面"
		return out
	out["city"] = city
	if str(city.owner_state_id) == PLAYER_FACTION_ID:
		out["reason"] = "该城已归我方"
		return out
	var sref: Variant = _resolve_settlement_ref(settlement_id)
	var map_id := str(sref.map_id) if sref != null else ""
	out["map_id"] = map_id
	if map_id.is_empty():
		out["reason"] = "未开放进入"
		return out
	var garrison_total: int = _garrison_total(city.garrison)
	out["garrison_total"] = garrison_total
	if garrison_total <= 0:
		out["reason"] = "守军为零"
		return out
	if _collect_attackers(_current_map()).is_empty():
		out["reason"] = "没有可出征的部队"
		return out
	if _director().has_method("has_active_battle") and _director().has_active_battle():
		out["reason"] = "战斗进行中"
		return out
	out["ok"] = true
	return out


## 出征请求入口（EventBus.conquest_requested 载荷直通；UI/测试亦可直调）。
## 校验 → 记 pending → 出发旅行；拒绝时经 ui_notification 反馈原因。
func request(settlement_id: String) -> void:
	if not _pending.is_empty():
		_notify("出征受阻", "已有出征在途，抵达前无法另启", "warn")
		return
	var check := can_attack(settlement_id)
	if not bool(check.get("ok", false)):
		_notify("出征受阻", str(check.get("reason", "不可出征")), "warn")
		return
	var map_id := str(check.get("map_id", ""))
	var city: Variant = check.get("city", null)
	_pending = {"settlement_id": settlement_id, "map_id": map_id}
	_notify("出征 · %s" % _display_name(settlement_id, city),
			"守军 %d · 战形 列阵迎击（通用阵列）" % int(check.get("garrison_total", 0)), "info")
	var loader := _loader()
	if loader == null or not loader.has_method("travel_to_map"):
		_pending = {}
		_notify("出征失败", "场景加载器未就绪", "warn")
		return
	var map: Node2D = loader.travel_to_map(map_id, TRAVEL_MODE_WALK, ENTRY_SIDE_LEFT)
	if map == null:
		# travel 被拒（未注册/未就绪）：放弃本次出征，恢复可再请求
		_pending = {}
		_notify("出征失败", "目标地图未就绪：%s" % map_id, "warn")


# ─────────────────────────────── 抵达接线 ────────────────────────────────

## 地图加载完成（EventBus.map_loaded）：命中在途目标图 → 守军落阵 + 接敌开战。
## 加载即同步发射（SceneLoader 实例化新图之后），此时 GameRoot 已 spawn 玩家与
## 随行编队（本地 map_loaded 先于 EventBus），我方收集可直接读图。
func _on_target_map_loaded(map_id: String, _map_type: int) -> void:
	if _pending.is_empty() or str(_pending.get("map_id", "")) != map_id:
		return
	# 先取出并清 pending：后续任一取消都不重试同一目标
	var settlement_id := str(_pending.get("settlement_id", ""))
	_pending = {}
	var map := _current_map()
	if map == null:
		_notify("出征取消", "目标地图未就绪", "warn")
		return
	var city: Variant = _resolve_cities().get(settlement_id)
	if city == null:
		_notify("出征取消", "目标城不在账面", "warn")
		return
	if str(city.owner_state_id) == PLAYER_FACTION_ID:
		_notify("出征取消", "目标城已归我方（无需攻城）", "warn")
		return
	var garrison: Dictionary = city.garrison
	if _garrison_total(garrison) <= 0:
		_notify("出征取消", "目标城守军为零", "warn")
		return
	# 攻方先查后刷：无可出征部队时不留守军实体在场上
	var attackers := _collect_attackers(map)
	if attackers.is_empty():
		_notify("出征取消", "没有可出征的部队", "warn")
		return
	var shape := _battle_shape(city)
	var defenders: Array = _spawn_defenders(map, garrison, attackers, shape)
	if defenders.is_empty():
		_notify("出征取消", "守军落阵失败", "warn")
		return
	# 账面语境：攻=玩家政权、守=目标城现属政权、目标=该城（结算端 C1 消费）
	var ctx: ScriptBattleContext = ScriptBattleContext.for_city(city, PLAYER_FACTION_ID)
	ctx.battle_shape = shape
	var bi: Node = _director().start_battle_at(map, attackers, defenders,
			ScriptBattleInstance.FACTION_ATTACKER, ctx)
	if bi == null:
		_notify("出征失败", "战斗启动失败", "warn")
		return
	_notify("接敌 · %s" % _display_name(settlement_id, city),
			"战形 %s · 守军 %d 已列阵，战斗开始" % [_shape_label(shape), defenders.size()], "info")


## 读档完成：清在途出征（读档换图会重发 map_loaded，不清会在新世界误开旧目标之战）
func _on_game_loaded(_slot_index: int) -> void:
	_pending = {}


# ─────────────────────────────── 守军落阵 ────────────────────────────────

## 守军按账面编成落阵（守方槽位 FACTION_DEFENDER）：
## 地图挂 ConquestAnchor 时以锚点为阵列原点（场景是布局唯一真相源），否则
## 程序化 fallback（地图右缘内缩、地面带垂直居中）——玩家自左入图，守军右列迎击。
## 战形细分（营地/要塞/城镇）属 C3+，本批通用阵列（GarrisonSpawner 默认行列规格）。
func _spawn_defenders(map: Node2D, garrison: Dictionary, attackers: Array = [],
		shape: String = "field") -> Array:
	var origin := _defender_origin(map)
	# 守军与攻方同深度带：ConquestAnchor 可能在地图底缘，若直接用其 y，
	# 双方分处不同 depth lane 会永远打不到（实测 1v2 相持 60s 不收束）。
	if not attackers.is_empty() and is_instance_valid(attackers[0]) and attackers[0] is Node2D:
		origin.y = (attackers[0] as Node2D).global_position.y
	var opts := {"faction_id": ScriptBattleInstance.FACTION_DEFENDER}
	# 战形阵列（C3 先行）：野战宽列/巷战紧凑/攻坚疏列；具体城墙掩体待战形批
	if shape == "street":
		opts["columns"] = 5
		opts["gap_x"] = 64.0
	elif shape == "assault":
		opts["columns"] = 4
		opts["gap_x"] = 80.0
	else:
		opts["columns"] = 8
		opts["gap_x"] = 48.0
	var scene := spawner_scene
	if scene == null:
		scene = _find_garrison_scene()
		spawner_scene = scene
	if scene != null:
		opts["scene"] = scene
	return ScriptGarrisonSpawner.spawn(map, garrison.duplicate(), origin, opts)


## 守军实体场景 fallback：沿祖先链读组合根脚本常量 `_STICKMAN_ENTITY_SCENE`
##（runtime duck 读取，不 preload units——combat 不得反向依赖 units）。
## 正常路径由 world 组合根注入 spawner_scene；本函数只兜底装配时序差。
func _find_garrison_scene() -> PackedScene:
	var node: Node = get_parent()
	while node != null:
		var scr: Script = node.get_script()
		if scr != null:
			var consts: Dictionary = scr.get_script_constant_map()
			if consts.has("_STICKMAN_ENTITY_SCENE"):
				var v: Variant = consts["_STICKMAN_ENTITY_SCENE"]
				if v is PackedScene:
					return v
		node = node.get_parent()
	return null


## 守军阵列原点：ConquestAnchor 优先，无锚点右缘内缩 + 地面带垂直居中
## 战形由目标城档位决定（1 村=野战 / 2 镇=巷战 / 3+ 城=攻坚）。
func _battle_shape(city: Variant) -> String:
	var level := int(city.level) if "level" in city else 1
	if level >= 3:
		return "assault"
	if level == 2:
		return "street"
	return "field"


func _shape_label(shape: String) -> String:
	match shape:
		"street": return "巷战"
		"assault": return "攻坚"
		_: return "野战"


func _defender_origin(map: Node2D) -> Vector2:
	var anchor := map.get_node_or_null(CONQUEST_ANCHOR_NODE) as Node2D
	if anchor != null:
		return anchor.global_position
	var right: float = float(map.get("map_right")) if "map_right" in map else 8192.0
	var gy: float = float(map.get("ground_y")) if "ground_y" in map else 810.0
	var gb: float = float(map.get("ground_bottom")) if "ground_bottom" in map else 1080.0
	return Vector2(right - FALLBACK_ANCHOR_INSET, (gy + gb) * 0.5)


# ─────────────────────────────── 我方收集 ────────────────────────────────

## 收集地图上我方可战单位：faction_id==0（未参战/我方默认槽）∧ 非村民 ∧ 未阵亡。
## 含玩家本人（指挥官，蓝图 §3.1 可接管参战）。村民以 is_villager 标记排除
##（InitialContent.spawn_npcs 写入），阵亡以 is_dead() 排除（has_method 防御）。
func _collect_attackers(map: Node2D) -> Array:
	if map == null or not map.has_method("get_entities"):
		return []
	var out: Array = []
	for e: Node in map.get_entities():
		if not is_instance_valid(e) or int(e.get("faction_id")) != 0:
			continue
		if bool(e.get("is_villager")):
			continue
		if e.has_method("is_dead") and e.is_dead():
			continue
		out.append(e)
	return out


# ─────────────────────────────── 注入解析 ────────────────────────────────

## 账面城字典（注入优先，缺省读 WorldState.cities 现值——读档换字典安全）
func _resolve_cities() -> Dictionary:
	if cities_provider.is_valid():
		var got: Variant = cities_provider.call()
		return got if got is Dictionary else {}
	return WorldState.cities


## 聚落引用（注入优先，缺省沿祖先链反查组装根 → 战略图 Content/Api）。
## 反查不到（战略图未装配/测试裸树）返回 null——map_id 判空拒绝，不崩。
func _resolve_settlement_ref(settlement_id: String) -> Variant:
	if settlement_ref_provider.is_valid():
		return settlement_ref_provider.call(settlement_id)
	var api: Node = _strategic_map_api()
	if api != null and api.has_method("get_settlement_ref"):
		return api.get_settlement_ref(settlement_id)
	return null


## 场景加载器（注入优先，缺省沿祖先链找持 scene_loader 属性的组装根 GameRoot）
func _loader() -> Node:
	if scene_loader != null:
		return scene_loader
	var node: Node = get_parent()
	while node != null:
		if "scene_loader" in node:
			return node.get("scene_loader")
		node = node.get_parent()
	return null


## 战斗调度器（注入优先，缺省取宿主 CombatApi._director——装配先于 _ready）
func _director() -> Node:
	if director != null:
		return director
	var host := get_parent()
	if host != null and "_director" in host:
		return host.get("_director")
	return null


## 当前场景图（scene_loader 现取；无图返回 null）
func _current_map() -> Node2D:
	var loader := _loader()
	if loader != null and loader.has_method("get_current_map"):
		return loader.get_current_map()
	return null


## 战略图 world_map api（沿祖先链反查 GameRoot._strategic_map → Content/Api；
## 与 BattleOutcomeSink._resolve_tile_owner_setter 同款鸭子协议，找不到返回 null）
func _strategic_map_api() -> Node:
	var node: Node = get_parent()
	while node != null:
		if "_strategic_map" in node:
			var sm: Node = node.get("_strategic_map")
			if sm != null:
				var content: Node = sm.get_node_or_null("Content")
				return content.get_node_or_null("Api") if content != null else null
			return null
		node = node.get_parent()
	return null


# ─────────────────────────────── 文案与小计 ────────────────────────────────

## 目标城显示名：账面城无名字段，聚落引用名优先，缺省回退 settlement_id
func _display_name(settlement_id: String, city: Variant) -> String:
	var sref: Variant = _resolve_settlement_ref(settlement_id)
	if sref != null and not str(sref.name).is_empty():
		return str(sref.name)
	if city != null and not str(city.settlement_id).is_empty():
		return str(city.settlement_id)
	return settlement_id


## 守军编成合计（{profile_id: int} 数量求和；负值钳 0）
static func _garrison_total(garrison: Dictionary) -> int:
	var n := 0
	for pid in garrison:
		n += maxi(0, int(garrison[pid]))
	return n


## 用户通知（ui_notification 通道；level "info"/"warn"）
func _notify(title: String, body: String, level: String) -> void:
	EventBus.ui_notification.emit(title, body, level)
