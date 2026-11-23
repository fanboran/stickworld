extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：兵役桥跨图/读档回绑（C6 余项）——经济士兵 entity_id 指向旧实例时，
## 按新实体 meta economy_person_id 反查并回绑，再按经济档案换装。
##
## 纯假件（不碰 autoload/场景树）：FakeRoot 提供当前图，FakeAPI 提供人口账。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ServiceScript := preload("res://modules/world/scripts/settlement_military_service.gd")


class FakeWeapon extends Node:
	var weapon_type: int = 6


class FakeUnit extends Node2D:
	var is_villager: bool = true
	var faction_id: int = 9
	var weapon_mount: FakeWeapon = null

	func _init() -> void:
		weapon_mount = FakeWeapon.new()
		add_child(weapon_mount)


class FakeMap extends Node2D:
	var ents: Array = []

	func get_entities() -> Array:
		return ents


class FakeRoot extends Node:
	var map: FakeMap = null

	func get_current_map() -> Node2D:
		return map


class FakeAPI extends Node:
	var people: Array = []
	var bound: Array = []

	func get_people() -> Array:
		return people

	func get_person(pid: String) -> Dictionary:
		for p in people:
			if String(p.get("id", "")) == pid:
				return p
		return {}

	func bind_entity(pid: String, eid: String) -> void:
		bound.append([pid, eid])


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("回绑: 旧 entity_id 失效 → 按 meta 反查新实体并 bind", _test_rebind_by_meta)
	_runner.add_test("回绑: 已有效实体不重复改绑（同 id 跳过）", _test_keep_valid)
	_runner.add_test("换装: 回绑后按经济档案给武器（铁矛=1）", _test_equip_after_rebind)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## 真实"已释放实例 id"：先建后 free，取其 id（超范围假 id 会触发引擎 slot 越界错误）
func _stale_id() -> String:
	var tmp := Node.new()
	var iid := tmp.get_instance_id()
	tmp.free()
	return str(iid)


func _make_env(eid: Variant) -> Array:
	var root := FakeRoot.new()
	var map := FakeMap.new()
	root.map = map
	var api := FakeAPI.new()
	api.people = [{"id": "p1", "soldier": true, "entity_id": eid, "weapon": "iron_spear"}]
	var svc = ServiceScript.new()
	svc._root = root
	svc._api = api
	return [svc, api, map, root]


func _test_rebind_by_meta() -> void:
	var env := _make_env(_stale_id())
	var svc = env[0]
	var api: FakeAPI = env[1]
	var map: FakeMap = env[2]
	var unit := FakeUnit.new()
	unit.set_meta("economy_person_id", "p1")
	map.ents = [unit]
	svc._reequip_soldiers()
	_runner.assert_equal(api.bound.size(), 1, "应发生一次回绑")
	if api.bound.size() == 1:
		_runner.assert_equal(String(api.bound[0][0]), "p1", "回绑人口 id")
		_runner.assert_equal(String(api.bound[0][1]), str(unit.get_instance_id()), "回绑新实体 id")
	(env[1] as Node).free()
	(env[0] as Node).free()
	env[3].free()
	unit.free()


func _test_keep_valid() -> void:
	var unit := FakeUnit.new()
	var env := _make_env(str(unit.get_instance_id()))
	var svc = env[0]
	var api: FakeAPI = env[1]
	var map: FakeMap = env[2]
	map.ents = []
	svc._reequip_soldiers()
	_runner.assert_equal(api.bound.size(), 0, "entity_id 有效时不重复改绑")
	(env[1] as Node).free()
	(env[0] as Node).free()
	env[3].free()
	unit.free()


func _test_equip_after_rebind() -> void:
	var env := _make_env(_stale_id())
	var svc = env[0]
	var map: FakeMap = env[2]
	var unit := FakeUnit.new()
	unit.set_meta("economy_person_id", "p1")
	map.ents = [unit]
	svc._reequip_soldiers()
	_runner.assert_false(unit.is_villager, "士兵标记（非村民）")
	_runner.assert_equal(unit.faction_id, 0, "阵营 0")
	_runner.assert_true(unit.has_meta("economy_soldier"), "economy_soldier meta")
	_runner.assert_true(unit.has_meta("economy_person_id"), "person 锚保留")
	_runner.assert_equal(unit.weapon_mount.weapon_type, 1, "铁矛 → weapon_type 1")
	(env[1] as Node).free()
	(env[0] as Node).free()
	env[3].free()
	unit.free()
