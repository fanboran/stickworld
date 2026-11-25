extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：改键覆盖层（InputBindings 运行时重绑 + user:// 持久化 + 冲突检测）。
##
## 覆盖层路径换成 user:// 测试文件，收尾清空并复位全局静态态/InputMap，
## 不碰真实改键、不污染同进程其他套件。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Bindings := preload("res://core/autoload/input_bindings.gd")

const TEST_PATH := "user://test_input_overrides.cfg"

var _runner: TestRunner
## InputBindings 无 class_name（与 autoload 同名），实例走动态调用
var _bin = null


func _ready() -> void:
	_cleanup_file()
	Bindings.set_override_path_for_tests(TEST_PATH)
	_bin = Bindings.new()
	Bindings.register_all(Bindings.data())
	_runner = TestRunner.new()
	_runner.add_test("默认: 动作绑定与提示可读", _test_defaults)
	_runner.add_test("改绑: 替换主绑定 + InputMap 生效 + 覆盖落盘", _test_rebind)
	_runner.add_test("持久化: 重建内存态后覆盖仍在", _test_persist)
	_runner.add_test("冲突: 同域撞键检出、跨域同键不算", _test_conflicts)
	_runner.add_test("解绑: 空数组合法并跨重载保留", _test_unbind)
	_runner.add_test("复位: 单动作/全部恢复默认并同步 InputMap", _test_reset)
	_runner.add_test("捕获: InputEvent → bind（键/修饰键/鼠标）", _test_event_to_bind)
	_runner.run()
	print(_runner.summary())
	_cleanup()
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _cleanup_file() -> void:
	var abs_path := ProjectSettings.globalize_path(TEST_PATH)
	if FileAccess.file_exists(TEST_PATH):
		DirAccess.remove_absolute(abs_path)


## 收尾：恢复默认绑定、回到基础表（不读真实 user:// 覆盖，避免玩家改键
## 污染同进程其他套件）、删除测试存档文件。
func _cleanup() -> void:
	_bin.reset_all_bindings()
	Bindings.set_override_path_for_tests(TEST_PATH)  # 清静态缓存，覆盖已空
	Bindings.register_all(Bindings.data())
	_cleanup_file()
	_bin.free()


func _test_defaults() -> void:
	var binds := Bindings.binds_of("user_control/move_up")
	_runner.assert_equal(binds.size(), 2, "move_up 双绑定（W/↑）")
	_runner.assert_equal(Bindings.action_key_hint("user_control/move_up"), "W", "提示取首个绑定")
	_runner.assert_equal(Bindings.action_key_hint("user_control/attack"), "左键", "鼠标绑定展示中文名")
	_runner.assert_false(Bindings.is_overridden("user_control/swing"), "初始无覆盖")


func _test_rebind() -> void:
	var ok: bool = _bin.rebind("user_control/swing", 0, {"physical": "T"})
	_runner.assert_true(ok, "改绑成功")
	var binds := Bindings.binds_of("user_control/swing")
	_runner.assert_equal(String(binds[0].get("physical", "")), "T", "主绑定已替换为 T")
	_runner.assert_equal(Bindings.action_key_hint("user_control/swing"), "T", "提示同步新键")
	_runner.assert_true(Bindings.is_overridden("user_control/swing"), "标记为覆盖")
	_runner.assert_true(FileAccess.file_exists(TEST_PATH), "覆盖文件已落盘")
	var has_t := false
	for ev: InputEvent in InputMap.action_get_events("user_control/swing"):
		if ev is InputEventKey and int((ev as InputEventKey).physical_keycode) == KEY_T:
			has_t = true
	_runner.assert_true(has_t, "InputMap 已注册物理键 T")
	_runner.assert_false(_bin.rebind("user_control/swing", 0, {"mouse": "NO_SUCH_BUTTON"}),
			"非法绑定拒绝改绑")


func _test_persist() -> void:
	# 清空内存态再装载 = 模拟重启（静态缓存走文件）
	Bindings.set_override_path_for_tests(TEST_PATH)
	var binds := Bindings.binds_of("user_control/swing")
	_runner.assert_equal(String(binds[0].get("physical", "")), "T", "重启后覆盖仍生效")
	_runner.assert_equal(Bindings.action_key_hint("user_control/swing"), "T", "重启后提示正确")


func _test_conflicts() -> void:
	var same := Bindings.conflicting_actions("user_control/swing", {"physical": "W"})
	_runner.assert_true(same.has("user_control/move_up"), "同域 W 撞 move_up")
	var cross := Bindings.conflicting_actions("world/open_inventory", {"physical": "G"})
	_runner.assert_true(cross.is_empty(), "跨域同键不算冲突（模式态常态）")


func _test_unbind() -> void:
	_runner.assert_true(_bin.unbind("user_control/swing", 0), "解绑成功")
	_runner.assert_true(Bindings.binds_of("user_control/swing").is_empty(), "内存无绑定")
	_runner.assert_true(InputMap.action_get_events("user_control/swing").is_empty(), "InputMap 无事件")
	Bindings.set_override_path_for_tests(TEST_PATH)
	_runner.assert_true(Bindings.binds_of("user_control/swing").is_empty(), "解绑跨重载保留")


func _test_reset() -> void:
	_runner.assert_true(_bin.reset_action("user_control/swing"), "单动作复位")
	_runner.assert_false(Bindings.is_overridden("user_control/swing"), "覆盖已移除")
	_runner.assert_equal(Bindings.action_key_hint("user_control/swing"), "G", "回到默认 G")
	var has_g := false
	for ev: InputEvent in InputMap.action_get_events("user_control/swing"):
		if ev is InputEventKey and int((ev as InputEventKey).physical_keycode) == KEY_G:
			has_g = true
	_runner.assert_true(has_g, "InputMap 回到默认 G")
	_bin.rebind("user_control/swing", 0, {"physical": "T"})
	_bin.reset_all_bindings()
	_runner.assert_false(Bindings.is_overridden("user_control/swing"), "全部复位清覆盖")
	_runner.assert_equal(Bindings.action_key_hint("user_control/swing"), "G", "全部复位后默认 G")


func _test_event_to_bind() -> void:
	var ke := InputEventKey.new()
	ke.pressed = true
	ke.physical_keycode = KEY_R
	ke.ctrl_pressed = true
	var kb := Bindings.event_to_bind(ke)
	_runner.assert_equal(String(kb.get("physical", "")), "R", "物理键名 R")
	_runner.assert_true((kb.get("mods", []) as Array).has("CTRL"), "携带 CTRL 修饰")
	ke.pressed = false
	_runner.assert_true(Bindings.event_to_bind(ke).is_empty(), "抬起事件不捕获")
	var mb := InputEventMouseButton.new()
	mb.pressed = true
	mb.button_index = MOUSE_BUTTON_RIGHT
	_runner.assert_equal(String(Bindings.event_to_bind(mb).get("mouse", "")), "RIGHT", "鼠标右键")
	mb.button_index = MOUSE_BUTTON_WHEEL_UP
	_runner.assert_equal(String(Bindings.event_to_bind(mb).get("mouse", "")), "WHEEL_UP", "滚轮可绑")
