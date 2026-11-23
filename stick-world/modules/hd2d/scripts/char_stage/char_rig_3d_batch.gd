extends RefCounted
## char_rig_3d_batch.gd —— char_rig_3d 的槽位批量写入子域（规模化批拆出，行数
## 棘轮口径）。
##
## 职责（宿主 char_rig_3d 的「写行」域整体搬入，宿主只留装配/feed 薄壳）：
## - 槽位簿记：身体两桶（stroke/body）各一块固定行段，领/还；跳写帧行内容
##   跨帧持久（无闪断），紧凑游标桶的「本帧不写=隐身」问题由此解绑；
## - 变化门控：姿态推进帧戳 / 世界摆位（插值后）/ 翻面 / 纵深 / 整卡透明度 /
##   光 tint / 描边档 / 图集静态量版本 / 强制位——全不变的帧整段跳写零成本；
## - 行写热环：折算数学与原 _fold3d 逐位同式（尺寸乘入、零中间 Transform2D），
##   色/UV 走部件静态量，每部件两次 Transform3D 构造 + 两次 setter。
##
## 宿主回引经 `h`（弱类型；下划线成员跨实例可及——GDScript 私有靠约定），
## Part 类型归宿主（char_rig_3d.Part）。生命周期：宿主持有本实例（RefCounted
## 随宿主释放），宿主 _exit_tree 时调 release_slots 还槽。

const StickProf := preload("res://core/services/stick_prof.gd")

# ─────────────────────────── 槽位簿记 ───────────────────────────

## 槽块基下标（-1 = 未领；headless/桶未装配不领）
var _slot_stroke := -1
var _slot_body := -1

# ─────────────────────────── 变化门控状态 ───────────────────────────
## _vis_pos 摆位（插值后世界位，逐位比较——静止时 lerp 结果逐位相同）
var _vis_pos := Vector3(1e9, 1e9, 1e9)
var _vis_flip := false
var _vis_depth := -1.0
var _vis_alpha := -1.0
var _vis_tint := Color(-1, -1, -1, -1)
## 姿态帧戳：rig 推进帧号（stickman_rig.last_advance_frame；自动模式每帧刷新）
var _vis_pose_frame := -1
var _vis_eff_q := -1.0
## 强制下一帧全写（构建/重见/换装后置位，写完清）
var _force_dirty := true

# ── 写行频率帽（规模化批）：密度档下的最小写间隔（ms）──
## 档位 hz → 间隔（60Hz=无帽每帧写；15Hz=66ms）。低帧（fps<帽率）时每帧都
## 满足间隔、写行照旧（无额外损失）；帧率高于帽率时跳写帧保持上帧姿态
##（槽位持久无闪断）——行写成本从 O(fps) 压到 O(帽率)。
## 位移豁免：距上次写行位置超阈值时无视帽（跑动单位位置平滑优先，
## 慢移/站桩才吃帽）；动画变体（攻击/受击 seq）由宿主 force_dirty 即时放行。
var _min_write_ms := 0.0
var _last_write_msec := 0
## 位移豁免阈值（世界单位，~8px 折算）：跑速 320px/s 每 25ms 超阈＝跑动
## 实质不吃帽；步行半帽；混战抖动/站桩满帽
const _POS_WRITE_THRESH := 0.34

# ─────────────────────────── 写行探针状态 ───────────────────────────
## 停写/恢复迁移探针：最后一次真写帧（-1=未写过）/ 段已打点标记 / 首写哨兵
var _last_written_frame := -1
var _stop_logged := -1
var _probed_once := false
## 行组装复用缓冲（描边/填充交错单表；_write_body 每写帧覆盖，无跨帧读）
var _rows_xf: Array = []
var _rows_col: Array = []
var _rows_cus: Array = []


## 领槽（身体两桶各 parts 行；幂等）。headless/桶未装配返回 false。
func ensure_slots(h) -> bool:
	if _slot_stroke >= 0:
		return true
	if h._pure_sim or h._buckets == null or not is_instance_valid(h._buckets):
		return false
	var stroke_bucket: Node = h._buckets.get("stroke")
	var body_bucket: Node = h._buckets.get("body")
	if stroke_bucket == null or body_bucket == null:
		return false
	_slot_stroke = stroke_bucket.slot_block(h._parts.size())
	_slot_body = body_bucket.slot_block(h._parts.size())
	return _slot_stroke >= 0


