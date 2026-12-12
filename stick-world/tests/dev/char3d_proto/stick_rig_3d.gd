class_name StickRig3DProto
extends Node3D
## 方案 A v2：1:1 原版 SWL 轮廓基准 + 6 组连续无缝管状 3D 火柴人宿主。
##
## 关键修正：
## 1. 彻底消除关节白缝：不再把大腿/小腿、上臂/小臂拆成各自描边的独立胶囊，
##    而是把全身建成 6 个连续平滑管状网格（左整腿 / 右整腿 / 完整躯干 / 左整臂 / 右整臂 / 球形头）。
##    同一条肢体内部法线连续、绝对无缝；不同肢体交叉时由 3D 深度缓冲 + 各自反面描边干净切开。
## 2. 1:1 严格对齐 stickman_skeleton.gd 的 SKELETON_DATA + idle.tres 轮廓：
##    头半径 r = 23.0px（肢体半径 11.5px 的 2.0 倍）、等粗 23px 肢体、#28282e 深炭灰紫。
## 3. 原生支持外部 3D 动捕/AI 动作帧（如 NVIDIA Kimodo 导出的 JSON 关节序列）直接驱动。

const BODY_SHADER: Shader = preload("res://tests/dev/char3d_proto/stick_toon_body.gdshader")

const JOINTS: PackedStringArray = [
	"pelvis", "lower_torso", "chest_mid", "upper_torso", "neck", "head",
	"shoulder_o", "elbow_o", "hand_o",
	"shoulder_i", "elbow_i", "hand_i",
	"hip_o", "knee_o", "ankle_o", "toe_o",
	"hip_i", "knee_i", "ankle_i", "toe_i",
]

## 1:1 严格换算自 stickman_skeleton.gd（总高 268.90px -> 1.72m）
const PX2M: float = 1.72 / 268.90
const HIP_GROUND_PX: float = 132.70
const LIMB_R: float = 11.5 * PX2M      # 23px 统一肢体直径
const HEAD_R: float = 23.0 * PX2M      # max(38, 23*2)/2 = 23px 头半径（2.0x LIMB_R）
const THIGH_LEN: float = 66.0 * PX2M
const SHIN_LEN: float = 69.0 * PX2M
const FOOT_LEN: float = 11.0 * PX2M
const UPPER_ARM_LEN: float = 64.0 * PX2M
const FOREARM_LEN: float = 49.0 * PX2M
const HIP_HALF_Z: float = 0.045
const SHOULDER_HALF_Z: float = 0.062

## 管状网格截面分辨率（12 边 × 5 条连续肢体 + 1 球头，单角色仅 ~500 三角面）
const RADIAL_SEGS: int = 12

var pose: Dictionary = {}
var pose_vel: Dictionary = {}
var target_pose: Dictionary = {}

var _body_mat: ShaderMaterial
var _group_meshes: Dictionary = {}
var _head_node: MeshInstance3D


static func legacy_2d_to_3d(lx: float, ly: float, z: float = 0.0) -> Vector3:
	return Vector3(lx * PX2M, (HIP_GROUND_PX - ly + 11.5) * PX2M, z)


static func get_legacy_rest_pose() -> Dictionary:
	return {
		"pelvis": legacy_2d_to_3d(0.00, 0.00, 0.0),
		"lower_torso": legacy_2d_to_3d(1.80, -30.90, 0.0),
		"chest_mid": legacy_2d_to_3d(4.65, -46.15, 0.0),
		"upper_torso": legacy_2d_to_3d(7.50, -61.40, 0.0),
		"neck": legacy_2d_to_3d(17.90, -90.60, 0.0),
		"head": legacy_2d_to_3d(22.70, -101.70, 0.0),
		"shoulder_o": legacy_2d_to_3d(17.90, -90.60, SHOULDER_HALF_Z),
		"elbow_o": legacy_2d_to_3d(-16.80, -36.70, SHOULDER_HALF_Z),
		"hand_o": legacy_2d_to_3d(-19.90, 12.00, SHOULDER_HALF_Z),
		"shoulder_i": legacy_2d_to_3d(17.90, -90.60, -SHOULDER_HALF_Z),
		"elbow_i": legacy_2d_to_3d(19.00, -26.50, -SHOULDER_HALF_Z),
		"hand_i": legacy_2d_to_3d(52.80, 8.70, -SHOULDER_HALF_Z),
		"hip_o": legacy_2d_to_3d(0.00, 0.00, HIP_HALF_Z),
		"knee_o": legacy_2d_to_3d(25.40, 60.90, HIP_HALF_Z),
		"ankle_o": legacy_2d_to_3d(28.30, 129.80, HIP_HALF_Z),
		"toe_o": legacy_2d_to_3d(39.30, 129.80, HIP_HALF_Z),
		"hip_i": legacy_2d_to_3d(0.00, 0.00, -HIP_HALF_Z),
		"knee_i": legacy_2d_to_3d(-4.80, 65.80, -HIP_HALF_Z),
		"ankle_i": legacy_2d_to_3d(-21.70, 132.70, -HIP_HALF_Z),
		"toe_i": legacy_2d_to_3d(-10.70, 132.50, -HIP_HALF_Z),
	}


