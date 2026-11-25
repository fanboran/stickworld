extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：玩家死亡语义（真身惩罚 / 接管单位退出接管）。
##
## 钉死口径（任务「玩家死亡语义」）：
## ① 真身死亡：行囊每类散落 1/3、聚落公账铜币散落 30%（下限 5）；在本方聚落
##    spawn 点复活、半血 + 虚弱 15 秒（StatusEffects.SLOW）；UI 通知损失与复活点；
## ② 不在本方聚落（敌城/战场）：回出生主街复活（旅行），map_loaded 落人后上标记
##    与虚弱；读档清 pending/去重表；
## ③ 接管单位（非真身）死亡：退出接管回真身、无任何惩罚；
## ④ 同一死亡信号重放不双扣/双复活；读档后无真身标记时当前接管体归一化为真身。
##
## 准入（batch 纪律）：inventory/economy/player/uci/scene_loader 全注入假件；
## EventBus 只用于死亡/UI 信号驱动与断言（既有套件先例）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptPlan := preload("res://modules/world/scripts/player_death_plan.gd")
const ScriptService := preload("res://modules/world/scripts/player_death_service.gd")
const ScriptStatus := preload("res://modules/units/scripts/entity/status_effects.gd")
const ScriptEntityDeath := preload("res://modules/units/scripts/entity/entity_death.gd")
const ScriptCity := preload("res://core/entities/city_state.gd")
const ScriptItems := preload("res://modules/items/core/item_container.gd")

const SID := "settlement_city_399"
const HOME_MAP := "hd2d_street"
const ENEMY_MAP := "l1_settlement_00"
const PLAYER := "player"
const AI := "fac_ai"


class FakeHealth extends Node:
	var hp: float = 100.0
	var max_hp: float = 100.0


class FakeStatus extends RefCounted:
	var applied: Array = []

	func apply(type: int, duration: float, power: float = 0.0, source: Node = null) -> void:
		applied.append({"type": type, "duration": duration})


class FakeAvatar extends Node2D:
	var is_villager: bool = false
	var faction_id: int = 0
	var user_controlled: bool = false
	var dead: bool = false
	var health_component: FakeHealth = null
	var status: FakeStatus = null

	func _init() -> void:
		health_component = FakeHealth.new()
		add_child(health_component)
		status = FakeStatus.new()

	func is_dead() -> bool:
		return dead

	func set_faction(f: int) -> void:
		faction_id = f

	func set_user_controlled(v: bool) -> void:
		user_controlled = v

	func is_user_controlled() -> bool:
		return user_controlled

	func get_status_effects() -> FakeStatus:
		return status


class FakeGround extends Node2D:
	var def_id: StringName = &""
	var count: int = 0
	var qual: int = 1

	func setup(d: StringName, c: int, q: int = 1) -> void:
		def_id = d
		count = c
		qual = q


class FakeBag extends RefCounted:
	var bag: ScriptItems = null

	func _init() -> void:
		bag = ScriptItems.new()


class FakeInventory extends Node:
	var inventory: FakeBag = null

	func _init() -> void:
		inventory = FakeBag.new()


class FakeEconomy extends Node:
	var stocks: Dictionary = {"coin": 40.0}
	var spent: Array = []

	func is_initialized() -> bool:
		return true

	func get_stocks() -> Dictionary:
		return stocks

	func spend_stock(goods_id: String, amount: float) -> float:
		var take: float = minf(float(stocks.get(goods_id, 0.0)), amount)
		stocks[goods_id] = float(stocks.get(goods_id, 0.0)) - take
		spent.append([goods_id, take])
		return take


class FakeUci extends Node:
	var current: Node2D = null

	func get_user_controlled_entity() -> Node2D:
		return current

	func control(e: Node2D) -> void:
		if current != null and is_instance_valid(current):
			current.set_user_controlled(false)
		current = e
		if e != null:
			e.set_user_controlled(true)

	func release() -> void:
		if current != null and is_instance_valid(current):
			current.set_user_controlled(false)
		current = null


class FakeLoader extends Node:
	var current_map: Node2D = null
	var current_id: String = HOME_MAP
	var travel_calls: Array = []

	func get_current_map() -> Node2D:
		return current_map

	func get_current_map_id() -> String:
		return current_id

	func travel_to_map(map_id: String, mode: int = 0, entry: int = 0) -> Node2D:
		travel_calls.append([map_id, mode, entry])
		return current_map


