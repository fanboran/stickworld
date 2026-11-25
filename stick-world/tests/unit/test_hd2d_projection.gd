extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：HD-2D 投影协议（视觉域坐标变换唯一出口）。
## 1. 压缩数学（Hd2dProjection）：k=sinθ 锚点值 + 正逆 round-trip 恒等
## 2. MapBase 恒等协议：2D 图三方法恒等、悬浮框=Range 原框（2D 行为不变线）
## 3. Hd2dStreetMap 覆写：mock 压缩率驱动真实地图方法（不入树、不装配 3D 世界），
##    验证 remap/unmap 互逆、悬浮框 billboard 几何（脚线锚定+深度缩放）、
##    _hd 未就绪回退 2D 恒等
## 4. Hd2dPlacement 落位换算（画布域 ↔ 场景域 / 视觉域薄壳）：基线锚点、方向、卡面宽

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
## billboard 几何真相源（随身特效抬升常量的同步对象）：角色视觉宿主
const CharRig3D := preload("res://modules/hd2d/scripts/char_rig_3d.gd")
## 骨架场景真相源（RIG_SCENE 必须取自此，禁跨模块裸路径字面量）
const StickRigAPI := preload("res://modules/stick_rig/api.gd")

var _runner: TestRunner


class MockHd extends Node3D:
	## 替身 3D 世界：只暴露压缩率读数（k=0.5 便于心算断言）
	func get_ground_squash() -> float:
		return 0.5


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("压缩率: k=sinθ 锚点值", _test_squash_k)
	_runner.add_test("round-trip: 正逆互为精确逆", _test_round_trip)
	_runner.add_test("MapBase: 2D 恒等协议", _test_map_base_identity)
	_runner.add_test("Hd2dPlacement: 画布域↔场景域锚点/方向/卡面宽/视觉域薄壳", _test_placement_anchors)
	_runner.add_test("Hd2dStreetMap: remap/unmap 互逆（mock k）", _test_street_remap_round_trip)
	_runner.add_test("Hd2dStreetMap: 悬浮框 billboard 几何", _test_street_hover_rect)
	_runner.add_test("Hd2dStreetMap: _hd 未就绪回退 2D 恒等", _test_street_fallback_identity)
	_runner.add_test("随身特效抬升: 协议口径 + billboard 几何同步", _test_fx_anchor_lift)
	_runner.add_test("实体碰撞箱: origin 空间贴脚线门控", _test_entity_collider_origin_space)
	_runner.add_test("billboard 骨架场景来源与存在性", _test_rig_scene_source)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


func _test_squash_k() -> void:
	_runner.assert_approx(Hd2dProjection.squash_k(), 0.4384, 0.001, "k=sin26°≈0.438（§4.2）")


func _test_round_trip() -> void:
	var k: float = Hd2dProjection.squash_k()
	# 锚线已从常量 WALK_FRONT_Y 改为实例级 walk_front_y（24px 换轨时删常量；
	# _ready 前取声明默认 970.5）——读生产默认值当锚，round-trip 对任意锚恒等
	var anchor := Hd2dStreetMap.new()
	var front: float = anchor.walk_front_y
	anchor.free()
	for y: float in [front, 1000.0, 800.0, 688.0, 472.6]:
		var v := Hd2dProjection.ground_to_visual_y(y, k, front)
		var back := Hd2dProjection.visual_to_ground_y(v, k, front)
		_runner.assert_approx(back, y, 0.0001, "y=%s 正逆恒等" % y)


func _test_map_base_identity() -> void:
	var map := MapBase.new()
	var p := Vector2(123.0, 800.0)
	_runner.assert_true(map.remap_fx_pos(p) == p, "2D remap 恒等")
	_runner.assert_true(map.unmap_fx_pos(p) == p, "2D unmap 恒等")
	var rect := map.entity_hover_rect(Vector2(8.5, 9.5), Vector2(90, 277), map)
	_runner.assert_true(rect == Rect2(Vector2(-36.5, -129.0), Vector2(90, 277)),
			"2D 悬浮框 = Range 原框（行为不变线）")
	map.free()


func _make_street_map() -> Hd2dStreetMap:
	var map := Hd2dStreetMap.new()
	map._hd = _runner.track_node(MockHd.new())
	return map


