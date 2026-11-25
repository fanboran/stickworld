extends Node
## 批量模式完成信号（TestRunner.finish_process 发射，batch_runner 消费）
signal test_done(code: int)
## 单元测试：行桶槽块领还（char_rig_3d 身体两桶的槽位簿记，char_row_bucket.gd）。
##
## 钉死的缺陷：slot_block 的空闲块复用路径不校验容量。换装走「还槽 → 按新部件数
## 重新领」，部件数变多时（无甲 15 件 → 穿甲 29 件）复用了装不下的旧块，写入越过
## 块尾：单角色越过高水位（引擎报错 + 身体行停写），多角色静默写进下一个角色的
## 行块，且复用路径水位不涨、坏了就一直坏。
##
## 覆盖：
##   1. 部件数变多（15→29）复用旧块：必须新拨，容量/缓存/实例数盖住块尾，写行不越界
##   2. 连续换装 8 次：每次领到的块都容得下当次部件数
##   3. 多角色同场：A 扩容不侵占 B/C/D 的块；A 让出的小块仍可被小请求复用
##   4. 还槽纪律：双还防御、复用块释放后可再领
##
## 写行前先断言前置条件（实例数/缓存盖住块尾），不满足即 return：坏版本会在
## slot_rows 里抛「Out of bounds」脚本错误并截断用例——那会凭前段断言以 OK
## 收场（测试框架假绿盲区），先断言让它判 FAIL。

@warning_ignore("shadowed_global_identifier")
const TestRunner := preload("res://tests/core/test_runner.gd")
const RowBucket := preload("res://modules/hd2d/scripts/char_row_bucket.gd")

var _runner: TestRunner


func _ready() -> void:
	_runner = TestRunner.new()
	_runner.add_test("扩容: 部件数 15→29 复用旧块必须新拨，写行不越界", _test_grow_on_reuse)
	_runner.add_test("换装: 连续 8 次每次块容量 ≥ 部件数", _test_eight_swaps)
	_runner.add_test("同场: A 扩容不侵占邻居块，小块可被小请求复用", _test_neighbors_not_clobbered)
	_runner.add_test("还槽: 双还防御 + 复用块释放后可再领", _test_release_discipline)
	_runner.run()
	print(_runner.summary())
	TestRunner.finish_process(self, 0 if _runner.all_passed() else 1)


## ── 1. 扩容 ──
func _test_grow_on_reuse() -> void:
	var b := _make_bucket("grow")
	var base0: int = b.slot_block(15)
	_runner.assert_equal(base0, 0, "首块从 0 起")
	_runner.assert_equal(b.slot_capacity(base0), 15, "容量 = 首拨行数")
	_write(b, base0, 15)
	b.slot_release(base0)
	var base1: int = b.slot_block(29)
	_runner.assert_true(b.slot_capacity(base1) >= 29,
			"扩容后块容量 ≥ 29（实际 %d）" % b.slot_capacity(base1))
	_runner.assert_true(base1 + 29 <= b.high_water, "水位盖住新块")
	_write(b, base1, 29)


## ── 2. 连续换装 ──
func _test_eight_swaps() -> void:
	var b := _make_bucket("swaps")
	var sizes: Array = [15, 29, 15, 29, 19, 29, 19, 15]
	var base: int = -1
	for i in sizes.size():
		if base >= 0:
			b.slot_release(base)
		var n: int = int(sizes[i])
		base = b.slot_block(n)
		_runner.assert_true(b.slot_capacity(base) >= n,
				"第 %d 次换装（%d 件）块容量 %d ≥ 部件数" % [i + 1, n, b.slot_capacity(base)])
		_write(b, base, n)
	b.slot_release(base)
	_runner.assert_true(b._slot_live.is_empty(), "全还后无在役块")


## ── 3. 多角色同场 ──
func _test_neighbors_not_clobbered() -> void:
	var b := _make_bucket("multi")
	var bases: Array = []
	for i in 4:
		var base: int = b.slot_block(15)
		bases.append(base)
		_write(b, base, 15)
	_runner.assert_equal(bases, [0, 15, 30, 45], "四角色各领一块 15 行")
	# A（块 0）换装变 29 件：旧块容量 15 不够 → 必须新拨到全部在役块之后，
	# 不得复用块 0 把第 15~28 行写进 B 的块
	b.slot_release(bases[0])
	var grown: int = b.slot_block(29)
	_runner.assert_true(grown >= 60, "扩容块新拨在全部在役块之后（实际 base=%d）" % grown)
	_runner.assert_true(b.slot_capacity(grown) >= 29, "扩容块容量够")
	_write(b, grown, 29)
	for i in range(1, 4):
		_runner.assert_true(b._slot_live.has(bases[i]), "邻居 %d 的块仍在役" % i)
		_runner.assert_equal(int(b._slot_live.get(bases[i], -1)), 15, "邻居 %d 的占用行数不变" % i)
	# A 让出的 15 行小块仍能被小请求复用（池不漏水）
	var small: int = b.slot_block(12)
	_runner.assert_equal(small, bases[0], "12 行请求复用容量 15 的空闲块")
	_write(b, small, 12)


## ── 4. 还槽纪律 ──
func _test_release_discipline() -> void:
	var b := _make_bucket("release")
	var big: int = b.slot_block(20)
	b.slot_release(big)
	b.slot_release(big)
	_runner.assert_equal(b._slot_free.count(big), 1, "双还只入池一次")
	var small: int = b.slot_block(8)
	_runner.assert_equal(small, big, "小请求复用大块")
	_write(b, small, 8)
	b.slot_release(small)
	_runner.assert_false(b._slot_live.has(big), "复用块释放后不在役")
	_runner.assert_true(b.slot_block(8) == big, "释放后可再领")


# ─────────────────────────────── 内部 ────────────────────────────────

## 建一个槽位桶（不进场景树；空 ArrayMesh 只为满足 MultiMesh 装配）
func _make_bucket(bucket_name: String) -> Node:
	var b: Node = RowBucket.new()
	_runner.track_node(b)
	b._setup(bucket_name, ArrayMesh.new(), null, true)
	b.uses_slots = true
	return b


## 往 [base, base+n) 写 n 行。前置条件先断言，不满足即 return（见类头）。
func _write(b: Node, base: int, n: int) -> void:
	var tail: int = base + n
	_runner.assert_true(int(b.mm.instance_count) >= tail,
			"实例数盖住块尾（%d ≥ %d）" % [b.mm.instance_count, tail])
	_runner.assert_true(b._col_cache.size() >= tail and b._cus_cache.size() >= tail,
			"色/自定义缓存盖住块尾（%d ≥ %d）" % [b._col_cache.size(), tail])
	if int(b.mm.instance_count) < tail or b._col_cache.size() < tail:
		return
	var xfs: Array = []
	var cols: Array = []
	var cuss: Array = []
	for i in n * 2:
		xfs.append(Transform3D(Basis.IDENTITY, Vector3(float(i), 0.0, 0.0)))
		cols.append(Color.WHITE)
		cuss.append(Color(0.1, 0.1, 0.5, 1.0))
	b.slot_rows(base, xfs, cols, cuss, n, 0)