## 还槽（幂等）：行段立即退化隐形 + 归还池；下次领槽强制全写
func release_slots(h) -> void:
	if h._buckets != null and is_instance_valid(h._buckets):
		if _slot_stroke >= 0:
			var stroke_bucket: Node = h._buckets.get("stroke")
			if stroke_bucket != null:
				stroke_bucket.slot_release(_slot_stroke)
		if _slot_body >= 0:
			var body_bucket: Node = h._buckets.get("body")
			if body_bucket != null:
				body_bucket.slot_release(_slot_body)
	_slot_stroke = -1
	_slot_body = -1
	_force_dirty = true


## 换装/重见等外部门：下一帧强制全写（不等姿态拍，也越过写行帽）
func force_dirty() -> void:
	_force_dirty = true


## 写行频率帽下发（LOD 档位 hz 折算；hz>=60 或 <=0 = 无帽每帧写）
func set_rate_hz(hz: float) -> void:
	_min_write_ms = 0.0 if hz <= 0.0 or hz >= 60.0 else 1000.0 / hz
	_last_write_msec = 0   # 立即放行一帧，防换档后长时间无写


# ─────────────────────────── 变化门控 ───────────────────────────

## 门控判定（宿主 _process_inner 每帧调）：返回 true = 本帧需全写。
## 副作用：静态量失效即刷（版本比对）、描边宽档监视（缩放换档入口在这里，
## 门控跳帧下不能省，否则 eff 档永不更新）。
func gate(h) -> bool:
	var forced := _force_dirty
	var dirty := forced
	_force_dirty = false
	var pose_frame: int = Engine.get_process_frames()
	var adv_frame: Variant = h._rig.get("last_advance_frame")
	if adv_frame != null:
		pose_frame = int(adv_frame)
	if pose_frame != _vis_pose_frame:
		_vis_pose_frame = pose_frame
		dirty = true
	var pos_moved: bool = h._pos != _vis_pos
	if pos_moved:
		dirty = true
	if h._flip != _vis_flip or h._depth != _vis_depth \
			or h._master_alpha != _vis_alpha or h._tint != _vis_tint:
		dirty = true
	if h._joint_atlas.version() != h._parts_statics_ver:
		refresh_statics(h)
		dirty = true
	h._watch_stroke_eff()
	if h._eff_q != _vis_eff_q:
		_vis_eff_q = h._eff_q
		dirty = true
	# 写行频率帽：帽内且位移未超豁免阈 → 姿态/摆位变化压到下一帽拍再写
	#（强制位（换装/重见/攻击变体）不受帽——低频且语义硬）
	if dirty and not forced and _min_write_ms > 0.0:
		var now := Time.get_ticks_msec()
		if now - _last_write_msec < int(_min_write_ms) \
				and (not pos_moved or h._pos.distance_to(_vis_pos) < _POS_WRITE_THRESH):
			return false
	_last_write_msec = Time.get_ticks_msec()
	return dirty
	return dirty


# ─────────────────────────── 写行（骨骼累乘 + 身体 + 武器） ───────────────────────────

## 全写一帧：先序累乘 → 折算参数定格 → 身体槽位行 → 武器紧凑行。
## 由宿主在 gate()==true 时调（1100 晚优先级，rig 推进(0)/俯仰叠加(1000) 之后）。
func solve_and_write(h) -> void:
	_vis_pos = h._pos
	_vis_flip = h._flip
	_vis_depth = h._depth
	_vis_alpha = h._master_alpha
	_vis_tint = h._tint
	# 先序累乘（batch_rig._write_transforms 同式：骨骼局部 → rig 局部）——
	# 热环：acc/bones/pidx 全部出动态域（h.* 逐成员访问 ~0.5µs/次 × 每骨）
	var acc: Array = h._acc
	var bones: Array = h._bones
	var pidx: PackedInt32Array = h._pidx
	var _pt1: int = StickProf.t0()
	for i in bones.size():
		var bone: Bone2D = bones[i] as Bone2D
		if bone == null:
			continue
		var local := bone.transform
		var pi: int = pidx[i]
		acc[i] = local if pi < 0 else acc[pi] * local
	var t := deg_to_rad(h._tilt_deg)
	h._f_ct = cos(t)
	h._f_st = sin(t)
	h._f_s = h.S * h._depth
	h._f_sfx = h._f_s * (-1.0 if h._flip else 1.0)
	h._f_p = h._pos
	StickProf.t1("rig骨骼", _pt1)
	var _pt2: int = StickProf.t0()
	_write_body(h)
	_write_weapons(h)
	StickProf.t1("rig行写", _pt2)


