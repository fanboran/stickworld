extends Node
## 集成测试：战略图下钻（L3 → L2 → L1）——换地区 / 下钻到 L1 / 下钻结束后的开图路径。
##
## 守两处玩家看得见的缺陷及其配套不变量：
##   ① L2 换地区后政权色块属于新地区——L2MapRenderer.set_data 换包要先撤旧政治层再建新的
##      （不撤的话建层见旧层非空早退，进过 region_001 再进 region_002，画的仍是 region_001
##      的三角网）；
##   ② L2 → L1 下钻停在点中的地块——StrategicMapController.open_l1 走的 open() 不得切回
##      玩家所在省（旧实现无条件 ensure_player_l1：请求地块 #5，打开的是 #69）；
##   ③ 下钻会话结束（ESC 返回 / close 收起）后 api 当前数据照旧是玩家所在省、再开图也回玩家
##      所在省——② 的修复不得做过头；缩略窗等读 api 当前数据的地方不认下钻标记。
## 另守 set_data 的三条配套口径：mask 回退层换地区同样撤掉、同地区重复 set_data 不重建、
## LUT 颜色变化信号只接一次（换 LUT 对象先断开旧的）。
## 以及下钻路径上看得到的两处观感缺陷：
##   ⑦ 非玩家所在省的包里不画「你在这里」——玩家不在那里：蓝光描边不建、位置标记不可见；
##      会话结束切回玩家所在省后恢复；
##   ⑧ L2 政权 fill 裁进 context 窗口——生成端的三角网覆盖到窗口外的邻省陆地，不裁会伸出
##      窗口右缘 / 下缘压在窗口外的空白上。
##
## 夹具照 tests/dev/world_map_cycle_probe.gd 的装配（= 生产 system_setup_strategic_map 的顺序）：
## L1 场景 + Api.initialize → L3 set_data → L2 → set_l2_view / set_l1_view；不经过 world 宿主。
## 每个用例自建自毁（fixture 挂在 runner.track_node 的根下，用例结束整棵释放）。
## 跑法：godot --headless --path stick-world res://tests/integration/test_map_drill_down.tscn -- --fresh-start

const TestRunner := preload("res://tests/core/test_runner.gd")
const L1_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map.tscn")
const L3_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l3.tscn")
const L2_SCENE: PackedScene = preload("res://modules/world_map/scenes/strategic_map_l2.tscn")
const L2WorldData := preload("res://modules/world_map/data/l2_world_data.gd")
const L3WorldData := preload("res://modules/world_map/data/l3_world_data.gd")
const PoliticalLut := preload("res://modules/world_map/data/political_lut.gd")
const WorldStyle := preload("res://modules/world_map/scripts/style/world_style.gd")

const SM_BASE := "res://config/strategic_map"
## 两个地区包的三角形数 / 顶点位置互不相同（换包前后的网格分得清）
const REGION_A := "region_001"
const REGION_B := "region_002"

var _runner: TestRunner


## 三个常驻视图的 Content 节点（StrategicMapController / L3MapController / L2MapController）
class Views:
	var l1: Node = null
	var l2: Node = null
	var l3: Node = null


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("① L2 换地区：政权色块属于新地区（region_001 → region_002）",
			_test_region_switch_rebuilds_fill, true)
	_runner.add_test("② L2 点非玩家所在省的地块下钻 L1：停在点中的地块",
			_test_drill_l1_opens_clicked_tile, true)
	_runner.add_test("③ 下钻会话结束（ESC 回 L2 / close 收起）：api 当前数据与再开图都回到玩家所在省",
			_test_after_drill_reopen_returns_to_player, true)
	_runner.add_test("④ L2 政治层 mask 回退路线：换地区时旧回退层撤掉、矢量 fill 按新地区重建",
			_test_mask_fallback_layer_swapped, true)
	_runner.add_test("⑤ 同地区重复 set_data 不重建矢量 fill（政治层缺失时才补建）",
			_test_same_region_keeps_fill, true)
	_runner.add_test("⑥ LUT 颜色变化信号只接一次；换 LUT 对象先断开旧的",
			_test_lut_signal_bound_once, true)
	_runner.add_test("⑦ 下钻到非玩家所在省不画「你在这里」；切回玩家所在省恢复",
			_test_drill_hides_player_marks, true)
	_runner.add_test("⑧ 政权 fill 全部三角形落在 context 窗口内（region_001 / region_002）",
			_test_political_fill_inside_context, true)
	await _runner.run_async()
	print("[drill_down] WorldStyle state=%d（%s）" % [WorldStyle.state(), WorldStyle.State.keys()[WorldStyle.state()]])
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


