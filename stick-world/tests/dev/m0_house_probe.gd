extends RefCounted
## 用导入后的实网格验收墙线与门洞，装配参数只提供探针起始坐标。
const Blockout := preload("res://tests/dev/m0_room_blockout.gd")
const MASK := 16
var _model: MeshInstance3D
var _room: Dictionary


func _init(model: MeshInstance3D, room: Dictionary) -> void:
	_model = model
	_room = room
	var wall := StaticBody3D.new()
	wall.collision_layer = MASK
	wall.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = model.mesh.create_trimesh_shape()
	wall.add_child(shape)
	model.add_child(wall)


func _ray(start: Vector3, end: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(start, end, MASK)
	var hit := _model.get_world_3d().direct_space_state.intersect_ray(query)
	return start.distance_to(hit.position) if not hit.is_empty() else INF


func check() -> bool:
	var origin := _model.global_position
	var foot := origin + Vector3(_room.door_x, _room.plinth_h, 0)
	# 以中心纵线量两侧内墙，避免门洞和窗。
	var center := origin + Vector3.UP * 0.65
	for axis in [Vector3.FORWARD, Vector3.BACK]:
		# 避开门和立柱，从外侧复测抹灰墙面。
		var offset := center + Vector3.LEFT * 0.28
		var outside := 5.0 - _ray(offset + axis * 5, offset)
		if absf(outside - 3.63) > 0.001:
			push_error("外墙位置异常 %s" % outside)
			return false
		var distance := _ray(center, center + axis * 5)
		if absf(distance - 3.37) > 0.001:
			push_error("内墙位置异常 %s" % distance)
			return false
	for i in range(-33, 37):
		var point := foot + Vector3.BACK * (i * 0.1)
		if absf(_ray(point + Vector3.UP * 0.4, point - Vector3.UP) - 0.4) > 0.002:
			push_error("地板中断 %s" % point)
			return false
	var capsule := CapsuleShape3D.new()
	capsule.radius = Blockout.BODY_RADIUS
	capsule.height = Blockout.BODY_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = MASK
	# 离地一厘米，单独验证门洞净空，室外台阶不计入水平扫掠。
	var start := foot + Vector3(0, capsule.height / 2 + 0.01, 4.25)
	query.transform = Transform3D(Basis.IDENTITY, start)
	query.motion = Vector3.FORWARD * 8
	var space := _model.get_world_3d().direct_space_state
	var travel := space.cast_motion(query)[0] * 8
	if absf(travel - (4.25 + 3.37 - capsule.radius)) > 0.06:
		push_error("入口至后墙扫掠距离异常 %s" % travel)
		return false
	query.transform.origin = start + Vector3.FORWARD * 7.15
	query.motion = Vector3.BACK * 7.15
	if space.cast_motion(query)[0] < 1.0:
		return false
	query.transform.origin = start + Vector3.RIGHT * 0.55
	query.motion = Vector3.FORWARD * 2
	if space.cast_motion(query)[0] >= 0.5:
		return false
	print("[house] ", _model.name, " clear=6.74 travel=", travel)
	return true


func cutaway() -> void:
	# 在物理检查之后仅裁掉遮挡视野的网格片元，保留碰撞。
	install_cut(_model, _room.eave_h)
	_model.set_instance_shader_parameter("reveal", 1.0)


static func install_cut(model: MeshInstance3D, eave: float, door_floor := -1.0) -> void:
	# 所有表面共享每栋房屋各自的剖切进度，避免按材质逐帧写参数。
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
uniform vec4 tint : source_color;
uniform float eave;
uniform float door_floor;
instance uniform float reveal = 0.0;
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	// 从临街面向后退去，避免剖切中屋脊两侧出现悬空的檐条。
	float sweep = smoothstep(0.0, 0.58, reveal + (local.z - 4.6) * 0.044);
	float cap = mix(eave + 3.0, eave - 0.42, sweep);
	if (local.z > 3.31) cap = mix(eave + 3.0, 0.48, smoothstep(0.10, 1.0, reveal));
	// 门扇绕本地轴转动，按与前墙相同的世界高度裁切。
	if (door_floor >= 0.0) cap = mix(eave + 3.0, 0.48, smoothstep(0.10, 1.0, reveal)) - door_floor;
	if (local.y > cap) discard;
	ALBEDO = tint.rgb;
}
"""
	for i in model.mesh.get_surface_count():
		var base := model.mesh.surface_get_material(i) as StandardMaterial3D
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("eave", eave)
		mat.set_shader_parameter("door_floor", door_floor)
		mat.set_shader_parameter("tint", base.albedo_color)
		model.set_surface_override_material(i, mat)
