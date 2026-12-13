extends RefCounted
## proc_stick_writer.gd —— 网页 drawCharacterSeamless 规则的 3D MultiMesh 行组装器。
##
## 把 proc_stick_pose 解算出的 20 关节（米制）折进 26° 取景平面，组装为 36 行
## 固定槽位解析 SDF 胶囊/圆形实例：
##   - 15 行统一外轮廓（z=-0.060，全关节零接缝）；
##   - 21 行分层内芯 + 裁根内白边（z=0.000..+0.032，完全复刻网页图层序与
##     torso 底 1.45r/顶 2.8r、legO 根 2.8r、armO 根 2.5r 裁切口径，头永置顶）。
## 全程复用预分配行缓冲，单角色写入零对象分配。

const Pose := preload("res://modules/hd2d/scripts/char_stage/proc_stick_pose.gd")
const RowBucket := preload("res://modules/hd2d/scripts/char_row_bucket.gd")

const ROW_COUNT := 36
## 网页精确配色（sRGB -> 线性域供 spatial ALBEDO 使用）
const COL_MAIN_SRGB := Color(0.156, 0.156, 0.182)   # #28282e
const COL_BACK_SRGB := Color(0.133, 0.133, 0.157)   # #222228
const COL_OUTLINE_SRGB := Color(0.961, 0.973, 0.988) # #f5f8fc
const SHADE_STRENGTH := 0.40
const ZB_OUTER := -0.060

var _xfs: Array = []
var _cols: Array = []
var _cuss: Array = []
var _pts2d := PackedVector2Array()
var _trim_buf := PackedVector2Array()
var _cursor := 0
var _ct := 1.0
var _st := 0.0
var _base_pos := Vector3.ZERO


func _init() -> void:
	_xfs.resize(ROW_COUNT)
	_cols.resize(ROW_COUNT)
	_cuss.resize(ROW_COUNT)
	_pts2d.resize(Pose.J.COUNT)
	for i in ROW_COUNT:
		_xfs[i] = RowBucket.XF_HIDDEN
		_cols[i] = Color.WHITE
		_cuss[i] = Color.BLACK


