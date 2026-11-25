extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 内景域（P2b 建筑差集）纯逻辑三件套 + 域组件装配。
##
## 覆盖（验收项）：
##   1. def→内景资产映射 34/34（在册数、路径构造、盘上资产存在性）
##   2. 未知 def 回退安全（空路径/0 档/卡名兜底解析）
##   3. 层序/alpha 状态机（OUT→ENTERING→INSIDE→LEAVING 契约值 0.3/0.2s、
##      中途折返不跳变、幂等）
##   4. 落位数学（只缩不放、钉基线公式锁、缩放下限、交互区矩形）
##   5. 域组件装配（真资产单卡登记→幽灵材质换装→回装；零 autoload）

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Catalog := preload("res://modules/hd2d/scripts/interiors/hd2d_interior_catalog.gd")
const InteriorState := preload("res://modules/hd2d/scripts/interiors/hd2d_interior_state.gd")
const Layout := preload("res://modules/hd2d/scripts/interiors/hd2d_interior_layout.gd")
const Interiors := preload("res://modules/hd2d/scripts/interiors/hd2d_interiors.gd")
const WindowMask := preload("res://modules/hd2d/scripts/cards/hd2d_window_mask.gd")
const CARD_SHADER := preload("res://modules/hd2d/shaders/card.gdshader")

var _runner: TestRunner


## 卡呈现域替身：只供内景域消费的窄接口（字段名与真 hd2d_cards 对齐）
class FakeCards:
	var _card_mats: Array[ShaderMaterial] = []
	var _interior_mats: Array[ShaderMaterial] = []
	var _interior_fill_mats: Array[ShaderMaterial] = []
	var _window_mats: Array[ShaderMaterial] = []
	func _card_visual_height(_card: String) -> float:
		return 300.0
	func _card_base_cut(_card: String) -> float:
		return 0.0
	func _cam_basis() -> Basis:
		var t := deg_to_rad(26.0)
		return Basis(Vector3(1, 0, 0), Vector3(0, cos(t), -sin(t)),
			Vector3(0, sin(t), cos(t)))


## 宿主门面替身（interiors.w 声明 Node3D；常量/词汇与真门面同值）
class FakeWorld extends Node3D:
	const TILT_DEG := 26.0
	const CARD_SHADER := preload("res://modules/hd2d/shaders/card.gdshader")
	var _cards: Dictionary = {
		"smithy1_w8": {"def": "smithy1", "cells": 8.0, "units": [382.0, 363.0]},
	}
	var cards := FakeCards.new()
	func _verbose() -> bool:
		return false


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("目录: 映射 34/34 且盘上资产齐", _test_catalog_full)
	_runner.add_test("目录: 未知 def 回退安全", _test_catalog_unknown)
	_runner.add_test("状态机: 进区 1.0→0.3 契约值与落态", _test_state_enter)
	_runner.add_test("状态机: 出区回 1.0 与中途折返", _test_state_exit_reversal)
	_runner.add_test("落位: alpha bbox 扫描", _test_layout_bbox)
	_runner.add_test("落位: 只缩不放与钉基线公式", _test_layout_place)
	_runner.add_test("落位: 缩放下限与交互区矩形", _test_layout_zone)
	_runner.add_test("组件: 单卡登记→换装→回装（真资产）", _test_component_lifecycle)
	_runner.add_test("窗掩码: glow 亮块→白掩码，全黑→null", _test_window_mask)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ── 1. 目录 34/34 ──
func _test_catalog_full() -> void:
	_runner.assert_equal(Catalog.DEFS.size(), 34, "在册 def 数应为 34（管线交付全集）")
	for def: String in Catalog.DEFS.keys():
		var bp := Catalog.back_path(def)
		var fp := Catalog.front_path(def)
		_runner.assert_true(not bp.is_empty() and not fp.is_empty(), "%s 路径非空" % def)
		_runner.assert_true(FileAccess.file_exists(bp), "%s _back 在盘: %s" % [def, bp])
		_runner.assert_true(FileAccess.file_exists(fp), "%s _front 在盘" % def)
		_runner.assert_gt(Catalog.tier_cells(def), 0, "%s 档位>0" % def)


