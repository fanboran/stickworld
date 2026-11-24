extends RefCounted
## char_rig_3d_rows.gd —— char_rig_3d 宿主的「行内容组装」子域（2026-11 性能批拆出，
## 行数棘轮口径 + 职责内聚：一行 = 一个部件的一次折算）。
##
## 是什么：把 rig 的 2D 部件（容器变换 + 图集格位尺寸 + 实例色 + UV 子矩形）折算成
## 26° 上仰平面的 3D 行——每部件两行（描边 2i / 填充 2i+1），写进复用缓冲交桶落盘。
##
## 为什么这么写（热环设计，勿回退成「逐部件 acc·P 再折」）：
##   fold 对 2D 基列是线性的：fold(A·P).x = e1·P.x + e2·P.y，其中
##   e1/e2 = fold(A.x)/fold(A.y)，a0 = fold(A.origin)。于是**骨级折叠每帧只做
##   一次（每骨 12 标量）**，逐部件只剩「乘部件静态列」两次 Vector3 乘加；同时
##   部件静态量全部压进 Packed 表，热环里零脚本属性访问。
##   实测（tools/dev/bench_rowwrite.tscn）：组装段 1.08 → 0.38 µs/行（-65%），
##   等价性由 tests/unit/test_hd2d_rowfold.gd 逐位守住。
##
## 色/自定义通道跳过（cols_clean/cus_clean）：描边色 = 白×tint×alpha、填充色 =
## 填充色×tint×alpha、UV 子矩形——全是「tint/alpha/图集不变则逐位不变」的量；
## 宿主声明干净时整通道不写（桶仍留缓存兜底，写与不写语义等价）。
##
## 生命周期：宿主 batch 实例持有本实例（RefCounted 随宿主释放）。

## 行装配输出（batch 读取后按 offset 0/1 交两桶落盘）
var xfs: Array = []
var cols: Array = []
var cuss: Array = []
## 色/UV 通道「与桶内缓存一致」标记（true 时整通道跳过；见类头）
var cols_clean := false
var cus_clean := false

## 部件静态表（行序：部件 i → 2i 描边 / 2i+1 填充）
##   _pidx = 所属骨下标；_c0s/_c1s = 容器基列 × 描边格位尺寸；
##   _c0f/_c1f = 容器基列 × 填充格位尺寸；_off = 容器原点（rig px）
##   _cus_s/_cus_f = 图集 UV 子矩形（打包色）；_col_f = 填充实例色（tint/alpha 变脏时重建）
var _pidx := PackedInt32Array()
var _c0s := PackedVector2Array()
var _c1s := PackedVector2Array()
var _c0f := PackedVector2Array()
var _c1f := PackedVector2Array()
var _off := PackedVector2Array()
var _cus_s: Array = []
var _cus_f: Array = []
var _col_f: Array = []
## 骨级折叠缓存（每写帧重算，尺寸随骨骼数 ≤ ~12）
var _be1 := PackedVector3Array()
var _be2 := PackedVector3Array()
var _ba0 := PackedVector3Array()
## STICK_TRACE_PARTS 诊断开关惰性求值（生产路径不逐帧读环境变量）
static var _trace_parts := -1


## 部件静态表重建（图集格位/部件表变化时一次；热环不碰 Part 属性）。
func rebuild(h) -> void:
	var n: int = h._parts.size()
	_pidx.resize(n)
	_c0s.resize(n)
	_c1s.resize(n)
	_c0f.resize(n)
	_c1f.resize(n)
	_off.resize(n)
	_cus_s.resize(n)
	_cus_f.resize(n)
	_col_f.resize(n)
	for i in n:
		var p = h._parts[i]
		_pidx[i] = p.pidx
		_c0s[i] = p.cont_xf.x * p.cs_s.x
		_c1s[i] = p.cont_xf.y * p.cs_s.y
		_c0f[i] = p.cont_xf.x * p.cs.x
		_c1f[i] = p.cont_xf.y * p.cs.y
		_off[i] = p.cont_xf.origin
		_cus_s[i] = p.cus_s
		_cus_f[i] = p.cus_b
		_col_f[i] = p.col_body
	cols_clean = false
	cus_clean = false