## 将 20 关节组装进 36 行并一次性写入 body 槽位桶
func write_character(body_bucket: Node, slot_base: int, pose_arr: PackedVector3Array,
		is_clerk: bool, base_pos: Vector3, tilt_deg: float, m2w: float,
		flip: bool, outline_w: float, tint: Color, alpha: float) -> void:
	var t := deg_to_rad(tilt_deg)
	_ct = cos(t)
	_st = sin(t)
	_base_pos = base_pos
	var sx := -m2w if flip else m2w
	for i in Pose.J.COUNT:
		var p := pose_arr[i]
		_pts2d[i] = Vector2(p.x * sx, p.y * m2w)

	var r := Pose.LIMB_R * m2w
	var head_r := Pose.HEAD_R * m2w
	var r_out := r + outline_w
	var head_r_out := head_r + outline_w

	var col_main := _mul_tint(COL_MAIN_SRGB.srgb_to_linear(), tint, alpha)
	var col_back := _mul_tint(COL_BACK_SRGB.srgb_to_linear(), tint, alpha)
	var col_out := _mul_tint(COL_OUTLINE_SRGB.srgb_to_linear(), tint, alpha)
	var show_clavicle := is_clerk and _pts2d[Pose.J.SH_O].distance_to(_pts2d[Pose.J.SH_I]) > r * 0.6

	_cursor = 0
	# ── 1. 统一外轮廓（15 行，ZB_OUTER = -0.060，全关节零接缝）──
	_push_chain_3(Pose.J.SH_I, Pose.J.EL_I, Pose.J.HA_I, r_out, ZB_OUTER, col_out, 0.0, false)
	_push_chain_4(Pose.J.HIP_I, Pose.J.KN_I, Pose.J.AN_I, Pose.J.TOE_I, r_out, ZB_OUTER, col_out, 0.0, false)
	_push_chain_4(Pose.J.PELVIS, Pose.J.LOWER_TORSO, Pose.J.UPPER_TORSO, Pose.J.NECK, r_out, ZB_OUTER, col_out, 0.0, false)
	if show_clavicle:
		_push_capsule(_pts2d[Pose.J.SH_I], _pts2d[Pose.J.SH_O], r_out, ZB_OUTER, col_out, 0.0, 0.0)
	else:
		_push_hidden()
	_push_chain_4(Pose.J.HIP_O, Pose.J.KN_O, Pose.J.AN_O, Pose.J.TOE_O, r_out, ZB_OUTER, col_out, 0.0, false)
	_push_chain_3(Pose.J.SH_O, Pose.J.EL_O, Pose.J.HA_O, r_out, ZB_OUTER, col_out, 0.0, false)
	_push_circle(_pts2d[Pose.J.HEAD], head_r_out, ZB_OUTER, col_out, 0.0)

	# ── 2. 分层内芯 + 裁根内白边（21 行，严格复刻网页图层序）──
	# 2a. armI 芯（2 行）
	_push_chain_3(Pose.J.SH_I, Pose.J.EL_I, Pose.J.HA_I, r, 0.000, col_back, SHADE_STRENGTH, true)
	# 2b. legI 芯（3 行）
	_push_chain_4(Pose.J.HIP_I, Pose.J.KN_I, Pose.J.AN_I, Pose.J.TOE_I, r, 0.004, col_back, SHADE_STRENGTH, true)
	# 2c. torso 中段白边（1 行：底裁 1.45*r 避开胯根，顶裁 2.8*r 避开肩根）
	_push_torso_mid_outline(r, r_out, 0.008, col_out)
	# 2d. torso + clavicle 芯（4 行）
	_push_chain_4(Pose.J.PELVIS, Pose.J.LOWER_TORSO, Pose.J.UPPER_TORSO, Pose.J.NECK, r, 0.012, col_main, SHADE_STRENGTH, true)
	if show_clavicle:
		_push_capsule(_pts2d[Pose.J.SH_I], _pts2d[Pose.J.SH_O], r, 0.012, col_main, SHADE_STRENGTH, 3.0)
	else:
		_push_hidden()
	# 2e. legO 裁根白边（3 行：胯根裁掉 2.8*r 保持融接，自由段清晰分离）
	_push_trimmed_chain_4(Pose.J.HIP_O, Pose.J.KN_O, Pose.J.AN_O, Pose.J.TOE_O, r * 2.8, r_out, 0.016, col_out)
	# 2f. legO 芯（3 行）
	_push_chain_4(Pose.J.HIP_O, Pose.J.KN_O, Pose.J.AN_O, Pose.J.TOE_O, r, 0.020, col_main, SHADE_STRENGTH, true)
	# 2g. armO 裁根白边（2 行：肩根裁掉 2.5*r 保持融接，自由段清晰分离）
	_push_trimmed_chain_3(Pose.J.SH_O, Pose.J.EL_O, Pose.J.HA_O, r * 2.5, r_out, 0.024, col_out)
	# 2h. armO 芯（2 行）
	_push_chain_3(Pose.J.SH_O, Pose.J.EL_O, Pose.J.HA_O, r, 0.028, col_main, SHADE_STRENGTH, true)
	# 2i. head 芯（1 行，永远置顶，不被手臂遮挡）
	_push_circle(_pts2d[Pose.J.HEAD], head_r, 0.032, col_main, SHADE_STRENGTH)

	body_bucket.slot_rows_dense(slot_base, _xfs, _cols, _cuss, ROW_COUNT)


func _push_chain_3(i0: int, i1: int, i2: int, r: float, z_off: float, col: Color,
		shade: float, fade_inner: bool) -> void:
	_push_capsule(_pts2d[i0], _pts2d[i1], r, z_off, col, shade, 3.0 if fade_inner else 0.0)
	_push_capsule(_pts2d[i1], _pts2d[i2], r, z_off, col, shade, 1.0 if fade_inner else 0.0)


func _push_chain_4(i0: int, i1: int, i2: int, i3: int, r: float, z_off: float, col: Color,
		shade: float, fade_inner: bool) -> void:
	_push_capsule(_pts2d[i0], _pts2d[i1], r, z_off, col, shade, 3.0 if fade_inner else 0.0)
	_push_capsule(_pts2d[i1], _pts2d[i2], r, z_off, col, shade, 3.0 if fade_inner else 0.0)
	_push_capsule(_pts2d[i2], _pts2d[i3], r, z_off, col, shade, 1.0 if fade_inner else 0.0)


