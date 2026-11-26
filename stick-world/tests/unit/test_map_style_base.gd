extends Node
## 单元测试：风格化地表的运行时底面层（MapMeshBuilder 透出码 / 重烘 / WorldStyle 坐标口径）。
##
## 覆盖：
##   · 政治矢量 fill 分块构建的形状不变量——每块不超顶点上限、三角形索引数守恒、块数远小于
##     三角形数（**回归**：收口语句若被误缩进到三角形循环内，会每 3 个索引建一个 mesh——
##     十万余个 GPU 缓冲撞 Vulkan 分配上限，进程内存涨到十几 GB）；
##   · 每块自带「块内顶点 → 码」表且与顶点一一对应（流式分块下块内顶点顺序 ≠ 全局码顺序，
##     重烘只能认这张表）；
##   · 透出码：海（0）/ 湖（254）顶点 alpha = 0、其余 alpha = 1；不传透出码 = 全不透明旧口径；
##   · 重烘：LUT 不变时逐顶点不变色（**回归**：旧实现按偏移对照全局码数组，实测八成顶点
##     张冠李戴）；改某政权色后恰好该政权的顶点变色、其余不动、透出顶点仍透出；
##   · WorldStyle 元数据：资源在位、13 个 L2 地区的 context 世界原点齐备且落在世界域附近；
##   坐标口径（L2 世界原点 / 轴序 / 越界窗口）在 test_map_style_coords.gd。
##
## 断言一律不假设"块内顶点顺序 = 全局码顺序"——校验只走黑盒（改前 / 改后差集）与白盒
## （mesh 自带码表）两条路，二者互为印证。

signal test_done(code: int)

const TestRunner := preload("res://tests/core/test_runner.gd")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")
const PoliticalLut := preload("res://modules/world_map/data/political_lut.gd")
const MapMeshBuilder := preload("res://modules/world_map/scripts/map_mesh_builder.gd")
const WorldStyle := preload("res://modules/world_map/scripts/style/world_style.gd")

const SM_BASE := "res://config/strategic_map"
const WORLD_SIZE := 8192.0
## 允许 context 原点落在世界域外的余量（地区 context 含外扩窗口，可略越出世界边界）
const ORIGIN_SLACK := 600.0
const SEE := [0, PoliticalLut.CODE_LAKE]
const RECOLOR := Color(1.0, 0.0, 0.0, 1.0)

var _runner: TestRunner
var _data: L3WorldData
var _pm: Dictionary
## 独立 LUT 实例（不碰进程级共享单例——改色用例不污染其他套件）
var _lut: PoliticalLut


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("map_style: fill 分块形状不变量（块上限 / 索引守恒 / 块数上界）", _test_fill_chunking)
	_runner.add_test("map_style: 每块自带码表且与顶点一一对应", _test_mesh_code_table)
	_runner.add_test("map_style: 透出码 alpha 口径（旧口径全不透明）", _test_see_through_alpha)
	_runner.add_test("map_style: LUT 不变时重烘幂等", _test_rebake_idempotent)
	_runner.add_test("map_style: 改色重烘恰好改到该政权的顶点，透出口径不变", _test_rebake_recolor)
	_runner.add_test("map_style: WorldStyle 元数据与 L2 世界原点", _test_style_meta)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _load() -> bool:
	if _data != null:
		return true
	_data = L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE)
	if _data == null:
		return false
	_pm = _data.political_mesh
	_lut = PoliticalLut.new()
	_lut._build(_data.states)
	return not (_pm.get("fill_idx", PackedInt32Array()) as PackedInt32Array).is_empty()


func _build(see_through: bool = true) -> Array:
	var see := PackedInt32Array(SEE) if see_through else PackedInt32Array()
	return MapMeshBuilder.build_political_fill_parts(_pm["fill_verts"], _pm["fill_code"], _pm["fill_idx"],
			_lut, see)


## 各块顶点色快照（与 parts 同序）
func _snapshot(parts: Array) -> Array:
	var out: Array = []
	for m in parts:
		out.append((m as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR].duplicate())
	return out