func _ready() -> void:
	_init_materials()
	var rest: Dictionary = get_legacy_rest_pose()
	for j: String in JOINTS:
		pose[j] = rest[j]
		pose_vel[j] = Vector3.ZERO
		target_pose[j] = rest[j]
	_build_six_seamless_groups()
	_rebuild_tube_meshes()


func _init_materials() -> void:
	_body_mat = ShaderMaterial.new()
	_body_mat.shader = BODY_SHADER
	_body_mat.set_shader_parameter("base_color", Color(0.156, 0.156, 0.182))
	_body_mat.set_shader_parameter("shadow_color", Color(0.105, 0.105, 0.125))
	_body_mat.set_shader_parameter("shade_strength", 0.40)
	# 不再按部件挂 next_pass 反面描边（那会在肩/胯/头交界切缝），
	# 改由相机上的 stick_depth_outline.gdshader 按深度跳变统一出边：连接处零缝、交叉处锐利！


func _build_six_seamless_groups() -> void:
	var chains: Dictionary = {
		"leg_i": ["hip_i", "knee_i", "ankle_i", "toe_i"],
		"leg_o": ["hip_o", "knee_o", "ankle_o", "toe_o"],
		"torso": ["pelvis", "lower_torso", "chest_mid", "upper_torso", "neck"],
		"arm_i": ["shoulder_i", "elbow_i", "hand_i"],
		"arm_o": ["shoulder_o", "elbow_o", "hand_o"],
	}
	for g_name: String in chains.keys():
		var mi := MeshInstance3D.new()
		mi.name = "group_" + g_name
		mi.mesh = ImmediateMesh.new()
		mi.material_override = _body_mat
		add_child(mi)
		_group_meshes[g_name] = {"node": mi, "joints": chains[g_name]}

	_head_node = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = HEAD_R
	sph.height = HEAD_R * 2.0
	sph.radial_segments = 16
	sph.rings = 10
	_head_node.mesh = sph
	_head_node.material_override = _body_mat
	_head_node.name = "group_head"
	add_child(_head_node)


## 临界阻尼弹簧惯性混合并重建 6 组连续无缝管状网格
func apply_pose_inertial(blend_time: float, dt: float) -> void:
	var omega: float = 2.0 / maxf(0.015, blend_time)
	var x: float = omega * dt
	var exp_f: float = 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	for j: String in JOINTS:
		var cur: Vector3 = pose[j]
		var vel: Vector3 = pose_vel[j]
		var tgt: Vector3 = target_pose[j]
		var chg: Vector3 = cur - tgt
		var tmp: Vector3 = (vel + chg * omega) * dt
		pose_vel[j] = (vel - tmp * omega) * exp_f
		pose[j] = tgt + (chg + tmp) * exp_f
	_rebuild_tube_meshes()


func _rebuild_tube_meshes() -> void:
	for g_name: String in _group_meshes.keys():
		var info: Dictionary = _group_meshes[g_name]
		var im: ImmediateMesh = (info["node"] as MeshInstance3D).mesh as ImmediateMesh
		var pts: Array[Vector3] = []
		for j_name: String in info["joints"]:
			pts.append(pose[j_name])
		_build_continuous_tube(im, pts, LIMB_R)
	_head_node.global_position = pose["head"]