## ── 2. 未知 def 回退 ──
func _test_catalog_unknown() -> void:
	_runner.assert_false(Catalog.has_def("death_star"), "未知 def 不在册")
	_runner.assert_equal(Catalog.back_path("death_star"), "", "未知 def back 路径空串")
	_runner.assert_equal(Catalog.front_path(""), "", "空 def front 路径空串")
	_runner.assert_equal(Catalog.tier_cells("death_star"), 0, "未知 def 档位 0")
	_runner.assert_equal(Catalog.def_of_card("smithy1_w8", {}), "smithy1",
		"无 meta 时卡名前缀解析")
	_runner.assert_equal(Catalog.def_of_card("house_w16", {"def": "house"}), "house",
		"meta.def 字段优先")
	_runner.assert_equal(Catalog.def_of_card("shop", {}), "shop", "无 _w 卡名原样")
	_runner.assert_equal(Catalog.def_of_card("house_f2_w8", {}), "house",
		"层数变体卡名剥 _f<层>")
	_runner.assert_equal(Catalog.def_of_card("shell_wood_f2_w8", {}), "shell_wood",
		"壳体卡名剥 _f<层>")
	_runner.assert_equal(
		Catalog.def_of_card("shell_wood_f2_w8_door_forge", {}), "shell_wood",
		"壳体卡名带开口后缀仍可解析")


## ── 3. 状态机：进区 ──
func _test_state_enter() -> void:
	_runner.assert_equal(InteriorState.ALPHA_INSIDE, 0.3, "契约 alpha=0.3（building 基类同值）")
	_runner.assert_equal(InteriorState.FADE_SEC, 0.2, "契约 Tween 0.2s")
	var st := InteriorState.new()
	_runner.assert_approx(st.alpha(), 1.0, 0.0001, "初始前墙实体 alpha=1")
	_runner.assert_false(st.inside(), "初始不在区内")
	st.enter()
	_runner.assert_true(st.inside(), "enter 后语义在区内")
	st.advance(0.1)
	_runner.assert_approx(st.alpha(), 0.65, 0.0001, "半程 alpha=1−0.5×0.7")
	st.advance(0.1)
	_runner.assert_approx(st.alpha(), 0.3, 0.0001, "满 0.2s 落到 0.3")
	_runner.assert_true(st.inside(), "落态 INSIDE")
	st.enter()
	st.advance(0.05)
	_runner.assert_approx(st.alpha(), 0.3, 0.0001, "INSIDE 幂等（重复 enter 不再降）")


## ── 3b. 状态机：出区/折返 ──
func _test_state_exit_reversal() -> void:
	var st := InteriorState.new()
	st.enter()
	st.advance(0.2)
	_runner.assert_approx(st.alpha(), 0.3, 0.0001, "前置：进区完成")
	st.exit()
	_runner.assert_false(st.inside(), "exit 后语义出区（alpha 尚在回程）")
	st.advance(0.1)
	_runner.assert_approx(st.alpha(), 0.65, 0.0001, "出区半程回 0.65")
	st.advance(0.2)
	_runner.assert_approx(st.alpha(), 1.0, 0.0001, "出区落态回 1.0")
	_runner.assert_false(st.inside(), "落态 OUT")
	# 中途折返：进到 0.65 时立刻出 → 从当前值回升，不跳变
	st.enter()
	st.advance(0.1)
	_runner.assert_approx(st.alpha(), 0.65, 0.0001, "折返前置：半程")
	st.exit()
	st.advance(0.1)
	_runner.assert_approx(st.alpha(), 1.0, 0.0001, "折返后一整段回满")
	# OUT/LEAVING 下 exit 幂等
	st.exit()
	_runner.assert_false(st.inside(), "OUT 态 exit 幂等")


## ── 4a. alpha bbox ──
func _test_layout_bbox() -> void:
	var img := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(8, 56):
		for x in range(16, 48):
			img.set_pixel(x, y, Color(1, 1, 1, 1))
	var r := Layout.alpha_bbox(img)
	_runner.assert_true(r == Rect2i(16, 8, 32, 48), "内容包围盒 = 非透明区（得 %s）" % str(r))
	_runner.assert_true(Layout.alpha_bbox(Image.create_empty(8, 8, false, Image.FORMAT_RGBA8))
		== Rect2i(0, 0, 0, 0), "全透明图 bbox 为空")


