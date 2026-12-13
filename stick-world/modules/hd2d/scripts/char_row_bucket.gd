extends Node
## char_row_bucket.gd —— 行桶（官方 setter 写行；多实例网格的一行 = 一个面片）。
##
## 从 char_direct_buckets.gd 的内部类拆出（行数棘轮口径）：桶管理（谁用哪个桶、
## 材质/图集绑定）留原文件，本文件只管「一个 MultiMesh 的行怎么写、怎么清、
## 槽块怎么领怎么还」。
##
## 两种用法：
##   紧凑游标桶（武器/盾）：row() 帧戳游标追加，end_tick 把本帧未写的旧行清隐。
##   槽位桶（身体两桶）：slot_block/slot_rows/slot_release——每个宿主一块固定
##   行段，行内容跨帧持久，不写的帧保持上帧姿态（跳写不闪断）。
##
## 写行铁律＝**官方 setter 全程**（set_instance_transform/color/custom_data）：
## 裸 buffer 手打包编码依赖渲染后端格式，官方 setter 是唯一无格式风险的坦途。
##
## 生命周期：由桶管理节点 new + add_child + _setup 装配，随父节点释放。

const StickProf := preload("res://core/services/stick_prof.gd")

## 世界占位 AABB（MultiMesh 剔除按盒，实例动态写入不逐帧精确，给全域冗余）
const WORLD_AABB := AABB(Vector3(-30000.0, -2000.0, -30000.0), Vector3(60000.0, 4000.0, 60000.0))
## 退化变换（零基＝零面积三角形＝隐形；清尾用）
const XF_HIDDEN := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
## 「不写 custom 通道」哨兵色（合法 Color 域之外）
const CUSTOM_SKIP := Color(-1.0, -1.0, -1.0, -1.0)

var mm: MultiMesh = null
var cursor := 0            # 本帧已写行数
var high_water := 0        # 历史最大行数（instance_count 水位）
var _stamp := -1           # 帧戳（新帧自动复位游标）
## custom 通道是否启用（武器桶 use_custom=false——探针据此跳过
## get_instance_custom_data，否则每帧刷「isn't using custom data」报错）
var use_custom := false
## 槽位模式（身体两桶 = true）：行由宿主持久槽块持有，end_tick 不清尾
## （紧凑游标桶 = false：本帧未写行当帧清隐）
var uses_slots := false
## 色/UV 逐行缓存（P0 帧成本治理）：rig 宿主每帧重写的 color/custom 绝大多数
## 与上帧逐位相同（描边白×tint、填充色、UV 子矩形全是静态量）——值不变就
## 跳过 setter（MultiMesh 三通道调用是 rig 宿主 ~17ms/帧的大头之一）。
## 写前值比较：行易主（单位死亡后游标前移、后继单位行序前移）时新值≠旧值
## 照样落写，无陈旧缓存风险。变换通道每帧必写（动画位移动态），不缓存。
var _col_cache := PackedColorArray()
var _cus_cache := PackedColorArray()
const SENTINEL := Color(-1.0, 0.0, 0.0, 0.0)
## 塌陷探针：上一帧游标（-1=未记）
var _last_cursor := -1
## 行 0 数据探针去重缓存
var _last_row0_probe := ""

# ── 槽位模式的槽块簿记 ──
## 空闲槽块基下标池（值语义 PackedInt32Array 不可变元素——用普通 Array）
var _slot_free: Array = []
## 在役槽块：base -> 当前占用行数（release 校验，防双还）
var _slot_live: Dictionary = {}
## 槽块容量：base -> 首次拨出时的行数（块自首拨起固定不变；复用按它校验）
var _slot_cap: Dictionary = {}


func _setup(name: String, mesh: ArrayMesh, mat: Material, p_use_custom: bool) -> void:
	set_name(name)
	use_custom = p_use_custom
	var mmi := MultiMeshInstance3D.new()
	mmi.material_override = mat
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = use_custom
	mm.mesh = mesh
	mm.instance_count = 0
	mm.custom_aabb = WORLD_AABB
	mmi.multimesh = mm
	add_child(mmi)

## 扩容到 high_water（水位只增不减）。MultiMesh instance_count 赋值 = 实例缓冲区
## **重新分配并全零**（颜色/自定义通道归零透明）——缓存必须全量失效，否则跳写
## 通道停在零值 = 整批身体隐形（2026-10-13 r35 连拍实锤：血条/箭矢/影在、
## 身体全没；写入侧游标正常）。稳态零开销。
func _realloc() -> void:
	mm.instance_count = high_water
	_col_cache.resize(high_water)
	_cus_cache.resize(high_water)
	_col_cache.fill(SENTINEL)
	_cus_cache.fill(SENTINEL)

