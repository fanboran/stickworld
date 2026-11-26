extends Node
## 单元测试：王国视觉识别表与 L3 王国标注层（MapStyleKingdoms）。
##
## 覆盖：
##   · 表完整：十大王国齐备、id 唯一、每行有国名 / 主辅色（可解析的十六进制）/ 旗形 / 徽记；
##     墨色在表里；表自身标注「提案/待定」（王国与国名是提案稿，配色与徽记同属提案）；
##   · 王国 ↔ 地块：13 个地块各有且仅有一个归属王国、互不重叠；无领地的行会有派生锚点；
##   · 政权归属：全部政权按都城所在地块都能归到王国，每家都有政权；
##   · 旗帜图集：资源在位，尺寸 = 格 × 列数 × 行数；各格铺满图集且互不重叠。

signal test_done(code: int)

const TestRunner := preload("res://tests/core/test_runner.gd")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")
const Kingdoms := preload("res://modules/world_map/scripts/style/map_style_kingdoms.gd")

const SM_BASE := "res://config/strategic_map"
const REGION_COUNT := 13


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("kingdoms: 表完整（十家 / 字段 / 色值 / 提案标注）", _test_table)
	_runner.add_test("kingdoms: 王国 ↔ 地块一一归属，无领地行会有锚点", _test_regions)
	_runner.add_test("kingdoms: 全部政权按都城地块归属王国", _test_states)
	_runner.add_test("kingdoms: 旗帜图集尺寸与分格", _test_atlas)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_table() -> void:
	var t: Dictionary = Kingdoms.table()
	_runner.assert_true(not t.is_empty(), "王国表可读")
	if t.is_empty():
		return
	var ks: Array = Kingdoms.kingdoms()
	_runner.assert_equal(ks.size(), 10, "十大王国")
	_runner.assert_true(str(t.get("status", "")).contains("提案"), "表自身标注提案/待定")
	var ink: Variant = t.get("ink")
	_runner.assert_true(ink is String and str(ink).begins_with("#") and str(ink).length() == 7, "墨色在表里且是 #RRGGBB")
	var ids := {}
	var bad := 0
	for kd in ks:
		var d: Dictionary = kd
		ids[str(d.get("id", ""))] = true
		for key in ["primary", "secondary"]:
			var raw: Variant = d.get(key)
			if not (raw is String and str(raw).begins_with("#") and str(raw).length() == 7):
				bad += 1
		for key in ["name", "shape", "emblem", "emblem_text"]:
			if str(d.get(key, "")).is_empty():
				bad += 1
	_runner.assert_equal(ids.size(), ks.size(), "id 唯一")
	_runner.assert_equal(bad, 0, "每行字段齐全、主辅色是 #RRGGBB")


func _test_regions() -> void:
	var seen := {}
	var overlap := 0
	var seatless: Array = []
	for kd in Kingdoms.kingdoms():
		var regions: Array = (kd as Dictionary).get("regions", [])
		if regions.is_empty():
			seatless.append(kd)
			continue
		for label in regions:
			if seen.has(int(label)):
				overlap += 1
			seen[int(label)] = true
	_runner.assert_equal(seen.size(), REGION_COUNT, "13 个地块都有归属王国")
	_runner.assert_equal(overlap, 0, "地块归属不重叠")
	_runner.assert_equal(seatless.size(), 1, "恰有一家无领地（行会）")
	if seatless.size() == 1:
		var anchor: Variant = (seatless[0] as Dictionary).get("anchor_2048")
		_runner.assert_true(anchor is Array and (anchor as Array).size() == 2
				and Vector2(float(anchor[0]), float(anchor[1])).length() > 0.0, "无领地行会有派生锚点")
	for label in range(1, REGION_COUNT + 1):
		_runner.assert_true(not Kingdoms.kingdom_of_region(label).is_empty(), "region_%03d 归属王国" % label)
	_runner.assert_true(Kingdoms.kingdom_of_region(99).is_empty(), "未知地块无归属")


func _test_states() -> void:
	var l3 := L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	_runner.assert_true(l3 != null, "L3 世界数据装载")
	if l3 == null:
		return
	var counts := {}
	var homeless := 0
	for sid in l3.states:
		var kd := Kingdoms.kingdom_of_state(l3, l3.states[sid])
		if kd.is_empty():
			homeless += 1
			continue
		var key := str(kd.get("id", ""))
		counts[key] = int(counts.get(key, 0)) + 1
	_runner.assert_gt(float(l3.states.size()), 0.0, "有政权数据")
	_runner.assert_equal(homeless, 0, "全部政权都归属王国（都城地块）")
	_runner.assert_equal(counts.size(), 9, "九家领地王国各有政权")
	_runner.assert_true(Kingdoms.kingdom_of_state(l3, {"capital": ""}).is_empty(), "无都城 → 无归属")


func _test_atlas() -> void:
	var path := str((Kingdoms.table().get("atlas", {}) as Dictionary).get("file", ""))
	_runner.assert_true(ResourceLoader.exists(path), "旗帜图集在位 " + path)
	if not ResourceLoader.exists(path):
		return
	var tex: Texture2D = load(path)
	var atlas: Dictionary = Kingdoms.table().get("atlas", {})
	var cell: Array = atlas.get("cell", [0, 0])
	var cols := int(atlas.get("columns", 0))
	var n := Kingdoms.kingdoms().size()
	_runner.assert_equal(tex.get_width(), int(cell[0]) * cols, "图集宽 = 格宽 × 列数")
	_runner.assert_equal(tex.get_height(), int(cell[1]) * int(ceil(float(n) / float(cols))), "图集高 = 格高 × 行数")
	var covered := 0
	for i in n:
		var r := Kingdoms.atlas_region(i)
		_runner.assert_true(r.position.x >= 0.0 and r.end.x <= float(tex.get_width())
				and r.end.y <= float(tex.get_height()), "第 %d 格在图集内" % i)
		covered += int(r.size.x * r.size.y)
	_runner.assert_equal(covered, tex.get_width() * tex.get_height(), "各格铺满图集且互不重叠")
