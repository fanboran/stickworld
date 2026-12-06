extends Node
## char_direct_buckets.gd —— 关节烘焙路线的全局 3D 桶管理（每 hd2d_world 一份）。
##
## 职责：角色身体两桶（几何两遍·裁决#24：描边桶 + 填充桶，同款预烘关节
## 贴图图集采样、同 shader 不同 edge_cutoff——见 char3d_body_opaque 头注）
## + 武器/盾（按纹理分桶）+ 关节贴图图集（char_joint_atlas 子节点，宿主
## 申报规格、本节点在版本变化时把新贴图绑给两桶材质）+ 血条图集
##（char_bar_atlas 子节点）。
##
## 写段铁律＝**官方 setter 全程**（set_instance_transform/color/custom_data，
## 交接档 §二b-1 裁定：裸 buffer 手打包编码是死路，官方 setter 是唯一无格式
## 风险的坦途——temp/mm3d_setter_probe 实证三通道全到位）。紧凑行制：宿主在
## 晚优先级 _process(1100) 逐行追加（行写入自带帧戳游标复位），本节点 1200
## 清尾部（退化变换）——无段池无空闲簿记，死单位不追加即消失。
##
## 渐隐（尸体）不换桶——实例色 alpha 逐帧压低（本桶材质本就是 blend_mix
## 透明混合，深度写保跨角色遮挡）。

const BODY_SHADER := preload("res://modules/hd2d/shaders/char3d_body_opaque.gdshader")
const STROKE_SHADER := preload("res://modules/hd2d/shaders/char3d_body_stroke.gdshader")
const Outline: GDScript = preload("res://modules/stick_rig/api.gd").OUTLINE_PROFILE_SCRIPT
const StickProf := preload("res://core/services/stick_prof.gd")
const WEAPON_SHADER := preload("res://modules/hd2d/shaders/char3d_weapon_atlas.gdshader")
const JOINT_ATLAS_SCRIPT := preload("res://modules/hd2d/scripts/char_joint_atlas.gd")
const BAR_ATLAS_SCRIPT := preload("res://modules/hd2d/scripts/char_bar_atlas.gd")

## 行桶（官方 setter 写行；紧凑游标/槽位两种模式）——槽块领还簿记、清尾与
## 写行值缓存在其头注；本文件只管桶的装配/材质/图集绑定
const RowBucket := preload("res://modules/hd2d/scripts/char_row_bucket.gd")

# ─────────────────────────── 静态网格（3D 版） ───────────────────────────

## 1x1 居中 quad（XY 平面，z=0，白色顶点色——MultiMesh 实例色与顶点色相乘）
static var _quad3d: ArrayMesh = null

static func get_quad3d() -> ArrayMesh:
	if _quad3d != null:
		return _quad3d
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0.5, 0.5, 0), Vector3(-0.5, 0.5, 0),
	])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
	])
	var cols := PackedColorArray()
	cols.resize(4)
	cols.fill(Color.WHITE)
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_quad3d = m
	return m


# ─────────────────────────── 实例状态 ───────────────────────────