# ───────────────────────────── 夹具 ─────────────────────────────

## 照生产装配实例化三个场景并接好线（不要的视图传 false）。L2 政治层建在 set_data 里，
## 与风格化底图是否就绪无关；底图出结局前的回调会清一次矢量 fill，所以用例开工前先等它出结局。
func _assemble(with_l1: bool = true, with_l3: bool = true) -> Views:
	var v := Views.new()
	var root: Node = _runner.track_node(Node.new())
	add_child(root)
	if with_l1:
		var l1: CanvasLayer = L1_SCENE.instantiate()
		l1.name = "StrategicMap"
		root.add_child(l1)
		v.l1 = l1.get_node("Content")
		v.l1.api.initialize(SM_BASE + "/l1_world.json", SM_BASE)
	if with_l3:
		var l3: CanvasLayer = L3_SCENE.instantiate()
		l3.name = "StrategicMapL3"
		root.add_child(l3)
		v.l3 = l3.get_node("Content")
		v.l3.map_renderer.set_data(L3WorldData.load_from(SM_BASE + "/l3_world.json", SM_BASE))
	var l2: CanvasLayer = L2_SCENE.instantiate()
	l2.name = "StrategicMapL2"
	root.add_child(l2)
	v.l2 = l2.get_node("Content")
	if v.l3 != null:
		v.l3.set_l2_view(v.l2)
	if v.l1 != null:
		v.l2.set_l1_view(v.l1)
	return v


## 等风格化底图加载出结局（就绪 / 失败二选一；进程内一次性，后续调用立即返回）。
## 没出结局就断言的话，回调可能落在断言之后把矢量 fill 清掉
func _style_settled() -> bool:
	var done := func() -> bool:
		var s := WorldStyle.state()
		return s == WorldStyle.State.READY or s == WorldStyle.State.FAILED
	return await TestHelpers.await_condition(done, 10.0, "WorldStyle 出结局")


func _load_region(region_id: String) -> L2WorldData:
	return L2WorldData.load_from("%s/l2_packs/%s/l2_world.json" % [SM_BASE, region_id],
			"%s/l2_packs/%s" % [SM_BASE, region_id])


# ───────────────────────────── 用例 ─────────────────────────────

