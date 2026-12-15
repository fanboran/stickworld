extends RefCounted
## char_quad_mesh.gd —— 角色 3D 面片共用的 1x1 居中 QuadMesh 静态库。
##
## 1x1 居中 quad（XY 平面，z=0，白色顶点色——MultiMesh 实例色与顶点色相乘）。
## 程序化身体桶 / 武器分纹理桶 / 血条图集面片共用同一份网格资源，避免各脚本
## 各自复制顶点数据（也切断 char_bar_atlas 对旧桶管理脚本的静态 preload 依赖）。

static var _quad3d: ArrayMesh = null


static func get_quad3d() -> ArrayMesh:
	if _quad3d != null:
		return _quad3d
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([
		Vector3(-0.5, -0.5, 0.0), Vector3(0.5, -0.5, 0.0),
		Vector3(0.5, 0.5, 0.0), Vector3(-0.5, 0.5, 0.0),
	])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0),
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
