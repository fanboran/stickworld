class_name MapMeshBuilder
extends RefCounted
## 政治矢量 fill 的 ArrayMesh 构建（边界超分 S3 共用工具，L2/L3 渲染器同源）。
##
## 顶点色 = PoliticalLut 采样的**最终显示色**（直烘，无 shader——实测 d3d12 下
## ShaderMaterial 的 canvas mesh 在 L3 真实场景整体不渲染，无材质可靠；LUT 改色
## 由渲染器订阅 state_color_changed 后调 rebake_colors 重烘）。
##
## ⚠️ canvas 渲染的 ArrayMesh 单 surface 顶点数受 65535（16-bit index）限制——
## 超限的 surface 实测整体不渲染（L3 全图 fill 34 万顶点曾整幅消失，L2 小 region
## 正常）。这里按三角形流式分块（每 surface 顶点重映射、≤ SURFACE_MAX_VERTS），
## 对索引引用顺序零假设。
##
## ⚠️ 流式分块下**块内顶点顺序 ≠ 全局码顺序**（顶点按"首次被引用"入块，分块边界的
## 三角形还会跨块重复顶点）。所以每块自带「块内顶点 → 码」表（存在 mesh 的
## META_CODES 元数据里），重烘只认这张表——不按偏移对照全局码数组（那样会大面积
## 张冠李戴：实测 LUT 不变重烘也有八成顶点变色）。

## 单 surface 顶点上限（留余量避开 65535 边界与单三角 +3 溢出）
const SURFACE_MAX_VERTS := 20000

## 每块 mesh 的元数据键：块内顶点顺序对应的码表（PackedInt32Array，与顶点一一对应）
const META_CODES := &"fill_codes"


## 当前生效的透出码表：风格化底图资源在位（加载中 / 就绪）= 海（0）与湖（254）透出底图；
## 资源缺失 = 空表（fill 回到自带海洋 / 湖泊底的不透明旧口径）。
## 风格化底图自带分层浅滩、浪线、湖岸描边——纯色矩形盖上去反而抹掉这些；政权色块只管陆地。
## 渲染器构建与重烘 fill 都从这里取，两条路径口径恒一致。
## （GDScript const 不接受 PackedInt32Array 构造，故每次现建——调用只发生在构建 / 重烘 fill）
static func active_see_through_codes() -> PackedInt32Array:
	if not WorldStyle.available():
		return PackedInt32Array()
	return PackedInt32Array([0, PoliticalLut.CODE_LAKE])


## 分块构建：返回 ArrayMesh 列表，每个恰一个 surface，顶点色 = LUT 采样的最终显示色。
## transparent_codes 内的码顶点色 alpha = 0（三角形照画但不可见，底图透出）
static func build_political_fill_parts(verts: PackedVector2Array, codes: PackedInt32Array,
		idx: PackedInt32Array, lut: PoliticalLut,
		transparent_codes: PackedInt32Array = PackedInt32Array()) -> Array:
	var out: Array = []
	if verts.is_empty() or idx.is_empty() or codes.size() < verts.size():
		return out
	var sverts := PackedVector2Array()
	var scolors := PackedColorArray()
	var sidx := PackedInt32Array()
	var scodes := PackedInt32Array()
	var remap := {}
	for t in range(0, idx.size(), 3):
		var grows := false
		for k in 3:
			if not remap.has(idx[t + k]):
				grows = true
		# 本三角引入新顶点会突破上限 → 先收口当前块
		if grows and sverts.size() + 3 > SURFACE_MAX_VERTS and not sverts.is_empty():
			out.append(_make_surface_mesh(sverts, scolors, sidx, scodes))
			sverts = PackedVector2Array()
			scolors = PackedColorArray()
			sidx = PackedInt32Array()
			scodes = PackedInt32Array()
			remap = {}
		for k in 3:
			var gi := idx[t + k]
			var local: int = remap.get(gi, -1)
			if local < 0:
				local = sverts.size()
				remap[gi] = local
				sverts.append(verts[gi])
				scolors.append(_fill_color(lut, codes[gi], transparent_codes))
				scodes.append(codes[gi])
			sidx.append(local)
	if not sverts.is_empty():
		out.append(_make_surface_mesh(sverts, scolors, sidx, scodes))
	return out


## 码 → 顶点色（transparent_codes 内的码 alpha = 0）
static func _fill_color(lut: PoliticalLut, code: int, transparent_codes: PackedInt32Array) -> Color:
	var col := lut.color_of_code(code)
	if transparent_codes.has(code):
		col.a = 0.0
	return col


## LUT 改色重烘：按各块自带的码表（META_CODES）以新 LUT 重写顶点色，就地替换列表元素
## （draw_mesh 路线由渲染器持缓存数组）。transparent_codes 须与构建时一致（透出的码保持透出）。
## LUT 不变时重烘逐顶点不变色（幂等）。
static func rebake_colors(parts_meshes: Array, lut: PoliticalLut,
		transparent_codes: PackedInt32Array = PackedInt32Array()) -> void:
	for mi in parts_meshes.size():
		var m: ArrayMesh = parts_meshes[mi]
		if m == null or m.get_surface_count() == 0:
			continue
		var arrays: Array = m.surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var mcodes: PackedInt32Array = m.get_meta(META_CODES, PackedInt32Array())
		if mcodes.size() != colors.size():
			push_warning("MapMeshBuilder.rebake_colors: 第 %d 块缺码表或与顶点数不符（%d / %d），跳过不改色"
					% [mi, mcodes.size(), colors.size()])
			continue
		for i in colors.size():
			colors[i] = _fill_color(lut, mcodes[i], transparent_codes)
		arrays[Mesh.ARRAY_COLOR] = colors
		var rebuilt := ArrayMesh.new()
		rebuilt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		rebuilt.set_meta(META_CODES, mcodes)
		parts_meshes[mi] = rebuilt


