extends Node
## 单元测试：风格化地表的坐标口径（WorldStyle 的 L2 世界原点 / 轴序 / 越界窗口）。
## 与 test_map_style_base.gd 同一条线的另一半：那边管底面层的网格与重烘，这边管"裁的是不是对的地方"。
##
## 覆盖：
##   · 坐标轴序（轴序写反时底图画到对角镜像的位置，而原点表自身看不出错）——元数据的原点
##     直接对着运行时装载器校验：L2「原点 + 归一化后的城 pos = 世界 anchor」逐地区 ≥ 九成；
##     L1 出生包「world_origin + 城 position = 世界 anchor」同款印证 anchor 的轴序；
##   · 越界窗口：地区 context 窗口可越出世界域（region_004 东缘 / region_009 北缘），
##     两轴切分首尾相接铺满窗口，CPU 裁图与不越界裁片在世界内逐像素一致、世界外为外圈色。

signal test_done(code: int)

const TestRunner := preload("res://tests/core/test_runner.gd")
const L1WorldData := preload("res://modules/world_map/data/l1_world_data.gd")
const L2WorldData := preload("res://modules/world_map/data/l2_world_data.gd")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")
const WorldStyle := preload("res://modules/world_map/scripts/style/world_style.gd")

const SM_BASE := "res://config/strategic_map"

var _runner: TestRunner
var _data: L3WorldData


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("map_style: L2 原点对运行时装载器成立（原点 + 城 pos = 世界 anchor）", _test_l2_origin_vs_runtime)
	_runner.add_test("map_style: L1 出生包 world_origin + 城 position = 世界 anchor", _test_l1_origin)
	_runner.add_test("map_style: 越界窗口切分与裁图（世界内一致 / 世界外边缘色）",
			_test_out_of_world_window, true)
	await _runner.run_async()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _load() -> bool:
	if _data == null:
		_data = L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	return _data != null and not _data.city_tiles.is_empty()


## 城块 label → 世界坐标 anchor。l3_city.json 的 anchor 是世界 **[x, y]**——与同文件城块多边形
## 的 [y, x] 相反。轴序不靠本函数自证：_test_l1_origin 用运行时既有的约定
## （world_origin 与 context 同序，见 map_renderer_neighbors.gd）独立印证。
func _world_anchors() -> Dictionary:
	var out := {}
	for t in _data.city_tiles:
		var a: Variant = (t as Dictionary).get("anchor")
		if a is Array and (a as Array).size() >= 2:
			out[int((t as Dictionary).get("label", 0))] = Vector2(float(a[0]), float(a[1]))
	return out


func _city_num(settlement_id: String) -> int:
	return int(settlement_id.rsplit("_", true, 1)[1])


## L2：各地区 ≥ 九成的城满足「元数据原点 + 运行时归一化的 pos = 世界 anchor」。
## pos 的归一化走 L2WorldData 自己的装载器（json [y, x] → Vector2(x, y)），本测试不另写一遍轴序。
func _test_l2_origin_vs_runtime() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据（城块 anchor）装载")
	if not loaded:
		return
	var anchor := _world_anchors()
	var checked := 0
	var worst := 1.0
	var worst_id := ""
	for label in range(1, 14):
		var rid := "region_%03d" % label
		var dir := SM_BASE + "/l2_packs/" + rid
		var doc: Dictionary = L2WorldData._read_data_dict(dir + "/l2_world.json")
		var cities: Array = L2WorldData._cities_from(doc.get("cities", []))
		if cities.is_empty():
			continue
		checked += 1
		var origin := WorldStyle.l2_world_origin(rid)
		var hit := 0
		for c in cities:
			var num := _city_num(str((c as Dictionary).get("id", "")))
			if anchor.has(num) and (origin + ((c as Dictionary).get("pos") as Vector2)).distance_to(anchor[num]) <= 1.0:
				hit += 1
		var ratio := float(hit) / float(cities.size())
		if ratio < worst:
			worst = ratio
			worst_id = rid
	_runner.assert_equal(checked, 13, "13 个地区的 L2 数据都可装载")
	_runner.assert_true(worst >= 0.9,
			"各地区 ≥ 九成的城：原点 + 城 pos = 世界 anchor（最差 %s = %.2f；轴序转置时非对角地区会跌到 0）"
			% [worst_id, worst])


## L1 出生包：world_origin（与 context 同序，既有运行时约定）+ 城 position = 世界 anchor——
## 印证 anchor 的 [x, y] 轴序，也钉死 L1 底图窗口 Rect2(world_origin, context_size) 的口径。
func _test_l1_origin() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据（城块 anchor）装载")
	if not loaded:
		return
	var data := L1WorldData.load_from(SM_BASE + "/l1_world.json", SM_BASE)
	_runner.assert_true(data != null, "L1 出生包装载")
	if data == null:
		return
	var anchor := _world_anchors()
	var total := 0
	var hit := 0
	for tile in data.tiles:
		if tile.settlement == null:
			continue
		var num := _city_num(tile.settlement.settlement_id)
		if not anchor.has(num):
			continue
		total += 1
		if (Vector2(data.world_origin) + tile.settlement.position).distance_to(anchor[num]) <= 1.0:
			hit += 1
	_runner.assert_gt(float(total), 0.0, "出生包里有可对上城块 anchor 的城")
	_runner.assert_equal(hit, total, "出生包全部城：world_origin + position = anchor")