## 落位换算（契约 §一~§二）：G ↔ S 的基线锚点、往返恒等、三条方向断言、
## 卡面宽换算、视觉域薄壳与地图基线同步——改相机/换轨/改基线时的防回归锚
func _test_placement_anchors() -> void:
	_runner.assert_approx(Hd2dPlacement.ground_z(516.0), 0.0, 0.0001, "基线 y=516 → z=0")
	_runner.assert_approx(Hd2dPlacement.ground_z(1284.0), 32.0, 0.0001, "战场出生线 y=1284 → z=32")
	_runner.assert_approx(Hd2dPlacement.ground_y(32.0), 1284.0, 0.0001, "z=32 → y=1284")
	for z: float in [-6.73, 0.0, 18.94, 93.1]:
		_runner.assert_approx(Hd2dPlacement.ground_z(Hd2dPlacement.ground_y(z)), z, 0.0001,
				"往返恒等 z=%s" % z)
	var s: Vector3 = Hd2dPlacement.to_3d(Vector2(400.0, 1284.0))
	_runner.assert_approx(s.x, 400.0 / 24.0, 0.0001, "x = gx / 24")
	_runner.assert_approx(s.y, 0.0, 0.0001, "缺省高度 0 = 踩地")
	_runner.assert_true(Hd2dPlacement.to_3d(Vector2(480.0, 516.0)).x
			> Hd2dPlacement.to_3d(Vector2(0.0, 516.0)).x, "画布 x 大 → 场景 x 大（屏幕右）")
	_runner.assert_true(Hd2dPlacement.ground_z(1000.0) > Hd2dPlacement.ground_z(600.0),
			"画布 y 大 → 场景 z 大（近 = 屏幕下）")
	_runner.assert_approx(Hd2dPlacement.to_3d(Vector2(0.0, 516.0), 3.0).y, 3.0, 0.0001, "高度向上")
	_runner.assert_approx(Hd2dPlacement.card_width_px(382.0), 286.5, 0.01, "house_w8 卡面宽 286.5px")
	var p := Vector2(120.0, 900.0)
	var m2 := MapBase.new()
	_runner.assert_true(Hd2dPlacement.to_visual(m2, p) == p, "2D 图 to_visual 恒等")
	m2.free()
	var sm := _make_street_map()
	_runner.assert_true(Hd2dPlacement.to_visual(sm, p) == sm.remap_fx_pos(p),
			"HD-2D 图 to_visual = remap_fx_pos")
	_runner.assert_approx(sm.depth_y_min, Hd2dPlacement.DEFAULT_BASE_PX, 0.0001, "地图纵深基线 = 换算基线")
	_runner.assert_approx(sm.walk_back_y, Hd2dPlacement.DEFAULT_BASE_PX, 0.0001, "行走带深界 = 基线")
	sm.free()
	_runner.assert_true(Hd2dPlacement.to_screen(null, Vector3.ZERO) == Vector2.ZERO, "空相机 → 零")


func _test_street_remap_round_trip() -> void:
	var map := _make_street_map()
	# 锚线读被测实例（24px 换轨后 WALK_FRONT_Y 常量已删，锚线改实例级 walk_front_y；
	# 未入树 _ready 不跑 → 即声明默认 970.5，与 remap/unmap 内部取值同源）
	var front: float = map.walk_front_y
	for y: float in [front, 1100.0, 800.0, 700.0]:
		var v := map.remap_fx_pos(Vector2(50.0, y))
		_runner.assert_approx(v.x, 50.0, 0.0001, "x 恒等（俯角只压纵深）")
		_runner.assert_approx(v.y, front - (front - y) * 0.5, 0.0001, "k 压缩式 y=%s" % y)
		var back := map.unmap_fx_pos(v)
		_runner.assert_approx(back.y, y, 0.0001, "经图方法正逆恒等 y=%s" % y)
	map.free()


func _test_street_hover_rect() -> void:
	var map := _make_street_map()
	var ent := Node2D.new()
	map.add_child(ent)
	ent.position = Vector2(100.0, 800.0)
	var rect := map.entity_hover_rect(Vector2(108.5, 809.5), Vector2(90.0, 277.0), ent)
	var ds: float = map.depth_scale_at(800.0)
	var foot_v: float = map.remap_fx_pos(Vector2(0.0, 800.0)).y
	_runner.assert_approx(rect.end.y, foot_v, 0.0001, "底边贴视觉脚线（origin=脚）")
	_runner.assert_approx(rect.get_center().x, 100.0, 0.0001, "x 以 origin 居中（billboard 无朝向偏移）")
	_runner.assert_approx(rect.size.x, 90.0 * ds, 0.0001, "宽随深度缩放（Range 宽口径）")
	_runner.assert_approx(rect.size.y, Hd2dStreetMap.BILLBOARD_BODY_H_PX * ds, 0.0001,
			"高=billboard 视觉身高 156（非 Range 2D 全身高 277）")
	_runner.assert_approx(rect.get_center().y, foot_v - Hd2dStreetMap.BILLBOARD_BODY_H_PX * ds * 0.5,
			0.0001, "框心=半身高（脚下线框裁决：选中/悬浮锚身体中心）")
	map.free()   # ent 为 map 子节点，随 map 一并释放（勿二次 free）