## ①：经 L3 的 open_region 下钻（生产路径）先后开两个地区，渲染器的矢量 fill 必须整套换成新地区的
func _test_region_switch_rebuilds_fill() -> void:
	var v := _assemble(false)
	_runner.assert_true(await _style_settled(), "前置：风格化底图加载出结局")
	v.l3.open()
	v.l3.open_region(REGION_A)
	var data_a: L2WorldData = v.l2.data
	var fills_a: Array = v.l2.map_renderer._political_fill_meshes
	var sig_a := _mesh_signature(fills_a)
	v.l3.show_l3()
	v.l3.open_region(REGION_B)
	var data_b: L2WorldData = v.l2.data
	var fills_b: Array = v.l2.map_renderer._political_fill_meshes
	var sig_b := _mesh_signature(fills_b)
	var pack_a := _pack_signature(data_a.political_mesh)
	var pack_b := _pack_signature(data_b.political_mesh)
	print("[drill_down] ① %s：%d 块 %d 三角 / %d 顶点（包 %d 三角 / %d 顶点）；"
			% [data_a.region_id, fills_a.size(), sig_a.tris, sig_a.verts.size(), pack_a.tris, pack_a.verts.size()]
			+ "换到 %s：%d 块 %d 三角 / %d 顶点（包 %d 三角 / %d 顶点）；换包前后同一批网格=%s"
			% [data_b.region_id, fills_b.size(), sig_b.tris, sig_b.verts.size(), pack_b.tris, pack_b.verts.size(),
			str(_instance_ids(fills_a) == _instance_ids(fills_b))])
	_runner.assert_true(data_a != null and data_a.region_id == REGION_A
			and data_b != null and data_b.region_id == REGION_B, "前置：L2 先后打开 region_001 / region_002")
	_runner.assert_true(not fills_a.is_empty(), "前置：region_001 的矢量 fill 已建（政治层走矢量路线）")
	_runner.assert_true(pack_a.tris != pack_b.tris, "前置：两个地区包的三角形数不同，换没换网格分得清")
	_runner.assert_true(not fills_b.is_empty(), "换地区后政权 fill 非空")
	_runner.assert_true(_instance_ids(fills_a) != _instance_ids(fills_b), "换地区后政权 fill 不是同一批网格")
	# 换包后 fill = region_002 的三角网**裁到 context 窗口**（生成端的三角网伸到窗口外，见 ⑧）：
	# 顶点要么是包里就有的点，要么落在窗口边界上（裁剪交点）；三角数不超过包里的三角数
	var pack_keys: Dictionary = pack_b.verts
	var win := Rect2(Vector2.ZERO, Vector2(data_b.context_size))
	var foreign := 0
	for k in sig_b.verts:
		if not pack_keys.has(k) and not _on_window_edge(k, win):
			foreign += 1
	_runner.assert_equal(foreign, 0, "fill 顶点都来自 region_002 的包或窗口边界（外来 %d 个）" % foreign)
	_runner.assert_true(sig_b.tris <= pack_b.tris,
			"fill 三角数不超过包（%d ≤ %d）" % [sig_b.tris, pack_b.tris])
	_runner.assert_true(sig_b.tris * 2 > pack_b.tris,
			"fill 三角数在包的一半以上（%d / %d）——不是另一种口径的空网格" % [sig_b.tris, pack_b.tris])


## ②：走 L2 的点击路径（_handle_l1_click，生产里 L2 → L1 只此一条）点一块非玩家所在省的地块
func _test_drill_l1_opens_clicked_tile() -> void:
	var v := _assemble()
	_runner.assert_true(v.l1.api.is_initialized(), "前置：出生 L1 初始化成功")
	v.l3.open()
	v.l3.open_region(REGION_A)
	var api: Node = v.l1.api
	var player: int = api.get_current_l1_label()
	var target := _pick_tile(v.l2.data, player, api, v.l2.map_camera)
	_runner.assert_true(not target.is_empty(), "前置：region_001 里有非玩家所在省、有数据包、点得中的地块")
	if target.is_empty():
		return
	var label := int(target.label)
	_click_drill(v, target)
	print("[drill_down] ② 点中地块 #%d（玩家所在省 #%d）→ 打开后当前 L1=#%d、包 parent_l1_label=%d"
			% [label, player, api.get_current_l1_label(), api.get_data().parent_l1_label])
	_runner.assert_true(v.l1.visible and not v.l2.visible, "下钻后 L1 可见、L2 隐藏")
	_runner.assert_equal(api.get_current_l1_label(), label, "L1 视图当前地块 = 点中的地块")
	_runner.assert_equal(api.get_data().parent_l1_label, label, "L1 加载的是点中地块的包")