## 部件帧环静态量刷新（图集重烘发布后格位表可能整表变化——版本比对失效）
func refresh_statics(h) -> void:
	h._parts_statics_ver = h._joint_atlas.version()
	for p in h._parts:
		p.sk = h._stroke_key(p.cont.name)
		p.cs_s = h._joint_atlas.cell_size(p.sk)
		p.uv_s = h._joint_atlas.uv_rect(p.sk)
		p.cs = h._joint_atlas.cell_size(p.cont.name)
		p.uv = h._joint_atlas.uv_rect(p.cont.name)
		# 槽位制静态量：容器局部变换（骨上挂点，不随动画变）+ custom 打包色
		#（UV 子矩形 → Color 通道，桶侧按值缓存跳写，逐帧重建纯浪费）
		p.cont_xf = p.cont.transform
		p.cus_s = Color(p.uv_s.position.x, p.uv_s.position.y, p.uv_s.size.x, p.uv_s.size.y)
		p.cus_b = Color(p.uv.position.x, p.uv.position.y, p.uv.size.x, p.uv.size.y)


## 填充实例色重建（tint/alpha 变脏时）：col_body = 填充色 × tint × alpha。
## 与逐帧 Color() 重建等值——同一算式搬出帧环（tint/alpha 不变的帧零分配）
func _refresh_body_cols(h, tr: Color, alpha: float) -> void:
	for p in h._parts:
		p.col_body = Color(p.col_fill.r * tr.r, p.col_fill.g * tr.g,
				p.col_fill.b * tr.b, p.col_fill.a * alpha)
	h._body_cols_dirty = false


## 身体写入（槽位直写热环）：逐部件描边行（ZB_STROKE 垫后）+ 填充行成对。
## 跨角色走真深度（前角色连描边整体压后角色＝画布 y-sort 等价）——由 3D 深度
## 缓冲承担，行序只保同角色内「填充盖描边、树序融合」语义。
func _write_body(h) -> void:
	# 停写/恢复迁移探针（STICK_PROBE=1 才开，vanish 类报障取证口）：
	# 本宿主 >10 帧没写过行 = 一次停写段；停写边沿与恢复边沿各打一行
	var fr: int = Engine.get_process_frames()
	if h._joint_atlas == null or h._buckets.body == null:
		if StickProf._probe_on() and _last_written_frame > 0 \
				and fr - _last_written_frame > 10 \
				and _stop_logged != _last_written_frame:
			_stop_logged = _last_written_frame
			print("[PartsProbe] f=%d iid=%d 停写中 gap>=%d帧 atlas=%s body桶=%s" % [
					fr, h.get_instance_id(), fr - _last_written_frame,
					h._joint_atlas != null, h._buckets != null and h._buckets.body != null])
		return
	if StickProf._probe_on():
		if _last_written_frame > 0 and fr - _last_written_frame > 10:
			print("[PartsProbe] f=%d iid=%d 恢复 gap=%d帧" % [
					fr, h.get_instance_id(), fr - _last_written_frame])
		if not _probed_once:
			_probed_once = true
			print("[PartsProbe] f=%d iid=%d 首写 parts=%d" % [
					fr, h.get_instance_id(), h._parts.size()])
	_last_written_frame = fr
	var tr: Color = h._tint
	var alpha: float = h._master_alpha
	if h._body_cols_dirty:
		_refresh_body_cols(h, tr, alpha)
	var stroke_col := Color(tr.r, tr.g, tr.b, alpha)
	if OS.get_environment("STICK_TRACE_PARTS") == "1" and fr % 60 == 0:
		var p0 = h._parts[0] if h._parts.size() > 0 else null
		var p0_fresh: Variant = p0.cont.transform if p0 != null else Transform2D()
		print("[PartsTrace] iid=%d f=%d atlas_ver=%s statics_ver=%d parts=%d p0.cs=%s p0.uv=%s p0.cont_xf=%s p0.fresh=%s p0.sketch_match=%s slot s:%d b:%d stroke_col=%s tint=%s" % [
				h.get_instance_id(), fr, h._joint_atlas.version(),
				h._parts_statics_ver, h._parts.size(),
				p0.cs if p0 != null else Vector2.ZERO, p0.uv if p0 != null else Rect2(),
				p0.cont_xf if p0 != null else Transform2D(), p0_fresh,
				p0.cont_xf == p0_fresh if p0 != null else "null",
				_slot_stroke, _slot_body, stroke_col, tr])
	var stroke_bucket: Node = h._buckets.stroke
	var body_bucket: Node = h._buckets.body
	var sfx: float = h._f_sfx
	var fs: float = h._f_s
	var ct: float = h._f_ct
	var st: float = h._f_st
	var px: float = h._f_p.x
	var py: float = h._f_p.y
	var pz: float = h._f_p.z
	var anchor_x: float = h.FOOT_ANCHOR.x
	var anchor_y: float = h.FOOT_ANCHOR.y + h._foot_pad_rig
	var acc: Array = h._acc
	var parts: Array = h._parts
	var n: int = parts.size()
	# 行组装复用缓冲（随宿主生命周期；每写帧覆盖，无跨帧读）
	if _rows_xf.size() < n * 2:
		_rows_xf.resize(n * 2)
		_rows_col.resize(n * 2)
		_rows_cus.resize(n * 2)
	var zb_s: float = h.ZB_STROKE
	var k := 0
	for p in parts:
		var xf: Transform2D = acc[p.pidx] * p.cont_xf
		var ox := sfx * (xf.origin.x - anchor_x)
		var oy := -fs * (xf.origin.y - anchor_y)
		var axx := sfx * xf.x.x
		var axy := -fs * xf.x.y
		var ayx := sfx * xf.y.x
		var ayy := -fs * xf.y.y
		var row_origin := Vector3(px + ox, py + oy * ct, pz - oy * st)
		var normal := Vector3(0.0, st, ct)
		# 描边行（ZB_STROKE 沿法线垫后）
		_rows_xf[k] = Transform3D(
				Basis(Vector3(axx * p.cs_s.x, axy * ct * p.cs_s.x, -axy * st * p.cs_s.x),
						Vector3(ayx * p.cs_s.y, ayy * ct * p.cs_s.y, -ayy * st * p.cs_s.y),
						normal),
				row_origin + Vector3(0.0, zb_s * st, zb_s * ct))
		_rows_col[k] = stroke_col
		_rows_cus[k] = p.cus_s
		k += 1
		# 填充行（zb=0）
		_rows_xf[k] = Transform3D(
				Basis(Vector3(axx * p.cs.x, axy * ct * p.cs.x, -axy * st * p.cs.x),
						Vector3(ayx * p.cs.y, ayy * ct * p.cs.y, -ayy * st * p.cs.y),
						normal),
				row_origin)
		_rows_col[k] = p.col_body
		_rows_cus[k] = p.cus_b
		k += 1
	# 一次批量落桶（省逐行 slot_row 调用税）；描边/填充行序 = 部件序内交替，
	# 与逐行追加语义一致（同桶内树序融合/深度分离由行序+实深度承担）
	stroke_bucket.slot_rows(_slot_stroke, _rows_xf, _rows_col, _rows_cus, n, 0)
	body_bucket.slot_rows(_slot_body, _rows_xf, _rows_col, _rows_cus, n, 1)