## 逐顶点遍历：回调收 (顶点色, 该顶点的码)——码只取 mesh 自带码表（取不到 = -1）
func _for_each(parts: Array, fn: Callable) -> void:
	for m in parts:
		var colors: PackedColorArray = (m as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var mcodes: PackedInt32Array = (m as ArrayMesh).get_meta(MapMeshBuilder.META_CODES, PackedInt32Array())
		for i in colors.size():
			fn.call(colors[i], int(mcodes[i]) if i < mcodes.size() else -1)


func _test_fill_chunking() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据 + 政权 LUT 装载")
	if not loaded:
		return
	var idx: PackedInt32Array = _pm["fill_idx"]
	var cap := MapMeshBuilder.SURFACE_MAX_VERTS
	var parts := _build()
	var total_idx := 0
	var max_verts := 0
	for m in parts:
		var arrays: Array = (m as ArrayMesh).surface_get_arrays(0)
		max_verts = maxi(max_verts, (arrays[Mesh.ARRAY_VERTEX] as PackedVector2Array).size())
		total_idx += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()
	_runner.assert_gt(float(parts.size()), 0.0, "至少一块")
	_runner.assert_true(max_verts <= cap, "单块顶点数不超上限（最大 %d / %d）" % [max_verts, cap])
	_runner.assert_equal(total_idx, idx.size(), "三角形索引数守恒")
	# 块数上界：被索引引用的独立顶点数 / 上限，再翻倍留余量。每三角形一块的回归会到十万量级
	var referenced := {}
	for gi in idx:
		referenced[gi] = true
	var upper := int(ceil(float(referenced.size()) / float(cap))) * 2 + 2
	_runner.assert_true(parts.size() <= upper,
			"块数 %d 不超过上界 %d（三角形 %d 个）" % [parts.size(), upper, idx.size() / 3])


func _test_mesh_code_table() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据 + 政权 LUT 装载")
	if not loaded:
		return
	var bad := 0
	var total := 0
	for m in _build():
		var colors: PackedColorArray = (m as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var mcodes: PackedInt32Array = (m as ArrayMesh).get_meta(MapMeshBuilder.META_CODES, PackedInt32Array())
		total += colors.size()
		if mcodes.size() != colors.size():
			bad += 1
	_runner.assert_gt(float(total), 0.0, "有顶点")
	_runner.assert_equal(bad, 0, "每块的码表长度 = 顶点数")


func _test_see_through_alpha() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据 + 政权 LUT 装载")
	if not loaded:
		return
	var water_seen := [0]
	var solid_seen := [0]
	var bad := [0]
	_for_each(_build(true), func(c: Color, code: int) -> void:
		if code < 0:
			bad[0] += 1
		elif code in SEE:
			water_seen[0] += 1
			if c.a != 0.0:
				bad[0] += 1
		else:
			solid_seen[0] += 1
			if c.a != 1.0:
				bad[0] += 1)
	_runner.assert_gt(float(water_seen[0]), 0.0, "数据里有海 / 湖顶点")
	_runner.assert_gt(float(solid_seen[0]), 0.0, "数据里有陆地顶点")
	_runner.assert_equal(bad[0], 0, "海 / 湖顶点 alpha = 0 且陆地顶点 alpha = 1")
	var opaque_bad := [0]
	_for_each(_build(false), func(c: Color, _code: int) -> void:
		if c.a != 1.0:
			opaque_bad[0] += 1)
	_runner.assert_equal(opaque_bad[0], 0, "不传透出码时全部顶点 alpha = 1")


func _test_rebake_idempotent() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据 + 政权 LUT 装载")
	if not loaded:
		return
	var parts := _build()
	var before := _snapshot(parts)
	MapMeshBuilder.rebake_colors(parts, _lut, PackedInt32Array(SEE))
	_runner.assert_equal(parts.size(), before.size(), "重烘后块数不变")
	var changed := 0
	for i in mini(parts.size(), before.size()):
		var after: PackedColorArray = (parts[i] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		if after.size() != before[i].size():
			changed += after.size()
			continue
		for j in after.size():
			if after[j] != before[i][j]:
				changed += 1
	_runner.assert_equal(changed, 0, "LUT 不变时重烘逐顶点不变色")


func _test_rebake_recolor() -> void:
	var loaded := _load()
	_runner.assert_true(loaded, "L3 世界数据 + 政权 LUT 装载")
	if not loaded:
		return
	# 挑城数最多的政权作样本（保证有足够顶点可验）
	var sid := ""
	var best := -1
	for key in _data.states:
		var n := int((_data.states[key] as Dictionary).get("n_cities", 0))
		if n > best:
			best = n
			sid = key
	var code := int((_data.states[sid] as Dictionary).get("lut_index", 0))
	_runner.assert_gt(float(code), 0.0, "样本政权 %s 有 LUT 码" % sid)
	if code <= 0:
		return
	var parts := _build(true)
	var before := _snapshot(parts)
	_lut.set_state_color(sid, RECOLOR)
	MapMeshBuilder.rebake_colors(parts, _lut, PackedInt32Array(SEE))
	var target := 0     # 码 = 样本码 的顶点数（应全部变色）
	var recolored := 0
	var wrong := 0      # 该变没变 / 不该变却变了 / 透出顶点不透出
	for i in parts.size():
		var after: PackedColorArray = (parts[i] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var mcodes: PackedInt32Array = (parts[i] as ArrayMesh).get_meta(MapMeshBuilder.META_CODES, PackedInt32Array())
		for j in after.size():
			var is_target := j < mcodes.size() and int(mcodes[j]) == code
			if is_target:
				target += 1
			var changed: bool = after[j] != before[i][j]
			if is_target and changed:
				recolored += 1
			if is_target != changed:
				wrong += 1
			if j < mcodes.size() and int(mcodes[j]) in SEE and after[j].a != 0.0:
				wrong += 1
	_runner.assert_gt(float(target), 0.0, "样本政权有顶点")
	_runner.assert_equal(recolored, target, "样本政权的顶点全部变色")
	_runner.assert_equal(wrong, 0, "其他政权的顶点不动，海 / 湖仍透出")


func _test_style_meta() -> void:
	_runner.assert_true(WorldStyle.available(), "风格化底图资源在位（底图 / 浮雕 / 元数据）")
	var names: Array = []
	for label in range(1, 14):
		var rid := "region_%03d" % label
		var origin: Vector2 = WorldStyle.l2_world_origin(rid)
		_runner.assert_true(origin.x >= -ORIGIN_SLACK and origin.y >= -ORIGIN_SLACK
				and origin.x <= WORLD_SIZE and origin.y <= WORLD_SIZE,
				"%s 的 context 世界原点落在世界域附近 %s" % [rid, origin])
		names.append(origin)
	var unique := {}
	for o in names:
		unique["%d,%d" % [roundi(o.x), roundi(o.y)]] = true
	_runner.assert_equal(unique.size(), 13, "13 个地区的世界原点互不相同")
