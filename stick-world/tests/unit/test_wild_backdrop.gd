extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：野外多层 matte 背景契约
##
## 锁死四件事（docs/技术/架构/建筑管线/HD-2D纵深分层.md §七/§8.4）：
##   1. 层表 Stage 合法、贴图存在、z 严格递减、alpha 合法、render_priority 递减；
##   2. 树线/远林/山脊/花坡的视差系数按深度递减，交互层不动（本表不含交互层）；
##   3. 每个 quad 的宽度能覆盖「地图半宽 + 该层最大视差偏移 + 最小缩放档半视宽」；
##   4. 贴图密度 24px/格、单张 128 格、quad 平铺次数 = QUAD_W / TILE_UNITS。
##
## 这些是野外视觉批的回归锚：任何层位移/尺寸/贴图路径变动都必须在这里显式更新。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Wild := preload("res://modules/hd2d/scripts/depth/hd2d_wild_backdrop.gd")
const StageModel := preload("res://modules/hd2d/scripts/depth/hd2d_stage_model.gd")
## 地图半宽（格，与 hd2d_world 的 ±123 地图边界同源；测试锁的是覆盖账本）
const MAP_HALF := 123.0
## 最小缩放档（uz=0.25）可视半宽：80 格 / 0.25 / 2 = 160 格
const MIN_ZOOM_VIEW_HALF := 160.0

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("野外: 层表自洽（Stage/贴图/z 递减/优先级）", _test_specs)
	_runner.add_test("城市: 城外层叠原野（不透明/贴图存在/墙后留原野）", _test_city_specs)
	_runner.add_test("野外: 视差系数按深度递减", _test_parallax)
	_runner.add_test("野外: quad 宽度覆盖地图+视差+最小缩放", _test_quad_cover)
	_runner.add_test("野外: 贴图密度与平铺周期", _test_tile_scale)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_specs() -> void:
	var errs: Array[String] = Wild.validate_specs()
	_runner.assert_equal(errs, [] as Array[String], "生产层表自洽: " + str(errs))
	# 五层齐全，且 Stage 覆盖 transition / back_row_1 / back_row_2 / horizon
	var by_name: Dictionary = {}
	var by_stage: Dictionary = {}
	for spec: Dictionary in Wild.LAYER_SPECS:
		by_name[str(spec["name"])] = spec
		by_stage[str(spec["stage"])] = true
	for n: String in ["Layer_transition", "Layer_back_row_1",
			"Layer_back_row_2", "WildRidgeNear", "WildRidgeFar"]:
		_runner.assert_true(by_name.has(n), "层表缺少 " + n)
	for s: String in ["transition", "back_row_1", "back_row_2", "horizon"]:
		_runner.assert_true(by_stage.has(s), "Stage 覆盖缺少 " + s)
	# render_priority 必须按近→远递减（透明队列靠它压住 AABB 排序误差）
	var prio: Array[float] = [
		float(by_name["Layer_transition"].get("priority", 0)),
		float(by_name["Layer_back_row_1"].get("priority", 0)),
		float(by_name["Layer_back_row_2"].get("priority", 0)),
		float(by_name["WildRidgeNear"].get("priority", 0)),
		float(by_name["WildRidgeFar"].get("priority", 0)),
	]
	for i in prio.size() - 1:
		_runner.assert_gt(prio[i], prio[i + 1],
				"render_priority 必须近层大于远层（%d→%d）" % [i, i + 1])