## ── 4b. 落位公式 ──
func _test_layout_place() -> void:
	# 画幅 320×200，内容 bbox 底缘在 y=180（中心 100 下方 80px）
	var img := Vector2i(320, 200)
	var bbox := Rect2i(10, 30, 300, 150)
	# 卡 16 格（512px≥内容 300px）与卡可见高 300≥内容 150 → 只缩不放 scale=1
	var p: Dictionary = Layout.place(img, bbox, 16.0, 300.0, 5.0, 1.0, 0.65, 26.0)
	_runner.assert_true(bool(p["ok"]), "正常入参 ok")
	_runner.assert_approx(float(p["scale"]), 1.0, 0.0001, "宽高皆容得下 → 不缩")
	_runner.assert_approx((p["size"] as Vector2).x, 10.0, 0.0001, "quad 宽=320/32")
	# 钉基线：pos = (x, ground+cos·d, z_off−sin·d) − 法向×SEP，d=内容底到画幅中心
	var t := deg_to_rad(26.0)
	var d := (float(bbox.end.y) - 100.0) / 32.0
	var pos: Vector3 = p["pos"]
	_runner.assert_approx(pos.x, 5.0, 0.0001, "画幅中心对卡位 x")
	_runner.assert_approx(pos.y, 0.65 + cos(t) * d - sin(t) * Layout.SEP_CELLS, 0.0001,
		"内容底缘钉 (ground, z_off) + 视轴退避")
	_runner.assert_approx(pos.z, 1.0 - sin(t) * d - cos(t) * Layout.SEP_CELLS, 0.0001,
		"基线 z_off + 退避")
	# 卡 8 格（256px < 内容 300px）→ 按格宽缩入 256/300
	var p2: Dictionary = Layout.place(img, bbox, 8.0, 300.0, 0.0, 0.6, 0.0, 26.0)
	_runner.assert_approx(float(p2["scale"]), 256.0 / 300.0, 0.0001, "卡窄 → 按格宽缩")
	# 卡可见高 60 < 内容 150 → 按高缩（只缩不放双约束取小）
	var p3: Dictionary = Layout.place(img, bbox, 16.0, 60.0, 0.0, 0.6, 0.0, 26.0)
	_runner.assert_approx(float(p3["scale"]), 60.0 / 150.0, 0.0001, "卡矮 → 按可见高缩")
	# 空 bbox → ok=false（未知/坏资产安全回退）
	var p4: Dictionary = Layout.place(img, Rect2i(0, 0, 0, 0), 8.0, 300.0, 0.0, 0.6, 0.0, 26.0)
	_runner.assert_false(bool(p4["ok"]), "空 bbox 拒绝落位")


## ── 4c. 缩放下限/交互区 ──
func _test_layout_zone() -> void:
	var img := Vector2i(320, 200)
	var huge := Rect2i(0, 0, 3200, 200)   # 内容 3200px vs 卡 1 格 32px → 0.01 触下限
	var p: Dictionary = Layout.place(img, huge, 1.0, 300.0, 0.0, 0.6, 0.0, 26.0)
	_runner.assert_approx(float(p["scale"]), Layout.MIN_SCALE, 0.0001, "极端不匹配落缩放下限")
	var r := Layout.zone_rect(10.0, 1.0, 4.5)
	_runner.assert_approx(r.position.x, 10.0 * 24.0 - 4.5 * 24.0, 0.001, "区 x=卡位±半宽")
	_runner.assert_approx(r.position.y, 516.0 + 24.0 - 24.0, 0.001, "区上沿=基线−24")
	_runner.assert_approx(r.size.y, 224.0, 0.001, "区高 224px（门脸带）")


