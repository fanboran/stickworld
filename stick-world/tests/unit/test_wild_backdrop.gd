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
const Walls := preload("res://modules/hd2d/scripts/walls/hd2d_walls.gd")
const Outskirts := preload("res://modules/hd2d/scripts/placer/hd2d_outskirts.gd")
const FarCards := preload("res://modules/hd2d/scripts/cards/hd2d_far_cards.gd")
## 地图半宽（格，与 hd2d_world 的 ±123 地图边界同源；测试锁的是覆盖账本）
const MAP_HALF := 123.0
## 最小缩放档（uz=0.25）可视半宽：80 格 / 0.25 / 2 = 160 格
const MIN_ZOOM_VIEW_HALF := 160.0

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("野外: 层表自洽（Stage/贴图/z 递减/优先级）", _test_specs)
	_runner.add_test("城市: 城外远景（山脊在后墙之后 / 城郊卡齐 / 大气单调）", _test_city_specs)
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
	# 城外的树与城墙是 Blender 3D 建模烘出来的卡（创始人 2026-12-05：不要纸片），
	# 远景 matte 只剩山脊一层。锁四件事：
	#   ① 山脊贴图在、全不透明、排在后墙与墙后远林之后；
	#   ② 墙段卡 / 树卡在道具库里，且日版 / 辉光 / 夜版三张贴图齐（随包镜像）；
	#   ③ 墙后远林带整段落在后墙之后，城市地面铺到远林之后；
	#   ④ 大气透视随深度单调增强、近端为 0、后墙深度有可读的强度。
	var ridge: Dictionary = Wild.OUTSIDE_RIDGE
	var path := Wild.WILD_DIR + str(ridge.get("file", ""))
	_runner.assert_true(FileAccess.file_exists(path), "城外山脊贴图存在: " + path)
	_runner.assert_approx(float(ridge.get("alpha", 1.0)), 1.0, 0.0001, "山脊必须全不透明")
	var back_z: float = float(Walls.BACK_WALL_Z)
	var grove_far := 0.0
	var grove_near := -999.0
	for row: Dictionary in Outskirts.FAR_GROVE_ROWS:
		var rz := float(row["z"])
		grove_far = minf(grove_far, rz)
		grove_near = maxf(grove_near, rz)
	_runner.assert_true(grove_near < back_z - 1.0, "墙后远林整段在后墙之后")
	_runner.assert_true(float(ridge["z"]) < grove_far - 1.0, "山脊必须在后墙与远林之后")
	_runner.assert_true(float(Walls.GROUND_FAR_Z) <= float(ridge["z"]), "城市地面要铺过山脊脚")
	var far_cards: RefCounted = FarCards.new()
	_runner.assert_approx(float(far_cards.haze_at(0.0)), 0.0, 0.0001, "近端零大气")
	_runner.assert_true(float(far_cards.haze_at(back_z)) > 0.10, "后墙深度必须有可读的大气透视")
	var last := -1.0
	var mono := true
	for z_v: float in [20.0, 0.0, -10.0, -20.0, -30.0, -40.0, -50.0, -57.0]:
		var h := float(far_cards.haze_at(z_v))
		if h < last - 0.0001:
			mono = false
		last = h
	_runner.assert_true(mono, "大气透视随深度单调增强")
	# 城郊卡：墙段四种 + 孤树表与远林配比里点到的每一张
	var names: Array[String] = ["wall_back_a", "wall_back_b", "wall_side_l", "wall_side_r"]
	for t: Dictionary in Outskirts.TREES:
		names.append(str(t["card"]))
	for e: Array in Outskirts.GROVE_MIX:
		names.append(str(e[0]) + "_s0")
		names.append(str(e[0]) + "_s1")
	var by: Dictionary = {}
	for c: Variant in Hd2dAPI.load_meta("proto_hd2d/props.json"):
		if c is Dictionary:
			by[str(c.get("card", ""))] = c
	var dir := "res://modules/hd2d/assets/tex/proto_hd2d/props/"
	for n in names:
		_runner.assert_true(by.has(n), "道具库缺城郊卡: " + n)
		for suffix: String in ["", "_glow", "_night"]:
			_runner.assert_true(FileAccess.file_exists(dir + n + suffix + ".png"),
					"城郊卡贴图缺: " + n + suffix)
	for n: String in ["wall_back_a", "wall_back_b", "wall_side_l", "wall_side_r"]:
		var r: Variant = by.get(n, {}).get("reach")
		_runner.assert_true(r is Array and (r as Array).size() == 2
				and float(r[1]) > float(r[0]), "墙段卡须带卡底接地前伸 reach: " + n)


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
