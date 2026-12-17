extends Node3D
## 每个实例独立持有门轴、碰撞和剖切进度。所有坐标在本户内计算。
const Probe := preload("res://tests/dev/m0_house_probe.gd")
const FRONT := 3.5
const RAMP_RUN := 0.77
const RAMP_START := FRONT + 0.2
const RAMP_WIDTH := 1.1
var queue := preload("res://tests/dev/m0_door_queue.gd").new()
var panel: MeshInstance3D
var shell: MeshInstance3D
var door_x: float
var floor_y: float
var reveal := 0.0
var hinge := AnimatableBody3D.new()
var _requested := false
var _hold := 0.0
var _width: float


func build(folder: String, record: Dictionary) -> bool:
	door_x = record.room.door_x
	floor_y = record.room.plinth_h
	_width = record.room.opening[0]
	var height: float = record.room.opening[1]
	var home := _load(folder.path_join(record.file), self)
	var furniture := _load(folder.path_join(record.furniture.file), self)
	hinge.sync_to_physics = false
	hinge.position = Vector3(door_x - _width / 2, floor_y, FRONT - record.room.wall_thickness / 2)
	add_child(hinge)
	var leaf := _load(folder.path_join(record.leaf.file), hinge)
	if not home or not furniture or not leaf:
		return false
	furniture.position.y = floor_y
	shell = home.find_children("*", "MeshInstance3D", true, false)[0]
	shell.create_trimesh_collision()
	furniture.find_children("*", "MeshInstance3D", true, false)[0].create_trimesh_collision()
	panel = leaf.find_children("*", "MeshInstance3D", true, false)[0]
	Probe.install_cut(panel, record.room.eave_h, floor_y)
	Probe.install_cut(shell, record.room.eave_h)
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(record.leaf.maximum[0] - record.leaf.minimum[0],
			record.leaf.maximum[1] - record.leaf.minimum[1], -2 * record.leaf.minimum[2])
	hit.shape = box
	hit.position = Vector3(_width / 2, height / 2, 0)
	hinge.add_child(hit)
	return true


func _load(path: String, parent: Node3D) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	var root := doc.generate_scene(state) as Node3D
	if not root or root.find_children("*", "MeshInstance3D", true, false).size() != 1:
		if root:
			root.free()
		return null
	parent.add_child(root)
	return root


# 本步先汇总所有人的接近方向及占位，再统一推进一次门轴。
func request_passage(visitor: CharacterBody3D, direction: Vector2) -> void:
	var pos := to_local(visitor.global_position)
	var offset := pos.x - door_x
	var dz := pos.z - hinge.position.z
	# 顺街路过不触发。出门一侧需要提前让出向屋内旋转的门扇。
	var approaching := absf(offset) < 0.54 and ((dz >= 0 and dz < 1.24 and direction.y < -0.2)
			or (dz < 0 and dz > -1.98 and direction.y > 0.2))
	var sweep := absf(offset) < _width / 2 + 0.34 and dz > -_width - 0.34 and dz < 0.38
	_requested = _requested or approaching or (sweep and hinge.rotation.y > 0)


func advance(visitor: CharacterBody3D, direction: Vector2, delta: float) -> void:
	request_passage(visitor, direction)
	# 门口已有反向等候者时，保持已开的门至这批人交接，避免反复拍门。
	if _requested or (queue.hold_open() and hinge.rotation.y > 0):
		_hold = 0.24
	else:
		_hold = maxf(0, _hold - delta)
	_requested = false
	var target_angle := PI / 2 if _hold > 0 else 0.0
	hinge.rotation.y = move_toward(hinge.rotation.y, target_angle, delta * 4.5)
	# 门由所有人共用，屋内视野只跟随当前观察对象。
	var pos := to_local(visitor.global_position)
	var offset := pos.x - door_x
	var inside := absf(pos.x) < 2.5 and pos.z > -FRONT and pos.z < FRONT - 0.15
	var target := 1.0 - smoothstep(2.87, 4.52, pos.z) if inside or (absf(offset) < 0.56 and _hold > 0) else 0.0
	reveal = move_toward(reveal, target, delta * 2.4)
	shell.set_instance_shader_parameter("reveal", reveal)
	panel.set_instance_shader_parameter("reveal", reveal)


func closed() -> bool:
	return is_zero_approx(hinge.rotation.y) and is_zero_approx(reveal)


func waiting_slots(radius: float) -> Array[Vector2]:
	# 让出整条门洞正前方和坡道，横向另留一人通过的余量。
	var margin := maxf(_width * 0.5 + radius * 2, RAMP_WIDTH * 0.5 + radius) + 0.06
	var z := RAMP_START + RAMP_RUN + radius + 0.10
	var slots: Array[Vector2] = []
	for side in [-1, 1]:
		var point := to_global(Vector3(door_x + side * margin, 0, z))
		slots.append(Vector2(point.x, point.z))
	return slots
