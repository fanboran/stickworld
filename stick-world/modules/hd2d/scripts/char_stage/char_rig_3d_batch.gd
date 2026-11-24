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
## 行内容组装子域（RefCounted；宿主 batch 持有、随宿主释放）
const ROWS_SCRIPT := preload("res://modules/hd2d/scripts/char_stage/char_rig_3d_rows.gd")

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
## 行内容组装子域（静态表/骨级折叠/行缓冲/通道干净位都在那边，见其类头）
var rows = ROWS_SCRIPT.new()
## 上次写行时各桶缓冲代数（instance_count 重分配 = 色/自定义缓冲全零，缓存语义
## 由 bucket.alloc_gen 承担——代数变了必须重写全通道）
var _stroke_gen := -1
var _body_gen := -1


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
	# 新领块的行内容不归本宿主所有（前宿主可能写过别的色/UV）→ 全通道重写
	rows.cols_clean = false
	rows.cus_clean = false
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
	rows.cols_clean = false
	rows.cus_clean = false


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
	_watch_stroke_eff(h)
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


## 描边宽档监视（裁决#24）：相机缩放改档（0.5 rig px 量化）时重报图集
## 规格——格位 4px 量化下多数缩放不换格位尺寸（零 UV 闪变），跨档才异步
## 重烘（旧贴图原子换新前照常服务）。子域 gate() 每帧调（缩放换档入口）。
func _watch_stroke_eff(h) -> void:
	if h._joint_atlas == null or h._buckets == null:
		return
	var q := roundf(float(h._buckets.get("outline_eff")) * 2.0) * 0.5
	if q > 0.0 and q != h._eff_q:
		h._eff_q = q
		h._foot_pad_rig = line_pad(h)
		h._joint_atlas.ensure(h._build_specs())


## 脚底接地垫：最宽线肢半宽（圆头探出量）+ 当前描边档（环带外沿）——
## 视觉脚底（描边环外底）恰好落在世界脚点/地面上。宿主装配/自愈期也走本口。
func line_pad(h) -> float:
	# 只量身体件：护甲件（护胫/肩甲）比肢体宽，混进来会把脚底垫到悬空
	var wmx := 0.0
	for p in h._parts:
		if p.fill_l != null and not String(p.cont.name).begins_with("sprite_armor_"):
			wmx = maxf(wmx, p.fill_l.width)
	return wmx * 0.5 + maxf(h._eff_q, 0.5)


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
	# 打包静态表（热环 V1）：写行只读 packed 索引，不再逐部件读脚本属性
	rows.rebuild(h)


## 身体写入（槽位直写热环）：行内容组装在 rows 子域（骨级折叠 + 静态表乘加），
## 本函数只做「停写/恢复探针 + 交两桶落盘」。
## 行序：2i 描边（ZB_STROKE 垫后）→ 2i+1 填充，与旧实现一致（同桶内树序融合）。
func _write_body(h) -> void:
	# 停写/恢复迁移探针（STICK_PROBE=1 才开，vanish 类报障取证口）：
	# 本宿主 >10 帧没写过行 = 一次停写段；停写边沿与恢复边沿各打一行
	var probe: bool = StickProf._probe_on()
	var fr: int = Engine.get_process_frames()
	if h._joint_atlas == null or h._buckets.body == null:
		if probe and _last_written_frame > 0 				and fr - _last_written_frame > 10 				and _stop_logged != _last_written_frame:
			_stop_logged = _last_written_frame
			print("[PartsProbe] f=%d iid=%d 停写中 gap>=%d帧 atlas=%s body桶=%s" % [
					fr, h.get_instance_id(), fr - _last_written_frame,
					h._joint_atlas != null, h._buckets != null and h._buckets.body != null])
		return
	if probe:
		if _last_written_frame > 0 and fr - _last_written_frame > 10:
			print("[PartsProbe] f=%d iid=%d 恢复 gap=%d帧" % [
					fr, h.get_instance_id(), fr - _last_written_frame])
		if not _probed_once:
			_probed_once = true
			print("[PartsProbe] f=%d iid=%d 首写 parts=%d" % [
					fr, h.get_instance_id(), h._parts.size()])
		_last_written_frame = fr
	var n: int = rows.build(h)
	var xfs: Array = rows.xfs
	var cols: Array = rows.cols
	var cuss: Array = rows.cuss
	# 一次批量落桶（省逐行 slot_row 调用税）；描边/填充行序 = 部件序内交替
	var stroke_bucket: Node = h._buckets.stroke
	var body_bucket: Node = h._buckets.body
	var same_buf: bool = (_stroke_gen == int(stroke_bucket.alloc_gen)
			and _body_gen == int(body_bucket.alloc_gen))
	var skip_col: bool = rows.cols_clean and same_buf
	var skip_cus: bool = rows.cus_clean and same_buf
	stroke_bucket.slot_rows(_slot_stroke, xfs, cols, cuss, n, 0, skip_col, skip_cus)
	body_bucket.slot_rows(_slot_body, xfs, cols, cuss, n, 1, skip_col, skip_cus)
	# 写出即同步：色/自定义通道已与桶内缓存对齐（缓冲重分配则下帧重写全通道）
	rows.cols_clean = true
	rows.cus_clean = true
	_stroke_gen = int(stroke_bucket.alloc_gen)
	_body_gen = int(body_bucket.alloc_gen)


## 武器/盾：手骨 acc × 挂点补偿 × Sprite 局部 → 3D quad（紧凑游标桶，
## 每单位 1-2 行，变化门控随身体全写帧一起写）。
## 热环：武器色 = tint 线性域 × alpha——缓存到 tint/alpha 变化，免逐写帧
## srgb_to_linear 与「[weapon, shield] 数组字面量」分配。
func _write_weapons(h) -> void:
	var has_w: bool = not h._weapon.is_empty()
	var has_s: bool = not h._shield.is_empty()
	if not has_w and not has_s:
		return
	if _weapon_col.r < 0.0 or h._tint != _weapon_tint or h._master_alpha != _weapon_alpha:
		_weapon_tint = h._tint
		_weapon_alpha = h._master_alpha
		_weapon_col = h._tint.srgb_to_linear()
		_weapon_col.a = h._master_alpha
	if has_w:
		var w: Dictionary = h._weapon
		var xf: Transform2D = h._acc[w["hand"]] * w["attach"] * w["sprite_xf"]
		var tsz: Vector2 = w["tex_size"]
		h._buckets.weapon_row(w["tex_path"], w["tex"],
				_fold3d(h, xf * _sc2(tsz.x, tsz.y), h.ZB_WEAPON), _weapon_col)
	if has_s:
		var sh: Dictionary = h._shield
		var xf2: Transform2D = h._acc[sh["hand"]] * sh["attach"] * sh["sprite_xf"]
		var tsz2: Vector2 = sh["tex_size"]
		h._buckets.weapon_row(sh["tex_path"], sh["tex"],
				_fold3d(h, xf2 * _sc2(tsz2.x, tsz2.y), h.ZB_WEAPON), _weapon_col)

var _weapon_col := Color(-1, -1, -1, -1)
var _weapon_tint := Color(-1, -1, -1, -1)
var _weapon_alpha := -1.0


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