class FakeMap extends Node2D:
	var spawned: Array = []

	func spawn_entity(_scene: PackedScene, pos: Vector2, _def_id: String = "") -> Node2D:
		var a := FakeAvatar.new()
		a.position = pos
		add_child(a)
		spawned.append(a)
		return a

	func get_spawn_point() -> Vector2:
		return Vector2(120.0, 900.0)

	func get_entities() -> Array:
		var out: Array = []
		for c in get_children():
			if c is FakeAvatar:
				out.append(c)
		return out


class FakeRoot extends Node:
	var current_map: Node2D = null
	var player: Node2D = null
	var uci: Node = null
	var scene_loader: Node = null

	func get_current_map() -> Node2D:
		return current_map

	func get_player_entity() -> Node2D:
		return player

	func get_user_control_interface() -> Node:
		return uci


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("数值: 行囊 1/3 / 铜币 30% 下限 5 / 提示文案", _test_plan_numbers)
	_runner.add_test("死亡通道: 真身/接管体/普通 NPC 三分", _test_death_channel)
	_runner.add_test("真身死·本方聚落: 掉落+铜币+复活半血虚弱+UI", _test_avatar_death_friendly)
	_runner.add_test("真身死·敌图: 回出生主街，map_loaded 落人上虚弱", _test_avatar_death_hostile)
	_runner.add_test("接管单位死: 回真身、零惩罚", _test_controlled_death)
	_runner.add_test("重放防护: 同一死亡信号不双扣", _test_duplicate_guard)
	_runner.add_test("读档: 清 pending + 无真身标记归一化", _test_load_recovery)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _make_fixture(map_id: String = HOME_MAP) -> Dictionary:
	var focus: RefCounted = ScriptCity.new()
	focus.settlement_id = SID
	focus.owner_state_id = PLAYER
	focus.sim_tier = ScriptCity.SimTier.FOCUS
	var enemy: RefCounted = ScriptCity.new()
	enemy.settlement_id = "settlement_city_374"
	enemy.owner_state_id = AI
	var cities := {SID: focus, "settlement_city_374": enemy}
	var map := FakeMap.new()
	_runner.track_node(map)
	var loader := FakeLoader.new()
	_runner.track_node(loader)
	loader.current_map = map
	loader.current_id = map_id
	var uci := FakeUci.new()
	_runner.track_node(uci)
	var root := FakeRoot.new()
	_runner.track_node(root)
	root.current_map = map
	root.uci = uci
	root.scene_loader = loader
	var economy := FakeEconomy.new()
	_runner.track_node(economy)
	var inv_service := FakeInventory.new()
	_runner.track_node(inv_service)
	var packed := PackedScene.new()
	var ground_root := FakeGround.new()
	packed.pack(ground_root)
	ground_root.free()  # pack 只取快照，源节点不自动释放
	var service: Node = _runner.track_node(ScriptService.new())
	add_child(service)
	service.cities_provider = func() -> Dictionary: return cities
	service.economy_provider = func() -> Node: return economy
	service.inventory_provider = func() -> Node: return inv_service
	service.scene_loader = loader
	service.player_query = func() -> Node2D: return root.player
	service.uci_provider = func() -> Node: return uci
	service.ground_item_scene = packed
	service.setup(root)
	return {"focus": focus, "cities": cities, "map": map, "loader": loader,
			"uci": uci, "root": root, "economy": economy, "inventory": inv_service,
			"service": service}


func _add_avatar(fx: Dictionary, user_controlled: bool = true) -> FakeAvatar:
	var a := FakeAvatar.new()
	a.set_meta("player_avatar", true)
	a.user_controlled = user_controlled
	fx["map"].add_child(a)
	if user_controlled:
		fx["uci"].current = a
	fx["root"].player = a
	return a


func _add_unit(fx: Dictionary, user_controlled: bool = false) -> FakeAvatar:
	var u := FakeAvatar.new()
	u.user_controlled = user_controlled
	fx["map"].add_child(u)
	return u


func _grounds(map: FakeMap) -> Array:
	var out: Array = []
	for c in map.get_children():
		if c.has_method("setup") and "def_id" in c:
			out.append(c)
	return out


func _capture_ui(sink: Array) -> Callable:
	var cb := func(title: String, body: String, level: String) -> void:
		sink.append({"title": title, "body": body, "level": level})
	EventBus.ui_notification.connect(cb)
	return cb


