extends Node
## 单元测试：王国视觉识别表与 L3 王国标注层（MapStyleKingdoms）。
##
## 覆盖：
##   · 表完整：十大王国齐备、id 唯一、每行有国名 / 主辅色（可解析的十六进制）/ 旗形 / 徽记；
##     墨色在表里；表自身标注「提案/待定」（王国与国名是提案稿，配色与徽记同属提案）；
##   · 王国 ↔ 地块：13 个地块各有且仅有一个归属王国、互不重叠；无领地的行会有派生锚点；
##   · 政权归属：全部政权按都城所在地块都能归到王国，每家都有政权；
##   · 旗帜图集：资源在位，尺寸 = 格 × 列数 × 行数；各格铺满图集且互不重叠；
##   · 标注层显隐：缩放读数经宿主的 camera.get_zoom()——落在显示区间内可见、超过 FLAG_MAX_SCALE 不可见
##     （回归：读视口画布变换恒得 1，层把自己永久藏起来，旗一面都不出现）；
##   · 标注尺寸按屏幕像素恒定（÷zoom）：适配档下名牌不小于 40×12 像素、两档缩放的屏幕尺寸相同
##     （回归：名牌尺寸是世界单位，适配档下只剩十来像素看不见）；旗在锚点右上、不压锚点处的
##     城市 / 都城标记（回归：旗居中悬在锚点上方，盖住锚点上的标记）。

signal test_done(code: int)

const TestRunner := preload("res://tests/core/test_runner.gd")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")
const Kingdoms := preload("res://modules/world_map/scripts/style/map_style_kingdoms.gd")
const L3Renderer := preload("res://modules/world_map/scripts/l3_map_renderer.gd")
const ScriptMapCamera := preload("res://modules/world_map/scripts/map_camera.gd")
const LabelLayer := preload("res://modules/world_map/scripts/map_label_layer.gd")
const LabelReserve := preload("res://modules/world_map/scripts/map_label_reserve.gd")

const SM_BASE := "res://config/strategic_map"
const REGION_COUNT := 13


var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("kingdoms: 表完整（十家 / 字段 / 色值 / 提案标注）", _test_table)
	_runner.add_test("kingdoms: 王国 ↔ 地块一一归属，无领地行会有锚点", _test_regions)
	_runner.add_test("kingdoms: 全部政权按都城地块归属王国", _test_states)
	_runner.add_test("kingdoms: 旗帜图集尺寸与分格", _test_atlas)
	_runner.add_test("kingdoms: 标注层按宿主相机的缩放显隐", _test_layer_zoom)
	_runner.add_test("kingdoms: 适配档下名牌不小于 40×12 像素、旗在锚点右上", _test_label_scale)
	_runner.add_test("kingdoms: 标注层收到王国占位矩形、盖住的都城标记让位", _test_label_reserve)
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


## 标注层的缩放读法 = 经宿主的 camera.get_zoom()。MapCamera 把缩放写在宿主节点的 scale 上、视口画布
## 变换恒为单位阵——读视口变换恒得 1，层会把自己永久藏起来（十面旗在战略图上一面都不出现）。
## 裸装配：真宿主 + 真相机 + 标注层（不进场景树、不喂数据——显隐只看缩放），手动调 _process
func _test_layer_zoom() -> void:
	var host: Node2D = _runner.track_node(L3Renderer.new())
	var cam: Node = _runner.track_node(ScriptMapCamera.new())
	host.set_camera(cam)
	var layer: Node2D = Kingdoms.new()
	host.add_child(layer)
	_runner.assert_true(layer.visible, "刚挂上的标注层默认可见")
	cam.set_zoom(Kingdoms.FLAG_MAX_SCALE + 0.1)
	layer._process(0.0)
	_runner.assert_false(layer.visible, "缩放超过 FLAG_MAX_SCALE → 隐藏")
	cam.set_zoom(Kingdoms.FLAG_MAX_SCALE)
	layer._process(0.0)
	_runner.assert_true(layer.visible, "缩放恰为 FLAG_MAX_SCALE → 显示（闭区间）")
	cam.set_zoom(0.12)
	layer._process(0.0)
	_runner.assert_true(layer.visible, "整图适配档的缩放 → 显示")
	_runner.assert_approx(layer._zoom(), 0.12, 0.0001, "缩放读数 = 宿主相机的缩放")
	# 宿主没挂相机：按 1.0 算（超过 FLAG_MAX_SCALE，不显示）
	var bare: Node2D = _runner.track_node(L3Renderer.new())
	var stray: Node2D = Kingdoms.new()
	bare.add_child(stray)
	stray._process(0.0)
	_runner.assert_false(stray.visible, "宿主没挂相机 → 按 1.0 算，隐藏")


