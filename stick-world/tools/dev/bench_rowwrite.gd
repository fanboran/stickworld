extends Node
## 行写热环微基准（dev 工装，headless）：判定「每行成本」由哪一段构成，并
## 同进程对比两套实现变体（免疫共享机器负载漂移——同一进程内连续量）。
##
## 被测对象 = char_rig_3d_batch._write_body 的等价工作量：38 行/单位
## （19 部件 × 描边+填充）。变体：
##   V0 legacy  每次 Transform2D 累乘 + 逐部件脚本属性读（现状）
##   V1 folded  骨骼级折叠（每骨 e1/e2/a0）+ 部件静态量打包（PackedVector2Array）
##   V1s        V1 但跳过 setter（隔离数学/读取段成本）
##   V0s        V0 但跳过 setter
## 另有 MultiMesh.buffer 整包赋值对照（前批只按「格式风险」排除，未量过速度）。
##
## 用法：godot --headless --path stick-world res://tools/dev/bench_rowwrite.tscn

const ROWS_PER_UNIT := 38
const UNITS := 96

## 模拟 rig 部件（V0 走脚本属性读——与 char_rig_3d.Part 同形）
class FakePart:
	var pidx := 0
	var cont_xf := Transform2D()
	var cs_s := Vector2.ONE
	var cs := Vector2.ONE
	var cus_s := Color.BLACK
	var cus_b := Color.BLACK
	var col_body := Color.WHITE


var _parts: Array = []
## V1 静态打包（每部件一套；行序 2i/2i+1）
var _rw_pidx := PackedInt32Array()
var _rw_c0s := PackedVector2Array()
var _rw_c1s := PackedVector2Array()
var _rw_c0f := PackedVector2Array()
var _rw_c1f := PackedVector2Array()
var _rw_off := PackedVector2Array()
var _rw_cus_s: Array = []
var _rw_cus_f: Array = []
var _rw_col_f: Array = []
## 骨骼累乘结果与折叠缓存
var _acc: Array = []
var _bones_n := 10
var _be1 := PackedVector3Array()
var _be2 := PackedVector3Array()
var _ba0 := PackedVector3Array()
var _bbase := PackedVector3Array()
## 行组装缓冲
var _rows_xf: Array = []
var _rows_col: Array = []
var _rows_cus: Array = []
var _mm: MultiMesh
## 每骨部件分配（pidx 值域 0..9）
func _ready() -> void:
	_build_parts()
	_build_mm()
	var r0 := _bench("V0 legacy 全通道", _run_v0)
	var r1 := _bench("V1 folded 全通道", _run_v1)
	var r0s := _bench("V0 legacy 仅组装", _run_v0_no_set)
	var r1s := _bench("V1 folded 仅组装", _run_v1_no_set)
	var rb := _bench("buffer 整包（20f/行，GDScript 逐元素）", _run_buffer)
	var per := float(UNITS * ROWS_PER_UNIT)
	print("[BenchRow] 每行成本（µs/行，%d 单位 × %d 行 = %d 行/轮）" % [UNITS, ROWS_PER_UNIT, int(per)])
	print("[BenchRow]   V0 legacy 全通道 %6.3f   仅组装 %6.3f" % [r0 / per, r0s / per])
	print("[BenchRow]   V1 folded 全通道 %6.3f   仅组装 %6.3f" % [r1 / per, r1s / per])
	print("[BenchRow]   buffer 整包       %6.3f" % [rb / per])
	print("[BenchRow] 整帧折算（96 单位同帧全写）: V0=%.2fms V1=%.2fms" % [r0 / 1000.0, r1 / 1000.0])
	get_tree().quit(0)