## ③：② 的修复不得做过头——下钻会话结束（ESC 回 L2 / close 收起）时 api 当前数据就切回玩家所在省
## （L1 缩略窗、HUD「地区 L2」反查读的是它），之后开图（Tab / HUD「本省 L1」最终都调 open()）也在玩家所在省
func _test_after_drill_reopen_returns_to_player() -> void:
	var v := _assemble()
	_runner.assert_true(v.l1.api.is_initialized(), "前置：出生 L1 初始化成功")
	v.l3.open()
	v.l3.open_region(REGION_A)
	var api: Node = v.l1.api
	var player: int = api.get_current_l1_label()
	var target := _pick_tile(v.l2.data, player, api, v.l2.map_camera)
	_runner.assert_true(not target.is_empty(), "前置：region_001 里有可下钻的非玩家省地块")
	if target.is_empty():
		return
	var label := int(target.label)
	var back := {"n": 0}
	v.l1.back_requested.connect(func() -> void: back.n += 1)

	# 下钻到非玩家省（生产里 L2 → L1 只有点击路径），ESC：返回 L2（下钻态结束）
	_click_drill(v, target)
	_runner.assert_true(v.l1.visible and not v.l2.visible, "前置：点击下钻后 L1 可见、L2 隐藏")
	v.l1.handle_escape()
	var after_esc: int = api.get_current_l1_label()
	_runner.assert_true(not v.l1.visible and v.l2.visible, "ESC 后 L1 隐藏、L2 回显")
	_runner.assert_true(back.n == 1, "ESC 发了一次 back_requested")
	_runner.assert_equal(after_esc, player, "ESC 返回 L2 时 api 当前数据已切回玩家所在省（L1 缩略窗 / HUD 反查读的就是它）")
	# 再开图（生产里先结束 L3 会话才轮得到 Tab；HUD 路径不经这步，两条最终都只看 open()）
	v.l3.close()
	v.l1.open()
	print("[drill_down] ③ ESC 回 L2：当前 L1=#%d；再开图：当前 L1=#%d（玩家所在省 #%d）"
			% [after_esc, api.get_current_l1_label(), player])
	_runner.assert_true(v.l1.visible, "再开图后 L1 可见")
	_runner.assert_equal(api.get_current_l1_label(), player, "再开图回到玩家所在省")
	# 下钻态已结束：ESC 是关图，不再回 L2
	v.l1.handle_escape()
	_runner.assert_true(not v.l1.visible and back.n == 1, "非下钻态 ESC 关闭地图、不再发 back_requested")

	# 另一条收起路径：下钻视图被 close() 收起（装配方开 L3 / L2 时的互斥、Tab 关图）。
	# 关图回调会拿 api 当前数据喂缩略窗，所以 close() 一返回数据就得是玩家所在省
	v.l3.open()
	v.l3.open_region(REGION_A)
	_click_drill(v, target)
	_runner.assert_true(v.l1.visible and not v.l2.visible, "前置：再次点击下钻后 L1 可见、L2 隐藏")
	v.l1.close()
	var after_close: int = api.get_current_l1_label()
	v.l1.open()
	print("[drill_down] ③ 下钻视图被 close() 收起：当前 L1=#%d；再开图：当前 L1=#%d"
			% [after_close, api.get_current_l1_label()])
	_runner.assert_equal(after_close, player, "close() 收起下钻视图后 api 当前数据已切回玩家所在省")
	_runner.assert_equal(api.get_current_l1_label(), player, "下钻视图被 close() 收起后再开图，回到玩家所在省")
	v.l1.handle_escape()
	_runner.assert_true(not v.l1.visible and back.n == 1, "close() 收起过的下钻视图：ESC 是关图、不回 L2")

	# 非下钻会话里的切省（切省箭头）不受影响：关图再开，照旧回玩家所在省——这条靠的是
	# open() 里对非下钻开图的 ensure_player_l1（下钻会话的恢复已前移到会话结束处）
	var nb := _neighbor_with_data(api, player)
	_runner.assert_true(nb > 0, "前置：玩家所在省有带数据包的邻省")
	if nb > 0:
		_runner.assert_true(v.l1.switch_province(nb), "前置：箭头切到邻省 #%d" % nb)
		v.l1.close()
		v.l1.open()
		print("[drill_down] ③ 箭头切到邻省 #%d 后关图再开：当前 L1=#%d" % [nb, api.get_current_l1_label()])
		_runner.assert_equal(api.get_current_l1_label(), player, "箭头切省后关图再开，照旧回玩家所在省")
		v.l1.close()