## 标注尺寸 = 屏幕像素恒定：旗 / 名牌矩形按 ÷zoom 换算，适配档下也读得清、也不压标记。
## 裸装配：真宿主 + 真相机 + 装配了 L3 数据的标注层（几何只算矩形，不需要贴图与渲染）。
## 适配档 zoom 取 0.12（视口高 1080 时整图适配 ≈ 0.13，见 FLAG_MAX_SCALE 注释）。
func _test_label_scale() -> void:
	var l3 := L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	_runner.assert_true(l3 != null and not l3.regions.is_empty(), "前置：L3 世界数据装载")
	if l3 == null or l3.regions.is_empty():
		return
	var host: Node2D = _runner.track_node(L3Renderer.new())
	var cam: Node = _runner.track_node(ScriptMapCamera.new())
	host.set_camera(cam)
	var layer: Node2D = Kingdoms.new()
	host.add_child(layer)
	layer.setup(l3)
	_runner.assert_equal(layer._entries.size(), Kingdoms.kingdoms().size(), "前置：十家王国标注点全部装配")
	_runner.assert_true(SketchFonts.hand() != null, "前置：手写字体在位（名牌宽度按它量）")
	var fit := 0.12
	# 适配档（整图一屏）：每个名牌的屏幕矩形都不小于 40×12，取最窄的一家判
	var smallest := Vector2(INF, INF)
	var widest := Vector2.ZERO
	for i in layer._entries.size():
		var px: Vector2 = layer.name_plate_rect(i, fit).size * fit
		smallest = smallest.min(px)
		widest = widest.max(px)
	print("[kingdoms] 适配档 zoom=%.2f：名牌最小 %.1f×%.1f、最大 %.1f×%.1f 像素"
			% [fit, smallest.x, smallest.y, widest.x, widest.y])
	_runner.assert_true(smallest.x >= 40.0 and smallest.y >= 12.0,
			"适配档下名牌矩形不小于 40×12 像素（最小 %.1f×%.1f）" % [smallest.x, smallest.y])
	# 屏幕像素恒定：另一档缩放（仍在名牌显示区间 ≤ NAME_MAX_SCALE）屏幕尺寸不变
	var zoomed := 0.30
	for i in layer._entries.size():
		var a: Vector2 = layer.name_plate_rect(i, fit).size * fit
		var b: Vector2 = layer.name_plate_rect(i, zoomed).size * zoomed
		if not a.is_equal_approx(b):
			_runner.assert_true(false, "第 %d 家名牌屏幕尺寸随缩放漂移（%.1f×%.1f → %.1f×%.1f）"
					% [i, a.x, a.y, b.x, b.y])
			break
	_runner.assert_true(true, "名牌屏幕尺寸在适配档与放大档之间恒定")
	# 旗位：锚点右上（底边在锚点上方、左边在锚点右侧）——锚点处的城市 / 都城标记不落在旗里
	var bad_flags := 0
	for i in layer._entries.size():
		var rect: Rect2 = layer.flag_rect(i, fit)
		var pos: Vector2 = layer._entries[i].pos
		var bottom_px: float = (pos.y - rect.end.y) * fit     # 旗底边离锚点的屏幕像素
		var left_px: float = (rect.position.x - pos.x) * fit  # 旗左边离锚点的屏幕像素
		if bottom_px < rect.size.y * fit * Kingdoms.FLAG_DROP - 0.01 \
				or left_px < Kingdoms.FLAG_SIDE_GAP - 0.01:
			bad_flags += 1
	_runner.assert_equal(bad_flags, 0, "十面旗都在锚点右上（底边离锚点 1/4 旗高、左边离锚点 %.0f 像素）"
			% Kingdoms.FLAG_SIDE_GAP)
	# 占位矩形合同（标注层据此让政权名避开）：名牌显示档 = 每家旗 + 名牌两块；只显示旗的档 =
	# 每家一块；整个隐藏的档 = 空表。矩形是屏幕口径（与标注层同一 zoom / offset 换算）
	var n: int = layer._entries.size()
	var off := Vector2(37.0, -11.0)
	_runner.assert_equal(layer.screen_reserve_rects(fit, off).size(), n * 2,
			"名牌显示档：每家交旗 + 名牌两块占位矩形")
	_runner.assert_equal(layer.screen_reserve_rects(Kingdoms.FLAG_MAX_SCALE, off).size(), n,
			"只画旗的档：每家只交旗一块")
	_runner.assert_equal(layer.screen_reserve_rects(Kingdoms.FLAG_MAX_SCALE + 0.1, off).size(), 0,
			"整层隐藏的档：不交占位矩形")
	# 屏幕口径核对：矩形位置 = 世界矩形 × zoom + offset（每家两块按旗 / 名牌交替入表）
	var probe: int = mini(3, n - 1)
	var world: Rect2 = layer.flag_rect(probe, fit)
	var screen: Rect2 = layer.screen_reserve_rects(fit, off)[probe * 2]
	_runner.assert_true((screen.position - (world.position * fit + off)).length() < 0.01
			and (screen.size - world.size * fit).length() < 0.01,
			"占位矩形 = 世界矩形 × zoom + offset（第 %d 家的旗）" % probe)