func _push_torso_mid_outline(r: float, r_out: float, z_off: float, col: Color) -> void:
	var p0 := _pts2d[Pose.J.PELVIS]
	var p1 := _pts2d[Pose.J.NECK]
	var diff := p1 - p0
	var dist := diff.length()
	var trim_bot := r * 1.45
	var trim_top := r * 2.8
	if dist <= trim_bot + trim_top + 0.005:
		_push_hidden()
		return
	var dir := diff / dist
	_push_capsule(p0 + dir * trim_bot, p1 - dir * trim_top, r_out, z_off, col, 0.0, 0.0)


func _push_trimmed_chain_3(i0: int, i1: int, i2: int, trim_d: float, r_out: float,
		z_off: float, col: Color) -> void:
	var a := _pts2d[i0]
	var b := _pts2d[i1]
	var c := _pts2d[i2]
	var d0 := a.distance_to(b)
	if d0 > trim_d + 0.004:
		var s := a.lerp(b, trim_d / d0)
		_push_capsule(s, b, r_out, z_off, col, 0.0, 0.0)
		_push_capsule(b, c, r_out, z_off, col, 0.0, 0.0)
	else:
		_push_hidden()
		var rem := trim_d - d0
		var d1 := b.distance_to(c)
		if d1 > rem + 0.004:
			_push_capsule(b.lerp(c, rem / d1), c, r_out, z_off, col, 0.0, 0.0)
		else:
			_push_hidden()


func _push_trimmed_chain_4(i0: int, i1: int, i2: int, i3: int, trim_d: float, r_out: float,
		z_off: float, col: Color) -> void:
	var pts := [_pts2d[i0], _pts2d[i1], _pts2d[i2], _pts2d[i3]]
	var rem := trim_d
	for s_idx in 3:
		var a: Vector2 = pts[s_idx]
		var b: Vector2 = pts[s_idx + 1]
		var d := a.distance_to(b)
		if rem <= 0.0:
			_push_capsule(a, b, r_out, z_off, col, 0.0, 0.0)
		elif d > rem + 0.004:
			_push_capsule(a.lerp(b, rem / d), b, r_out, z_off, col, 0.0, 0.0)
			rem = 0.0
		else:
			_push_hidden()
			rem -= d


func _push_capsule(a: Vector2, b: Vector2, r: float, z_off: float, col: Color,
		shade: float, cap_bits: float) -> void:
	var mid := (a + b) * 0.5
	var diff := b - a
	var seg_len := diff.length()
	var half_len := seg_len * 0.5
	var total_half := half_len + r
	var dir := diff / seg_len if seg_len > 1e-5 else Vector2.RIGHT
	var perp := Vector2(-dir.y, dir.x)
	var w_quad := total_half * 2.0
	var h_quad := r * 2.0
	var ax := Vector3(dir.x * w_quad, dir.y * _ct * w_quad, -dir.y * _st * w_quad)
	var ay := Vector3(perp.x * h_quad, perp.y * _ct * h_quad, -perp.y * _st * h_quad)
	var az := Vector3(0.0, _st, _ct)
	var orig := Vector3(
			_base_pos.x + mid.x,
			_base_pos.y + mid.y * _ct + z_off * _st,
			_base_pos.z - mid.y * _st + z_off * _ct)
	_xfs[_cursor] = Transform3D(Basis(ax, ay, az), orig)
	_cols[_cursor] = col
	_cuss[_cursor] = Color(half_len / total_half, r / total_half, shade, cap_bits)
	_cursor += 1


func _push_circle(center: Vector2, r: float, z_off: float, col: Color, shade: float) -> void:
	var diam := r * 2.0
	var ax := Vector3(diam, 0.0, 0.0)
	var ay := Vector3(0.0, _ct * diam, -_st * diam)
	var az := Vector3(0.0, _st, _ct)
	var orig := Vector3(
			_base_pos.x + center.x,
			_base_pos.y + center.y * _ct + z_off * _st,
			_base_pos.z - center.y * _st + z_off * _ct)
	_xfs[_cursor] = Transform3D(Basis(ax, ay, az), orig)
	_cols[_cursor] = col
	_cuss[_cursor] = Color(0.0, 1.0, shade, 0.0)
	_cursor += 1


func _push_hidden() -> void:
	_xfs[_cursor] = RowBucket.XF_HIDDEN
	_cols[_cursor] = Color.BLACK
	_cuss[_cursor] = Color.BLACK
	_cursor += 1


static func _mul_tint(base_lin: Color, tint: Color, alpha: float) -> Color:
	return Color(base_lin.r * tint.r, base_lin.g * tint.g, base_lin.b * tint.b, alpha)
