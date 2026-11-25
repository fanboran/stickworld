extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：EnvironmentSystem 天气状态机（environment 模块）。
##
## 覆盖面：
##   - set_weather 名校验：未登记天气 push_warning 并忽略（状态/信号不动）
##   - 强度归一：档名查 INTENSITY_PRESETS、未登记档名回落 normal、数值钳 0~1
##   - clear 强度恒 0；get_weather/get_weather_intensity 读回
##   - weather_changed 信号：天气切换与同天气强度切换都发射；幂等（同天气同
##     强度）不重发
##   - 雨声驱动：rain → AudioManager 天气循环播放器起播雨声（资产路径正确），
##     音量走淡入补间；clear → 淡出补间调度；缺 AudioManager 的裸树不炸
##     （音频断言带 AudioManager 存在性守卫）
##   - 自动演变：晴↔雨按游戏小时轮换，关闭 weather_auto 后计时不推进
##   - 组登记：_ready 进 "environment_system" 组（HD-2D 雨层轮询的发现面）
##
## batch 准入：照 test_environment_system 先例的准入豁免——全局副作用只有
## AudioManager 天气通道（起播/淡出补间），收尾 stop_weather(0) 即时停 +
## 杀补间复原；EventBus 只读不发射；WorldState 不触碰（天气态纯本节点）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const ScriptEnvSystem := preload("res://modules/environment/scripts/environment_system.gd")

var _runner: TestRunner
var _case_root: Node = null


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("校验: 未登记天气名忽略不炸", _test_unknown_name_ignored)
	_runner.add_test("强度: 档名/数值/钳制/回落归一", _test_intensity_resolve)
	_runner.add_test("信号: 切换发射/幂等不重发/强度变化重发", _test_signal_emission)
	_runner.add_test("自动演变: 晴→雨→晴 轮换 + 关闭后不推进", _test_auto_cycle)
	_runner.add_test("雨声: rain 起播雨声/clear 调度淡出", _test_audio_drive)
	_runner.add_test("装配: _ready 进 environment_system 组", _test_group_registration)
	_runner.run()
	print(_runner.summary())
	_cleanup()
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ─────────────────────────────── 生命周期 ────────────────────────────────

func _cleanup() -> void:
	if _case_root != null and is_instance_valid(_case_root):
		remove_child(_case_root)
		_case_root.free()
	_case_root = null
	# 全局态复原：天气播放器即时停 + 杀淡入淡出补间（防残留补间抬高音量）
	if AudioManager != null and AudioManager._weather_player != null:
		AudioManager.stop_weather(0.0)
		AudioManager._weather_channel.kill_tween()


func _new_case() -> void:
	_cleanup()
	_case_root = Node.new()
	_case_root.name = "CaseRoot"
	add_child(_case_root)


## 环境系统夹具：禁用自动 _process（本测不依赖时间推进，防批次帧污染全局时钟）
func _make_sys() -> Node:
	var sys: Node = ScriptEnvSystem.new()
	sys.set_process(false)
	_case_root.add_child(sys)
	return sys


## 信号收集桩：weather_changed 参数逐条入账
func _make_signal_book(sys: Node) -> Array:
	var book: Array = []
	sys.weather_changed.connect(func(w: String, i: float) -> void:
		book.append([w, i]))
	return book


# ─────────────────────────────── 用例 ────────────────────────────────

func _test_unknown_name_ignored() -> void:
	_new_case()
	var sys := _make_sys()
	var book := _make_signal_book(sys)
	sys.set_weather("snow")     # 未登记：忽略（雪/雾未进 WEATHER_TYPES 前）
	sys.set_weather("暴雨")      # 拼错同理
	_runner.assert_equal(sys.get_weather(), "clear", "未登记天气名不改变状态")
	_runner.assert_equal(sys.get_weather_intensity(), 0.0, "未登记天气名不改变强度")
	_runner.assert_equal(book.size(), 0, "未登记天气名不发射信号")


func _test_intensity_resolve() -> void:
	_new_case()
	var sys := _make_sys()
	# 档名 → 线性强度
	sys.set_weather("rain", "light")
	_runner.assert_approx(sys.get_weather_intensity(), 0.35, 0.0001, "light → 0.35")
	sys.set_weather("rain", "heavy")
	_runner.assert_approx(sys.get_weather_intensity(), 1.0, 0.0001, "heavy → 1.0")
	# 未登记档名回落 normal
	sys.set_weather("rain", "暴雨")
	_runner.assert_approx(sys.get_weather_intensity(), 0.65, 0.0001, "未登记档名回落 normal")
	# 数值直给：钳 0~1
	sys.set_weather("rain", 0.5)
	_runner.assert_approx(sys.get_weather_intensity(), 0.5, 0.0001, "数值 0.5 原样")
	sys.set_weather("rain", 2.0)
	_runner.assert_approx(sys.get_weather_intensity(), 1.0, 0.0001, "数值超界钳到 1")
	sys.set_weather("rain", -0.3)
	_runner.assert_approx(sys.get_weather_intensity(), 0.0, 0.0001, "负值钳到 0")
	# clear 强度恒 0（传入数值/档名都被归零）
	sys.set_weather("clear", 1.0)
	_runner.assert_equal(sys.get_weather(), "clear", "clear 切回晴")
	_runner.assert_equal(sys.get_weather_intensity(), 0.0, "clear 强度恒 0")