func _build_parts() -> void:
	_rows_xf.resize(ROWS_PER_UNIT)
	_rows_col.resize(ROWS_PER_UNIT)
	_rows_cus.resize(ROWS_PER_UNIT)
	for i in UNITS:
		var unit: Array = []
		for j in 19:
			var p := FakePart.new()
			p.pidx = (i * 7 + j) % 10
			p.cont_xf = Transform2D(Vector2(0.98, 0.05 * float(j % 3)),
					Vector2(-0.05 * float(j % 3), 0.98), Vector2(float(j), 141.0))
			p.cs_s = Vector2(1.2, 1.2)
			p.cs = Vector2(1.0, 1.0)
			p.cus_s = Color(0.1 * float(j), 0.2, 0.3, 0.4)
			p.cus_b = Color(0.11 * float(j), 0.21, 0.31, 0.41)
			p.col_body = Color(0.9, 0.85, 0.8, 1.0)
			unit.append(p)
			_rw_pidx.append(p.pidx)
			_rw_c0s.append(p.cont_xf.x * p.cs_s.x)
			_rw_c1s.append(p.cont_xf.y * p.cs_s.y)
			_rw_c0f.append(p.cont_xf.x * p.cs.x)
			_rw_c1f.append(p.cont_xf.y * p.cs.y)
			_rw_off.append(p.cont_xf.origin)
			_rw_cus_s.append(p.cus_s)
			_rw_cus_f.append(p.cus_b)
			_rw_col_f.append(p.col_body)
		_parts.append(unit)
	for i in _bones_n:
		_acc.append(Transform2D(Vector2(0.99, 0.12), Vector2(-0.12, 0.99),
				Vector2(float(i) * 2.0, float(i) * 3.0)))
	_be1.resize(_bones_n)
	_be2.resize(_bones_n)
	_ba0.resize(_bones_n)
	_bbase.resize(_bones_n)


func _build_mm() -> void:
	var mmi := MultiMeshInstance3D.new()
	add_child(mmi)
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	_mm.mesh = load("res://modules/hd2d/scripts/char_direct_buckets.gd").get_quad3d()
	_mm.instance_count = UNITS * ROWS_PER_UNIT
	mmi.multimesh = _mm


func _bench(label: String, fn: Callable) -> float:
	var samples: Array[float] = []
	for r in 11:
		var t0 := Time.get_ticks_usec()
		fn.call()
		samples.append(float(Time.get_ticks_usec() - t0))
	samples.sort()
	var v: float = samples[samples.size() / 2]
	print("[BenchRow] %-36s 中位 %8.1f µs" % [label, v])
	return v


# ── 折算参数定格（两变体共用）──
const SFX := -1.0
const FS := 0.0125
const CT := 0.8988
const ST := 0.4384
const ANCHOR := Vector2(3.0, 141.0)
const ZB := -0.06


## V0：现状语义（逐部件 Transform2D 累乘 + 脚本属性读 + 逐行 setter）
func _run_v0() -> void:
	_run_v0_core(true)


func _run_v0_no_set() -> void:
	_run_v0_core(false)


func _run_v0_core(with_set: bool) -> void:
	var normal := Vector3(0.0, ST, CT)
	var zbv := Vector3(0.0, ZB * ST, ZB * CT)
	for u in UNITS:
		var parts: Array = _parts[u]
		var k := 0
		for p in parts:
			var xf: Transform2D = _acc[p.pidx] * p.cont_xf
			var ox := SFX * (xf.origin.x - ANCHOR.x)
			var oy := -FS * (xf.origin.y - ANCHOR.y)
			var axx := SFX * xf.x.x
			var axy := -FS * xf.x.y
			var ayx := SFX * xf.y.x
			var ayy := -FS * xf.y.y
			var row_origin := Vector3(ox, oy * CT, -oy * ST)
			var cs_s: Vector2 = p.cs_s
			_rows_xf[k] = Transform3D(
					Basis(Vector3(axx * cs_s.x, axy * CT * cs_s.x, -axy * ST * cs_s.x),
							Vector3(ayx * cs_s.y, ayy * CT * cs_s.y, -ayy * ST * cs_s.y),
							normal), row_origin + zbv)
			_rows_col[k] = Color.WHITE
			_rows_cus[k] = p.cus_s
			k += 1
			var cs: Vector2 = p.cs
			_rows_xf[k] = Transform3D(
					Basis(Vector3(axx * cs.x, axy * CT * cs.x, -axy * ST * cs.x),
							Vector3(ayx * cs.y, ayy * CT * cs.y, -ayy * ST * cs.y),
							normal), row_origin)
			_rows_col[k] = p.col_body
			_rows_cus[k] = p.cus_b
			k += 1
		if with_set:
			_flush_rows(u, 0.0)
			_flush_rows(u, 1.0)


## V1：骨骼级折叠（每骨一次）+ 部件静态打包（Packed 索引读）
func _run_v1() -> void:
	_run_v1_core(true)


func _run_v1_no_set() -> void:
	_run_v1_core(false)


