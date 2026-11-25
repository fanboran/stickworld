extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：关节图集规格申报（char_rig_3d_skin.build_specs）与重烘判定。
##
## 钉死的缺陷：图集规格申报序曾是「可见件在前、其余护甲追加在后」——可见集随
## 换装变，规格序跟着变，指纹变 = 每次换装都重烘（实测单次 124~166ms 主线程
## 卡顿）。修后规格走规范序（身体件树序 + 护甲件部件表序），与可见集无关。
##
## 覆盖：
##   1. 规范序：任意皮肤下规格逐字相同（换装不改指纹）
##   2. 全量：规格数 = 2×（身体件 + 部件表条数），名字唯一、含全部护甲件
##   3. 重烘判定：同集合重复申报不重烘；格位集合真变（描边宽档切换）只烘一次
##   4. 规范序稳定：同一皮肤两次收集逐字相同（树序/表序都不依赖遍历偶然性）
##
## 搭法：假宿主（只带 _parts/_eff_q）+ 真部件（Armor.build/apply 真建节点）+
## 真覆盖序（SkinDomain.reorder_parts）——测的是生产用的同一函数；
## 重烘判定用计数替身覆盖 _bake（headless 无 frame_post_draw，真烘不会返回）。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const Armor := preload("res://modules/stick_rig/scripts/stickman_armor.gd")
const SkinDomain := preload("res://modules/hd2d/scripts/char_stage/char_rig_3d_skin.gd")
const JointAtlas := preload("res://modules/hd2d/scripts/char_joint_atlas.gd")

var _runner: TestRunner


## 假宿主：build_specs 只读这三个成员
class FakeHost:
	extends RefCounted
	var _parts: Array = []
	var _eff_q := 1.5


## 假部件：字段与 char_rig_3d.Part 同名同义（build_specs 鸭子读取）
class FakePart:
	extends RefCounted
	var cont: Node2D = null
	var fill_l: Line2D = null
	var fill_p: Polygon2D = null
	var length := 0.0
	var r_fill := 0.0


## 计数图集：只数 _bake 次数，不做真烘焙
class CountingAtlas:
	extends "res://modules/hd2d/scripts/char_joint_atlas.gd"
	var bakes := 0

	func _bake(_specs: Array) -> void:
		bakes += 1
		_baking = false


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("规范序: 任意皮肤下规格逐字相同", _test_specs_skin_invariant)
	_runner.add_test("全量: 规格数 = 2×(身体件+部件表)，名字唯一", _test_specs_complete)
	_runner.add_test("重烘: 同集合不重烘，集合变只烘一次", _test_ensure_bakes_once_per_set)
	_runner.add_test("稳定: 同一皮肤两次收集逐字相同", _test_specs_deterministic)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ── 1. 规范序 ──
func _test_specs_skin_invariant() -> void:
	var skins: Array = [
		{},
		{"head": 1, "chest": 1, "legs": 1},
		{"head": 2, "chest": 2, "legs": 2},
		{"head": 3, "chest": 3, "legs": 3},
		{"head": 3, "chest": 0, "legs": 0},
		{"head": 0, "chest": 2, "legs": 3},
	]
	var first := ""
	for skin: Dictionary in skins:
		var h := _make_host(skin)
		var text := str(SkinDomain.build_specs(h))
		if first.is_empty():
			first = text
		else:
			_runner.assert_true(text == first, "皮肤 %s 下规格与无甲逐字相同" % str(skin))
	_runner.assert_false(first.is_empty(), "规格非空")


## ── 2. 全量 ──
func _test_specs_complete() -> void:
	var h := _make_host({"head": 3, "chest": 3, "legs": 3})
	var specs: Array = SkinDomain.build_specs(h)
	var n_body: int = _count_body(h._parts)
	_runner.assert_gt(float(n_body), 0.0, "有身体件")
	_runner.assert_equal(specs.size(), 2 * (n_body + Armor.PARTS.size()),
			"规格数 = 2×(身体件 %d + 部件表 %d)" % [n_body, Armor.PARTS.size()])
	var names := {}
	for s: Dictionary in specs:
		var n: String = str(s["name"])
		_runner.assert_false(names.has(n), "规格名唯一: " + n)
		names[n] = true
	# 每个部件表条目都有填充格位与描边格位（与 refresh_statics 的键名公式同源）
	for desc: Dictionary in Armor.PARTS:
		var base: String = str(desc["name"])
		_runner.assert_true(names.has(base), "含填充格位: " + base)
		_runner.assert_true(names.has(SkinDomain.stroke_key(base)), "含描边格位: " + base)