func _test_city_specs() -> void:
	# 城外层叠原野：整幅野外 matte 立在城外地面（y=0），全不透明、世界锚定、不挂视差；
	# 墙与树线之间留出草甸（层都排在 z<−20），读作"墙外有原野"而不是贴墙的树墙。
	var specs: Array = Wild.OUTSIDE_SPECS
	_runner.assert_true(specs.size() >= 3, "城外至少三层（花坡 + 树线 + 远林）")
	var seen: Array[String] = []
	var zs: Array[float] = []
	for spec: Dictionary in specs:
		var file := str(spec.get("file", ""))
		_runner.assert_true(not file.is_empty(), "城外层缺 file")
		var path := Wild.WILD_DIR + file
		_runner.assert_true(FileAccess.file_exists(path), "城外层贴图存在: " + path)
		# 同一张图可以近/远各铺一层（混交林带缩小再铺一遍补缝），但 z 必须不同（见下）
		_runner.assert_true(not seen.has("%s@%.1f" % [file, float(spec.get("z", 0.0))]),
				"城外层不重复: " + file)
		var z := float(spec.get("z", 0.0))
		_runner.assert_true(z < -20.0, file + " 必须在墙外草甸之后（z<−20），墙与树线之间留出原野")
		zs.append(z)
		# 不透明：层表不得带 alpha < 1 的半透明档（创始人：「虚无缥缈」的根因）
		_runner.assert_approx(float(spec.get("alpha", 1.0)), 1.0, 0.0001,
				file + " 必须全不透明")
		var scale := float(spec.get("scale", 1.0))
		_runner.assert_true(scale > 0.3 and scale <= 1.0, file + " scale 须缩到与城内楼群相称")
	zs.sort()
	for i in range(1, zs.size()):
		_runner.assert_true(zs[i] > zs[i - 1], "城外层 z 必须互不相同（前/后分层）")
	# 远林层 = 林带同图缩小再铺：预压灰蓝（tint 偏冷）且带 UV 错位，不与近层同相
	var far: Dictionary = {}
	for spec: Dictionary in specs:
		if str(spec["file"]) == "grove.png" and float(spec["z"]) < -30.0:
			far = spec
	_runner.assert_true(not far.is_empty(), "混交林带须有远层补缝（grove.png z<−30）")
	_runner.assert_true(float(far.get("uv_offset", 0.0)) > 0.3, "远林层须带 UV 错位")
	# 山脊横贯全宽、排在所有城外层与后墙（z=−40）之后
	_runner.assert_true(float(Wild.OUTSIDE_RIDGE["z"]) < zs[0], "山脊必须在所有城外层之后")
	_runner.assert_true(Wild.OUTSIDE_W > 200.0, "城外每侧铺宽须盖住门洞机位的最远缩放档视窗")


func _test_parallax() -> void:
	# 深度近→远：花坡(0.90) > 树线(0.70) > 远林(0.40) > 山脊(0.20)
	var factors: Array[float] = [
		StageModel.parallax_factor("transition"),
		StageModel.parallax_factor("back_row_1"),
		StageModel.parallax_factor("back_row_2"),
		StageModel.parallax_factor("horizon"),
	]
	for i in factors.size() - 1:
		_runner.assert_gt(factors[i], factors[i + 1],
				"野外围观层视差必须严格递减（%.2f→%.2f）" % [factors[i], factors[i + 1]])
	# 纯函数：相机反向移动，位移反向
	var a: float = StageModel.parallax_shift_x(50.0, "back_row_1")
	var b: float = StageModel.parallax_shift_x(-50.0, "back_row_1")
	_runner.assert_approx(a, -b, 0.0001, "parallax_shift_x 必须奇函数")
	_runner.assert_approx(a, 50.0 * (1.0 - factors[1]), 0.0001,
			"shift = cam_x × (1 − factor)")


func _test_quad_cover() -> void:
	var half: float = Wild.QUAD_W * 0.5
	for spec: Dictionary in Wild.LAYER_SPECS:
		var stage := str(spec["stage"])
		var factor: float = StageModel.parallax_factor(stage)
		var max_shift: float = MAP_HALF * (1.0 - factor)
		var reach: float = half + absf(max_shift)
		_runner.assert_true(reach >= MAP_HALF + MIN_ZOOM_VIEW_HALF,
				"%s quad 覆盖不足：half+shift=%.1f < 地图半宽+视半宽=%.1f"
				% [spec["name"], reach, MAP_HALF + MIN_ZOOM_VIEW_HALF])


func _test_tile_scale() -> void:
	_runner.assert_approx(Wild.TEX_PX_PER_UNIT, 24.0, 0.0001,
			"贴图密度必须是 24px/格")
	_runner.assert_approx(Wild.TILE_UNITS, 128.0, 0.0001,
			"3072px / 24 = 128 格一张")
	var repeat: float = Wild.QUAD_W / Wild.TILE_UNITS
	_runner.assert_true(repeat >= 1.0, "quad 至少要铺满一张")
	# 每张层贴图宽度都应是 3072（绘制管线输出规格）
	for spec: Dictionary in Wild.LAYER_SPECS:
		var path: String = Wild.WILD_DIR + str(spec["file"])
		_runner.assert_true(FileAccess.file_exists(path), "缺贴图源文件: " + path)
		var img := Image.new()
		var err := img.load(path)
		_runner.assert_equal(err, OK, "读不出贴图: " + path)
		if err == OK:
			_runner.assert_equal(img.get_width(), 3072, "贴图宽应为 3072: " + path)
			_runner.assert_true(img.get_height() > 0, "贴图高非法: " + path)
