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
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
uniform vec4 tint : source_color;
uniform float eave;
varying vec3 local;
void vertex() { local = VERTEX; }
void fragment() {
	if (local.y > eave - 0.42 || local.z < -3.68 || (local.z > 3.31 && local.y > 0.48)) discard;
	ALBEDO = tint.rgb;
}
"""
	for i in _model.mesh.get_surface_count():
		var base := _model.mesh.surface_get_material(i) as StandardMaterial3D
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("eave", _room.eave_h)
		mat.set_shader_parameter("tint", base.albedo_color)
		_model.set_surface_override_material(i, mat)