func _test_plan_numbers() -> void:
	_runner.assert_equal(ScriptPlan.item_drop_amount(0), 0, "空数不掉")
	_runner.assert_equal(ScriptPlan.item_drop_amount(1), 1, "一件也掉一件")
	_runner.assert_equal(ScriptPlan.item_drop_amount(5), 2, "5 件掉 2（向上取整）")
	_runner.assert_equal(ScriptPlan.item_drop_amount(50), 17, "50 箭掉 17")
	_runner.assert_equal(ScriptPlan.coin_drop_amount(0.0), 0, "无钱不掉")
	_runner.assert_equal(ScriptPlan.coin_drop_amount(10.0), 5, "下限 5")
	_runner.assert_equal(ScriptPlan.coin_drop_amount(40.0), 12, "40 掉 12（30%）")
	_runner.assert_true(ScriptPlan.death_text(12, 3, "达拉集").contains("虚弱 15 秒"),
			"文案含虚弱时长")


func _test_death_channel() -> void:
	var avatar := FakeAvatar.new()
	avatar.set_meta("player_avatar", true)
	_runner.assert_equal(ScriptEntityDeath.player_death_channel(avatar), "avatar", "真身通道")
	avatar.free()
	var taken := FakeAvatar.new()
	taken.user_controlled = true
	_runner.assert_equal(ScriptEntityDeath.player_death_channel(taken), "controlled", "接管通道")
	taken.free()
	var npc := FakeAvatar.new()
	_runner.assert_equal(ScriptEntityDeath.player_death_channel(npc), "", "普通 NPC 无通道")
	npc.free()


func _test_avatar_death_friendly() -> void:
	var fx := _make_fixture(HOME_MAP)
	var avatar := _add_avatar(fx)
	var bag: ItemContainer = fx["inventory"].inventory.bag
	bag.add(&"con_bandage", 5)
	bag.add(&"ammo_arrow_001", 50)
	var ui: Array = []
	var cb := _capture_ui(ui)
	EventBus.player_avatar_died.emit(avatar)
	# 掉落：行囊每类 1/3 + 铜币
	_runner.assert_equal(bag.count_of(&"con_bandage"), 3, "绷带 5 掉 2")
	_runner.assert_equal(bag.count_of(&"ammo_arrow_001"), 33, "箭 50 掉 17")
	_runner.assert_equal(float(fx["economy"].stocks["coin"]), 28.0, "铜币 40 掉 12")
	_runner.assert_equal(fx["economy"].spent, [["coin", 12.0]], "公账实扣 12")
	var drops := _grounds(fx["map"])
	_runner.assert_equal(drops.size(), 3, "三类掉落落地（绷带/箭/铜币）")
	var coin_node: Variant = null
	for d in drops:
		if String(d.def_id) == "con_coin":
			coin_node = d
	_runner.assert_not_null(coin_node, "铜币落物存在")
	if coin_node != null:
		_runner.assert_equal(int(coin_node.count), 12, "铜币落物数量")
	# 复活：新真身 / 接管 / 半血 + 虚弱
	var new_avatar: FakeAvatar = fx["uci"].current
	_runner.assert_not_null(new_avatar, "新真身已接管")
	_runner.assert_false(new_avatar == avatar, "不是原尸体")
	_runner.assert_true(new_avatar.get_meta("player_avatar", false), "新真身带标记")
	_runner.assert_equal(new_avatar.health_component.hp, 50.0, "复活半血")
	_runner.assert_equal(new_avatar.status.applied.size(), 1, "虚弱效果已施加")
	_runner.assert_equal(int(new_avatar.status.applied[0]["type"]), ScriptStatus.Type.SLOW,
			"虚弱 = SLOW")
	_runner.assert_equal(float(new_avatar.status.applied[0]["duration"]), 15.0, "虚弱 15 秒")
	_runner.assert_false(avatar.user_controlled, "旧尸体解除接管（允许淡出）")
	_runner.assert_equal(ui.size(), 1, "一条死亡提示")
	_runner.assert_true(String(ui[0]["body"]).contains("散落铜币 12"), "提示含铜币损失")
	print("[probe] 真身死: 绷带 5→%d / 箭 50→%d / 铜币 40→%d / 复活 HP=%.0f / 虚弱=%.0fs / 落物=%d 类" % [
			bag.count_of(&"con_bandage"), bag.count_of(&"ammo_arrow_001"),
			int(fx["economy"].stocks["coin"]), new_avatar.health_component.hp,
			float(new_avatar.status.applied[0]["duration"]), drops.size()])
	EventBus.ui_notification.disconnect(cb)


