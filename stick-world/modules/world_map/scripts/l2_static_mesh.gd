extends RefCounted
## L2 静态网格构建助手 —— 烘焙网格装载、描边段扁平化、地块描边四边形网格缓存。
##
## 网格与描边缓存状态留宿主（_static_mesh / _tile_border_mesh 等），经 _host 读写；
## 本类只做构建与缓存判定（线宽变化超 10% 才重烘）。

var _host: Node2D = null


func _init(host: Node2D) -> void:
	_host = host


func build() -> void:
	_host._static_mesh = null
	_host._neighbors_mesh = null
	_host._lakes_mesh = null
	_host._holes_mesh = null
	if _host._data == null:
		return
	_host._tiles_offset = Vector2(_host._data.tiles_offset[0], _host._data.tiles_offset[1])
	_host._context_size = Vector2(_host._data.context_size[0], _host._data.context_size[1])
	# 烘焙 mesh 顺序：[tiles, holes, lakes, neighbors]
	var meshes: Array = _host._data.baked_meshes
	if meshes.size() >= 1:
		_host._static_mesh = _make_mesh_from_baked(meshes[0])
	if meshes.size() >= 2:
		_host._holes_mesh = _make_mesh_from_baked(meshes[1])
	if meshes.size() >= 3:
		_host._lakes_mesh = _make_mesh_from_baked(meshes[2])
	if meshes.size() >= 4:
		_host._neighbors_mesh = _make_mesh_from_baked(meshes[3])
	# 描边段（烘焙时已合并共线段并滤除边缘段）
	_host._tile_border_segs = _host._data.tile_border_segs
	_host._neighbor_border_segs = _host._data.neighbor_border_segs
	_host._tile_border_lines = _seg_pairs(_host._tile_border_segs)
	_host._neighbor_border_lines = _seg_pairs(_host._neighbor_border_segs)
	_host._tile_border_mesh = null
	_host._tile_border_mesh_w = -1.0


## [a,b] 段数组 → draw_multiline 端点对扁平数组（一次绘制命令）
static func _seg_pairs(segs: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(segs.size() * 2)
	var i := 0
	for seg: Variant in segs:
		var pair: Array = seg
		out[i] = pair[0]
		out[i + 1] = pair[1]
		i += 2
	return out


## 地块描边 → 四边形网格（线宽变化超 10% 才重烘；一次 draw_mesh 替代数万条线命令）
func tile_border_baked(width: float) -> ArrayMesh:
	if _host._tile_border_mesh != null and absf(width - _host._tile_border_mesh_w) <= _host._tile_border_mesh_w * 0.1:
		return _host._tile_border_mesh
	var verts := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var hw := maxf(width, 0.5) * 0.5
	var col := MapTokens.L2_TILE_BORDER_COLOR
	var base := 0
	for seg: Variant in _host._tile_border_segs:
		var pair: Array = seg
		var a: Vector2 = pair[0]
		var b: Vector2 = pair[1]
		var d := b - a
		if d.length_squared() < 0.000001:
			continue
		var dir := d.normalized()
		var n := Vector2(-dir.y, dir.x) * hw
		# 两端各外扩半宽，短段拼接处不留缺口
		a -= dir * hw
		b += dir * hw
		verts.append(a - n)
		verts.append(a + n)
		verts.append(b + n)
		verts.append(b - n)
		colors.append(col)
		colors.append(col)
		colors.append(col)
		colors.append(col)
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)
		indices.append(base)
		indices.append(base + 2)
		indices.append(base + 3)
		base += 4
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	_host._tile_border_mesh = ArrayMesh.new()
	_host._tile_border_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_host._tile_border_mesh_w = width
	return _host._tile_border_mesh


func _make_mesh_from_baked(baked: Dictionary) -> ArrayMesh:
	var verts: PackedVector3Array = baked.get("verts", PackedVector3Array())
	var colors: PackedColorArray = baked.get("colors", PackedColorArray())
	var indices: PackedInt32Array = baked.get("indices", PackedInt32Array())
	if verts.is_empty() or indices.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh
