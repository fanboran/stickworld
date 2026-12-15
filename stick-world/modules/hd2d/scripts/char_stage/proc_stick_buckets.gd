extends Node
## proc_stick_buckets.gd —— 程序化 3D 火柴人全局 MultiMesh 桶管理（每 hd2d_world 一份）。
##
## 全场百人/千人仅 1 个身体 MultiMesh 桶（含外轮廓、内白边、芯填充与左上受光高光，
## 经解析 SDF 着色器与微深度分层完成）+ 武器/盾分纹理桶 + 血条图集（复用 char_bar_atlas）。

const CAPSULE_SHADER := preload("res://modules/hd2d/shaders/char3d_proc_capsule.gdshader")
const WEAPON_SHADER := preload("res://modules/hd2d/shaders/char3d_weapon_atlas.gdshader")
const BAR_ATLAS_SCRIPT := preload("res://modules/hd2d/scripts/char_bar_atlas.gd")
const RowBucket := preload("res://modules/hd2d/scripts/char_row_bucket.gd")
const Outline: GDScript = preload("res://modules/stick_rig/api.gd").OUTLINE_PROFILE_SCRIPT
const StickProf := preload("res://core/services/stick_prof.gd")
const QuadMesh3D := preload("res://modules/hd2d/scripts/char_quad_mesh.gd")

const BAR_BASE_SCALE := 0.55


## 唯一身体槽位桶（外轮廓 + 裁根内白边 + 芯填充全走解析 SDF，零图集重烘）
var body: RowBucket = null
var _body_mat: ShaderMaterial = null
## 当前发布的描边世界宽（rig px 口径，与 StickOutlineProfile 同源，宿主乘 S 换算）
var outline_eff: float = float(Outline.quantize_eff(Outline.hd2d_rig_width(0.75), -1.0))
## 血条显示缩放（兼容 char_bar_atlas 读取）
var bar_scale := BAR_BASE_SCALE
## 武器/盾按纹理分桶（兼容原有武器贴图）
var _weapon_buckets: Dictionary = {}
## 血条图集（headless 跳过装配）
var bar_atlas: Node = null


func _ready() -> void:
	process_priority = 1200  # 宿主(1100) 之后清武器游标桶尾部
	if DisplayServer.get_name() == "headless":
		return
	var body_node := RowBucket.new()
	add_child(body_node)
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = CAPSULE_SHADER
	body_node._setup("ProcStick3DBody", QuadMesh3D.get_quad3d(), _body_mat, true)
	body_node.uses_slots = true
	body = body_node
	bar_atlas = BAR_ATLAS_SCRIPT.new()
	bar_atlas.name = "CharBarAtlas"
	add_child(bar_atlas)


## 相机缩放变化时即时刷新描边宽（解析 SDF 无需重烘图集，连续平滑无跳档）
func update_outline_eff(cam_zoom: float) -> void:
	outline_eff = maxf(float(Outline.hd2d_rig_width(cam_zoom)), 2.2)
	bar_scale = clampf(BAR_BASE_SCALE * pow(0.75 / maxf(cam_zoom, 0.05), 0.35), 0.42, 0.72)


func _process(_delta: float) -> void:
	if body == null:
		return
	var _pt := StickProf.t0()
	for path in _weapon_buckets:
		(_weapon_buckets[path]["bucket"] as RowBucket).end_tick()
	StickProf.t1("桶清尾", _pt)


## 武器/盾行（按纹理分桶）
func weapon_row(tex: Texture2D, tex_path: String, xf: Transform3D, col: Color) -> void:
	if body == null or tex == null:
		return
	var entry: Dictionary = _weapon_buckets.get(tex_path, {})
	if entry.is_empty():
		var b := RowBucket.new()
		add_child(b)
		var mat := ShaderMaterial.new()
		mat.shader = WEAPON_SHADER
		mat.set_shader_parameter("tex", tex)
		b._setup("Char3DWeap%d" % _weapon_buckets.size(), QuadMesh3D.get_quad3d(), mat, false)
		entry = {"bucket": b, "mat": mat}
		_weapon_buckets[tex_path] = entry
	(entry["bucket"] as RowBucket).row(xf, col, RowBucket.CUSTOM_SKIP)