func _test_signal_emission() -> void:
	_new_case()
	var sys := _make_sys()
	var book := _make_signal_book(sys)
	sys.set_weather("rain", "normal")
	_runner.assert_equal(book.size(), 1, "天气切换发射一次")
	if book.size() == 1:
		_runner.assert_equal(String(book[0][0]), "rain", "信号载荷=天气名")
		_runner.assert_approx(float(book[0][1]), 0.65, 0.0001, "信号载荷=强度")
	# 幂等：同天气同强度不重发
	sys.set_weather("rain", "normal")
	_runner.assert_equal(book.size(), 1, "同天气同强度幂等不重发")
	# 同天气强度变化：重发（雨声/雨量跟随的依据）
	sys.set_weather("rain", "heavy")
	_runner.assert_equal(book.size(), 2, "同天气强度变化重发")
	if book.size() == 2:
		_runner.assert_approx(float(book[1][1]), 1.0, 0.0001, "强度载荷更新")
	# 切晴再切晴：第一次发、第二次幂等
	sys.set_weather("clear")
	_runner.assert_equal(book.size(), 3, "切晴发射")
	sys.set_weather("clear", "heavy")
	_runner.assert_equal(book.size(), 3, "晴态重复设置幂等（强度恒 0）")


func _test_auto_cycle() -> void:
	_new_case()
	var sys := _make_sys()
	sys.set_weather_auto(true)
	sys.set_weather("clear")
	_runner.assert_gt(sys.get_weather_hours_left(), 0.0, "晴天排了停留时长")
	# 耗尽晴天时段 → 自动落雨（强度在自动区间内）
	sys._advance_weather(sys.get_weather_hours_left() + 0.01)
	_runner.assert_equal(sys.get_weather(), "rain", "晴天时段耗尽自动转雨")
	var inten: float = sys.get_weather_intensity()
	_runner.assert_true(inten >= sys.AUTO_RAIN_MIN and inten <= sys.AUTO_RAIN_MAX,
			"自动雨强度落在轻~中重区间")
	# 耗尽雨天时段 → 自动放晴
	sys._advance_weather(sys.get_weather_hours_left() + 0.01)
	_runner.assert_equal(sys.get_weather(), "clear", "雨天时段耗尽自动转晴")
	# 关闭自动演变：计时再久也不切换
	sys.set_weather_auto(false)
	sys.set_weather("rain", "normal")
	sys._advance_weather(10000.0)
	_runner.assert_equal(sys.get_weather(), "rain", "关闭自动后由 set_weather 锁定")


func _test_audio_drive() -> void:
	_new_case()
	var sys := _make_sys()
	if AudioManager == null or AudioManager._weather_player == null:
		_runner.assert_true(true, "无 AudioManager 裸树：音频驱动跳过（状态机各断言已过）")
		return
	AudioManager.stop_weather(0.0)   # 干净起点（防前序用例残留淡出补间）
	# rain：天气循环播放器起播雨声，资产路径正确
	sys.set_weather("rain", "normal")
	_runner.assert_true(AudioManager._weather_player.playing, "rain 起播天气循环播放器")
	var path: String = AudioManager._weather_player.stream.resource_path
	_runner.assert_equal(path, sys.RAIN_AUDIO_PATH, "雨声资产 = 在役 rain_loop.wav")
	_runner.assert_true(AudioManager._weather_channel.is_fading(),
			"雨声走淡入补间（非瞬时全量）")
	# clear：淡出补间调度（2s 收尾，瞬时断言只查补间存在）
	sys.set_weather("clear")
	_runner.assert_true(AudioManager._weather_channel.is_fading(),
			"clear 调度淡出补间（转晴不戛然而止）")
	# 即时停出口仍在（测试/清理路径）
	AudioManager.stop_weather(0.0)
	_runner.assert_false(AudioManager._weather_player.playing, "stop_weather(0) 即时停")


func _test_group_registration() -> void:
	_new_case()
	var sys := _make_sys()
	_runner.assert_true(sys.is_in_group("environment_system"),
			"_ready 进 environment_system 组（HD-2D 雨层轮询发现面）")
