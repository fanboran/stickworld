extends Node
## 冒烟测试：主菜单自动存档闸门（「主菜单挂机覆盖 0 号槽」的回归锚）。
##
## 背景：SaveManager._process 从进程启动起每 60s 自动存档 0 号槽，而主菜单
## 「继续游戏」读的就是它。主菜单不是对局——停在菜单满一分钟曾被默认空
## WorldState 整槽覆盖（P0，2026-12-06 复现）。
## 修复：闸门真相源 = 场景树里有没有 GameRoot（其 _ready 入 game_root 组）；
## 无对局时到点只重置计时、不落盘。
##
## 运行：
##   godot --headless --path stick-world res://tests/smoke/test_menu_autosave_guard.tscn
##
## 退出码：0 全部通过，1 有失败
##
## 测试内容：
##   1. 主菜单场景里没有 game_root（闸门判定依据）；
##   2. 挂机超过自动存档间隔（直接推进计时，不真等 60s）不写 0 号槽。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")

const MENU_SCENE: PackedScene = preload("res://modules/ui_global/scenes/menus/main_menu.tscn")
const SLOT_PATH := "user://saves/save_0.db"

var _runner: TestRunner
var _menu: Control = null


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("主菜单无对局", _test_menu_no_game_root, true)
	_runner.add_test("挂机超时不写 0 号槽", _test_idle_no_write, true)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_menu_no_game_root() -> void:
	_menu = MENU_SCENE.instantiate()
	add_child(_menu)
	await get_tree().process_frame
	_runner.assert_true(get_tree().get_nodes_in_group("game_root").is_empty(),
			"主菜单场景不应有 game_root（自动存档判定依据）")


func _test_idle_no_write() -> void:
	var before: int = FileAccess.get_modified_time(SLOT_PATH)
	# 模拟挂机超过自动存档间隔：直接推进 _process 的计时累计。
	# 真等 60s 无必要——被测行为就是「到点判定无对局后只重置计时，不落盘」。
	SaveManager._process(61.0)
	SaveManager._process(61.0)
	var after: int = FileAccess.get_modified_time(SLOT_PATH)
	_runner.assert_equal(after, before, "主菜单挂机不得改写 0 号槽（mtime 不变）")
	_runner.assert_equal(SaveManager._auto_save_timer, 0.0, "到点判定后计时器应重置")
	if _menu != null and is_instance_valid(_menu):
		_menu.queue_free()
