extends RefCounted
## L3MapRenderer 政治层子域（全 static；第一参传宿主 h = L3MapRenderer，经宿主回引读写其
## _political_* 状态——l2_map_renderer_political.gd 同款先例；不写 class_name 防全局类循环引用）。
##
## 两条路线：矢量 fill（边界超分 S3 主路线：共享弧拓扑 earcut 三角网，顶点色直烘
## PoliticalLut 最终 RGB，画进宿主 _draw 的 draw_mesh，先画=垫底）优先；数据缺失时回退
## mask 查表着色层（Sprite2D 子节点）。状态字段与界线绘制留在宿主；
## 本文件只管建层 / LUT 订阅 / 重烘 / 界线缓存构建。


## 建层（幂等）：两条路线任一在位即早退。LUT 全游戏共享一份（PoliticalLut.shared_from_states
## 首调构建）——改 LUT 即 L2/L3/图例全换色；states 为空（数据缺失）不建层。
## ⚠️ fill 不用子节点/材质——实测 d3d12 下 ShaderMaterial canvas mesh 与各种 z/挂载组合
## 在 L3 真实场景均不渲染（矩阵实验十九轮，见 MapMeshBuilder 注）；draw_mesh 走宿主
## _draw 管线，先画即垫底，与界线/光流/hover 同一变换。
static func ensure(h) -> void:
	if not h._political_fill_meshes.is_empty() or h._political_layer != null or h._data == null:
		return
	var lut := PoliticalLut.shared_from_states(h._data.states)
	if lut == null:
		return
	var parts := build_fill_parts(h, lut)
	if not parts.is_empty():
		h._political_fill_meshes = parts
		if not lut.state_color_changed.is_connected(h._on_lut_color_changed):
			lut.state_color_changed.connect(h._on_lut_color_changed)
		h.queue_redraw()
		return
	# mask 回退路线（S3 前的主路线，数据兼容保留）：Sprite2D + NEAREST，
	# L2 近 1:1 视角有纹素台阶
	if h._data.political_id_image == null:
		return
	var mask_tex := ImageTexture.create_from_image(h._data.political_id_image)
	var mat := ShaderMaterial.new()
	mat.shader = PoliticalLut.COLORIZE_SHADER
	mat.set_shader_parameter("id_mask", mask_tex)
	mat.set_shader_parameter("lut", lut.texture)
	var layer := Sprite2D.new()
	layer.texture = mask_tex
	layer.centered = false
	layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.material = mat
	layer.visible = h._political_on()
	h.add_child(layer)
	h._political_layer = layer


## 矢量 fill 三角网 → 分块 ArrayMesh 列表（顶点色直烘 PoliticalLut 最终 RGB；
## 三角剖分生成端 earcut 已完成，运行时零几何计算）。数据缺失返回空数组（mask 回退）
static func build_fill_parts(h, lut: PoliticalLut) -> Array:
	var pm: Dictionary = h._data.political_mesh
	var verts: PackedVector2Array = pm.get("fill_verts", PackedVector2Array())
	var codes: PackedInt32Array = pm.get("fill_code", PackedInt32Array())
	var idx: PackedInt32Array = pm.get("fill_idx", PackedInt32Array())
	if verts.is_empty() or idx.is_empty() or codes.size() < verts.size():
		return []
	return MapMeshBuilder.build_political_fill_parts(verts, codes, idx, lut,
			MapMeshBuilder.active_see_through_codes())


## LUT 改色（PoliticalLut.set_state_color）→ 重烘 fill 顶点色（调试低频操作）
static func rebake(h) -> void:
	if h._political_fill_meshes.is_empty() or h._data == null:
		return
	var lut := PoliticalLut.shared_from_states(h._data.states)
	if lut == null:
		return
	MapMeshBuilder.rebake_colors(h._political_fill_meshes, lut,
			MapMeshBuilder.active_see_through_codes())
	h.queue_redraw()