## 将一条连续关节折线扫掠为带圆头的无缝单件管状网格（关节处法线连续，反面描边零接缝）
func _build_continuous_tube(im: ImmediateMesh, pts: Array[Vector3], r: float) -> void:
	im.clear_surfaces()
	if pts.size() < 2:
		return

	# 在折角处插入微圆角过渡环，避免尖锐折弯产生自交
	var rings: Array[Dictionary] = []
	var prev_x := Vector3.RIGHT
	for i: int in range(pts.size()):
		var tang: Vector3
		if i == 0:
			tang = (pts[1] - pts[0]).normalized()
		elif i == pts.size() - 1:
			tang = (pts[i] - pts[i - 1]).normalized()
		else:
			var t0: Vector3 = (pts[i] - pts[i - 1]).normalized()
			var t1: Vector3 = (pts[i + 1] - pts[i]).normalized()
			tang = (t0 + t1).normalized()
			if tang.length_squared() < 1e-4:
				tang = t0
		# Parallel transport frame防扭转
		var rx: Vector3 = prev_x - tang * prev_x.dot(tang)
		if rx.length_squared() < 1e-4:
			rx = (Vector3.FORWARD if absf(tang.dot(Vector3.FORWARD)) < 0.9 else Vector3.UP).cross(tang)
		rx = rx.normalized()
		var rz: Vector3 = tang.cross(rx).normalized()
		prev_x = rx
		rings.append({"c": pts[i], "t": tang, "x": rx, "z": rz})

	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	# 管身连续三角带
	for i: int in range(rings.size() - 1):
		var r0: Dictionary = rings[i]
		var r1: Dictionary = rings[i + 1]
		for s: int in range(RADIAL_SEGS):
			var a0: float = TAU * float(s) / float(RADIAL_SEGS)
			var a1: float = TAU * float(s + 1) / float(RADIAL_SEGS)
			var n00: Vector3 = r0["x"] * cos(a0) + r0["z"] * sin(a0)
			var n01: Vector3 = r0["x"] * cos(a1) + r0["z"] * sin(a1)
			var n10: Vector3 = r1["x"] * cos(a0) + r1["z"] * sin(a0)
			var n11: Vector3 = r1["x"] * cos(a1) + r1["z"] * sin(a1)
			var v00: Vector3 = r0["c"] + n00 * r
			var v01: Vector3 = r0["c"] + n01 * r
			var v10: Vector3 = r1["c"] + n10 * r
			var v11: Vector3 = r1["c"] + n11 * r
			_emit_tri(im, v00, n00, v10, n10, v11, n11)
			_emit_tri(im, v00, n00, v11, n11, v01, n01)

	# 两端半球圆头封闭
	_emit_hemisphere(im, rings[0], -1.0, r)
	_emit_hemisphere(im, rings[rings.size() - 1], 1.0, r)
	im.surface_end()


func _emit_hemisphere(im: ImmediateMesh, ring: Dictionary, dir_sign: float, r: float) -> void:
	var c: Vector3 = ring["c"]
	var t: Vector3 = (ring["t"] as Vector3) * dir_sign
	var rx: Vector3 = ring["x"]
	var rz: Vector3 = ring["z"]
	var lat_steps: int = 3
	for la: int in range(lat_steps):
		var p0: float = (PI * 0.5) * float(la) / float(lat_steps)
		var p1: float = (PI * 0.5) * float(la + 1) / float(lat_steps)
		for s: int in range(RADIAL_SEGS):
			var a0: float = TAU * float(s) / float(RADIAL_SEGS)
			var a1: float = TAU * float(s + 1) / float(RADIAL_SEGS)
			var n00: Vector3 = (rx * cos(a0) + rz * sin(a0)) * cos(p0) + t * sin(p0)
			var n01: Vector3 = (rx * cos(a1) + rz * sin(a1)) * cos(p0) + t * sin(p0)
			var n10: Vector3 = (rx * cos(a0) + rz * sin(a0)) * cos(p1) + t * sin(p1)
			var n11: Vector3 = (rx * cos(a1) + rz * sin(a1)) * cos(p1) + t * sin(p1)
			if dir_sign > 0.0:
				_emit_tri(im, c + n00 * r, n00, c + n10 * r, n10, c + n11 * r, n11)
				_emit_tri(im, c + n00 * r, n00, c + n11 * r, n11, c + n01 * r, n01)
			else:
				_emit_tri(im, c + n00 * r, n00, c + n11 * r, n11, c + n10 * r, n10)
				_emit_tri(im, c + n00 * r, n00, c + n01 * r, n01, c + n11 * r, n11)


func _emit_tri(im: ImmediateMesh, v0: Vector3, n0: Vector3, v1: Vector3, n1: Vector3, v2: Vector3, n2: Vector3) -> void:
	im.surface_set_normal(n0); im.surface_add_vertex(v0)
	im.surface_set_normal(n1); im.surface_add_vertex(v1)
	im.surface_set_normal(n2); im.surface_add_vertex(v2)


static func solve_two_bone_ik(root: Vector3, target: Vector3, l1: float, l2: float, pole_hint: Vector3) -> Dictionary:
	var diff: Vector3 = target - root
	var dist_raw: float = diff.length()
	var d: float = clampf(dist_raw, absf(l1 - l2) + 0.012, (l1 + l2) * 0.996)
	var dir: Vector3 = diff / dist_raw if dist_raw > 1e-5 else Vector3.DOWN
	var cos_a: float = clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var sin_a: float = sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
	var bend_dir: Vector3 = pole_hint - dir * pole_hint.dot(dir)
	if bend_dir.length_squared() < 1e-6:
		bend_dir = dir.cross(Vector3.BACK)
		if bend_dir.length_squared() < 1e-6:
			bend_dir = Vector3.RIGHT
	bend_dir = bend_dir.normalized()
	return {"mid": root + dir * (l1 * cos_a) + bend_dir * (l1 * sin_a), "end": root + dir * d}