## 描边桶（几何两遍的底遍：加宽胶囊行、白色实例色、ZB_STROKE 垫后；
## edge_cutoff=0.5 硬切＝环宽即几何意图宽，2026-10-13 创始人点正「描边太粗」
## 后与填充同款收口——旧 0.004 软阈保留 mip 摊开的 alpha 裙边（实测 4~14px））
var stroke: RowBucket = null
var _stroke_mat: ShaderMaterial = null
var body: RowBucket = null          # 身体填充桶（edge_cutoff=0.5 硬切边——内边界 crisp）
var _body_mat: ShaderMaterial = null
## 描边单侧宽的唯一发布值（rig px，已量化）：所有宿主只读本值，不各自对
## 连续 zoom 做 round，避免档边界的微小浮点抖动让描边粗细反复跳档。
## 屏幕宽度口径与 2D 画布同归 StickOutlineProfile；换档带滞回 + 最小间隔，
## 连续缩放期间不会触发图集重烘风暴。初值按默认观察档 zoom=0.75。
var outline_eff: float = float(Outline.quantize_eff(Outline.hd2d_rig_width(0.75), -1.0))
## 最近一次换档时刻（进程 ms）；连续缩放的最短换档间隔由它守。
var _eff_last_change_ms := -100000
## 最小间隔内被压住的待应用原始宽度；_process 到点再按当前档做滞回判定。
var _eff_pending_raw := -1.0
## 血条显示缩放（世界乘数，2026-11-24 可读性批）：原版槽宽 ≈1.9 倍角色身高，
## 混战里条幅面积是画面第一噪声源。zoom 0.75 基准 0.55，钳 [0.42, 0.72]；
## 只缩面片，条内部绘制/数值不动（原版资产值复用口径不变）。
const BAR_BASE_SCALE := 0.55
var bar_scale := BAR_BASE_SCALE
var _weapon_buckets: Dictionary = {}  # 纹理路径 → 桶（每纹理独立 MultiMesh，纹理=uniform）
## 关节贴图图集（headless 跳过装配；宿主申报规格，版本变化时绑新贴图）
var joint_atlas: Node = null
var _joint_tex_version := -1
## 血条图集（headless 跳过装配）
var bar_atlas: Node = null
## 渲染状态探针去重缓存
var _last_render_state := ""


func _ready() -> void:
	process_priority = 1200  # 宿主(1100) 之后清尾
	if DisplayServer.get_name() != "headless":
		# 描边桶先建（树序即绘制序，语义上「底遍」；深度语义下非必需）
		var stroke_node := RowBucket.new()
		add_child(stroke_node)
		_stroke_mat = ShaderMaterial.new()
		_stroke_mat.shader = STROKE_SHADER
		_stroke_mat.render_priority = -1  # 描边先画，身体填充随后覆盖环内区域
		stroke_node._setup("Char3DBodyStroke", get_quad3d(), _stroke_mat, true)
		stroke_node.uses_slots = true
		stroke = stroke_node
		var body_node := RowBucket.new()
		add_child(body_node)
		_body_mat = ShaderMaterial.new()
		_body_mat.shader = BODY_SHADER
		_body_mat.set_shader_parameter("edge_cutoff", 0.5)
		body_node._setup("Char3DBody", get_quad3d(), _body_mat, true)
		body_node.uses_slots = true
		body = body_node
		joint_atlas = JOINT_ATLAS_SCRIPT.new()
		joint_atlas.name = "JointBakeAtlas"
		add_child(joint_atlas)
		bar_atlas = BAR_ATLAS_SCRIPT.new()
		bar_atlas.name = "CharBarAtlas"
		add_child(bar_atlas)


## 相机缩放变化时刷新描边宽（hd2d_world.set_cam_zoom 调；宿主逐帧读
## outline_eff，量化档变化才触发图集重烘）与血条显示缩放。
func update_outline_eff(cam_zoom: float) -> void:
	var raw: float = float(Outline.hd2d_rig_width(cam_zoom))
	var q: float = float(Outline.quantize_eff(raw, outline_eff))
	if is_equal_approx(q, outline_eff):
		_eff_pending_raw = -1.0
	else:
		var now := Time.get_ticks_msec()
		if now - _eff_last_change_ms < Outline.EFF_MIN_INTERVAL_MS:
			_eff_pending_raw = raw
		else:
			_apply_outline_eff(q)
	# 血条缩放：zoom↑（放大看）收一档、zoom↓（全景）略放保读
	bar_scale = clampf(BAR_BASE_SCALE * pow(0.75 / maxf(cam_zoom, 0.05), 0.35), 0.42, 0.72)


func _apply_outline_eff(q: float) -> void:
	if is_equal_approx(q, outline_eff):
		return
	if OS.get_environment("STICK_TRACE_ATLAS") == "1":
		print("[EffTrace] f=%d eff=%.4f→%.4f" % [
				Engine.get_process_frames(), outline_eff, q])
	outline_eff = q
	_eff_last_change_ms = Time.get_ticks_msec()
	_eff_pending_raw = -1.0