## 构建政治模式界线缓存（首次政治绘制一次；落宿主三个段数组）。
## **矢量路线（边界超分 S3，优先）**：界线 = 共享弧本身——生成端按弧两侧政权
## （lut code）预判界类型（arc_border：1 国界 / 2 地区界 / 3 自由城邦界 / 0 非界），
## 这里按 zoom 固化虚线并展开段对。与 fill 色块同一几何源（同一批弧），线与色块
## 逐像素贴合；相邻块边界不再有 1~3px 错位（弧化前 l3_city 多边形各自独立平滑，
## 共享边 key 配对率实测仅 6%，探针方案就是为绕开它而生的）。
## **mask 探针回退**（political_mesh 缺失时）：几何取城块多边形边，「是不是界」由
## 政权 ID mask 外法向探针判定（C19 修正的旧口径）：
##   从每条边中点沿**外法向**探针 4px 采样 mask 像素值（= lut_index）：
##     外侧是另一政权 → 国界（实线 + 底衬）
##     恰一侧是 253 自由城邦 → 自由城邦界（细灰短虚线，防御类）
##     外侧同政权 → 查 2048 地区划分图：地区不同 → 地区界（墨色长虚线）
##     外侧 0 海洋 / 254 湖泊 → 海岸线/湖岸，本层不画
## 同一条物理界两侧各出一条近乎重合的边 → 中点空间哈希**仅跨城块**去重。
static func build_borders(h) -> void:
	h._political_borders_built = true
	h._national_border_segs = PackedVector2Array()
	h._political_region_segs = PackedVector2Array()
	h._free_city_border_segs = PackedVector2Array()
	if h._data == null:
		return
	var zz := 1.0
	if h._camera != null and h._camera.has_method("get_zoom"):
		zz = h._camera.get_zoom()
	if zz <= 0.0001:
		zz = 1.0
	# ---- 矢量路线：弧源三级界线 ----
	var pm: Dictionary = h._data.political_mesh
	var arcs: PackedFloat32Array = pm.get("arcs", PackedFloat32Array())
	if arcs.size() > 0:
		var ptr: PackedInt32Array = pm.get("arc_ptr", PackedInt32Array())
		var border: PackedInt32Array = pm.get("arc_border", PackedInt32Array())
		var region_lines: Array = []
		var free_lines: Array = []
		for aid in border.size():
			var bt := border[aid]
			if bt == MapTokens.ARC_BORDER_NONE or ptr[aid + 1] - ptr[aid] < 4:
				continue
			var pts := PackedVector2Array()
			pts.resize((ptr[aid + 1] - ptr[aid]) / 2)
			for k in pts.size():
				pts[k] = Vector2(arcs[ptr[aid] + k * 2], arcs[ptr[aid] + k * 2 + 1])
			match bt:
				MapTokens.ARC_BORDER_NATIONAL:
					for k in pts.size() - 1:
						h._national_border_segs.append(pts[k])
						h._national_border_segs.append(pts[k + 1])
				MapTokens.ARC_BORDER_REGION:
					region_lines.append(pts)
				MapTokens.ARC_BORDER_FREE_CITY:
					free_lines.append(pts)
		# 虚线界：同组弧先串成长链再切虚线——相位连续、长短统一
		for ln in MapSketch.chain_polylines(region_lines):
			MapSketch.dash_segments(h._political_region_segs, ln,
				MapTokens.DASH_LONG / zz, MapTokens.DASH_LONG_GAP / zz)
		for ln in MapSketch.chain_polylines(free_lines):
			MapSketch.dash_segments(h._free_city_border_segs, ln,
				MapTokens.DASH_SHORT / zz, MapTokens.DASH_SHORT_GAP / zz)
		return
	# ---- mask 探针回退（political_mesh 缺失时）----
	if h._data.political_id_image == null:
		return
	var mask: Image = h._data.political_id_image
	var part: Image = h._data.mask_image          # 2048 地区划分（像素 = 地区 label）
	var part_scale := 1.0
	if part != null and h._data.size > 0:
		part_scale = float(part.get_width()) / float(h._data.size)
	var lut_of := {}
	for sid in h._data.states:
		lut_of[sid] = int((h._data.states[sid] as Dictionary).get("lut_index", 0))
	# 中点空间哈希（跨城块去重）：bucket key -> 已登记城块 label
	var weld := {}
	for t in h._data.city_tiles:
		var sid := str(t.get("state_id", ""))
		var self_idx := int(lut_of.get(sid, 0))
		var self_rg := int(t.get("region", 0))
		var label := int(t.get("label", 0))
		for poly in (t.get("polygons", []) as Array):
			var n: int = poly.size()
			if n < 3:
				continue
			var pts := PackedVector2Array()
			pts.resize(n)
			var cx := 0.0
			var cy := 0.0
			for i in n:
				var pp = poly[i]
				pts[i] = pp if pp is Vector2 else Vector2(pp[1], pp[0])
				cx += pts[i].x
				cy += pts[i].y
			var centroid := Vector2(cx / float(n), cy / float(n))
			for i in n:
				var a := pts[i]
				var b := pts[(i + 1) % n]
				var mid := (a + b) * 0.5
				var outward := mid - centroid
				if outward.length_squared() < 0.0001:
					continue
				var probe := mid + outward.normalized() * MapTokens.BORDER_PROBE_DIST
				if _weld_seen(weld, mid, label):
					continue
				var idx_out := _mask_code(mask, probe)
				if idx_out == self_idx:
					# 同国：看是不是地区界（2048 划分图）
					if part != null and self_rg > 0:
						var rg_out := _mask_code(part, probe * part_scale)
						if rg_out > 0 and rg_out != self_rg:
							_weld_mark(weld, mid, label)
							MapSketch.dash_segments(h._political_region_segs,
								PackedVector2Array([a, b]),
								MapTokens.DASH_LONG / zz, MapTokens.DASH_LONG_GAP / zz)
					continue
				if idx_out <= 0 or idx_out == PoliticalLut.CODE_LAKE \
						or idx_out == PoliticalLut.CODE_NEIGHBOR:
					continue  # 海岸/湖岸：非政权界
				_weld_mark(weld, mid, label)
				if idx_out == PoliticalLut.CODE_FREE_CITY \
						or self_idx == PoliticalLut.CODE_FREE_CITY:
					MapSketch.dash_segments(h._free_city_border_segs,
						PackedVector2Array([a, b]),
						MapTokens.DASH_SHORT / zz, MapTokens.DASH_SHORT_GAP / zz)
				else:
					h._national_border_segs.append(a)
					h._national_border_segs.append(b)


## mask/划分图像素值（R 通道 × 255；clamp 到图内）
static func _mask_code(img: Image, p: Vector2) -> int:
	if img == null:
		return 0
	var x := clampi(roundi(p.x), 0, img.get_width() - 1)
	var y := clampi(roundi(p.y), 0, img.get_height() - 1)
	return roundi(img.get_pixel(x, y).r * 255.0)


## 中点是否已被**别的城块**登记过（同城块返回 false——同块内相邻短边不能去重）
static func _weld_seen(weld: Dictionary, mid: Vector2, label: int) -> bool:
	var gx := roundi(mid.x / MapTokens.BORDER_WELD_GRID)
	var gy := roundi(mid.y / MapTokens.BORDER_WELD_GRID)
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			var got: Variant = weld.get("%d,%d" % [gx + dx, gy + dy], null)
			if got != null and int(got) != label:
				return true
	return false


static func _weld_mark(weld: Dictionary, mid: Vector2, label: int) -> void:
	var gx := roundi(mid.x / MapTokens.BORDER_WELD_GRID)
	var gy := roundi(mid.y / MapTokens.BORDER_WELD_GRID)
	weld["%d,%d" % [gx, gy]] = label