## ── 3. 重烘判定 ──
func _test_ensure_bakes_once_per_set() -> void:
	var atlas: Node = CountingAtlas.new()
	_runner.track_node(atlas)
	var h := _make_host({})
	var specs_a: Array = SkinDomain.build_specs(h)
	atlas.ensure(specs_a)
	_runner.assert_equal(atlas.bakes, 1, "首烘一次")
	# 换装（可见集变）后的规格：同集合 → 不重烘
	var specs_b: Array = SkinDomain.build_specs(_make_host({"head": 3, "chest": 3, "legs": 3}))
	atlas.ensure(specs_b)
	_runner.assert_equal(atlas.bakes, 1, "换装后重复申报不重烘")
	# 格位集合真变（描边宽档切换：描边格位加宽量变）→ 恰好再烘一次
	h._eff_q = 2.5
	var specs_c: Array = SkinDomain.build_specs(h)
	_runner.assert_true(atlas.fingerprint(specs_c) != atlas.fingerprint(specs_a),
			"描边档切换改变指纹")
	atlas.ensure(specs_c)
	_runner.assert_equal(atlas.bakes, 2, "集合变烘一次")
	atlas.ensure(specs_c)
	_runner.assert_equal(atlas.bakes, 2, "同集合再申报不重烘")


## ── 4. 稳定 ──
func _test_specs_deterministic() -> void:
	var a := str(SkinDomain.build_specs(_make_host({"head": 3, "chest": 3, "legs": 2})))
	var b := str(SkinDomain.build_specs(_make_host({"head": 3, "chest": 3, "legs": 2})))
	_runner.assert_true(a == b, "同一皮肤两次收集逐字相同")


# ─────────────────────────────── 内部 ────────────────────────────────

## 按 skin 建一个假宿主：真护甲部件（Armor.build/apply）+ 两件合成身体件，
## 经生产同款 reorder_parts 排序后放进 _parts
func _make_host(skin: Dictionary) -> FakeHost:
	var root := _runner.track_node(Node2D.new()) as Node2D
	var bones: Dictionary = {}
	for bid: int in Armor.BONE_IDS.values():
		var b := Node2D.new()
		b.name = "bone_%d" % bid
		root.add_child(b)
		bones[bid] = b
	var parts: Dictionary = Armor.build(root, bones)
	Armor.apply(parts, skin)
	var list: Array = []
	for key: String in parts:
		var rec: Dictionary = parts[key]
		var cont: Node2D = rec["cont"]
		if not cont.visible:
			continue
		var fp := FakePart.new()
		fp.cont = cont
		var fill: Node = rec["fill"]
		if fill is Line2D:
			fp.fill_l = fill
			var pts: PackedVector2Array = fp.fill_l.points
			fp.length = absf(pts[pts.size() - 1].x - pts[0].x)
		else:
			fp.fill_p = fill
			fp.r_fill = (fp.fill_p.polygon[0] as Vector2).length()
		list.append(fp)
	list.append(_body_line("sprite_3"))
	list.append(_body_circle("sprite_10"))
	var h := FakeHost.new()
	h._parts = SkinDomain.reorder_parts(list)
	return h


func _body_line(part_name: String) -> FakePart:
	# 合成件一律交 runner 追踪：不追踪会在进程退出时泄漏（CanvasItem RID + 实例）
	var cont := _runner.track_node(Node2D.new()) as Node2D
	cont.name = part_name
	var fill := Line2D.new()
	fill.name = "fill"
	fill.points = PackedVector2Array([Vector2(-34.5, 0), Vector2(34.5, 0)])
	fill.width = 23.0
	cont.add_child(fill)
	var p := FakePart.new()
	p.cont = cont
	p.fill_l = fill
	p.length = 69.0
	return p


func _body_circle(part_name: String) -> FakePart:
	var cont := _runner.track_node(Node2D.new()) as Node2D
	cont.name = part_name
	var fill := Polygon2D.new()
	fill.name = "fill"
	# 圆顶点自备（不依赖护甲脚本内部助手；40 边、首顶点在 +x）
	var pts := PackedVector2Array()
	for i in range(40):
		pts.append(Vector2(cos(TAU * float(i) / 40.0), sin(TAU * float(i) / 40.0)) * 23.0)
	fill.polygon = pts
	cont.add_child(fill)
	var p := FakePart.new()
	p.cont = cont
	p.fill_p = fill
	p.r_fill = 23.0
	return p


func _count_body(parts: Array) -> int:
	var n := 0
	for p in parts:
		if not String(p.cont.name).begins_with(Armor.PREFIX):
			n += 1
	return n
