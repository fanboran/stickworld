extends RefCounted
## proc_stick_extras.gd —— proc_stick_host 的武器/盾挂接、阴影、血条、劳作条与接管四角框助手。
##
## 拆出以保持 proc_stick_host.gd 专注生命周期、feed API 与每帧解算调度（< 400 行棘轮口径）。

const StickRigAPI := preload("res://modules/stick_rig/api.gd")
const WEAPON_HELPER := preload("res://modules/stick_rig/api.gd").WEAPON_SCRIPT
const SHADOW_SHADER := preload("res://modules/hd2d/shaders/char_shadow.gdshader")
const Pose := preload("res://modules/hd2d/scripts/char_stage/proc_stick_pose.gd")

const BAR_H := (144.0 - 8.0) / 24.0
const BAR_STAGGER_RANGE := 0.5
const BAR_STAGGER_PHASE := 1.35
const BAR_STAGGER_ID_PHASE := 1.7
const ZB_WEAPON := 0.040
const WP_SIZE := Vector2(1.3, 0.16)
const WP_LIFT := -0.15

static var _weapon_spec_cache: Dictionary = {}
static var _bracket_tex: ImageTexture = null

var shadow: MeshInstance3D = null
var shadow_mat: ShaderMaterial = null
var wp_bg: MeshInstance3D = null
var wp_fill: MeshInstance3D = null
var wp_ratio := -1.0
var bracket_quad: MeshInstance3D = null
var weapon: Dictionary = {}
var shield: Dictionary = {}


func build_shadow(host: Node3D) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(2.6, 1.45)
	shadow = MeshInstance3D.new()
	shadow.mesh = q
	shadow_mat = ShaderMaterial.new()
	shadow_mat.shader = SHADOW_SHADER
	shadow.material_override = shadow_mat
	shadow.rotation = Vector3(deg_to_rad(-90), 0, 0)
	shadow.position = Vector3(0, 0.09, 0)
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(shadow)


func sync_shadow(pos: Vector3, ground_lift: float, depth: float) -> void:
	if shadow != null:
		shadow.position = Vector3(pos.x, ground_lift + 0.09, pos.z)
		shadow.scale = Vector3(depth, depth, 1.0)


func sync_light(tint: Color) -> void:
	if shadow_mat != null:
		shadow_mat.set_shader_parameter("blob_color",
				Color(0.06, 0.05, 0.05, 0.50 * clampf(tint.get_luminance() + 0.25, 0.0, 1.0)))


func set_weapon_type(wt: int) -> void:
	weapon = _load_weapon_spec(str(StickRigAPI.WEAPON_SCENE_PATHS.get(wt, "")))


func set_shield_visible(on: bool) -> void:
	shield = {} if not on else _load_weapon_spec(StickRigAPI.WEAPON_SHIELD_PATH)


func write_weapons(buckets: Node, pose_arr: PackedVector3Array, pos: Vector3, tilt_deg: float,
		m2w: float, s_unit: float, depth: float, flip: bool, tint: Color, alpha: float) -> void:
	var col := Color(tint.r, tint.g, tint.b, alpha)
	if not weapon.is_empty():
		_emit_item(buckets, weapon, pose_arr[Pose.J.EL_I], pose_arr[Pose.J.HA_I],
				pos, tilt_deg, m2w, s_unit, depth, flip, col)
	if not shield.is_empty():
		_emit_item(buckets, shield, pose_arr[Pose.J.EL_O], pose_arr[Pose.J.HA_O],
				pos, tilt_deg, m2w, s_unit, depth, flip, col)


func _emit_item(buckets: Node, item: Dictionary, pe: Vector3, ph: Vector3, pos: Vector3,
		tilt_deg: float, m2w: float, s_unit: float, depth: float, flip: bool, col: Color) -> void:
	var sx := -m2w if flip else m2w
	var e2 := Vector2(pe.x * sx, pe.y * m2w)
	var h2 := Vector2(ph.x * sx, ph.y * m2w)
	var fdir := h2 - e2
	var ang := atan2(fdir.y, fdir.x) if fdir.length_squared() > 1e-6 else (PI if flip else 0.0)
	var sp_xf: Transform2D = item["sprite_xf"]
	var off: Vector2 = item["offset"]
	var sz: Vector2 = item["tex_size"]
	var rig_s := s_unit * depth
	var c_rot := ((off + sp_xf.origin) * rig_s).rotated(ang)
	if flip:
		c_rot.y = -c_rot.y
	var pos2 := h2 + c_rot
	var w_w := sz.x * absf(sp_xf.x.length()) * rig_s
	var w_h := sz.y * absf(sp_xf.y.length()) * rig_s
	var t := deg_to_rad(tilt_deg)
	var ct := cos(t)
	var st := sin(t)
	var ca := cos(ang)
	var sa := sin(ang)
	var fy := -1.0 if flip else 1.0
	var ax := Vector3(ca * w_w, sa * ct * w_w, -sa * st * w_w)
	var ay := Vector3(-sa * fy * w_h, ca * fy * ct * w_h, -ca * fy * st * w_h)
	var az := Vector3(0.0, st, ct)
	var orig := Vector3(pos.x + pos2.x, pos.y + pos2.y * ct + ZB_WEAPON * st, pos.z - pos2.y * st + ZB_WEAPON * ct)
	buckets.weapon_row(item["tex"], item["tex_path"], Transform3D(Basis(ax, ay, az), orig), col)