## 越界窗口：一维切分首尾相接覆盖整窗；CPU 裁图在世界内与不越界裁片一致、世界外为边缘色实填。
## 裁图用例需底图就绪（headless 下线程加载同样可用）；拉不到就绪记为失败而非静默跳过——
## 越界窗是 L2 地区包的实际形态，不能无人看守。
func _test_out_of_world_window() -> void:
	var ws := WorldStyle.world_size()
	var cases := [
		[100.0, 200.0, [Vector2(100, 200)]],
		[-50.0, 200.0, [Vector2(-50, 0), Vector2(0, 200)]],
		[8000.0, ws + 300.0, [Vector2(8000, ws), Vector2(ws, ws + 300)]],
		[-50.0, -10.0, [Vector2(-50, -10)]],
		[ws + 100.0, ws + 500.0, [Vector2(ws + 100, ws + 500)]],
	]
	for c in cases:
		var bands: Array = WorldStyle._bands(c[0], c[1], ws)
		_runner.assert_equal(bands, c[2], "切分 [%d, %d]" % [c[0], c[1]])
	# CPU 侧切分（窗口内起点, 长度, 贴图内起点, 贴图内长度）：各段首尾相接铺满窗口，越出段取最外 1 纹素
	var span_cases := [
		[10, 20, [Vector4i(0, 10, 10, 10)]],
		[-5, 20, [Vector4i(0, 5, 0, 1), Vector4i(5, 20, 0, 20)]],
		[90, 130, [Vector4i(0, 10, 90, 10), Vector4i(10, 30, 99, 1)]],
		[-5, -1, [Vector4i(0, 4, 0, 1)]],
		[150, 160, [Vector4i(0, 10, 99, 1)]],
	]
	for c in span_cases:
		var spans: Array = WorldStyle._spans(c[0], c[1], 100)
		_runner.assert_equal(spans, c[2], "CPU 切分 [%d, %d)" % [c[0], c[1]])
		var covered := 0
		for s: Vector4i in spans:
			covered += s.y
		_runner.assert_equal(covered, c[1] - c[0], "CPU 切分 [%d, %d) 铺满窗口" % [c[0], c[1]])
	var ready := await _style_terminal()
	_runner.assert_true(ready, "风格化底图就绪（状态 %d）" % WorldStyle.state())
	if not ready:
		return
	var edge := Vector2i(918, 918)
	var across := WorldStyle.context_image(Rect2i(Vector2i(8000, 8000), edge), edge)
	_runner.assert_true(across != null and across.get_size() == edge, "越界窗裁图尺寸 = 目标尺寸")
	if across == null:
		return
	var inner := WorldStyle.context_image(Rect2i(Vector2i(8000, 8000), Vector2i(192, 192)), Vector2i(192, 192))
	_runner.assert_true(inner != null, "不越界裁片")
	if inner == null:
		return
	var worst := 0.0
	for p in [Vector2i(4, 4), Vector2i(96, 40), Vector2i(187, 187)]:
		worst = maxf(worst, _color_gap(across.get_pixel(p.x, p.y), inner.get_pixel(p.x, p.y)))
	_runner.assert_true(worst <= 0.02, "越界窗的世界内部分与不越界裁片一致（最大色差 %.3f）" % worst)
	var filled := across.get_pixel(917, 917)
	_runner.assert_true(filled.a >= 0.99, "世界外部分实填（不透明）")
	var tex := WorldStyle.base_texture()
	_runner.assert_equal(tex.get_width(),
			roundi(WorldStyle.world_size() * WorldStyle.texel_per_world()) + 2 * WorldStyle.margin(),
			"贴图边长 = 世界域纹素数 + 两侧外圈")
	var img: Image = WorldStyle._base_img
	_runner.assert_true(_color_gap(filled, img.get_pixel(img.get_width() - 1, img.get_height() - 1)) <= 0.01,
			"世界外填的是底图外圈色")


## 两色的最大单通道差（Color 无 distance_to）
func _color_gap(a: Color, b: Color) -> float:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b))


## 把 WorldStyle 拉到终态（就绪 / 失败），返回是否就绪
func _style_terminal() -> bool:
	WorldStyle.ensure()
	for i in 240:
		WorldStyle.poll()
		if WorldStyle.state() == WorldStyle.State.READY or WorldStyle.state() == WorldStyle.State.FAILED:
			break
		await get_tree().process_frame
	return WorldStyle.is_ready()