## 填充实例色重建（tint/alpha 变脏时）：col_body = 填充色 × tint × alpha。
## 与逐帧 Color() 重建等值——同一算式搬出帧环（tint/alpha 不变的帧零分配）
func refresh_cols(h, tr: Color, alpha: float) -> void:
	for i in h._parts.size():
		var p = h._parts[i]
		var cf: Color = p.col_fill
		var c := Color(cf.r * tr.r, cf.g * tr.g, cf.b * tr.b, cf.a * alpha)
		p.col_body = c
		_col_f[i] = c
	h._body_cols_dirty = false
	cols_clean = false


## 组装全部行，返回部件数（行数 = 2n，交 batch 落两桶）。
## 前置：h._f_* 折算参数已定格、h._acc 骨骼累乘已算好。
func build(h) -> int:
	if _trace_parts < 0:
		_trace_parts = 1 if OS.get_environment("STICK_TRACE_PARTS") == "1" else 0
	if _trace_parts == 1 and Engine.get_process_frames() % 60 == 0:
		var p0 = h._parts[0] if h._parts.size() > 0 else null
		print("[PartsTrace] iid=%d f=%d statics_ver=%d parts=%d p0.cs=%s p0.uv=%s" % [
				h.get_instance_id(), Engine.get_process_frames(), h._parts_statics_ver,
				h._parts.size(), p0.cs if p0 != null else Vector2.ZERO,
				p0.uv if p0 != null else Rect2()])
	var tr: Color = h._tint
	var alpha: float = h._master_alpha
	if h._body_cols_dirty:
		refresh_cols(h, tr, alpha)
	# ── ① 骨级折叠（每骨一次）──
	var acc: Array = h._acc
	var bones_n: int = h._bones.size()
	var sfx: float = h._f_sfx
	var fs: float = h._f_s
	var ct: float = h._f_ct
	var st: float = h._f_st
	var anchor_x: float = h.FOOT_ANCHOR.x
	var anchor_y: float = h.FOOT_ANCHOR.y + h._foot_pad_rig
	if _be1.size() < bones_n:
		_be1.resize(bones_n)
		_be2.resize(bones_n)
		_ba0.resize(bones_n)
	for i in bones_n:
		var a: Transform2D = acc[i]
		_be1[i] = Vector3(sfx * a.x.x, -fs * a.x.y * ct, fs * a.x.y * st)
		_be2[i] = Vector3(sfx * a.y.x, -fs * a.y.y * ct, fs * a.y.y * st)
		var dx := sfx * (a.origin.x - anchor_x)
		var dy := -fs * (a.origin.y - anchor_y)
		_ba0[i] = Vector3(dx, dy * ct, -dy * st)
	var normal := Vector3(0.0, st, ct)
	var zbv := Vector3(0.0, h.ZB_STROKE * st, h.ZB_STROKE * ct)
	var p3: Vector3 = h._f_p
	# ── ② 部件行（只读 packed 静态表）──
	var n: int = _pidx.size()
	if xfs.size() < n * 2:
		xfs.resize(n * 2)
		cols.resize(n * 2)
		cuss.resize(n * 2)
	var stroke_col := Color(tr.r, tr.g, tr.b, alpha)
	var k := 0
	for i in n:
		var pi: int = _pidx[i]
		var e1: Vector3 = _be1[pi]
		var e2: Vector3 = _be2[pi]
		var off: Vector2 = _off[i]
		var origin: Vector3 = p3 + _ba0[pi] + e1 * off.x + e2 * off.y
		var c0: Vector2 = _c0s[i]
		var c1: Vector2 = _c1s[i]
		xfs[k] = Transform3D(
				Basis(e1 * c0.x + e2 * c0.y, e1 * c1.x + e2 * c1.y, normal), origin + zbv)
		if not cols_clean:
			cols[k] = stroke_col
		if not cus_clean:
			cuss[k] = _cus_s[i]
		k += 1
		c0 = _c0f[i]
		c1 = _c1f[i]
		xfs[k] = Transform3D(
				Basis(e1 * c0.x + e2 * c0.y, e1 * c1.x + e2 * c1.y, normal), origin)
		if not cols_clean:
			cols[k] = _col_f[i]
		if not cus_clean:
			cuss[k] = _cus_f[i]
		k += 1
	return n