## 行写入（官方 setter 三通道；custom=CUSTOM_SKIP 则不写该通道）
func row(xf: Transform3D, col: Color, custom: Color) -> void:
	var f := Engine.get_process_frames()
	if f != _stamp:
		_stamp = f
		cursor = 0
	if cursor >= high_water:
		high_water = cursor + 1
		_realloc()
	mm.set_instance_transform(cursor, xf)
	if _col_cache[cursor] != col:
		mm.set_instance_color(cursor, col)
		_col_cache[cursor] = col
	if custom != CUSTOM_SKIP and _cus_cache[cursor] != custom:
		mm.set_instance_custom_data(cursor, custom)
		_cus_cache[cursor] = custom
	cursor += 1

# ── 槽位模式（char_rig_3d 身体两桶专用；武器桶仍走 row() 紧凑游标）──
# 为什么：身体行占全场行数的 ~95%（38 行/单位），是密度档跳写节流的对象——
# 紧凑游标制下任何一帧不写 = end_tick 清尾 = 单位隐身一帧（跳帧闪断，2026-10-13
# r35 连拍实锤的同族机制）。槽位制 = 每宿主一块固定行段（build 时领、
# _exit_tree 还），不写的帧行内容**保持上帧姿态**（无闪断），跳写节流由此可行。
# 槽位簿记与 char_bar_atlas 的 slot 池同款纪律（release 即写退化行 + 还池）。

## 领一块 rows 行的槽段，返回基下标。
## 复用条件 = 空闲 **且容量 ≥ rows**。换装走「还槽 → 按新部件数重新领」：
## 部件数变多时（无甲 15 件 → 穿甲 29 件）旧块装不下，必须按水位新拨并扩容。
## 不校验容量的后果：写入越过块尾——单角色时越过高水位（引擎报 Instance index
## out of bounds + 缓存越界抛错，身体行停写）；多角色时静默写进**下一个角色的
## 行块**（邻居身体被覆盖），且复用路径水位不涨、坏了就一直坏。
func slot_block(rows: int) -> int:
	for i in _slot_free.size():
		var cand: int = int(_slot_free[i])
		if cand >= 0 and not _slot_live.has(cand) and int(_slot_cap.get(cand, 0)) >= rows:
			# 池里存的是 base（释放时已写退化行），直接复用
			_slot_free.remove_at(i)
			_slot_live[cand] = rows
			return cand
	var base := high_water
	high_water = base + rows
	if high_water > mm.instance_count:
		_realloc()   # 扩容 = 缓冲重分配全零（见 _realloc 注）
	_slot_cap[base] = rows
	_slot_live[base] = rows
	return base

## 还槽：块内行写退化变换（立即隐形）+ 回收进池。双还防御（不在役即忽略）。
func slot_release(base: int) -> void:
	var rows: Variant = _slot_live.get(base, -1)
	if typeof(rows) != TYPE_INT or int(rows) <= 0:
		return
	_slot_live.erase(base)
	_slot_free.append(base)
	for i in int(rows):
		mm.set_instance_transform(base + i, XF_HIDDEN)

## 槽块容量（首拨行数；未知块 = 0）
func slot_capacity(base: int) -> int:
	return int(_slot_cap.get(base, 0))

## 槽位行写入（官方 setter 三通道 + 值缓存跳写；custom=CUSTOM_SKIP 不写该通道）。
## 与 row() 的差异：无帧戳/游标（槽位内容跨帧持久），按绝对行号寻址。
func slot_row(idx: int, xf: Transform3D, col: Color, custom: Color) -> void:
	mm.set_instance_transform(idx, xf)
	if _col_cache[idx] != col:
		mm.set_instance_color(idx, col)
		_col_cache[idx] = col
	if custom != CUSTOM_SKIP and _cus_cache[idx] != custom:
		mm.set_instance_custom_data(idx, custom)
		_cus_cache[idx] = custom

## 槽位批量写（宿主热环直通）：xfs/cols/cuss 三表按行序写进 [base, base+n)。
## offset = 三表的行选取偏移（宿主把描边/填充行交错成偶/奇的单表——本桶取
## offset + i*2 号元素）。行内容组装在宿主子域（折算数学），
## 桶侧只做官方 setter + 值缓存——单次调用省掉逐行 slot_row 的方法调用税
##（每宿主 38 行 × ~1µs）
func slot_rows(base: int, xfs: Array, cols: Array, cuss: Array, n: int,
		offset: int) -> void:
	var k := offset
	for i in n:
		var idx := base + i
		mm.set_instance_transform(idx, xfs[k])
		var col: Color = cols[k]
		if _col_cache[idx] != col:
			mm.set_instance_color(idx, col)
			_col_cache[idx] = col
		var cus: Color = cuss[k]
		if cus != CUSTOM_SKIP and _cus_cache[idx] != cus:
			mm.set_instance_custom_data(idx, cus)
			_cus_cache[idx] = cus
		k += 2


