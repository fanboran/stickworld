extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：ExploreHandler 的模式停用契约（BATTLE / INDOOR 是子模式，保持接管）
##
## 1. 接管中的实体在切到 BATTLE、INDOOR 时不被释放——两者都沿用 ExploreHandler
##    （`地图与场景图.md` §5.4.1：INDOOR 下 WASD 不变）
## 2. 切到 BUILD / USER_CONTROL / UI / NONE 时释放：实体 user_controlled=false、回引清空
## 3. 回引已失效（上一张图的实体已销毁）时释放不报错、只清回引
##
## 第 1 条是开局死锁的回归锚：进楼交互区会切 INDOOR，若此时释放接管，楼的出区判定
## （只认当前受控实体）会把 interior_exited 过滤掉，模式退不出 INDOOR、玩家动不了。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ExploreHandlerScript := preload("res://modules/player_control/scripts/explore_handler.gd")

var _runner: TestRunner


## 只实现接管面的最小实体（ExploreHandler 的回引类型是 Node2D）
class FakePlayer extends CharacterBody2D:
	var controlled := false

	func set_user_controlled(p: bool) -> void:
		controlled = p

	func is_user_controlled() -> bool:
		return controlled


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("ExploreHandler: 切 BATTLE / INDOOR 保持接管", _test_submodes_keep_control)
	_runner.add_test("ExploreHandler: 切其它模式释放接管", _test_other_modes_release)
	_runner.add_test("ExploreHandler: 回引已失效时释放不报错", _test_stale_ref_release)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_submodes_keep_control() -> void:
	var h: Node = ExploreHandlerScript.new()
	var p := FakePlayer.new()
	p.controlled = true
	h._user_controlled_entity = p
	for m: int in [PlayerControlAPI.Mode.BATTLE, PlayerControlAPI.Mode.INDOOR]:
		h._on_mode_deactivated(PlayerControlAPI.Mode.EXPLORE, m)
		_runner.assert_true(h._user_controlled_entity == p, "切到模式 %d 后仍应持有实体回引" % m)
		_runner.assert_true(p.controlled, "切到模式 %d 后实体 user_controlled 应仍为 true" % m)
	h.free()
	p.free()


func _test_other_modes_release() -> void:
	var h: Node = ExploreHandlerScript.new()
	for m: int in [PlayerControlAPI.Mode.BUILD, PlayerControlAPI.Mode.USER_CONTROL,
			PlayerControlAPI.Mode.UI, PlayerControlAPI.Mode.NONE]:
		var p := FakePlayer.new()
		p.controlled = true
		h._user_controlled_entity = p
		h._on_mode_deactivated(PlayerControlAPI.Mode.EXPLORE, m)
		_runner.assert_false(p.controlled, "切到模式 %d 后实体 user_controlled 应为 false" % m)
		_runner.assert_null(h._user_controlled_entity, "切到模式 %d 后回引应清空" % m)
		p.free()
	h.free()


func _test_stale_ref_release() -> void:
	var h: Node = ExploreHandlerScript.new()
	var p := FakePlayer.new()
	h._user_controlled_entity = p
	p.free()
	h._on_mode_deactivated(PlayerControlAPI.Mode.EXPLORE, PlayerControlAPI.Mode.BUILD)
	_runner.assert_null(h._user_controlled_entity, "回引已失效时应只清回引")
	h.free()
