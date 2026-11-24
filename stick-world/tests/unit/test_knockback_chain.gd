extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：击退连锁（撞飞后排）——群体割韭菜第三式的几何与结算。
##
## 用例：
##   ① find_rear 几何：身后锥面内最近敌入选、侧后/超距/非敌不选
##   ② DamagePipeline 全链：knockback_chain=true 的重击对后排造成连锁伤+
##      二次击退+顿挫；连锁子伤害不再继续撞飞第三人（深度 1）
##   ③ 非连锁武器（knockback_chain=false）不触发连锁

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptChain := preload("res://modules/combat/scripts/battle/knockback_chain.gd")
const ScriptDamagePipeline := preload("res://modules/combat/scripts/battle/damage_pipeline.gd")
const ScriptHealth := preload("res://modules/units/scripts/entity/health_component.gd")

var _runner: TestRunner


## 桩单位：位置/阵营/受击记录（无场景树依赖——find_rear 只查全局位与存活；
## velocity 用 CharacterBody2D 原生属性）
class StubUnit:
	extends CharacterBody2D
	var faction_id: int = 1
	var last_kb: float = 0.0
	var stun: float = 0.0

	func get_faction() -> int:
		return faction_id

	func is_dead() -> bool:
		return false

	func apply_hit_reaction(_dir: Vector2, force: float) -> void:
		last_kb = force

	func set_hit_stun(sec: float) -> void:
		stun = maxf(stun, sec)


## 桩战斗：按阵营给存活敌军（find_rear / DamagePipeline 连锁查询消费面）
class StubBattle:
	extends Node
	var by_faction: Dictionary = {}

	func get_alive_enemies_of(faction: int) -> Array:
		return by_faction.get(3 - faction, [])

	func get_enemies_of(faction: int) -> Array:
		return by_faction.get(3 - faction, [])

	func get_alive_allies_of(faction: int) -> Array:
		return by_faction.get(faction, [])

	func get_allies_of(faction: int) -> Array:
		return by_faction.get(faction, [])

	func register_attacker(_t: Node, _a: Node) -> void:
		pass

	func get_battle_id() -> String:
		return "stub"


## 桩宿主（inflictor 语境：阵营 + 战斗实例）
class StubInflictor:
	extends CharacterBody2D
	var faction_id: int = 1
	var battle: Node = null

	func get_faction() -> int:
		return faction_id

	func get_battle_instance() -> Node:
		return battle


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("连锁: find_rear 身后锥面几何", _test_find_rear_geometry)
	_runner.add_test("连锁: 重击撞飞后排全链结算", _test_chain_pipeline)
	_runner.add_test("连锁: 深度 1 不再撞第三人", _test_chain_depth)
	_runner.add_test("连锁: 非连锁武器不触发", _test_no_chain_flag)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _make_unit(pos: Vector2, faction: int) -> StubUnit:
	var u := StubUnit.new()
	u.position = pos
	u.faction_id = faction
	var hp := ScriptHealth.new()
	hp.name = "HealthComponent"
	hp.max_hp = 100.0
	hp.hp = 100.0
	u.add_child(hp)
	return u


func _test_find_rear_geometry() -> void:
	var victim := _make_unit(Vector2(0, 0), 2)
	var rear := _make_unit(Vector2(80, 0), 2)      # 正后方（击退方向 +x）
	var side := _make_unit(Vector2(0, 100), 2)     # 侧后（点积 ≈ 0 不入选）
	var far := _make_unit(Vector2(200, 0), 2)      # 超距
	var battle := StubBattle.new()
	battle.by_faction = {2: [rear, side, far]}
	var found: Node = ScriptChain.find_rear(victim, Vector2.RIGHT, battle, 1)
	_runner.assert_equal(found, rear, "身后锥面内最近敌入选")


func _test_chain_pipeline() -> void:
	var inflictor := StubInflictor.new()
	inflictor.position = Vector2(-100, 0)
	var victim := _make_unit(Vector2(0, 0), 2)
	var rear := _make_unit(Vector2(80, 0), 2)
	var battle := StubBattle.new()
	battle.by_faction = {1: [inflictor], 2: [victim, rear]}
	inflictor.battle = battle
	add_child(inflictor)
	add_child(victim)
	add_child(rear)
	var p: DamagePipeline.Params = DamagePipeline.Params.new(20.0, inflictor)
	p.direction = Vector2.RIGHT
	p.type = DamagePipeline.DAMAGE_TYPE.MELEE
	p.knockback = 480.0
	p.knockback_chain = true
	var dealt: float = DamagePipeline.apply(victim, p)
	_runner.assert_gt(dealt, 0.0, "首发伤害生效")
	# 后排吃 40% 连锁伤 + 二次击退 + 顿挫
	_runner.assert_gt(rear.last_kb, 0.0, "后排吃二次击退")
	_runner.assert_gt(rear.stun, 0.0, "后排吃连锁顿挫")
	var rear_hp: Node = rear.get_node("HealthComponent")
	_runner.assert_lt(float(rear_hp.hp), 100.0, "后排吃连锁伤")
	# 首发目标自身受击反馈（击退）
	_runner.assert_gt(victim.last_kb, 0.0, "首发目标被撞飞")
	inflictor.queue_free()
	victim.queue_free()
	rear.queue_free()


func _test_chain_depth() -> void:
	var inflictor := StubInflictor.new()
	inflictor.position = Vector2(-100, 0)
	var victim := _make_unit(Vector2(0, 0), 2)
	var rear := _make_unit(Vector2(80, 0), 2)
	var third := _make_unit(Vector2(150, 0), 2)
	var battle := StubBattle.new()
	battle.by_faction = {1: [inflictor], 2: [victim, rear, third]}
	inflictor.battle = battle
	add_child(inflictor)
	add_child(victim)
	add_child(rear)
	add_child(third)
	var p: DamagePipeline.Params = DamagePipeline.Params.new(20.0, inflictor)
	p.direction = Vector2.RIGHT
	p.knockback = 480.0
	p.knockback_chain = true
	DamagePipeline.apply(victim, p)
	var third_hp: Node = third.get_node("HealthComponent")
	_runner.assert_equal(float(third_hp.hp), 100.0, "第三人不吃连锁（深度 1 到顶）")
	inflictor.queue_free()
	victim.queue_free()
	rear.queue_free()
	third.queue_free()


func _test_no_chain_flag() -> void:
	var inflictor := StubInflictor.new()
	inflictor.position = Vector2(-100, 0)
	var victim := _make_unit(Vector2(0, 0), 2)
	var rear := _make_unit(Vector2(80, 0), 2)
	var battle := StubBattle.new()
	battle.by_faction = {1: [inflictor], 2: [victim, rear]}
	inflictor.battle = battle
	add_child(inflictor)
	add_child(victim)
	add_child(rear)
	var p: DamagePipeline.Params = DamagePipeline.Params.new(20.0, inflictor)
	p.direction = Vector2.RIGHT
	p.knockback = 480.0
	p.knockback_chain = false  # 剑/斧等未分配连锁的武器
	DamagePipeline.apply(victim, p)
	var rear_hp: Node = rear.get_node("HealthComponent")
	_runner.assert_equal(float(rear_hp.hp), 100.0, "无连锁旗标不伤后排")
	_runner.assert_equal(rear.last_kb, 0.0, "无连锁旗标不推后排")
	inflictor.queue_free()
	victim.queue_free()
	rear.queue_free()