## ④：包里没有矢量 mesh（数据缺失 / 低端机）时政治层走 mask 回退（Sprite2D 查表着色层）。
## 换地区同样要换层——旧 Sprite2D 不撤，新地区要么不建层、要么压着旧地区的 ID mask
func _test_mask_fallback_layer_swapped() -> void:
	var v := _assemble(false, false)
	var renderer: Node = v.l2.map_renderer
	_runner.assert_true(await _style_settled(), "前置：风格化底图加载出结局")
	var with_mesh: L2WorldData = _load_region(REGION_A)
	var no_mesh: L2WorldData = _load_region(REGION_B)
	_runner.assert_true(no_mesh.political_id_texture != null
			and (no_mesh.political_mesh.get("verts", PackedVector2Array()) as PackedVector2Array).size() > 0,
			"前置：region_002 包带 ID mask 与矢量 mesh")
	no_mesh.political_mesh = {}
	renderer.set_data(with_mesh)
	var tris_a: int = _mesh_signature(renderer._political_fill_meshes).tris
	_runner.assert_true(tris_a > 0, "前置：带矢量 mesh 的地区先建了矢量 fill")
	renderer.set_data(no_mesh)
	var layer: Sprite2D = renderer._political_layer
	print("[drill_down] ④ 矢量包 → 无矢量 mesh 的包：矢量 fill=%d 块、回退层=%s"
			% [renderer._political_fill_meshes.size(), "已建" if layer != null else "未建"])
	_runner.assert_true(renderer._political_fill_meshes.is_empty(), "无矢量 mesh 的包：矢量 fill 清空")
	_runner.assert_true(layer != null, "无矢量 mesh 的包：建 mask 回退层")
	if layer == null:
		return
	_runner.assert_true(layer.texture == no_mesh.political_id_texture, "回退层贴的是本地区的 ID mask")
	# 换回带矢量 mesh 的地区：回退层撤掉并释放，矢量 fill 按新地区重建
	# （按实例 id 等释放：lambda 直接捕获节点的话，节点一释放引擎会报 capture freed）
	var old_id := layer.get_instance_id()
	renderer.set_data(with_mesh)
	var gone := func() -> bool: return instance_from_id(old_id) == null
	var freed: bool = await TestHelpers.await_condition(gone, 3.0, "旧回退层释放")
	_runner.assert_true(renderer._political_layer == null, "换地区后回退层引用已置空")
	_runner.assert_true(freed, "换地区后旧回退层已释放")
	_runner.assert_true(_sprite_children(renderer) == 0, "渲染器下不再残留回退层节点")
	_runner.assert_true(_mesh_signature(renderer._political_fill_meshes).tris == tris_a
			and tris_a > 0, "换到带矢量 mesh 的地区：矢量 fill 按新地区重建")


## ⑤：同一地区再 set_data（同 region_id 的新数据对象）不重建——重开同一地区不该白烘一遍三角网
func _test_same_region_keeps_fill() -> void:
	var v := _assemble(false, false)
	var renderer: Node = v.l2.map_renderer
	renderer.set_data(_load_region(REGION_A))
	var ids: Array = _instance_ids(renderer._political_fill_meshes)
	var again: L2WorldData = _load_region(REGION_A)
	renderer.set_data(again)
	_runner.assert_true(not ids.is_empty(), "前置：首次 set_data 建了矢量 fill")
	_runner.assert_true(renderer._data == again, "同地区重复 set_data：数据引用换成新对象")
	_runner.assert_true(_instance_ids(renderer._political_fill_meshes) == ids, "同地区重复 set_data 不重建矢量 fill")
	# 政治层不在位（如 LUT 当时缺位、或底图加载失败的回调清过）时，同一份数据再 set_data 仍会补建
	renderer._political_fill_meshes = []
	renderer.set_data(again)
	_runner.assert_true(not renderer._political_fill_meshes.is_empty(), "政治层缺失时同数据 set_data 会补建")