func _run_v1_core(with_set: bool) -> void:
	# 骨骼折叠：每骨 12 标量 → e1/e2/a0（方向基列折上仰平面）
	for i in _bones_n:
		var a: Transform2D = _acc[i]
		_be1[i] = Vector3(SFX * a.x.x, -FS * a.x.y * CT, FS * a.x.y * ST)
		_be2[i] = Vector3(SFX * a.y.x, -FS * a.y.y * CT, FS * a.y.y * ST)
		var dx := SFX * (a.origin.x - ANCHOR.x)
		var dy := -FS * (a.origin.y - ANCHOR.y)
		_ba0[i] = Vector3(dx, dy * CT, -dy * ST)
	var normal := Vector3(0.0, ST, CT)
	var zbv := Vector3(0.0, ZB * ST, ZB * CT)
	var n := _rw_pidx.size()
	for u in UNITS:
		var base_i := u * 19
		var k := 0
		for i in 19:
			var idx := base_i + i
			var pi := _rw_pidx[idx]
			var e1 := _be1[pi]
			var e2 := _be2[pi]
			var oa := _ba0[pi]
			var off := _rw_off[idx]
			var origin := oa + e1 * off.x + e2 * off.y
			var c0 := _rw_c0s[idx]
			var c1 := _rw_c1s[idx]
			_rows_xf[k] = Transform3D(
					Basis(e1 * c0.x + e2 * c0.y, e1 * c1.x + e2 * c1.y, normal), origin + zbv)
			_rows_col[k] = Color.WHITE
			_rows_cus[k] = _rw_cus_s[idx]
			k += 1
			c0 = _rw_c0f[idx]
			c1 = _rw_c1f[idx]
			_rows_xf[k] = Transform3D(
					Basis(e1 * c0.x + e2 * c0.y, e1 * c1.x + e2 * c1.y, normal), origin)
			_rows_col[k] = _rw_col_f[idx]
			_rows_cus[k] = _rw_cus_f[idx]
			k += 1
		if with_set:
			_flush_rows(u, 0.0)
			_flush_rows(u, 1.0)


## 桶侧落行（与 char_direct_buckets.slot_rows 同形：变换必写 + 色/自定义值缓存）
var _col_cache := PackedColorArray()
var _cus_cache := PackedColorArray()

func _flush_rows(u: int, _bucket: float) -> void:
	var base := u * ROWS_PER_UNIT
	if _col_cache.size() < base + ROWS_PER_UNIT:
		_col_cache.resize(UNITS * ROWS_PER_UNIT)
		_cus_cache.resize(UNITS * ROWS_PER_UNIT)
		for i in UNITS * ROWS_PER_UNIT:
			_col_cache[i] = Color(-2, -2, -2, -2)
			_cus_cache[i] = Color(-2, -2, -2, -2)
	for i in ROWS_PER_UNIT:
		var idx := base + i
		_mm.set_instance_transform(idx, _rows_xf[i])
		var c: Color = _rows_col[i]
		if _col_cache[idx] != c:
			_mm.set_instance_color(idx, c)
			_col_cache[idx] = c
		var cu: Color = _rows_cus[i]
		if _cus_cache[idx] != cu:
			_mm.set_instance_custom_data(idx, cu)
			_cus_cache[idx] = cu


func _run_buffer() -> void:
	var total := UNITS * ROWS_PER_UNIT
	if _floats.size() != total * 20:
		_floats.resize(total * 20)
	var k := 0
	for u in UNITS:
		for i in ROWS_PER_UNIT:
			var xf: Transform3D = _rows_xf[i]
			var b := xf.basis
			_floats[k] = b.x.x; _floats[k + 1] = b.x.y; _floats[k + 2] = b.x.z; _floats[k + 3] = xf.origin.x
			_floats[k + 4] = b.y.x; _floats[k + 5] = b.y.y; _floats[k + 6] = b.y.z; _floats[k + 7] = xf.origin.y
			_floats[k + 8] = b.z.x; _floats[k + 9] = b.z.y; _floats[k + 10] = b.z.z; _floats[k + 11] = xf.origin.z
			var c: Color = _rows_col[i]
			_floats[k + 12] = c.r; _floats[k + 13] = c.g; _floats[k + 14] = c.b; _floats[k + 15] = c.a
			var cu: Color = _rows_cus[i]
			_floats[k + 16] = cu.r; _floats[k + 17] = cu.g; _floats[k + 18] = cu.b; _floats[k + 19] = cu.a
			k += 20
	_mm.buffer = _floats

var _floats := PackedFloat32Array()