func _test_avatar_death_hostile() -> void:
	var fx := _make_fixture(ENEMY_MAP)
	var avatar := _add_avatar(fx)
	var ui: Array = []
	var cb := _capture_ui(ui)
	EventBus.player_avatar_died.emit(avatar)
	_runner.assert_equal(fx["loader"].travel_calls, [[HOME_MAP, 0, 0]], "敌图死亡送回出生主街")
	_runner.assert_false(fx["service"]._pending_respawn.is_empty(), "跨图复活挂起")
	# GameRoot 正常 spawn 后 map_loaded 落人
	var reborn := FakeAvatar.new()
	fx["map"].add_child(reborn)
	reborn.user_controlled = true
	fx["root"].player = reborn
	EventBus.map_loaded.emit(HOME_MAP, 0)
	_runner.assert_true(reborn.get_meta("player_avatar", false), "落人即真身")
	_runner.assert_equal(reborn.health_component.hp, 50.0, "跨图复活同样半血")
	_runner.assert_true(fx["service"]._pending_respawn.is_empty(), "落人清挂起")
	_runner.assert_true(ui.size() >= 2, "倒下 + 复活双提示")
	EventBus.ui_notification.disconnect(cb)


func _test_controlled_death() -> void:
	var fx := _make_fixture(HOME_MAP)
	var avatar := _add_avatar(fx, false)  # 真身在本图但未被接管
	var taken := _add_unit(fx, true)
	fx["uci"].current = taken
	fx["root"].player = taken
	var ui: Array = []
	var cb := _capture_ui(ui)
	EventBus.user_controlled_unit_died.emit(taken)
	_runner.assert_equal(fx["uci"].current, avatar, "退出接管回真身")
	_runner.assert_false(taken.user_controlled, "尸体解除接管")
	_runner.assert_equal(float(fx["economy"].stocks["coin"]), 40.0, "接管死无铜币惩罚")
	_runner.assert_equal(_grounds(fx["map"]).size(), 0, "接管死不在此处掉行囊")
	_runner.assert_equal(ui.size(), 1, "一条退出接管提示")
	_runner.assert_true(String(ui[0]["body"]).contains("无惩罚"), "提示明确无惩罚")
	print("[probe] 接管死: 铜币不变=%d / 落行囊=%d / 换回真身=%s" % [
			int(fx["economy"].stocks["coin"]), _grounds(fx["map"]).size(),
			str(fx["uci"].current == avatar)])
	EventBus.ui_notification.disconnect(cb)


func _test_duplicate_guard() -> void:
	var fx := _make_fixture(HOME_MAP)
	var avatar := _add_avatar(fx)
	fx["inventory"].inventory.bag.add(&"con_bandage", 5)
	EventBus.player_avatar_died.emit(avatar)
	var spent_after_first: int = fx["economy"].spent.size()
	var spawned_after_first: int = fx["map"].spawned.size()
	EventBus.player_avatar_died.emit(avatar)
	_runner.assert_equal(fx["economy"].spent.size(), spent_after_first, "重放不二次扣钱")
	_runner.assert_equal(fx["map"].spawned.size(), spawned_after_first, "重放不二次复活")


func _test_load_recovery() -> void:
	var fx := _make_fixture(HOME_MAP)
	var avatar := _add_avatar(fx)
	fx["service"]._pending_respawn = {"text": "x"}
	EventBus.game_loaded.emit(0)
	_runner.assert_true(fx["service"]._pending_respawn.is_empty(), "读档清 pending")
	# 读档重建实体：旧图实体全部释放，当前接管体是存档 is_player 行
	avatar.get_parent().remove_child(avatar)
	avatar.free()
	var restored := FakeAvatar.new()
	restored.user_controlled = true
	fx["map"].add_child(restored)
	fx["root"].player = restored
	fx["uci"].current = restored
	fx["service"]._processed.clear()
	EventBus.map_loaded.emit(HOME_MAP, 0)
	_runner.assert_true(restored.get_meta("player_avatar", false), "当前接管体归一化为真身")
