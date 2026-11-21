extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：出征入口 ConquestLauncher（征服外壳 C2）。
## 运行：godot --headless --path . --script res://tests/lib/unit_suite_main.gd -- res://tests/unit/test_conquest_launcher.gd
##
## 钉死六条语义（完整版蓝图 §二 征服循环前三拍）：
## ① can_attack 完整闸门：非敌城（玩家所有）/不在账面/无 map_id/守军为零/
##    无可出征兵力/战斗进行中，逐项拒绝并给中文原因；
## ② request：校验通过记 pending + 调 scene_loader.travel_to_map(WALK, 左侧入图)；
## ③ 抵达接线：目标图 map_loaded → 守军按账面落阵（守方槽位 2）+
##    start_battle_at 攻方=我方收集、player_faction=攻方、context 账面坐标完整；
## ④ 防重入：在途出征期间二次 request 拒绝、travel 不重复；
## ⑤ 取消路径：非目标图忽略 / 攻方为空不落阵不开战 / 读档（game_loaded）清 pending；
## ⑥ EventBus.conquest_requested 信号驱动 request（UI→launcher 全链路）。
##
## 准入（batch 纪律）：不读 autoload 状态——cities_provider / settlement_ref_provider /
## scene_loader / director / spawner_scene 全注入假件；EventBus 只用于
## conquest_requested 断言与 game_loaded 驱动（既有套件先例）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptLauncher := preload("res://modules/combat/scripts/battle/conquest_launcher.gd")
const ScriptContext := preload("res://modules/combat/scripts/battle/battle_context.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptInstance := preload("res://modules/combat/scripts/battle/battle_instance.gd")

const SID := "settlement_city_001"
const TILE := "city_001"
const MAP_ID := "l1_settlement_00"
const DEF_FACTION := "fac_def"


## 聚落引用假件（duck：launcher 只读 map_id / name）
class FakeRef extends RefCounted:
	var map_id: String = ""
	var name: String = ""


## 我方/村民/敌军假单位（duck：launcher 读 faction_id / is_villager / is_dead()）
class FakeUnit extends Node2D:
	var faction_id: int = 0
	var is_villager: bool = false
	var dead: bool = false
	var stickman_def_id: String = ""

	func is_dead() -> bool:
		return dead


class FakeWeapon extends Node:
	var weapon_type: int = -1


## 守军假实体（spawn_entity 产物：带 weapon_mount 供 GarrisonSpawner 装备）
class FakeGarrisonUnit extends Node2D:
	var faction_id: int = 0
	var stickman_def_id: String = ""
	var weapon_mount: FakeWeapon = null

	func _init() -> void:
		weapon_mount = FakeWeapon.new()
		add_child(weapon_mount)


## 目标图假件：spawn_entity 建守军假实体 + get_entities 返回预置我方单位
class FakeMap extends Node2D:
	var spawned: Array = []
	var my_units: Array = []
	var map_right: float = 8192.0
	var ground_y: float = 810.0
	var ground_bottom: float = 1080.0

	func spawn_entity(_scene: PackedScene, pos: Vector2, def_id: String = "") -> Node2D:
		var u := FakeGarrisonUnit.new()
		u.stickman_def_id = def_id
		u.position = pos
		add_child(u)
		spawned.append({"unit": u, "pos": pos, "def_id": def_id})
		return u

	func get_entities() -> Array:
		return my_units


## 场景加载器假件：记录 travel 调用，可注入失败
class FakeSceneLoader extends Node:
	var travel_calls: Array = []
	var current_map: Node2D = null
	var fail_travel: bool = false

	func travel_to_map(map_id: String, mode: int = 0, entry_side: int = 0) -> Node2D:
		travel_calls.append({"map_id": map_id, "mode": mode, "entry": entry_side})
		if fail_travel:
			return null
		return current_map

	func get_current_map() -> Node2D:
		return current_map


## 战斗调度器假件：记录 start_battle_at 调用（context 载荷断言用）
class FakeDirector extends Node:
	var started: Array = []
	var active: bool = false

	func has_active_battle() -> bool:
		return active

	func start_battle_at(map: Node2D, attackers: Array, defenders: Array,
			player_faction: int, context: Variant = null) -> Node:
		started.append({"map": map, "attackers": attackers, "defenders": defenders,
				"player_faction": player_faction, "context": context})
		# 返回的战斗实例挂本假件名下（本节点被 track_node free 时连带释放，不泄漏）
		var bi := Node.new()
		add_child(bi)
		return bi


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("can_attack: 逐项闸门拒绝（非敌城/无 map_id/守军零/无兵/战斗中）", _test_can_attack_gates)
	_runner.add_test("can_attack: 合格目标放行且载荷完整", _test_can_attack_pass)
	_runner.add_test("request: 记 pending + travel(WALK,左入) 一步出发", _test_request_travels)
	_runner.add_test("request: 校验失败不 travel 不记 pending", _test_request_rejected)
	_runner.add_test("map_loaded: 守军落阵 + start_battle_at 带 context", _test_arrival_starts_battle)
	_runner.add_test("防重入: 在途二次 request 拒绝", _test_reentry_blocked)
	_runner.add_test("取消: 非目标图忽略 / 攻方空不落阵不开战", _test_cancellation_paths)
	_runner.add_test("清理: game_loaded 清 pending（读档不误开战）", _test_game_loaded_clears)
	_runner.add_test("锚点: ConquestAnchor 原点优先 / 无锚点右缘 fallback", _test_anchor_origin)
	_runner.add_test("链路: EventBus.conquest_requested 驱动 request", _test_event_bus_drive)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 夹具：假账面（敌城守军 6/2）+ 全假件 launcher；返回句柄表。
## launcher 不入树（_ready 的 EventBus 连接按需在信号用例入树），流程用例直调。
func _make_fixture(owner: String = DEF_FACTION, garrison: Dictionary = {"stm_spear_001": 6, "stm_bow_001": 2}) -> Dictionary:
	var city: RefCounted = ScriptCity.new()
	city.settlement_id = SID
	city.tile_key = TILE
	city.owner_state_id = owner
	city.garrison = garrison.duplicate()
	var cities := {SID: city}
	var sref := FakeRef.new()
	sref.map_id = MAP_ID
	sref.name = "丁马纳"
	var map := FakeMap.new()
	_runner.track_node(map)
	var loader := FakeSceneLoader.new()
	_runner.track_node(loader)
	loader.current_map = map
	var director := FakeDirector.new()
	_runner.track_node(director)
	var launcher: Node = _runner.track_node(ScriptLauncher.new())
	# 直调用例不入树：launcher._ready 只做 EventBus 订阅，直调路径不依赖树；
	# 注入点全走假件（本节点 free 时 track_node 统一收尾）
	launcher.cities_provider = func() -> Dictionary: return cities
	launcher.settlement_ref_provider = func(_sid: String) -> Variant: return sref
	launcher.scene_loader = loader
	launcher.director = director
	launcher.spawner_scene = PackedScene.new()
	return {"city": city, "cities": cities, "sref": sref, "map": map,
			"loader": loader, "director": director, "launcher": launcher}


## 给图上补 n 个我方单位（可掺村民/阵亡/敌军，考察收集过滤）。
## 实体挂图名下（map 被 track_node free 时连带释放，不泄漏）
func _add_units(map: FakeMap, n: int, faction: int = 0, villager: bool = false, dead: bool = false) -> Array:
	var out: Array = []
	for i in n:
		var u := FakeUnit.new()
		u.faction_id = faction
		u.is_villager = villager
		u.dead = dead
		map.add_child(u)
		map.my_units.append(u)
		out.append(u)
	return out


func _test_can_attack_gates() -> void:
	# 玩家自己的城
	var fx := _make_fixture(ScriptLauncher.PLAYER_FACTION_ID)
	var got: Dictionary = fx["launcher"].can_attack(SID)
	_runner.assert_false(bool(got.get("ok", true)), "我方城拒绝")
	_runner.assert_equal(String(got.get("reason", "")), "该城已归我方", "我方城原因")
	# 不在账面
	fx = _make_fixture()
	got = fx["launcher"].can_attack("settlement_city_999")
	_runner.assert_false(bool(got.get("ok", true)), "账面外拒绝")
	_runner.assert_equal(String(got.get("reason", "")), "目标城不在账面", "账面外原因")
	# 无 map_id（未开放进入）
	fx = _make_fixture()
	fx["sref"].map_id = ""
	got = fx["launcher"].can_attack(SID)
	_runner.assert_false(bool(got.get("ok", true)), "无 map_id 拒绝")
	_runner.assert_equal(String(got.get("reason", "")), "未开放进入", "无 map_id 原因")
	# 守军为零
	fx = _make_fixture(DEF_FACTION, {})
	got = fx["launcher"].can_attack(SID)
	_runner.assert_false(bool(got.get("ok", true)), "守军为零拒绝")
	_runner.assert_equal(String(got.get("reason", "")), "守军为零", "守军为零原因")
	# 无可出征兵力（图上只有村民/敌军/阵亡）
	fx = _make_fixture()
	_add_units(fx["map"], 2, 0, true)      # 村民
	_add_units(fx["map"], 1, 2)            # 敌军残留
	_add_units(fx["map"], 2, 0, false, true)  # 阵亡
	got = fx["launcher"].can_attack(SID)
	_runner.assert_false(bool(got.get("ok", true)), "无可出征兵力拒绝")
	_runner.assert_equal(String(got.get("reason", "")), "没有可出征的部队", "无兵原因")
	# 战斗进行中
	fx = _make_fixture()
	_add_units(fx["map"], 3)
	fx["director"].active = true
	got = fx["launcher"].can_attack(SID)
	_runner.assert_false(bool(got.get("ok", true)), "战斗中拒绝")
	_runner.assert_equal(String(got.get("reason", "")), "战斗进行中", "战斗中原因")


func _test_can_attack_pass() -> void:
	var fx := _make_fixture()
	_add_units(fx["map"], 3)  # 我方 3 人（含玩家本人同口径）
	var got: Dictionary = fx["launcher"].can_attack(SID)
	_runner.assert_true(bool(got.get("ok", false)), "合格目标放行")
	_runner.assert_equal(str(got.get("reason", "?")), "", "放行时无原因文案")
	_runner.assert_not_null(got.get("city", null), "载荷带回 city")
	_runner.assert_equal(String(got.get("map_id", "")), MAP_ID, "载荷带回 map_id")
	_runner.assert_equal(int(got.get("garrison_total", 0)), 8, "载荷带回守军合计")


func _test_request_travels() -> void:
	var fx := _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	_runner.assert_equal(fx["loader"].travel_calls,
			[{"map_id": MAP_ID, "mode": ScriptLauncher.TRAVEL_MODE_WALK,
			"entry": ScriptLauncher.ENTRY_SIDE_LEFT}], "travel 一步出发（步行/左侧入图）")
	# 在途状态：pending 占位（经防重入行为验证）
	fx["loader"].travel_calls.clear()
	fx["launcher"].request(SID)
	_runner.assert_equal(fx["loader"].travel_calls, [], "在途期间二次请求不出发")
	# 抵达前的 pending 仍占用（map_loaded 未到）——模拟：直接清空在途再请求可行
	fx["launcher"]._pending = {}
	fx["launcher"].request(SID)
	_runner.assert_equal(fx["loader"].travel_calls.size(), 1, "清在途后可再出征")


func _test_request_rejected() -> void:
	var fx := _make_fixture()
	fx["sref"].map_id = ""  # 无 map_id → 校验失败
	fx["launcher"].request(SID)
	_runner.assert_equal(fx["loader"].travel_calls, [], "校验失败不 travel")
	_runner.assert_true(fx["launcher"]._pending.is_empty(), "校验失败不记 pending")


func _test_arrival_starts_battle() -> void:
	var fx := _make_fixture()
	var units := _add_units(fx["map"], 4)
	fx["launcher"].request(SID)
	# 读档界面等待期间账面守军可能变化：抵达时按现账面落阵
	fx["city"].garrison = {"stm_spear_001": 5}
	# 目标图加载完成（EventBus.map_loaded 载荷直通）
	fx["launcher"]._on_target_map_loaded(MAP_ID, 0)
	# 守军按账面落阵：5 长枪、守方槽位 2、来源标记
	var map: FakeMap = fx["map"]
	_runner.assert_equal(map.spawned.size(), 5, "守军按账面现值落阵")
	for entry in map.spawned:
		_runner.assert_equal((entry["unit"] as FakeGarrisonUnit).faction_id, 2,
				"守军挂守方槽位")
		_runner.assert_true((entry["unit"] as FakeGarrisonUnit).has_meta("garrison_unit"),
				"守军来源标记")
	# 守军布阵在右半区（玩家左入，敌军右列迎击）
	var origin_x: float = (map.spawned[0]["pos"] as Vector2).x
	_runner.assert_true(origin_x > float(map.map_right) * 0.5, "守军 fallback 右半区列阵")
	# 开战：攻方=我方收集、player_faction=攻方槽位、context 账面坐标完整
	_runner.assert_equal(fx["director"].started.size(), 1, "抵达即开战一场")
	var call: Dictionary = fx["director"].started[0]
	_runner.assert_equal(call["attackers"], units, "攻方=当前图我方单位")
	_runner.assert_equal((call["defenders"] as Array).size(), 5, "守方=落阵守军")
	_runner.assert_equal(int(call["player_faction"]), ScriptInstance.FACTION_ATTACKER,
			"玩家=攻方槽位")
	var ctx: ScriptContext = call["context"]
	_runner.assert_not_null(ctx, "战斗带 BattleContext")
	_runner.assert_equal(ctx.attacker_faction_id, ScriptLauncher.PLAYER_FACTION_ID, "context 攻方政权")
	_runner.assert_equal(ctx.defender_faction_id, DEF_FACTION, "context 守方政权")
	_runner.assert_equal(ctx.target_settlement_id, SID, "context 目标城")
	_runner.assert_equal(ctx.target_tile_key, TILE, "context 染色 tile")
	_runner.assert_true(ctx.is_player_attacker, "context 玩家攻方标记")
	# pending 已清（战斗在打，不再占用出征闸）
	_runner.assert_true(fx["launcher"]._pending.is_empty(), "开战后 pending 清空")


func _test_reentry_blocked() -> void:
	var fx := _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	# 目标 A 在途期间请求目标 B（账面造第二座敌城）
	var city_b: RefCounted = ScriptCity.new()
	city_b.settlement_id = "settlement_city_002"
	city_b.tile_key = "city_002"
	city_b.owner_state_id = DEF_FACTION
	city_b.garrison = {"stm_sword_001": 3}
	fx["cities"]["settlement_city_002"] = city_b
	var sref_b := FakeRef.new()
	sref_b.map_id = "l1_settlement_01"
	launcher_b_side(fx, sref_b)
	fx["loader"].travel_calls.clear()
	fx["launcher"].request("settlement_city_002")
	_runner.assert_equal(fx["loader"].travel_calls, [], "在途期间另启目标不出发")
	_runner.assert_true(not fx["launcher"]._pending.is_empty(), "原在途目标保持占用")


## 第二目标查询挂钩（settlement_ref_provider 按 id 分流）
func launcher_b_side(fx: Dictionary, sref_b: FakeRef) -> void:
	var sref: FakeRef = fx["sref"]
	fx["launcher"].settlement_ref_provider = func(sid: String) -> Variant:
		return sref_b if sid == "settlement_city_002" else sref


func _test_cancellation_paths() -> void:
	# 非目标图：pending 保持、不开战、不落阵
	var fx := _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	fx["launcher"]._on_target_map_loaded("road_abc", 0)
	_runner.assert_equal(fx["director"].started, [], "非目标图不开战")
	_runner.assert_true((fx["map"].spawned as Array).is_empty(), "非目标图不落阵")
	_runner.assert_true(not fx["launcher"]._pending.is_empty(), "非目标图 pending 保持")
	# 目标图但攻方为空：不落阵不开战、pending 清（不残留守军实体）
	fx = _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	fx["map"].my_units.clear()  # 抵达时兵力已空（全灭于途中语义之外，防御路径）
	fx["launcher"]._on_target_map_loaded(MAP_ID, 0)
	_runner.assert_true((fx["map"].spawned as Array).is_empty(), "攻方空不落阵（不留白刷守军）")
	_runner.assert_equal(fx["director"].started, [], "攻方空不开战")
	_runner.assert_true(fx["launcher"]._pending.is_empty(), "攻方空取消后 pending 清空")
	# 目标图但等待期间易手（已归我方）：取消不开战
	fx = _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	fx["city"].owner_state_id = ScriptLauncher.PLAYER_FACTION_ID
	fx["launcher"]._on_target_map_loaded(MAP_ID, 0)
	_runner.assert_equal(fx["director"].started, [], "等待期间易手 → 不打自家城")
	_runner.assert_true(fx["launcher"]._pending.is_empty(), "易手取消后 pending 清空")


func _test_game_loaded_clears() -> void:
	var fx := _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	# 读档完成：pending 必须清（读档换图会重发 map_loaded，不清会误开旧目标之战）
	fx["launcher"]._on_game_loaded(1)
	_runner.assert_true(fx["launcher"]._pending.is_empty(), "读档清 pending")
	# 旧目标图的 map_loaded 不再触发开战
	fx["launcher"]._on_target_map_loaded(MAP_ID, 0)
	_runner.assert_equal(fx["director"].started, [], "读档后旧目标不误开战")


func _test_anchor_origin() -> void:
	# 挂 ConquestAnchor（duck：命名 Node2D）→ 守军阵列以锚点为原点
	#（8 人单行 center=true：起点 = 锚点 x - (8-1)*48/2 = 锚点 x - 168，
	#  第二个才对齐锚点附近；断首实体起点与几何推导一致）
	var fx := _make_fixture()
	var units := _add_units(fx["map"], 2)
	var anchor := Node2D.new()
	anchor.name = "ConquestAnchor"
	anchor.position = Vector2(1500, 700)
	fx["map"].add_child(anchor)
	_runner.track_node(anchor)
	units.append(units[0])  # 夹具保持 2 单位；守军 8 人单行推导见上
	fx["launcher"].request(SID)
	fx["launcher"]._on_target_map_loaded(MAP_ID, 0)
	var origin_x: float = (fx["map"].spawned[0]["pos"] as Vector2).x
	_runner.assert_approx(origin_x, 1500.0 - 168.0, 2.0, "锚点在场 → 守军锚点为阵列原点")
	# 无锚点 → 右缘内缩 fallback（origin = 8192-300 = 7892，起点 = 7796）
	fx = _make_fixture()
	_add_units(fx["map"], 2)
	fx["launcher"].request(SID)
	fx["launcher"]._on_target_map_loaded(MAP_ID, 0)
	origin_x = (fx["map"].spawned[0]["pos"] as Vector2).x
	_runner.assert_approx(origin_x, float(fx["map"].map_right) - 300.0 - 168.0, 2.0,
			"无锚点 → 右缘内缩列阵")


func _test_event_bus_drive() -> void:
	# UI → EventBus.conquest_requested → request 全链路（launcher 入树订阅）
	var fx := _make_fixture()
	var launcher: Node = fx["launcher"]
	add_child(launcher)  # _ready 订阅 conquest_requested / map_loaded / game_loaded
	_add_units(fx["map"], 2)
	EventBus.conquest_requested.emit(SID)
	_runner.assert_equal(fx["loader"].travel_calls.size(), 1, "信号驱动出征出发")
	# 抵达（经 EventBus.map_loaded 广播）→ 开战
	EventBus.map_loaded.emit(MAP_ID, 0)
	_runner.assert_equal(fx["director"].started.size(), 1, "EventBus.map_loaded 抵达开战")