## ⑥：fill 顶点色直烘 LUT 的 RGB，LUT 改色靠信号重烘——订阅必须恰好一条
func _test_lut_signal_bound_once() -> void:
	var v := _assemble(false, false)
	var renderer: Node = v.l2.map_renderer
	for rid in [REGION_A, REGION_B, REGION_A, REGION_B]:
		renderer.set_data(_load_region(rid))
	var shared: PoliticalLut = PoliticalLut._shared
	_runner.assert_true(shared != null, "前置：共享 LUT 已建")
	if shared == null:
		return
	var n_shared := _lut_connections(shared, renderer)
	# 换 LUT 对象再换地区：旧的先断开，新的只接一次
	var alt: PoliticalLut = PoliticalLut.new()
	alt._build(shared.states)
	PoliticalLut._shared = alt
	renderer.set_data(_load_region(REGION_A))
	var n_old := _lut_connections(shared, renderer)
	var n_alt := _lut_connections(alt, renderer)
	PoliticalLut._shared = shared
	print("[drill_down] ⑥ 四次换地区后共享 LUT 上的订阅=%d；换 LUT 对象后：旧 LUT=%d、新 LUT=%d"
			% [n_shared, n_old, n_alt])
	_runner.assert_equal(n_shared, 1, "多次换地区后 LUT 颜色信号只接一次")
	_runner.assert_equal(n_old, 0, "换 LUT 对象后旧的信号已断开")
	_runner.assert_equal(n_alt, 1, "新 LUT 只接一次")


# ───────────────────────────── 取样 / 比对 ─────────────────────────────

## 走 L2 的点击路径下钻到 target（_pick_tile 的结果）——生产里 L2 → L1 只此一条：
## 点击路径里把 L1 的 back_requested 接到 L2._on_l1_back（ESC 返回靠它），开 L1 后隐藏 L2
func _click_drill(v: Views, target: Dictionary) -> void:
	v.l2._handle_l1_click(v.l2.map_camera.map_to_screen(target.pos))


## 网格列表的实例 id（换包前后是不是同一批）
func _instance_ids(meshes: Array) -> Array:
	var out: Array = []
	for m in meshes:
		out.append((m as Resource).get_instance_id())
	return out


## 网格列表的几何指纹：三角形总数 + 去重后的顶点位置集合。
## 顶点按地图单位的 (x, y) 取（surface 数组是 Vector2 或 Vector3 视构建输入而定），键按
## 1/64 地图单位取整防哈希抖动
func _mesh_signature(meshes: Array) -> Dictionary:
	var tris := 0
	var verts := {}
	for m in meshes:
		if m == null or (m as ArrayMesh).get_surface_count() == 0:
			continue
		var arrays: Array = (m as ArrayMesh).surface_get_arrays(0)
		var raw: Variant = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		tris += idx.size() / 3
		if raw is PackedVector2Array:
			for p in (raw as PackedVector2Array):
				verts[_key(p.x, p.y)] = true
		else:
			for p in (raw as PackedVector3Array):
				verts[_key(p.x, p.y)] = true
	return {"tris": tris, "verts": verts}


## 地区包 political_mesh 的几何指纹（只算被三角形引用到的顶点）
func _pack_signature(pm: Dictionary) -> Dictionary:
	var verts: PackedVector2Array = pm.get("verts", PackedVector2Array())
	var idx: PackedInt32Array = pm.get("idx", PackedInt32Array())
	var set := {}
	for gi in idx:
		set[_key(verts[gi].x, verts[gi].y)] = true
	return {"tris": idx.size() / 3, "verts": set}


func _key(x: float, y: float) -> Vector2:
	return Vector2(roundf(x * 64.0), roundf(y * 64.0))