## ── 5. 域组件：真资产单卡全生命周期 ──
func _test_component_lifecycle() -> void:
	var fw := _runner.track_node(FakeWorld.new()) as FakeWorld
	var dom := Interiors.new()
	dom.w = fw
	_runner.assert_true(dom.has_interior_for_card("smithy1_w8"), "smithy1 可接内景")
	_runner.assert_false(dom.has_interior_for_card("moat"), "无资产卡回退否")
	# 实体卡 MeshInstance（常档材质），登记后应建 _back 层与幽灵材质
	var mi := MeshInstance3D.new()
	var nm := ShaderMaterial.new()
	nm.shader = CARD_SHADER
	mi.material_override = nm
	_runner.track_node(mi)
	dom.register_front_card("smithy1_w8", -7.5, 0.45, 0.65, mi)
	_runner.assert_equal(dom.entry_count(), 1, "登记一条")
	_runner.assert_equal(fw.cards._interior_mats.size(), 1, "内景材质单独登记夜档表")
	_runner.assert_equal(fw.cards._card_mats.size(), 1, "幽灵材质入卡昼夜表")
	_runner.assert_equal(fw.cards._interior_fill_mats.size(), 1, "补缝衬底登记夜档表")
	# 补缝衬底与化开同开关：实体态不可见，进区后可见
	var fill: MeshInstance3D = fw.get_node_or_null("Interiors/IntFill_smithy1_w8")
	_runner.assert_not_null(fill, "补缝衬底建出")
	if fill != null:
		_runner.assert_false(fill.visible, "实体态衬底隐藏（不吃檐口透明区）")
	dom.finish_build()
	_runner.assert_not_null(fw.get_node_or_null("InteriorZones"), "交互区容器建出")
	_runner.assert_equal(dom.get_states().size(), 1, "状态快照可得")
	dom.set_inside_index(0, true)
	dom.tick(0.1)
	_runner.assert_true(mi.material_override != nm, "进区换装幽灵材质")
	_runner.assert_lt((mi.material_override as ShaderMaterial).get_shader_parameter("fade"), 1.0,
		"fade 开始下降")
	if fill != null:
		_runner.assert_true(fill.visible, "进区衬底显示（补缝）")
	for i in 10:
		dom.tick(0.05)
	_runner.assert_approx(dom.get_states()[0]["alpha"], 0.3, 0.0001, "tick 聚合落 0.3")
	_runner.assert_approx((mi.material_override as ShaderMaterial).get_shader_parameter("fade"),
		0.3, 0.001, "幽灵 fade=0.3")
	dom.set_inside_index(0, false)
	for i in 10:
		dom.tick(0.05)
	_runner.assert_approx(dom.get_states()[0]["alpha"], 1.0, 0.0001, "出区回 1.0")
	_runner.assert_true(mi.material_override == nm, "回装常档材质")
	if fill != null:
		_runner.assert_false(fill.visible, "出区衬底收回")


## ── 6. 窗玻璃掩码（glow 层派生）──
func _test_window_mask() -> void:
	# 全黑 glow（非自发光材质压黑层）→ 无玻璃 → null
	var black := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	black.fill(Color(0.02, 0.02, 0.02, 1.0))
	_runner.assert_true(WindowMask.build(black) == null, "全黑 glow 无窗格掩码")
	# 一块白窗（> 阈值）；腐蚀/膨胀后中心仍白、四角仍黑
	var glow := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	glow.fill(Color(0.02, 0.02, 0.02, 1.0))
	for y in range(20, 44):
		for x in range(20, 44):
			glow.set_pixel(x, y, Color(1, 1, 1, 1))
	var tex: ImageTexture = WindowMask.build(glow)
	_runner.assert_not_null(tex, "白窗块应生成掩码")
	if tex != null:
		var img := tex.get_image()
		var w := img.get_width()
		var h := img.get_height()
		_runner.assert_gt(w, 1, "掩码图非 1×1 黑图")
		_runner.assert_gt(img.get_pixel(w / 2, h / 2).r, 0.9, "窗格中心为白")
		_runner.assert_lt(img.get_pixel(1, 1).r, 0.1, "角落为黑")
	# 空白输入安全回退
	_runner.assert_true(WindowMask.build(null) == null, "null 输入返回 null")
