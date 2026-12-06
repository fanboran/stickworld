extends RefCounted
## hd2d_kerb_mesh.gd —— 台肩镶边倒角长条石的网格构建（hd2d_ground 的子域 static 库）。
##
## 职责：单块路缘石的 ArrayMesh——截面六边形（前/背/底全尺寸，顶面前后缘各削
## KERB_CHAMFER 倒角），UV 以世界 x 锚定连续取样（跨块纹样不断开），法线逐面写死、
## 末尾 generate_tangents。只管几何：材质、摆位、长度抖动与铺设节奏归
## hd2d_ground 的 _kerb_run / _kerb_ramp。
##
## 不持宿主回引（纯算法）：台面高 PLAT_H 由调用方传入，可脱离世界单独构造。

## 倒角长条石截面顶缘削角（格）：棱线吃光用
const KERB_CHAMFER := 0.08


## 倒角长条石网格：截面六边形（前/背/底全尺寸，顶面前后缘各削 KERB_CHAMFER 倒角），
## 沿局部 x ∈ [-bw/2, bw/2] 拉伸；cx_world=摆位中心世界 x（仅 UV 世界锚定用）；
## plat_h=台面高（格，宿主 hd2d_world.PLAT_H，截面与 UV 的 y 基准）。
## 绕序：正面=从外侧看逆时针，逐面用叉积核对过。
static func block(bw: float, cx_world: float, plat_h: float) -> ArrayMesh:
	var ch: float = KERB_CHAMFER
	var hw: float = bw * 0.5
	var h: float = plat_h * 0.5
	var y0: float = -h
	var y1: float = h
	var z0: float = -h
	var z1: float = h
	var y_off: float = plat_h * 0.5 - 0.01   # 摆位 y（v 的世界常量项，与摆位式一致）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var uvy := func(lx: float, ly: float) -> Vector2:
		return Vector2((cx_world + lx) / 1.2, maxf(0.0, (y_off + ly) / 1.2))
	var uvz := func(lx: float, lz: float) -> Vector2:
		return Vector2((cx_world + lx) / 1.2, (lz + h) / 1.2)
	var uvc := func(lz: float, ly: float) -> Vector2:
		return Vector2((lz + h) / 1.2, maxf(0.0, (y_off + ly) / 1.2))
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
			ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
		for p: Array in [[a, ua], [b, ub], [c, uc], [a, ua], [c, uc], [d, ud]]:
			st.set_normal(n)
			st.set_uv(p[1])
			st.add_vertex(p[0])
	# 前/背面（v 随世界 y）→ 顶/底面（条带窗口）→ 前后倒角 → 两端六边形
	quad.call(Vector3(-hw, y0, z1), Vector3(hw, y0, z1), Vector3(hw, y1 - ch, z1),
		Vector3(-hw, y1 - ch, z1), Vector3(0, 0, 1),
		uvy.call(-hw, y0), uvy.call(hw, y0), uvy.call(hw, y1 - ch), uvy.call(-hw, y1 - ch))
	quad.call(Vector3(hw, y0, z0), Vector3(-hw, y0, z0), Vector3(-hw, y1 - ch, z0),
		Vector3(hw, y1 - ch, z0), Vector3(0, 0, -1),
		uvy.call(hw, y0), uvy.call(-hw, y0), uvy.call(-hw, y1 - ch), uvy.call(hw, y1 - ch))
	quad.call(Vector3(-hw, y1, z0 + ch), Vector3(-hw, y1, z1 - ch), Vector3(hw, y1, z1 - ch),
		Vector3(hw, y1, z0 + ch), Vector3(0, 1, 0),
		uvz.call(-hw, z0 + ch), uvz.call(-hw, z1 - ch), uvz.call(hw, z1 - ch), uvz.call(hw, z0 + ch))
	quad.call(Vector3(-hw, y0, z1), Vector3(-hw, y0, z0), Vector3(hw, y0, z0),
		Vector3(hw, y0, z1), Vector3(0, -1, 0),
		uvz.call(-hw, z1), uvz.call(-hw, z0), uvz.call(hw, z0), uvz.call(hw, z1))
	var nc := Vector3(0, 1, 1).normalized()
	quad.call(Vector3(-hw, y1 - ch, z1), Vector3(hw, y1 - ch, z1), Vector3(hw, y1, z1 - ch),
		Vector3(-hw, y1, z1 - ch), nc,
		uvy.call(-hw, y1 - ch), uvy.call(hw, y1 - ch), uvy.call(hw, y1), uvy.call(-hw, y1))
	var nb := Vector3(0, 1, -1).normalized()
	quad.call(Vector3(hw, y1 - ch, z0), Vector3(-hw, y1 - ch, z0), Vector3(-hw, y1, z0 + ch),
		Vector3(hw, y1, z0 + ch), nb,
		uvy.call(hw, y1 - ch), uvy.call(-hw, y1 - ch), uvy.call(-hw, y1), uvy.call(hw, y1))
	# 端面六边形（凸，两 quad 拼）：P0..P5 = 前下→前上斜→顶→背→背下斜→背下
	var hex := [Vector3(0, y0, z1), Vector3(0, y1 - ch, z1), Vector3(0, y1, z1 - ch),
		Vector3(0, y1, z0 + ch), Vector3(0, y1 - ch, z0), Vector3(0, y0, z0)]
	var pt := func(i: int, sx: float) -> Vector3: return hex[i] + Vector3(sx, 0, 0)
	quad.call(pt.call(0, hw), pt.call(5, hw), pt.call(4, hw), pt.call(3, hw), Vector3(1, 0, 0),
		uvc.call(hex[0].z, hex[0].y), uvc.call(hex[5].z, hex[5].y),
		uvc.call(hex[4].z, hex[4].y), uvc.call(hex[3].z, hex[3].y))
	quad.call(pt.call(3, hw), pt.call(2, hw), pt.call(1, hw), pt.call(0, hw), Vector3(1, 0, 0),
		uvc.call(hex[3].z, hex[3].y), uvc.call(hex[2].z, hex[2].y),
		uvc.call(hex[1].z, hex[1].y), uvc.call(hex[0].z, hex[0].y))
	quad.call(pt.call(0, -hw), pt.call(1, -hw), pt.call(2, -hw), pt.call(3, -hw), Vector3(-1, 0, 0),
		uvc.call(hex[0].z, hex[0].y), uvc.call(hex[1].z, hex[1].y),
		uvc.call(hex[2].z, hex[2].y), uvc.call(hex[3].z, hex[3].y))
	quad.call(pt.call(3, -hw), pt.call(4, -hw), pt.call(5, -hw), pt.call(0, -hw), Vector3(-1, 0, 0),
		uvc.call(hex[3].z, hex[3].y), uvc.call(hex[4].z, hex[4].y),
		uvc.call(hex[5].z, hex[5].y), uvc.call(hex[0].z, hex[0].y))
	st.generate_tangents()
	return st.commit()