## 取整键回到地图单位坐标，判是否贴在 context 窗口的某条边上（裁剪交点；容差 1/32 单位）
func _on_window_edge(k: Vector2, win: Rect2) -> bool:
	var p := k / 64.0
	var tol := 0.03
	return absf(p.x - win.position.x) <= tol or absf(p.x - win.end.x) <= tol \
			or absf(p.y - win.position.y) <= tol or absf(p.y - win.end.y) <= tol


## 玩家所在省的邻省里第一个带 L1 数据包的（切省箭头的目标）；没有返回 0
func _neighbor_with_data(api: Node, player: int) -> int:
	for nb in api.get_data().neighbors:
		var label := int((nb as Dictionary).get("label", 0))
		if label > 0 and label != player and api.has_l1_data(label):
			return label
	return 0


## 在地区包里找一块点得中的非玩家省地块：有 L1 数据包，且多边形内存在一点经索引图查询
## 确实落在这块地上（点击路径就靠这一查）。返回 {label, pos}（pos = context 坐标），没有返回空字典
func _pick_tile(data: L2WorldData, player_label: int, api: Node, camera: Node) -> Dictionary:
	for t in data.tiles:
		var label := int((t as Dictionary).get("global_l1_label", 0))
		if label <= 0 or label == player_label or not api.has_l1_data(label):
			continue
		var pos := _interior_point(data, t, label, camera)
		if pos != Vector2.INF:
			return {"label": label, "pos": pos}
	return {}


## 地块内的可点位置：质心、多边形各顶点、各顶点与质心的中点，逐个走一遍
## 「地图 → 屏幕 → 地图」（点击路径同一条换算）再用索引图查证落在这块地上
func _interior_point(data: L2WorldData, tile: Dictionary, label: int, camera: Node) -> Vector2:
	var off := Vector2(data.tiles_offset)
	var to_map := func(p: Vector2) -> Vector2:
		return camera.screen_to_map(camera.map_to_screen(p)) - off if camera != null else p - off
	var ring: Array[Vector2] = []
	var poly: Variant = tile.get("polygon", [])
	if poly is PackedVector2Array:
		for p in poly:
			ring.append(p)
	elif poly is Array:
		for p in poly:
			if p is Vector2:
				ring.append(p)
			elif (p as Array).size() >= 2:
				ring.append(Vector2(float(p[1]), float(p[0])))   # [y, x] → (x, y)
	var c: Array = tile.get("centroid", [])
	var center := Vector2(float(c[1]), float(c[0])) if c.size() >= 2 else Vector2.ZERO   # 质心存 (y, x)
	var candidates: Array[Vector2] = [center]
	for p in ring:
		candidates.append(p)
	for p in ring:
		candidates.append((p + center) * 0.5)
	for p in candidates:
		var hit: Variant = data.query_at_map_pos(to_map.call(p)).get("tile", {})
		if hit is Dictionary and int((hit as Dictionary).get("global_l1_label", -1)) == label:
			return p
	return Vector2.INF


func _sprite_children(node: Node) -> int:
	var n := 0
	for c in node.get_children():
		if c is Sprite2D:
			n += 1
	return n


## lut 的 state_color_changed 上接到 renderer._on_lut_color_changed 的连接数
func _lut_connections(lut: PoliticalLut, renderer: Node) -> int:
	var n := 0
	for c in lut.state_color_changed.get_connections():
		if (c["callable"] as Callable).get_object() == renderer:
			n += 1
	return n


