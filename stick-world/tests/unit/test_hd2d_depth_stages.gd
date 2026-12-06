extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 纵深分层契约（P0/P1）
##
## 1. Stage 表自洽：七档齐全、深度序 z 严格递减、band 首尾相接、锚点在 band 内
## 2. 尺度/大气/LOD 单调：背景三层尺度严格递减、atmos_mix 非递减、LOD 非递减、
##    过渡带尺度落 0.90~0.95
## 3. 背景层 z 与 Stage 锚点同源：back_row_z(i) == 对应 Stage anchor，层数固定 3
## 4. 校验器能拦住坏表（坏表逐项改一处，validate_table 必须报错）
## 5. 大气剖面行为等价锁：昼/夜数值与旧 hd2d_light_rig 字面量逐项相同，
##    “缺键=不写”的跨档语义（夜档不重置雾密度/补光色/Environment 辉光）成立
##
## 这些用例是 P2/P3 改纵深行为前的回归锚：Stage 表或大气剖面的任何数值变动
## 都必须在这里显式更新，不允许静默漂移。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const StageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
const Atmosphere := preload("res://modules/hd2d/scripts/depth/hd2d_atmosphere.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("纵深: Stage 表自洽（深度序/band/锚点）", _test_stage_table)
	_runner.add_test("纵深: 背景层 z 与 Stage 锚点同源", _test_back_row_z)
	_runner.add_test("纵深: 尺度/大气/LOD 单调与过渡带档", _test_monotonic)
	_runner.add_test("纵深: 视差系数契约（默认 1.0 / 非匀速 / 纯函数）", _test_parallax)
	_runner.add_test("纵深: 坏表被校验器拦住", _test_bad_tables)
	_runner.add_test("大气: 昼剖面与旧实现逐项等价", _test_day_profile)
	_runner.add_test("大气: 夜剖面与旧实现逐项等价（缺键=不写）", _test_night_profile)
	_runner.add_test("大气: 基础环境/背景染色/DOF 常量", _test_base_env)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_stage_table() -> void:
	_runner.assert_equal(StageModel.STAGES.size(), 7, "Stage 词汇七档")
	_runner.assert_equal(StageModel.DEPTH_ORDER.size(), 7, "深度序七档")
	var errs: Array[String] = StageModel.validate()
	_runner.assert_equal(errs, [] as Array[String], "生产 Stage 表自洽: " + str(errs))
	# 深度序逐个 anchor 严格递减 + band 首尾相接
	for i in StageModel.DEPTH_ORDER.size() - 1:
		var a: String = StageModel.DEPTH_ORDER[i]
		var b: String = StageModel.DEPTH_ORDER[i + 1]
		_runner.assert_gt(StageModel.anchor_z(a), StageModel.anchor_z(b),
				"%s 应比 %s 近（z 更大）" % [a, b])
		var ba: Vector2 = StageModel.band(a)
		var bb: Vector2 = StageModel.band(b)
		_runner.assert_approx(ba.y, bb.x, 0.0001, "%s→%s band 应相接" % [a, b])
		_runner.assert_true(ba.x >= ba.y, "%s band 近端应 ≥ 远端" % a)
	# 锚点落在自己的 band 内
	for s: String in StageModel.STAGES:
		var band: Vector2 = StageModel.band(s)
		var az: float = StageModel.anchor_z(s)
		_runner.assert_true(az <= band.x + 0.0001 and az >= band.y - 0.0001,
				"%s anchor_z 应落在 band 内" % s)
	# 词汇顺序与深度序是两个口径：transition 在词汇里排第 3，在深度序里排第 4
	_runner.assert_equal(StageModel.STAGES.find("transition"), 2,
			"词汇顺序保持设计口径（foreground/walk/transition/...）")
	_runner.assert_equal(StageModel.DEPTH_ORDER.find("transition"), 3,
			"深度序里 transition 在前排之后（本作几何事实）")


func _test_back_row_z() -> void:
	_runner.assert_equal(StageModel.BG_LAYERS, 3, "现行三层背景")
	_runner.assert_approx(StageModel.back_row_z(0), -6.73, 0.0001, "bg1 = SKYLINE_Z")
	_runner.assert_approx(StageModel.back_row_z(1), -10.23, 0.0001, "bg2 = bg1 − 3.5")
	_runner.assert_approx(StageModel.back_row_z(2), -13.73, 0.0001, "bg3 = bg1 − 7.0")
	var names: Array[String] = ["back_row_1", "back_row_2", "horizon"]
	for li in 3:
		_runner.assert_equal(StageModel.back_row_stage(li), names[li],
				"bg%d 对应 Stage" % [li + 1])
		_runner.assert_approx(StageModel.back_row_z(li),
				StageModel.anchor_z(names[li]), 0.0001,
				"bg%d z 必须等于 Stage 锚点" % [li + 1])


func _test_monotonic() -> void:
	var bg_scales: Array[float] = [
		StageModel.scale("back_row_1"), StageModel.scale("back_row_2"),
		StageModel.scale("horizon"),
	]
	_runner.assert_gt(bg_scales[0], bg_scales[1], "bg1 尺度 > bg2")
	_runner.assert_gt(bg_scales[1], bg_scales[2], "bg2 尺度 > horizon")
	_runner.assert_approx(bg_scales[0], 0.94, 0.0001, "bg1 档 0.94")
	_runner.assert_approx(bg_scales[1], 0.86, 0.0001, "bg2 档 0.86")
	_runner.assert_approx(bg_scales[2], 0.78, 0.0001, "horizon 档 0.78")
	var ts: float = StageModel.scale("transition")
	_runner.assert_true(ts >= StageModel.TRANSITION_SCALE_MIN
			and ts <= StageModel.TRANSITION_SCALE_MAX,
			"过渡带尺度落 0.90~0.95（实际 %.2f）" % ts)
	_runner.assert_true(not is_equal_approx(ts, StageModel.scale("front_row")),
			"过渡带必须与前排不同尺度")
	# atmos_mix / LOD 按深度序非递减
	for i in StageModel.DEPTH_ORDER.size() - 1:
		var a: String = StageModel.DEPTH_ORDER[i]
		var b: String = StageModel.DEPTH_ORDER[i + 1]
		_runner.assert_true(StageModel.atmos_mix(a) <= StageModel.atmos_mix(b) + 0.0001,
				"%s→%s atmos_mix 非递减" % [a, b])
		_runner.assert_true(StageModel.lod(a) <= StageModel.lod(b),
				"%s→%s LOD 非递减" % [a, b])
	# 材质空气透视只允许背景两层 + horizon；前排/行走/过渡带为零
	for s: String in ["foreground", "walk", "front_row", "transition"]:
		_runner.assert_approx(StageModel.atmos_mix(s), 0.0, 0.0001,
				"%s 零材质空气透视" % s)
		_runner.assert_false(StageModel.fog_allowed(s), "%s 不允许雾" % s)
	_runner.assert_true(StageModel.fog_allowed("horizon"), "只有 horizon 允许微雾")
	_runner.assert_true(StageModel.HORIZON_FOG_DENSITY_MAX <= 0.18
			and StageModel.HORIZON_FOG_DENSITY_MAX > 0.0, "horizon 微雾密度有界")
	# LOD 档映射
	_runner.assert_equal(StageModel.lod_name("front_row"), "L0", "前排 L0")
	_runner.assert_equal(StageModel.lod_name("back_row_1"), "L1", "bg1 L1")
	_runner.assert_equal(StageModel.lod_name("back_row_2"), "L2", "bg2 L2")
	_runner.assert_equal(StageModel.lod_name("horizon"), "L3", "horizon L3")


func _test_parallax() -> void:
	# 每档都有 parallax 且落在契约区间；交互层与世界同步
	for s: String in StageModel.STAGES:
		var p: float = StageModel.parallax_factor(s)
		_runner.assert_true(p >= StageModel.PARALLAX_MIN and p <= StageModel.PARALLAX_MAX,
				"%s parallax 落 [%.2f, %.2f]（实际 %.2f）" % [
					s, StageModel.PARALLAX_MIN, StageModel.PARALLAX_MAX, p])
	for s: String in ["walk", "front_row"]:
		_runner.assert_approx(StageModel.parallax_factor(s), 1.0, 0.0001,
				"%s 是交互层，视差必须 1.0" % s)
	_runner.assert_gt(StageModel.parallax_factor("foreground"),
			StageModel.parallax_factor("walk"), "近景前景比行走层快")
	# 默认层：factor 1.0 等于当前行为（零偏移）
	_runner.assert_approx(StageModel.parallax_shift_x(37.5, "walk"), 0.0, 0.0001,
			"walk 在任意相机 x 下零偏移（默认行为不变）")
	_runner.assert_approx(StageModel.parallax_shift_x(-37.5, "front_row"), 0.0, 0.0001,
			"front_row 零偏移")
	# 纯函数：shift = cam_x × (1 − factor)
	_runner.assert_approx(StageModel.parallax_shift_x(20.0, "back_row_1"),
			20.0 * (1.0 - StageModel.parallax_factor("back_row_1")), 0.0001,
			"shift 公式 = cam_x × (1 − factor)")
	# 非匀速：同一相机位移下，越远层偏移越大（近层动得多、远层动得少）
	var cam := 30.0
	var near_shift: float = StageModel.parallax_shift_x(cam, "transition")
	var mid_shift: float = StageModel.parallax_shift_x(cam, "back_row_1")
	var far_shift: float = StageModel.parallax_shift_x(cam, "back_row_2")
	var ridge_shift: float = StageModel.parallax_shift_x(cam, "horizon")
	_runner.assert_gt(mid_shift, near_shift, "bg1 比过渡带偏移大（滚得慢）")
	_runner.assert_gt(far_shift, mid_shift, "bg2 比 bg1 偏移大")
	_runner.assert_gt(ridge_shift, far_shift, "horizon 偏移最大（滚得最慢）")
	# 单调性：cam_x 线性放大时偏移线性放大；反向相机 x 偏移反向
	_runner.assert_approx(StageModel.parallax_shift_x(60.0, "horizon"),
			2.0 * StageModel.parallax_shift_x(30.0, "horizon"), 0.0001,
			"horizon 偏移随相机 x 线性")
	_runner.assert_approx(StageModel.parallax_shift_x(-30.0, "horizon"),
			-StageModel.parallax_shift_x(30.0, "horizon"), 0.0001,
			"相机反向移动 → 偏移反向")
	# 屏幕速度 = factor：远层在屏幕上移动更少（等价判据）
	for s: String in ["back_row_1", "back_row_2", "horizon"]:
		_runner.assert_lt(StageModel.parallax_factor(s), 1.0,
				"%s 必须慢于相机" % s)
	# 未来失效：cam_x=0 时任何层都无偏移
	for s: String in StageModel.STAGES:
		_runner.assert_approx(StageModel.parallax_shift_x(0.0, s), 0.0, 0.0001,
				"%s 在街心零偏移" % s)


func _test_bad_tables() -> void:
	var base: Dictionary = StageModel.DEFS.duplicate(true)
	_runner.assert_equal(StageModel.validate_table(base), [] as Array[String],
			"复制表原样应通过")
	# 背景尺度递增破序
	var bad1: Dictionary = StageModel.DEFS.duplicate(true)
	bad1["back_row_2"]["scale"] = 0.95
	_runner.assert_true(not StageModel.validate_table(bad1).is_empty(),
			"背景尺度不递减必须报错")
	# 非 horizon 开雾
	var bad2: Dictionary = StageModel.DEFS.duplicate(true)
	bad2["walk"]["fog"] = true
	_runner.assert_true(not StageModel.validate_table(bad2).is_empty(),
			"walk 开雾必须报错")
	# 过渡带尺度越界
	var bad3: Dictionary = StageModel.DEFS.duplicate(true)
	bad3["transition"]["scale"] = 0.80
	_runner.assert_true(not StageModel.validate_table(bad3).is_empty(),
			"过渡带尺度越界必须报错")
	# band 反向
	var bad4: Dictionary = StageModel.DEFS.duplicate(true)
	bad4["horizon"]["band"] = Vector2(-12.0, -11.0)
	_runner.assert_true(not StageModel.validate_table(bad4).is_empty(),
			"band 近端 < 远端必须报错")
	# 锚点跑出 band
	var bad5: Dictionary = StageModel.DEFS.duplicate(true)
	bad5["front_row"]["anchor_z"] = 9.0
	_runner.assert_true(not StageModel.validate_table(bad5).is_empty(),
			"锚点跑出 band 必须报错")
	# 视差越界（负值）
	var bad6: Dictionary = StageModel.DEFS.duplicate(true)
	bad6["horizon"]["parallax"] = -0.1
	_runner.assert_true(not StageModel.validate_table(bad6).is_empty(),
			"视差为负必须报错")
	# 交互层偏离 1.0
	var bad7: Dictionary = StageModel.DEFS.duplicate(true)
	bad7["walk"]["parallax"] = 0.8
	_runner.assert_true(not StageModel.validate_table(bad7).is_empty(),
			"walk 视差 != 1.0 必须报错")
	# 背景视差递增破序
	var bad8: Dictionary = StageModel.DEFS.duplicate(true)
	bad8["back_row_2"]["parallax"] = 0.95
	_runner.assert_true(not StageModel.validate_table(bad8).is_empty(),
			"背景视差不递减必须报错")
	# 近景前景未快于行走层
	var bad9: Dictionary = StageModel.DEFS.duplicate(true)
	bad9["foreground"]["parallax"] = 1.0
	_runner.assert_true(not StageModel.validate_table(bad9).is_empty(),
			"foreground 未快于 walk 必须报错")


func _test_day_profile() -> void:
	var p: Dictionary = Atmosphere.profile("day")
	_runner.assert_equal(p["sky"], Atmosphere.DAY_SKY, "昼天幕色")
	_runner.assert_equal(p["ambient_color"], Color(0.64, 0.71, 0.86), "昼环境色")
	_runner.assert_approx(float(p["ambient_energy"]), 0.58, 0.0001, "昼环境能量")
	var fog: Dictionary = p["fog"]
	_runner.assert_false(bool(fog["enabled"]), "昼去雾")
	_runner.assert_approx(float(fog["density"]), 0.06, 0.0001, "昼雾密度")
	_runner.assert_equal(fog["light_color"], Color(0.84, 0.89, 0.96), "昼雾色")
	_runner.assert_approx(float(fog["depth_begin"]), 55.0, 0.0001, "昼雾起")
	_runner.assert_approx(float(fog["depth_end"]), 160.0, 0.0001, "昼雾止")
	var sun: Dictionary = p["sun"]
	_runner.assert_equal(sun["color"], Color(1.0, 0.95, 0.83), "昼主光色")
	_runner.assert_approx(float(sun["energy"]), 1.10, 0.0001, "昼主光能量")
	var fill: Dictionary = p["fill"]
	_runner.assert_equal(fill["color"], Color(0.70, 0.80, 1.0), "昼补光色")
	_runner.assert_approx(float(fill["energy"]), 0.12, 0.0001, "昼补光能量")
	_runner.assert_approx(float(p["glow"]), 0.0, 0.0001, "昼卡辉光 0")
	_runner.assert_approx(float(p["lamp"]), 0.0, 0.0001, "昼街灯 0")
	_runner.assert_approx(float(p["night_mix"]), 0.0, 0.0001, "昼 night_mix 0")
	_runner.assert_approx(float(p["night_comp"]), 0.0, 0.0001, "昼 night_comp 0")
	_runner.assert_false(p.has("glow_intensity"), "昼档不写 Environment 辉光强度（旧实现不重置）")
	_runner.assert_false(p.has("glow_bloom"), "昼档不写 Environment 辉光 bloom")
	var post: Dictionary = p["post"]
	_runner.assert_approx(float(post["exposure"]), 1.14, 0.0001, "昼曝光")
	_runner.assert_approx(float(post["saturation"]), 1.18, 0.0001, "昼饱和")
	_runner.assert_equal(post["lift"], Color(0.024, 0.022, 0.024), "昼 lift")


func _test_night_profile() -> void:
	var p: Dictionary = Atmosphere.profile("night")
	_runner.assert_equal(p["sky"], Atmosphere.NIGHT_SKY, "夜天幕色")
	_runner.assert_equal(p["ambient_color"], Color(0.60, 0.68, 0.90), "夜环境色")
	_runner.assert_approx(float(p["ambient_energy"]), 0.42, 0.0001, "夜环境能量")
	var fog: Dictionary = p["fog"]
	_runner.assert_false(bool(fog["enabled"]), "夜去雾")
	_runner.assert_false(fog.has("density"), "夜档不重置雾密度（旧实现不写）")
	_runner.assert_false(fog.has("light_color"), "夜档不重置雾色")
	_runner.assert_false(fog.has("depth_begin"), "夜档不重置雾起")
	_runner.assert_false(fog.has("depth_end"), "夜档不重置雾止")
	_runner.assert_approx(float(p["glow_intensity"]), 0.9, 0.0001, "夜 Environment 辉光强度")
	_runner.assert_approx(float(p["glow_bloom"]), 0.08, 0.0001, "夜 bloom")
	var sun: Dictionary = p["sun"]
	_runner.assert_equal(sun["color"], Color(0.62, 0.72, 1.0), "夜主光色")
	_runner.assert_approx(float(sun["energy"]), 0.15, 0.0001, "夜主光能量")
	var fill: Dictionary = p["fill"]
	_runner.assert_false(fill.has("color"), "夜档不重置补光色")
	_runner.assert_false(fill.has("rotation"), "夜档不重置补光方向")
	_runner.assert_approx(float(fill["energy"]), 0.03, 0.0001, "夜补光能量")
	_runner.assert_approx(float(p["glow"]), 0.7, 0.0001, "夜卡辉光")
	_runner.assert_approx(float(p["lamp"]), 1.3, 0.0001, "夜街灯")
	_runner.assert_approx(float(p["night_mix"]), 1.0, 0.0001, "夜 night_mix")
	_runner.assert_approx(float(p["night_comp"]), 0.6, 0.0001, "夜 night_comp")
	var post: Dictionary = p["post"]
	_runner.assert_approx(float(post["vig_strength"]), 0.50, 0.0001, "夜暗角")
	_runner.assert_approx(float(post["exposure"]), 1.08, 0.0001, "夜曝光")
	_runner.assert_approx(float(post["saturation"]), 1.02, 0.0001, "夜饱和")
	_runner.assert_equal(post["lift"], Color(0.008, 0.010, 0.022), "夜 lift")
	# 未知档回落到昼（旧 match 默认分支）
	var unknown: Dictionary = Atmosphere.profile("dusk")
	_runner.assert_equal(unknown["sky"], Atmosphere.DAY_SKY, "未接线时段回落昼档")


func _test_base_env() -> void:
	_runner.assert_equal(Atmosphere.BASE_ENV["background_color"], Atmosphere.DAY_SKY,
			"建世界底色 = 昼天幕色")
	_runner.assert_approx(float(Atmosphere.BASE_ENV["fog_density"]), 0.72, 0.0001,
			"建世界深雾密度")
	_runner.assert_true(bool(Atmosphere.BASE_ENV["fog_enabled"]), "建世界初值开雾")
	_runner.assert_approx(float(Atmosphere.BASE_ENV["glow_intensity"]), 0.85, 0.0001,
			"建世界辉光强度")
	_runner.assert_equal(Atmosphere.BG_TINTS.size(), 3, "背景距离染色三层")
	_runner.assert_equal(Atmosphere.BG_TINTS[0], Color(0.80, 0.84, 0.93), "bg1 tint")
	_runner.assert_equal(Atmosphere.BG_TINTS[1], Color(0.85, 0.885, 0.945), "bg2 tint")
	_runner.assert_equal(Atmosphere.BG_TINTS[2], Color(0.90, 0.925, 0.96), "bg3 tint")
	_runner.assert_approx(Atmosphere.BG_GLOW_RATIO, 0.45, 0.0001, "后景窗光倍率")
	_runner.assert_equal(Atmosphere.CARD_GLOW_TINT, Color(1.0, 0.90, 0.78), "窗光染色")
	_runner.assert_false(Atmosphere.DOF_NEAR_ENABLED, "近焦 DOF 关")
	_runner.assert_approx(Atmosphere.DOF_NEAR_DISTANCE, 24.0, 0.0001, "DOF 近距")
	_runner.assert_approx(Atmosphere.DOF_NEAR_TRANSITION, 10.0, 0.0001, "DOF 近过渡")
	_runner.assert_approx(Atmosphere.DOF_FAR_TRANSITION, 20.0, 0.0001, "DOF 远过渡")
	# 0.12：后墙（z=−40）落在满档模糊带——远景读得出模糊，砌石与垛口还认得出来
	# （0.20 糊成雾带、0.08 远景几乎实焦；见 HD-2D街景系统 §6.5）
	_runner.assert_approx(Atmosphere.DOF_BLUR_AMOUNT, 0.12, 0.0001, "DOF 模糊量")