func _process(_delta: float) -> void:
	# 推迟的缩放换档：到最小间隔后按「当前已发布档」重做滞回，避免把
	# 过期 raw 直接套进新档。静态相机下 pending 恒为 -1。
	if _eff_pending_raw > 0.0 \
			and Time.get_ticks_msec() - _eff_last_change_ms >= Outline.EFF_MIN_INTERVAL_MS:
		var q: float = float(Outline.quantize_eff(_eff_pending_raw, outline_eff))
		_apply_outline_eff(q)
		if is_equal_approx(q, outline_eff):
			_eff_pending_raw = -1.0
	if body == null:
		return
	# 图集原子发布：格位表+贴图同帧落地（重烘期间宿主继续用旧套，零错配帧）
	if joint_atlas != null:
		joint_atlas.publish()
		# 关节贴图版本监视：版本 bump（发布）后绑新贴图给两桶材质
		var v: int = joint_atlas.version()
		if v != _joint_tex_version:
			_joint_tex_version = v
			var tex: Texture2D = joint_atlas.texture()
			_body_mat.set_shader_parameter("atlas_tex", tex)
			_stroke_mat.set_shader_parameter("atlas_tex", tex)
	_render_probe()
	var _pt := StickProf.t0()
	stroke.end_tick()
	body.end_tick()
	for path in _weapon_buckets:
		(_weapon_buckets[path]["bucket"] as RowBucket).end_tick()
	StickProf.t1("桶清尾", _pt)


## 身体两桶渲染状态变更探针（STICK_PROBE=1 才开、变更才打一行；vanish 类"行在但隐形"
## 报障的取证口：贴图槽尺寸/实例数/可见层/材质优先级任何一项跳变即现形）
func _render_probe() -> void:
	if not StickProf._probe_on():
		return
	var tex: Texture2D = _body_mat.get_shader_parameter("atlas_tex")
	var tex_key := "null" if tex == null else str(tex.get_size())
	var state := "%s ic=%d/%d vis=%s pri=%d/%d" % [
			tex_key, stroke.mm.instance_count, body.mm.instance_count,
			stroke.get_child(0).visible, _stroke_mat.render_priority, _body_mat.render_priority]
	if state != _last_render_state:
		_last_render_state = state
		print("[BucketsProbe] f=%d %s" % [Engine.get_process_frames(), state])


# ─────────────────────────── 宿主写行口（1100 内调用） ───────────────────────────

## 描边行（几何两遍底遍）：变换 + 白×tint×alpha + 格位 UV 子矩形
func stroke_row(xf: Transform3D, col: Color, uv: Rect2) -> void:
	stroke.row(xf, col, Color(uv.position.x, uv.position.y, uv.size.x, uv.size.y))

## 身体部件填充行：变换 + 真色（填充身体色×tint×alpha）+ 格位 UV 子矩形
func body_row(xf: Transform3D, col: Color, uv: Rect2) -> void:
	body.row(xf, col, Color(uv.position.x, uv.position.y, uv.size.x, uv.size.y))


## 武器/盾行（按纹理分桶；无 custom——整纹理 UV）
func weapon_row(tex_path: String, tex: Texture2D, xf: Transform3D, col: Color) -> void:
	var b: Dictionary = _weapon_buckets.get(tex_path, {})
	if b.is_empty():
		var bucket := RowBucket.new()
		add_child(bucket)
		var mat := ShaderMaterial.new()
		mat.shader = WEAPON_SHADER
		mat.set_shader_parameter("atlas_tex", tex)
		bucket._setup("Char3DWeapon_%d" % _weapon_buckets.size(), get_quad3d(), mat, false)
		b = {"bucket": bucket, "tex": tex}
		_weapon_buckets[tex_path] = b
	(b["bucket"] as RowBucket).row(xf, col, RowBucket.CUSTOM_SKIP)