## 武器/盾：手骨 acc × 挂点补偿 × Sprite 局部 → 3D quad（紧凑游标桶，
## 每单位 1-2 行，变化门控随身体全写帧一起写）
func _write_weapons(h) -> void:
	if h._weapon.is_empty() and h._shield.is_empty():
		return
	var col: Color = h._tint.srgb_to_linear()
	col.a = h._master_alpha
	for w in [h._weapon, h._shield]:
		if w.is_empty():
			continue
		var xf: Transform2D = h._acc[w["hand"]] * w["attach"] * w["sprite_xf"]
		var tsz: Vector2 = w["tex_size"]
		h._buckets.weapon_row(w["tex_path"], w["tex"],
				_fold3d(h, xf * _sc2(tsz.x, tsz.y), h.ZB_WEAPON), col)


## 2D 部件变换折 3D（武器路径专用；身体热环走内联同式）：
## rig y-down 折 3D 取负；基列 = rig 列 (a,b)/(c,d) 折上仰平面，
## 法列 = (0,sin t,cos t) 朝相机；zb 沿法线（描边垫后/武器置前）。
## FOOT_ANCHOR+脚垫 钉角色世界脚点，depth 纵深缩放乘进 _f_s/_f_sfx。
func _fold3d(h, inst: Transform2D, zb: float) -> Transform3D:
	var a: float = h._f_sfx * inst.x.x
	var b: float = -h._f_s * inst.x.y
	var c: float = h._f_sfx * inst.y.x
	var d: float = -h._f_s * inst.y.y
	var dx: float = h._f_sfx * (inst.origin.x - h.FOOT_ANCHOR.x)
	var dy: float = -h._f_s * (inst.origin.y - (h.FOOT_ANCHOR.y + h._foot_pad_rig))
	return Transform3D(
			Basis(
					Vector3(a, b * h._f_ct, -b * h._f_st),
					Vector3(c, d * h._f_ct, -d * h._f_st),
					Vector3(0.0, h._f_st, h._f_ct)),
			Vector3(h._f_p.x + dx, h._f_p.y + dy * h._f_ct + zb * h._f_st,
					h._f_p.z - dy * h._f_st + zb * h._f_ct))


static func _sc2(sx: float, sy: float) -> Transform2D:
	return Transform2D(Vector2(sx, 0.0), Vector2(0.0, sy), Vector2.ZERO)