func _test_street_fallback_identity() -> void:
	var map := Hd2dStreetMap.new()   # 不入树/未 _ready：_hd 为 null
	var p := Vector2(50.0, 800.0)
	_runner.assert_true(map.remap_fx_pos(p) == p, "未就绪 remap 恒等")
	var rect := map.entity_hover_rect(Vector2(8.5, 9.5), Vector2(90, 277), map)
	_runner.assert_true(rect == Rect2(Vector2(-36.5, -129.0), Vector2(90, 277)),
			"未就绪悬浮框回退 2D 恒等")
	map.free()


func _test_entity_collider_origin_space() -> void:
	# 物理脚印口径门控（stickman_entity origin 空间）：2D=箱跟脚 origin+foot_offset
	# （origin=髋部语义）；origin 空间（HD-2D）=箱居 origin（视觉脚线）——
	# 否则物理脚印悬在视觉脚线前方，停位与视觉脱节（创始人 2026-09-16）
	var scene: PackedScene = preload("res://modules/units/scenes/stickman_entity.tscn")
	var ent: Node2D = scene.instantiate()
	add_child(ent)
	var col: CollisionShape2D = ent.get_node("Collider") as CollisionShape2D
	var foot_offset: float = ent.foot_offset
	_runner.assert_approx(col.position.y, foot_offset, 0.001,
			"默认 2D 口径：箱跟脚 origin+foot_offset")
	ent.set_ground_constraints(0.0, 1294.0, -1000.0, 1000.0, true)
	_runner.assert_approx(col.position.y, 0.0, 0.001,
			"origin 空间：物理脚印贴脚线（箱居 origin）")
	ent.set_ground_constraints(0.0, 1294.0, -1000.0, 1000.0, false)
	_runner.assert_approx(col.position.y, foot_offset, 0.001, "翻回 2D 口径：箱回脚位")
	remove_child(ent)
	ent.free()


## billboard 骨架场景来源闸：RIG_SCENE 必须取自 stick_rig api 出口常量，且该场景
## 真实存在。回归背景——模块迁移（stick_rig 抽出）后此处曾残留跨模块裸路径字面量，
## 指向已删除的 modules/units/scenes/stickman_test.tscn：build() 在 load 出 null 后
## 中途空指针返回，角色 quad 拿到 null material_override，被引擎默认材质画成**灰方块**
## （街上行走的村民全体变灰块），且不报任何可见错误。改经 api 出口 + 本断言双保险。
func _test_rig_scene_source() -> void:
	_runner.assert_true(CharRig3D.RIG_SCENE_PATH == StickRigAPI.RIG_SCENE_PATH,
			"RIG_SCENE 取 stick_rig api 出口（禁跨模块裸路径字面量）")
	_runner.assert_true(ResourceLoader.exists(CharRig3D.RIG_SCENE_PATH),
			"骨架场景存在: " + CharRig3D.RIG_SCENE_PATH)
	_runner.assert_true(load(CharRig3D.RIG_SCENE_PATH) is PackedScene,
			"骨架场景可加载为 PackedScene")


func _test_fx_anchor_lift() -> void:
	# 随身特效锚点抬升（铁律 2 的落地点）：2D 图原点=髋 → 0；HD-2D 图原点=视觉
	# 脚线 → billboard 髋高（命中飘字/挥砍弧据此抬到身体，不被压到脚面）
	var base := MapBase.new()
	_runner.assert_approx(base.fx_anchor_lift(), 0.0, 0.0001, "2D 图抬升恒 0")
	base.free()
	var map := _make_street_map()
	_runner.assert_approx(map.fx_anchor_lift(), Hd2dStreetMap.BILLBOARD_HIP_H_PX, 0.0001,
			"HD-2D 图抬升 = billboard 髋高")
	map.free()
	var fresh := Hd2dStreetMap.new()
	_runner.assert_approx(fresh.fx_anchor_lift(), 0.0, 0.0001, "_hd 未就绪回退 0")
	fresh.free()
	# 同步断言：常量必须等于 billboard 脚线以上到髋的几何（FOOT_ANCHOR 量到脚墨迹，
	# billboard 按脚墨迹落 FOOT_ROW）——改角色宿主（char_rig_3d）几何时本值必须同步
	_runner.assert_approx(Hd2dStreetMap.BILLBOARD_HIP_H_PX,
			CharRig3D.FOOT_ANCHOR.y * CharRig3D.RIG_SCALE, 0.01,
			"BILLBOARD_HIP_H_PX = FOOT_ANCHOR.y × RIG_SCALE（billboard 髋高）")