static func _make_surface_mesh(sverts: PackedVector2Array, scolors: PackedColorArray,
		sidx: PackedInt32Array, scodes: PackedInt32Array) -> ArrayMesh:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = sverts
	arr[Mesh.ARRAY_COLOR] = scolors
	arr[Mesh.ARRAY_INDEX] = sidx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.set_meta(META_CODES, scodes)
	return mesh


## 三角网裁到矩形窗口（L2 政权 fill 用：生成端的 fill 覆盖到窗口外的邻省陆地上，
## 直画会伸出 context 窗口压在窗口外的空白上）。逐三角 Sutherland–Hodgman 裁成凸多边形
## 再扇形三角化；完全在内的三角顶点不重建、完全在外的整块丢弃。
## 一个三角只属于一个政权（生成端保证同三角三顶点同码），裁出的新顶点沿用该码。
## 返回 {"verts": PackedVector2Array, "codes": PackedInt32Array, "idx": PackedInt32Array}
static func clip_triangles_to_rect(verts: PackedVector2Array, codes: PackedInt32Array,
		idx: PackedInt32Array, rect: Rect2) -> Dictionary:
	var out_v := PackedVector2Array()
	var out_c := PackedInt32Array()
	var out_i := PackedInt32Array()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0 or verts.is_empty() or idx.is_empty():
		return {"verts": verts, "codes": codes, "idx": idx}
	var lo := rect.position
	var hi := rect.end
	var remap := {}   # 去重键（位置按 1/8 单位取整 + 码）→ 输出顶点号
	for t in range(0, idx.size(), 3):
		var a := verts[idx[t]]
		var b := verts[idx[t + 1]]
		var c := verts[idx[t + 2]]
		var code := codes[idx[t]]
		# 快速排除：三角包围盒与窗口不相交（生成端大量三角落在窗口外）
		if maxf(a.x, maxf(b.x, c.x)) < lo.x or minf(a.x, minf(b.x, c.x)) > hi.x \
				or maxf(a.y, maxf(b.y, c.y)) < lo.y or minf(a.y, minf(b.y, c.y)) > hi.y:
			continue
		var poly := PackedVector2Array([a, b, c])
		if _tri_inside(a, b, c, lo, hi):
			_emit_tri(out_v, out_c, out_i, remap, a, b, c, code)
			continue
		poly = _clip_poly(poly, 0, lo.x, true)
		poly = _clip_poly(poly, 0, hi.x, false)
		poly = _clip_poly(poly, 1, lo.y, true)
		poly = _clip_poly(poly, 1, hi.y, false)
		for k in range(1, poly.size() - 1):
			_emit_tri(out_v, out_c, out_i, remap, poly[0], poly[k], poly[k + 1], code)
	return {"verts": out_v, "codes": out_c, "idx": out_i}


## 三角三顶点都在窗口内（先判这个，绝大多数三角免裁剪）
static func _tri_inside(a: Vector2, b: Vector2, c: Vector2, lo: Vector2, hi: Vector2) -> bool:
	for p: Vector2 in [a, b, c]:
		if p.x < lo.x or p.y < lo.y or p.x > hi.x or p.y > hi.y:
			return false
	return true


## 输出一个三角（顶点按「1/8 单位位置 + 码」去重，保持顶点数接近原网格）
static func _emit_tri(out_v: PackedVector2Array, out_c: PackedInt32Array, out_i: PackedInt32Array,
		remap: Dictionary, a: Vector2, b: Vector2, c: Vector2, code: int) -> void:
	for p: Vector2 in [a, b, c]:
		var key := Vector3i(roundi(p.x * 8.0), roundi(p.y * 8.0), code)
		var at: int = remap.get(key, -1)
		if at < 0:
			at = out_v.size()
			remap[key] = at
			out_v.append(p)
			out_c.append(code)
		out_i.append(at)


## Sutherland–Hodgman 一步：按单条轴对齐边界裁凸多边形（keep_greater = 保留 ≥ bound 那侧）
static func _clip_poly(poly: PackedVector2Array, axis: int, bound: float,
		keep_greater: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in n:
		var cur := poly[i]
		var prev := poly[(i + n - 1) % n]
		var cur_in: bool = cur[axis] >= bound if keep_greater else cur[axis] <= bound
		var prev_in: bool = prev[axis] >= bound if keep_greater else prev[axis] <= bound
		if cur_in != prev_in:
			var t: float = (bound - prev[axis]) / (cur[axis] - prev[axis])
			out.append(prev.lerp(cur, t))
		if cur_in:
			out.append(cur)
	return out