## 标注层侧接线：Content 下挂渲染器 + 标注层，渲染器下挂王国层——标注层经
## LabelReserve.collect 拿到的就是王国层交出的那批矩形；压在矩形上的都城标记不画
## （牌面是实心墨底，标记压上去只余噪点），矩形外的不受影响。
func _test_label_reserve() -> void:
	var l3 := L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	_runner.assert_true(l3 != null and not l3.regions.is_empty(), "前置：L3 世界数据装载")
	if l3 == null or l3.regions.is_empty():
		return
	var content: Node2D = _runner.track_node(Node2D.new())
	var host: Node2D = _runner.track_node(L3Renderer.new())
	content.add_child(host)
	var label: Node2D = _runner.track_node(LabelLayer.new())
	content.add_child(label)
	label.set_host(host)
	var king: Node2D = _runner.track_node(Kingdoms.new())
	host.add_child(king)
	king.setup(l3)
	var fit := 0.12
	var off := Vector2(120.0, 80.0)
	var got: Array = LabelReserve.collect(label, fit, off)
	var want: Array = king.screen_reserve_rects(fit, off)
	_runner.assert_equal(got.size(), want.size(), "标注层收到的占位矩形数 = 王国层交出的（%d 块）" % want.size())
	_runner.assert_true(got.size() > 0 and (got[0] as Rect2) == (want[0] as Rect2),
			"首块矩形逐值相同（标注层没做二次换算）")
	# 标记让位：把一颗标记摆在牌面正中、一颗摆在外侧，只有外侧那颗留下
	var z := fit
	var view := Rect2(0.0, 0.0, 8192.0, 8192.0)
	var plate: Rect2 = want[1] as Rect2   # 第 0 家的名牌（旗在 [0]）
	var inside_screen := plate.get_center()
	var outside_map := Vector2(8000.0, 8000.0)
	var inside_map := (inside_screen - off) / z
	var stars := [{"pos": inside_map}, {"pos": outside_map}]
	var occupied: Array[Rect2] = []
	var kept: Array = LabelReserve.stars_visible(stars, [plate], view, z, off, 5.2, occupied)
	_runner.assert_equal(kept.size(), 1, "压在王国名牌上的都城标记让位（剩 %d 颗）" % kept.size())
	_runner.assert_true(kept.size() == 1 and (kept[0] as Dictionary)["pos"] == outside_map,
			"留下的是名牌外那颗（牌面中心那颗被剔除）")
	_runner.assert_equal(occupied.size(), 1, "留下的标记仍写进政权名的占位集")
	# 宿主已释放（标注层挂在渲染器父级、比渲染器活得久）：按「没有上层标注层」处理——
	# 失效引用与 null 比较判不出，别在这里抛 "invalid previously freed instance"
	var gone_host: Node2D = L3Renderer.new()
	var late_label: Node2D = _runner.track_node(LabelLayer.new())
	late_label.set_host(gone_host)
	gone_host.free()
	_runner.assert_equal(LabelReserve.collect(late_label, fit, off).size(), 0,
			"宿主释放后 collect 返回空表（失效引用不当真）")