## ⑦：下钻到非玩家所在省的 L1——玩家不在那里，不画「你在这里」（蓝光描边不建、位置标记
## 不可见）。走生产里唯一的 L2 → L1 点击路径；ESC 结束会话切回玩家所在省后两者恢复。
func _test_drill_hides_player_marks() -> void:
	var v := _assemble()
	var api: Node = v.l1.api
	var renderer: Node = v.l1.map_renderer
	_runner.assert_true(api.is_initialized(), "前置：出生 L1 初始化成功")
	# 出生省 = 玩家所在省：默认锚定成立（标记在、描边在）
	_runner.assert_true(renderer._player_visible, "前置：玩家所在省画玩家位置标记")
	_runner.assert_true(renderer._glow_outline.size() >= 3, "前置：玩家所在省建了「你在这里」描边")
	v.l3.open()
	v.l3.open_region(REGION_A)
	var player: int = api.get_current_l1_label()
	var target := _pick_tile(v.l2.data, player, api, v.l2.map_camera)
	_runner.assert_true(not target.is_empty(), "前置：region_001 里有可下钻的非玩家省地块")
	if target.is_empty():
		return
	_click_drill(v, target)
	print("[drill_down] ⑦ 下钻到 #%d（玩家所在省 #%d）：玩家标记=%s、描边点 %d"
			% [int(target.label), player, str(renderer._player_visible), renderer._glow_outline.size()])
	_runner.assert_equal(api.get_current_l1_label(), int(target.label), "前置：已切到点中的地块")
	_runner.assert_false(renderer._player_visible, "下钻包（非玩家所在省）不画玩家位置标记")
	_runner.assert_equal(renderer._glow_outline.size(), 0, "下钻包（非玩家所在省）不建「你在这里」描边")
	v.l1.handle_escape()
	_runner.assert_equal(api.get_current_l1_label(), player, "前置：ESC 后当前 L1 回到玩家所在省")
	print("[drill_down] ⑦ 切回玩家所在省 #%d：玩家标记=%s、描边点 %d"
			% [player, str(renderer._player_visible), renderer._glow_outline.size()])
	_runner.assert_true(renderer._player_visible, "切回玩家所在省：玩家位置标记恢复")
	_runner.assert_true(renderer._glow_outline.size() >= 3, "切回玩家所在省：「你在这里」描边重建")


## ⑧：政权 fill 裁进 context 窗口。渲染坐标 = context 坐标、窗口 = [0, context_size]，
## 三角形全在窗口内 ⇔ 所有角点坐标落在窗口内（矩形是凸的，判角点足够）。
## 生成端的三角网故意覆盖到窗口外的邻省陆地（region_002 顶点最多到 1738 > 1395），不裁就伸出窗口
func _test_political_fill_inside_context() -> void:
	var v := _assemble(false, false)
	var renderer: Node = v.l2.map_renderer
	_runner.assert_true(await _style_settled(), "前置：风格化底图加载出结局")
	for rid in [REGION_A, REGION_B]:
		renderer.set_data(_load_region(rid))
		var data: L2WorldData = renderer._data
		var win := Rect2(Vector2.ZERO, Vector2(data.context_size))
		var meshes: Array = renderer._political_fill_meshes
		var tris := 0
		var worst := 0.0     # 角点越出窗口最远的距离（像素；窗口内为 0）
		for m in meshes:
			if m == null or (m as ArrayMesh).get_surface_count() == 0:
				continue
			var arrays: Array = (m as ArrayMesh).surface_get_arrays(0)
			tris += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			var raw: Variant = arrays[Mesh.ARRAY_VERTEX]
			if raw is PackedVector2Array:
				for p in (raw as PackedVector2Array):
					worst = maxf(worst, _outside(p, win))
			else:
				for p in (raw as PackedVector3Array):
					worst = maxf(worst, _outside(Vector2(p.x, p.y), win))
		print("[drill_down] ⑧ %s：%d 块 fill / %d 三角，角点越出 context 窗口最多 %.2f 像素"
				% [rid, meshes.size(), tris, worst])
		_runner.assert_true(meshes.size() > 0 and tris > 0, "前置：%s 的政权 fill 已建" % rid)
		_runner.assert_true(worst <= 0.01, "%s：政权层所有三角形落在 context 窗口内（越界 %.2f 像素）"
				% [rid, worst])


## 点越出矩形多远（在矩形内返回 0）
func _outside(p: Vector2, r: Rect2) -> float:
	return maxf(maxf(r.position.x - p.x, p.x - r.end.x),
			maxf(r.position.y - p.y, p.y - r.end.y))
