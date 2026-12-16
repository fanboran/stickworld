extends "res://tests/dev/m0_mill_view.gd"
## 东侧单人住宅与隔壁木器坊。沿用锯木坊的米制灰盒和同一套木料尺寸。
const Job := preload("res://tests/dev/m0_cart_job.gd")
const BED := Vector3(4.28, 0, -5.12)
const TABLE := Vector3(6.62, 0, -2.38)
const STAND := Vector3(6.6, 0, -5.48)
const DESK := Vector3(5.72, 0, -2.38)
const RACK := Vector3(7.53, 0, -5.48)
var _bundle: Array[Node3D] = []
var _kit := Node3D.new()
var _cart := Node3D.new()
var _iron: Node3D


func _part(root: Node3D, pos: Vector3, dims: Vector3, tint: Color, wheel := false) -> void:
	var part := _piece(pos, dims, tint, wheel)
	part.reparent(root, false)


func furnish(stage: Node3D) -> void:
	stage._box(Vector3(5.6, -0.09, -3.5), Vector3(5.6, 0.18, 7), Color("998876"))
	stage._wall(Vector3(5.6, 0, -7), 5.6, 0.24, 1.8)
	for x in [5.0, 8.32]:
		stage._wall(Vector3(x, 0, -3.5), 0.24, 7, 1.8)
	for edge in [Vector2(2.8, 3.28), Vector2(4.68, 5.88), Vector2(7.38, 8.4)]:
		stage._wall(Vector3((edge.x + edge.y) / 2, 0, 0), edge.y - edge.x, 0.24, 0.52)
	stage._barrier(Vector3(3.42, 0.2, BED.z), Vector3(0.78, 0.4, 2))
	_piece(Vector3(3.42, 0.2, BED.z), Vector3(0.78, 0.4, 2), OAK)
	_piece(Vector3(3.42, 0.44, BED.z + 0.2), Vector3(0.78, 0.12, 1.6), Color("b35c44"))
	_piece(Vector3(3.42, 0.5, BED.z - 0.74), Vector3(0.68, 0.15, 0.38), Color("eee7d3"))
	for center in [DESK, RACK]:
		var h := 0.9 if center == DESK else 0.2
		stage._barrier(center + Vector3.UP * h / 2, Vector3(1.0, h, 1.9))
		_piece(center + Vector3.UP * (h - 0.08), Vector3(1.0, 0.16, 1.9), WARM)
		for side in [-1, 1]:
			_piece(center + Vector3(0, h / 2, side * 0.72), Vector3(0.86, h, 0.12), OAK)
	_iron = _piece(DESK + Vector3(0, 1.01, -0.61), Vector3(0.56, 0.22, 0.28), STEEL)
	for i in 2:
		_bundle.append(_piece(Vector3.ZERO, Vector3(1.12, 0.12, 0.32), BOARD))
	add_child(_kit)
	add_child(_cart)
	for side in [-1, 1]:
		_part(_kit, Vector3(0, 0, side * 0.15), Vector3(1.04, 0.17, 0.16), OAK)
		_part(_cart, Vector3(side * 0.47, 0.34, -0.2), Vector3(0.12, 0.68, 0.68), STEEL, true)
		_part(_cart, Vector3(side * 0.34, 0.74, -0.2), Vector3(0.08, 0.44, 1.04), WARM)
		_part(_cart, Vector3(side * 0.27, 0.48, 0.14), Vector3(0.09, 0.1, 1.64), OAK)
	_part(_kit, Vector3.ZERO, Vector3(0.26, 0.28, 0.48), STEEL)
	_part(_cart, Vector3(0, 0.57, -0.2), Vector3(0.74, 0.12, 1.04), BOARD)
	_part(_cart, Vector3(0, 0.74, -0.7), Vector3(0.72, 0.44, 0.09), WARM)
	_cart.position = RACK + Vector3.UP * 0.2


func cart_model() -> Node3D:
	return _cart


func display(job: Job, pos: Vector3) -> void:
	_iron.visible = job.iron > 0
	for i in _bundle.size():
		_bundle[i].visible = job.boards > i
		var point := DESK if job.phase == Job.Phase.PREP else pos
		_bundle[i].position = point + Vector3(0, 0.98 + i * 0.14, 0.27)
	_kit.visible = job.parts > 0
	_kit.position = RACK + Vector3.UP * 0.36 if job.phase == Job.Phase.BUILD else pos + Vector3(0, 1, 0.3)
	_cart.visible = job.carts > 0