## 槽位连续批量写（单桶直通，步长=1；程序化火柴人专用）
func slot_rows_dense(base: int, xfs: Array, cols: Array, cuss: Array, n: int) -> void:
	for i in n:
		var idx := base + i
		mm.set_instance_transform(idx, xfs[i])
		var col: Color = cols[i]
		if _col_cache[idx] != col:
			mm.set_instance_color(idx, col)
			_col_cache[idx] = col
		var cus: Color = cuss[i]
		if cus != CUSTOM_SKIP and _cus_cache[idx] != cus:
			mm.set_instance_custom_data(idx, cus)
			_cus_cache[idx] = cus


## 尾部清隐（宿主全写完后调：本帧未写的旧行退化隐形——零面积三角形；
## 整帧零写入时游标也要复位，否则上帧旧行残留可见）
func end_tick() -> void:
	# 槽位桶跳过逐帧清尾：行内容跨帧持久（跳写=保持上帧姿态，非隐身），
	# 隐形只在 slot_release 时一次性写退化行
	if uses_slots:
		return
	var f := Engine.get_process_frames()
	if f != _stamp:
		_stamp = f
		cursor = 0
	# 整帧零写/塌陷边沿探针（STICK_PROBE=1 才开，vanish 类报障取证口）：
	# 高水位 >50 行时游标跌 0 = 整桶本帧零写入（全部身体隐形）；
	# 游标较上帧掉幅 >30% 水位 = 大批单位停写（跳写塌陷级）
	if StickProf._probe_on() and high_water > 50:
		if cursor == 0 and _last_cursor > 0:
			print("[RowProbe] %s f=%d 整帧零写 high=%d" % [name, f, high_water])
		elif _last_cursor > 0 and cursor < _last_cursor * 0.7:
			print("[RowProbe] %s f=%d 塌陷 %d→%d high=%d" % [
					name, f, _last_cursor, cursor, high_water])
	_last_cursor = cursor
	# 行 0 数据变更探针（低频采样；custom 探针仅 use_custom 桶——武器桶
	# 读了就是每帧报错刷屏）。custom=UV 子矩形、color=实例色都是行内容
	# 静态量——跳变 = 缓冲与缓存失同步/行内容被改写（vanish 类
	# "行在但隐形"的 GPU 侧取证口）
	if StickProf._probe_on() and high_water > 50 and f % 15 == 0:
		if use_custom:
			var c0: Color = mm.get_instance_custom_data(0)
			var col0: Color = mm.get_instance_color(0)
			var key := "%s|%s" % [c0, col0]
			if key != _last_row0_probe:
				_last_row0_probe = key
				print("[RowProbe] %s f=%d 行0 custom=%s color=%s" % [name, f, c0, col0])
		# 行退化探针（低频采样）：均匀抽 4 行查变换基长度，接近零 =
		# 零面积三角形（写入侧给的是退化变换 → 隐形的直接证据）
		for k in 4:
			var idx := int(high_water * float(k) / 4.0)
			if idx >= high_water:
				idx = high_water - 1
			var xf0 := mm.get_instance_transform(idx)
			var bl := xf0.basis.x.length() + xf0.basis.y.length() \
					+ xf0.basis.z.length()
			if bl < 0.01:
				print("[RowProbe] %s f=%d 行%d 退化 basis_len=%.5f" % [
						name, f, idx, bl])
	# 跳写塌陷打点（STICK_TRACE_WRITE=1）：>30% 行未写 = 有单位跳帧
	#（行按调用序分配，跳写者之后的所有单位行序前移、尾部当帧消失——
	# 「整个身体闪烁消失」候选机制的取证口）
	if OS.get_environment("STICK_TRACE_WRITE") == "1" and cursor > 0 \
			and cursor < high_water * 0.7:
		print("[WriteTrace] %s f=%d cursor=%d high=%d 跳写塌陷" % [name, f, cursor, high_water])
	for i in range(cursor, high_water):
		mm.set_instance_transform(i, XF_HIDDEN)
	# 水位不回缩（避免频繁 realloc；隐形行零渲染成本）
