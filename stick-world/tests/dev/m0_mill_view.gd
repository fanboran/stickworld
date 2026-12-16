extends Node3D
## 料架、手中货物和台面工件共用订单状态；换工序时同一件物料只画一次。

const Order := preload("res://tests/dev/m0_mill_order.gd")
const OAK := Color("805338")
const WARM := Color("c08b56")
const STEEL := Color("53656a")
const BOARD := Color("f5c582")
const IN_X := -7.42
const OUT_X := -3.78
const FRONT := -2.45
const BACK := -7.26
const STOPS := [Vector3(-6.38, 0, FRONT), Vector3(-6.38, 0, BACK),
		Vector3(-4.82, 0, BACK), Vector3(-4.82, 0, FRONT)]

var _logs: Array[Node3D] = []
var _boards: Array[Node3D] = []
var _cargo := {}
var _saw: Node3D
var _plane: Node3D


func _piece(pos: Vector3, dims: Vector3, tint: Color, round_log := false) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	if round_log:
		var log_mesh := CylinderMesh.new()
		log_mesh.height = dims.x
		log_mesh.top_radius = dims.y * 0.5
		log_mesh.bottom_radius = dims.y * 0.5
		log_mesh.radial_segments = 12
		part.mesh = log_mesh
		part.rotation.z = PI / 2
	else:
		var shape := BoxMesh.new()
		shape.size = dims
		part.mesh = shape
	var paint := StandardMaterial3D.new()
	paint.albedo_color = tint
	part.material_override = paint
	part.position = pos
	add_child(part)
	return part


func build(stage: Node3D) -> void:
	for x: float in [IN_X, OUT_X]:
		for z: float in [FRONT, BACK]:
			var surface := 0.92 if z == BACK else 0.32
			stage._barrier(Vector3(x, surface / 2, z), Vector3(1.2, surface, 1.6))
			_piece(Vector3(x, surface - 0.09, z), Vector3(1.2, 0.18, 1.6), WARM)
			for side: float in [-1, 1]:
				_piece(Vector3(x + side * 0.45, surface / 2, z), Vector3(0.14, surface, 1.32), OAK)
				if z == FRONT:
					_piece(Vector3(x + side * 0.53, 0.68, z - 0.68), Vector3(0.12, 1.36, 0.12), STEEL)
	# 锯架立柱与横梁。
	for side: float in [-1, 1]:
		_piece(Vector3(IN_X + side * 0.49, 1.5, BACK - 0.35), Vector3(0.1, 1.25, 0.14), STEEL)
	_piece(Vector3(IN_X, 2.12, BACK - 0.35), Vector3(1.13, 0.12, 0.14), STEEL)
	_saw = _piece(Vector3(IN_X, 1.61, BACK), Vector3(0.1, 0.97, 0.18), Color("becbcf"))
	_plane = _piece(Vector3(OUT_X, 1.21, BACK), Vector3(0.42, 0.17, 0.32), STEEL)
	for i in Order.CAPACITY:
		_logs.append(_piece(Vector3(IN_X, 0.48 + i * 0.31, FRONT), Vector3(1.2, 0.3, 0.3), OAK, true))
		_boards.append(_piece(Vector3(OUT_X, 0.4 + i * 0.16, FRONT), Vector3(1.16, 0.14, 0.85), BOARD))
	_cargo.log = _piece(Vector3.ZERO, Vector3(1.16, 0.29, 0.29), OAK, true)
	_cargo.timber = _piece(Vector3.ZERO, Vector3(1.16, 0.21, 0.25), WARM)
	_cargo.plank = _piece(Vector3.ZERO, Vector3(1.16, 0.14, 0.36), BOARD)


func sync(order: Order, worker: Vector3, active: bool) -> void:
	for i in Order.CAPACITY:
		_logs[i].visible = i < order.stock.log
		_boards[i].visible = i < order.stock.plank
	var sawing := active and order.step == Order.Step.SAW
	var planing := active and order.step == Order.Step.PLANE
	var wave := sin(order.progress * TAU * 5)
	_saw.position.y = 1.58 + wave * 0.21 if sawing else 1.69
	_plane.position.x = OUT_X + wave * 0.34 if planing else OUT_X + 0.34
	for key in _cargo:
		var item: Node3D = _cargo[key]
		item.visible = key == order.cargo
		if sawing or planing:
			item.position = Vector3(IN_X if sawing else OUT_X, 1.055, BACK)
		else:
			item.position = worker + Vector3(0, 1.05, 0.31)