func feed_bar(buckets: Node, host_id: int, bar_state: Dictionary, pos: Vector3,
		tilt_deg: float, depth: float, alpha: float, tint: Color, flip: bool) -> void:
	var atlas: Node = buckets.get("bar_atlas")
	if atlas == null or bar_state.is_empty():
		return
	var t := deg_to_rad(tilt_deg)
	var ct := cos(t)
	var st := sin(t)
	var phase := pos.z * BAR_STAGGER_PHASE + (BAR_STAGGER_ID_PHASE if (host_id & 1) == 1 else 0.0)
	var h := BAR_H * depth + (0.5 + 0.5 * sin(phase)) * BAR_STAGGER_RANGE
	atlas.feed(host_id, bar_state, Vector3(pos.x, pos.y + h * ct, pos.z - h * st),
			tilt_deg, depth, alpha, tint, flip)


func release_bar(buckets: Node, host_id: int) -> void:
	if buckets != null and is_instance_valid(buckets):
		var atlas: Node = buckets.get("bar_atlas")
		if atlas != null:
			atlas.release(host_id)


func set_work_progress(host: Node3D, ratio: float, pos: Vector3, tilt_deg: float, depth: float) -> void:
	if is_equal_approx(wp_ratio, ratio):
		return
	wp_ratio = ratio
	if ratio >= 0.0 and wp_bg == null:
		wp_bg = _make_flat_quad(host, WP_SIZE, Color(0.08, 0.08, 0.10, 0.72), 6)
		wp_fill = _make_flat_quad(host, WP_SIZE, Color(0.95, 0.72, 0.18, 0.95), 7)
	layout_work_bar(pos, tilt_deg, depth)


func layout_work_bar(pos: Vector3, tilt_deg: float, depth: float) -> void:
	if wp_bg == null:
		return
	var show := wp_ratio >= 0.0
	wp_bg.visible = show
	wp_fill.visible = show
	if not show:
		return
	var t := deg_to_rad(tilt_deg)
	var ct := cos(t)
	var st := sin(t)
	var b := Basis(Vector3(1, 0, 0), Vector3(0, ct, -st), Vector3(0, st, ct))
	var anchor := Vector3(pos.x, pos.y + (6.0 + WP_LIFT) * depth, pos.z)
	wp_bg.basis = b.scaled(Vector3(depth, depth, 1.0))
	wp_bg.position = anchor
	var r := clampf(wp_ratio, 0.0, 1.0)
	wp_fill.basis = b.scaled(Vector3(depth * r, depth, 1.0))
	wp_fill.position = Vector3(anchor.x - WP_SIZE.x * 0.5 * (1.0 - r) * depth, anchor.y, anchor.z + 0.02)


func set_bracket_visible(host: Node3D, v: bool, pos: Vector3, depth: float) -> void:
	if v and bracket_quad == null:
		var q := QuadMesh.new()
		q.size = Vector2(3.4, 2.2)
		var mi := MeshInstance3D.new()
		mi.mesh = q
		var m := StandardMaterial3D.new()
		m.albedo_texture = _get_bracket_tex()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.render_priority = 5
		mi.material_override = m
		mi.rotation = Vector3(deg_to_rad(-90), 0, 0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		host.add_child(mi)
		bracket_quad = mi
	if bracket_quad != null:
		bracket_quad.position = Vector3(pos.x, pos.y + 0.10, pos.z + 0.35)
		bracket_quad.scale = Vector3(depth, depth, 1.0)
		bracket_quad.visible = v


static func _make_flat_quad(host: Node3D, size: Vector2, color: Color, priority: int) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.no_depth_test = true
	m.render_priority = priority
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	host.add_child(mi)
	return mi


static func _load_weapon_spec(scene_path: String) -> Dictionary:
	if scene_path.is_empty():
		return {}
	if _weapon_spec_cache.has(scene_path):
		return _weapon_spec_cache[scene_path] as Dictionary
	var scene := load(scene_path) as PackedScene
	if scene == null:
		return {}
	var spec: Dictionary = WEAPON_HELPER.visual_spec(scene)
	var out: Dictionary = {} if spec.is_empty() else {
		"tex": spec["texture"],
		"tex_path": spec["texture_path"],
		"tex_size": spec["texture_size"],
		"offset": spec["offset"],
		"sprite_xf": spec["sprite_transform"],
	}
	_weapon_spec_cache[scene_path] = out
	return out


static func _get_bracket_tex() -> ImageTexture:
	if _bracket_tex != null:
		return _bracket_tex
	var img := Image.create(96, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var white := Color(1, 1, 1, 0.95)
	for k in 4:
		var cx := 8 if k % 2 == 0 else 88
		var cy := 8 if k < 2 else 56
		var dx := 1 if k % 2 == 0 else -1
		var dy := 1 if k < 2 else -1
		for i in 18:
			for tt in 4:
				img.set_pixel(cx + dx * i, cy + tt if dy > 0 else cy - tt, white)
				img.set_pixel(cx + tt if dx > 0 else cx - tt, cy + dy * i, white)
	_bracket_tex = ImageTexture.create_from_image(img)
	return _bracket_tex
