class_name L2WorldData
extends RefCounted
## L2 地区数据容器 —— M 键 L3 地图点击地区下钻视图
##
## 数据来源：tools/worldgen/l2_export/export_l2_view_packs.py 产出的 l2_world.json + PNG
## （底图/地块索引图/边界图，最长边 2048；地块 label 与 L3 独立命名空间）
## hover 高亮用地块索引图像素解码（P 社 provinces.bmp 机制）

## 底图（L2 地形）
var base_texture: Texture2D = null

## 地块索引图（label 直编，0=海洋/无地块，NEAREST 采样）
var mask_image: Image = null

## 地块边界边缘图（RGBA 透明背景 + 黄边，与 mask 同源）
var border_texture: Texture2D = null

## 地块列表（label 1..N，含面积/质心/多边形）
var tiles: Array[Dictionary] = []

## 底图像素尺寸（Vector2i, 宽高）
var size := Vector2i.ZERO

## context 尺寸（含相邻地区扩展区域，渲染画布）
var context_size := Vector2i.ZERO

## 当前地区 bbox 原点在 context 中的位置（渲染偏移）
var tiles_offset := Vector2i.ZERO

## 相邻 L2 地区（灰色显示）：[{label, polygons, holes}]（context 坐标）
var neighbors: Array = []

## 湖泊多边形（浅蓝显示）：[[(y,x),...]]（context 坐标）
var lakes: Array = []

## 河流折线（B3，[y,x] 顶点与 L2 惯例一致）：[{"pts": PackedVector2Array(x,y), "w": float}]
var rivers: Array = []

## 城市（C2 blob，blob_bake.py 注入）：[{"id": String, "pos": Vector2(context 坐标),
## "level": int, "score": float(已含每局扰动), "cap": PackedFloat32Array(16 方向容量)}]
var cities: Array = []

## 地区名（region_001 等）
var region_id: String = ""

## 烘焙几何（l2_geom.bin，素材阶段已三角剖分，运行时零几何计算）。
## meshes: Array[Dictionary]，顺序 [tiles, holes, lakes, neighbors]，
##   每项 {verts: PackedVector3Array, colors: PackedColorArray, indices: PackedInt32Array}
var baked_meshes: Array = []
## 描边段（渲染坐标，已合并共线段消除毛刷）：每项 PackedVector2Array（每段 2 点）
var tile_border_segs: Array = []
var neighbor_border_segs: Array = []

## 城市模式贴图（l2_city_preview.png，context 尺寸 RGBA：tiles 区域填城市蒙版色，其余透明）
var city_preview_texture: Texture2D = null

## 地形模式底图（l2_terrain.png，context 尺寸 RGBA：程序着色地形，世界边界外虚空透明）
var terrain_texture: Texture2D = null

## 政权 ID mask（l2_political_id.png，R7/R9：context 尺寸单通道，像素值 = 政权
## lut_index 1..80，0 = 海/无，254 = 湖泊，255 = 邻区灰底）。颜色不烘焙，
## 由 PoliticalLut 运行时查表上色（改 LUT 即全图换色）
var political_id_texture: Texture2D = null

## 政治矢量 mesh（边界超分 S3，l2_world.json 注入字段 "political_mesh"，context
## 坐标 [x,y]）：fill 三角网顶点色 = lut code + 三级界线折线。verts 非空 =
## POLITICAL 模式优先矢量路线（解析边界任意缩放零马赛克）；缺失/空 = mask 回退。
## 字段：verts(PackedVector2Array)/code/idx/borders_national/borders_region/
##       borders_free（Array[PackedVector2Array]）
var political_mesh: Dictionary = {}

## 政权表（P7，l2_world.json 顶层 "states"）：state_id -> {name,capital,culture,alliance,color,...}
var states: Dictionary = {}

var _tile_by_label: Dictionary = {}


## 从 JSON/紧凑 bin + PNG 加载（bin 优先，见 _read_data_dict）
static func load_from(json_path: String, base_dir: String) -> L2WorldData:
	var world := L2WorldData.new()
	var data := _read_data_dict(json_path)
	if data.is_empty():
		push_error("[L2WorldData] 无法读取/解析 %s" % json_path)
		return world

	world.region_id = str(data.get("region_id", ""))
	var sz: Array = data.get("size", [0, 0])
	world.size = Vector2i(int(sz[0]), int(sz[1]))
	# 上下文（相邻地区扩展区域）：context 尺寸 + 当前 bbox 原点偏移 + 邻居/湖泊多边形
	var csz: Array = data.get("context_size", sz)
	world.context_size = Vector2i(int(csz[0]), int(csz[1]))
	var toff: Array = data.get("tiles_offset", [0, 0])
	world.tiles_offset = Vector2i(int(toff[0]), int(toff[1]))
	world.neighbors = data.get("neighbors", [])
	world.lakes = data.get("lakes", [])
	world.rivers = _rivers_from(data.get("rivers", []))
	world.cities = _cities_from(data.get("cities", []))
	for sd in (data.get("states", {}) as Dictionary):
		world.states[sd] = data["states"][sd]
	# 政治矢量 mesh（可选，边界超分 S3；缺失时 POLITICAL 回退 mask 路线）
	if data.has("political_mesh"):
		var pm: Dictionary = data["political_mesh"]
		_compact_political_mesh(pm)
		world.political_mesh = pm
	world.load_baked_geom("%s/l2_geom.bin" % base_dir)
	# 城市模式贴图（可选）
	var cprev_path := "%s/l2_city_preview.png" % base_dir
	if ResourceLoader.exists(cprev_path):
		world.city_preview_texture = load(cprev_path) as Texture2D
	# 地形模式底图（可选，B2 程序着色产物）
	var terrain_path := "%s/l2_terrain.png" % base_dir
	if ResourceLoader.exists(terrain_path):
		var ttex := load(terrain_path) as Texture2D
		# Web LOD：4312² 原图在软件 WebGL 下单帧采样过重（L2 实测掉到个位数帧率）。
		# 切片降到 2048 并生成 mipmap；桌面/生产仍用原图。
		if ttex != null and OS.has_feature("web") and ttex.get_width() > 2048:
			var timg := ttex.get_image()
			if timg != null:
				timg.resize(2048, 2048, Image.INTERPOLATE_BILINEAR)
				timg.generate_mipmaps()
				ttex = ImageTexture.create_from_image(timg)
		world.terrain_texture = ttex
	# 政权 ID mask（可选，R7/R9 政权 ID 烘焙 + 运行时 LUT 上色）
	var political_path := "%s/l2_political_id.png" % base_dir
	if ResourceLoader.exists(political_path):
		var ptex := load(political_path) as Texture2D
		if ptex != null:
			# 格式归一 RGBA8（feedback1 掉色修复）：源 PNG 为单通道 L8，d3d12 渲染
			# 后端 canvas shader 采样 L8 纹理异常（.r 恒 0 → 全图只剩保留码/海洋色）。
			# L8→RGBA8 灰度值原样复制进 RGB，R 值逐位不变（254/255 保留码不受影响）。
			var pimg := ptex.get_image()
			if pimg != null and pimg.get_format() != Image.FORMAT_RGBA8:
				pimg.convert(Image.FORMAT_RGBA8)
				world.political_id_texture = ImageTexture.create_from_image(pimg)
			else:
				world.political_id_texture = ptex
	var base_path := "%s/%s" % [base_dir, data.get("base_texture", "l2_base_2048.png")]
	var mask_path := "%s/%s" % [base_dir, data.get("mask_texture", "l2_tiles_index_2048.png")]
	var border_path := "%s/%s" % [base_dir, data.get("border_texture", "l2_tiles_border_2048.png")]
	if ResourceLoader.exists(base_path):
		world.base_texture = load(base_path) as Texture2D
	if ResourceLoader.exists(mask_path):
		# 经导入资源加载（export 安全），与 L3 掩码同法；get_image() 已验证字节保真
		var tex: Texture2D = load(mask_path)
		if tex != null:
			world.mask_image = tex.get_image()
	if ResourceLoader.exists(border_path):
		world.border_texture = load(border_path) as Texture2D

	for td in (data.get("tiles", []) as Array):
		var t: Dictionary = td
		world.tiles.append(t)
		world._tile_by_label[int(t.get("label", 0))] = t
	return world


## 根据地图坐标查询命中的地块
## map_pos: 底图坐标系像素坐标
func query_at_map_pos(map_pos: Vector2) -> Dictionary:
	var result := {"tile": {}}
	if mask_image == null or map_pos.x < 0 or map_pos.y < 0 \
			or map_pos.x >= mask_image.get_width() or map_pos.y >= mask_image.get_height():
		return result
	var px := mask_image.get_pixel(int(map_pos.x), int(map_pos.y))
	var label := (int(px.r * 255.0) << 16) | (int(px.g * 255.0) << 8) | int(px.b * 255.0)
	if label <= 0:
		return result
	var t: Variant = _tile_by_label.get(label, null)
	if t != null:
		result["tile"] = t
	return result


func get_tile(label: int) -> Dictionary:
	return _tile_by_label.get(label, {})


## 解析 l2_geom.bin（素材阶段烘焙的三角剖分 + 描边段），运行时零几何计算。
## 格式见 tools/worldgen/l2_export/l2_bake.py 头部注释。
func load_baked_geom(bin_path: String) -> void:
	baked_meshes.clear()
	tile_border_segs.clear()
	neighbor_border_segs.clear()
	if not FileAccess.file_exists(bin_path):
		return
	var f := FileAccess.open(bin_path, FileAccess.READ)
	if f == null:
		return
	# magic + ver
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic != "L2GB":
		f.close()
		return
	var _ver: int = f.get_16()
	# 4 个 mesh section
	for _s in range(4):
		var tri_count := f.get_32()
		var verts := PackedVector3Array()
		var colors := PackedColorArray()
		var indices := PackedInt32Array()
		if tri_count > 0:
			# 批量解码：一次读整段（每三角形 28B = 6 顶点 float(x,y，z 恒 0 不落盘) + 4B 颜色），
			# 顶点走 to_float32_array（C++ 批量），替代逐三角形 10 次 FileAccess 调用
			var buf := f.get_buffer(tri_count * 28)
			var fl := buf.to_float32_array()  # 每 7 float 一组：前 6 为 (x,y)×3，第 7 是 RGBA 凑整（不用）
			var n := tri_count * 3
			verts.resize(n)
			colors.resize(n)
			indices.resize(n)
			var vi := 0
			var fi := 0      # float 视角游标（每三角形 7 float）
			var bi := 0      # 字节视角游标（颜色 4 字节在每三角形 28B 尾部）
			for _t in tri_count:
				var col := Color(
						float(buf[bi + 24]) / 255.0,
						float(buf[bi + 25]) / 255.0,
						float(buf[bi + 26]) / 255.0)
				verts[vi] = Vector3(fl[fi], fl[fi + 1], 0.0)
				verts[vi + 1] = Vector3(fl[fi + 2], fl[fi + 3], 0.0)
				verts[vi + 2] = Vector3(fl[fi + 4], fl[fi + 5], 0.0)
				colors[vi] = col
				colors[vi + 1] = col
				colors[vi + 2] = col
				indices[vi] = vi
				indices[vi + 1] = vi + 1
				indices[vi + 2] = vi + 2
				vi += 3
				fi += 7
				bi += 28
		baked_meshes.append({"verts": verts, "colors": colors, "indices": indices})
	# 2 个 border section
	tile_border_segs = _read_border_section(f)
	neighbor_border_segs = _read_border_section(f)
	f.close()


func _read_border_section(f: FileAccess) -> Array:
	var out := []
	var seg_count := f.get_32()
	if seg_count <= 0:
		return out
	# 批量解码：一次读整段（每段 16B = 4 float：a.x,a.y,b.x,b.y），
	# 替代逐段 4 次 FileAccess.get_float
	var fl := f.get_buffer(seg_count * 16).to_float32_array()
	out.resize(seg_count)
	var fi := 0
	for i in seg_count:
		out[i] = PackedVector2Array([
			Vector2(fl[fi], fl[fi + 1]), Vector2(fl[fi + 2], fl[fi + 3])])
		fi += 4
	return out


## 读取 l*_world 数据：优先同名紧凑 bin（LWDB + var_to_bytes，见 tools/worldgen/l_world_bake.gd），
## bin 缺失/格式不符（Godot 升级等）自动回退 JSON。JSON 回退时把 polygon 顶点统一转成
## PackedVector2Array(Vector2(x,y))，与 bin 产物一致（下游只面对一种形态）。
static func _read_data_dict(json_path: String) -> Dictionary:
	var bin_path := json_path.get_basename() + ".bin"
	if FileAccess.file_exists(bin_path):
		var f := FileAccess.open(bin_path, FileAccess.READ)
		if f != null:
			var magic := f.get_buffer(4).get_string_from_ascii()
			if magic == "LWDB":
				f.get_16()  # ver
				var got: Variant = bytes_to_var(f.get_buffer(f.get_length()))
				if got is Dictionary:
					return got
	var jt := FileAccess.get_file_as_string(json_path)
	if jt.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(jt)
	if parsed is Dictionary:
		return _compact_dict(parsed)
	return {}


## JSON 回退时统一 polygon 顶点形态（bin 已紧凑，此转换幂等）
static func _compact_dict(d: Dictionary) -> Dictionary:
	if d.has("tiles"):
		var tiles := []
		for t in (d["tiles"] as Array):
			var td: Dictionary = t
			if td.has("polygon") and (td["polygon"] is Array):
				td["polygon"] = _to_vec2(td["polygon"])
			for f in ["polygons", "holes"]:
				if td.has(f) and (td[f] is Array) and (td[f] as Array).size() > 0 \
						and ((td[f] as Array)[0] is Array):
					var arr := []
					for poly in (td[f] as Array):
						arr.append(_to_vec2(poly))
					td[f] = arr
			tiles.append(td)
		d["tiles"] = tiles
	for f in ["neighbors", "lakes"]:
		if d.has(f):
			d[f] = _compact_poly_list(d[f])
	return d


static func _compact_poly_list(arr: Variant) -> Array:
	var out := []
	for poly in (arr as Array):
		if poly is Array and (poly as Array).size() > 0 and (poly as Array)[0] is Array:
			out.append(_to_vec2(poly))
	return out


static func _to_vec2(poly: Array) -> PackedVector2Array:
	var arr := PackedVector2Array()
	arr.resize(poly.size())
	for i in poly.size():
		var p: Array = poly[i]
		arr[i] = Vector2(float(p[1]), float(p[0]))  # json [y,x] → Vector2(x,y)
	return arr


## 政治矢量 mesh 的 JSON 回退紧凑化（bin 产物已紧凑，幂等）：顶点 [x,y] 直转
## Vector2(x,y)（mesh 新格式无序交换）、数值数组转 Packed、界线折线转 Packed 数组
static func _compact_political_mesh(pm: Dictionary) -> void:
	if pm.get("verts") is Array:
		var va := PackedVector2Array()
		va.resize((pm["verts"] as Array).size())
		for i in va.size():
			var p: Array = pm["verts"][i]
			va[i] = Vector2(float(p[0]), float(p[1]))
		pm["verts"] = va
	for f in ["code", "idx"]:
		if pm.get(f) is Array:
			var ia := PackedInt32Array()
			ia.resize((pm[f] as Array).size())
			for i in ia.size():
				ia[i] = int(pm[f][i])
			pm[f] = ia
	for f in ["borders_national", "borders_region", "borders_free"]:
		if pm.get(f) is Array:
			var lines := []
			for ln in (pm[f] as Array):
				if ln is Array:
					lines.append(_to_vec2_xy(ln))
				else:
					lines.append(ln)   # 已是 PackedVector2Array（bin 路径）
			pm[f] = lines


static func _to_vec2_xy(poly: Array) -> PackedVector2Array:
	var arr := PackedVector2Array()
	arr.resize(poly.size())
	for i in poly.size():
		var p: Array = poly[i]
		arr[i] = Vector2(float(p[0]), float(p[1]))
	return arr


## 河流归一化（B3）：json 的 {"pts": [[y,x],...], "w": f} → {"pts": PackedVector2Array(x,y), "w": float}
## bin 路径 pts 保持 json 原样（l_world_bake 未转换 rivers），此处统一转渲染坐标
static func _rivers_from(arr: Array) -> Array:
	var out: Array = []
	for rv in arr:
		var d: Dictionary = rv if rv is Dictionary else {}
		var pts_var: Variant = d.get("pts", [])
		var pts := PackedVector2Array()
		if pts_var is PackedVector2Array:
			pts = pts_var
		elif pts_var is Array:
			pts = _to_vec2(pts_var)
		if pts.size() >= 2:
			out.append({"pts": pts, "w": float(d.get("w", 2.0))})
	return out


## 城市归一化（C2）：json 的 {"id","pos":[y,x],"level","population_score","blob_capacity"}
## → 渲染形态（pos→Vector2(x,y)、capacity→PackedFloat32Array、score 就地做每局扰动，
## 出生聚落免疫——出生 id 从出生包顶层读一次缓存，与 L1WorldData 装配同口径）
static func _cities_from(arr: Array) -> Array:
	var out: Array = []
	for c in arr:
		var d: Dictionary = c if c is Dictionary else {}
		var sid: String = str(d.get("id", ""))
		if sid.is_empty():
			continue
		var pos_arr: Array = d.get("pos", [0, 0])
		var city := {
			"id": sid,
			"pos": Vector2(float(pos_arr[1]), float(pos_arr[0])),   # json [y,x] → (x,y)
			"level": int(d.get("level", 1)),
			"score": SettlementRef.jitter_population_score(
				float(d.get("population_score", 0.0)), sid,
				WorldState.run_seed if WorldState else 0,
				sid == _birth_spawn_id()),
			"cap": PackedFloat32Array(),
		}
		var cap_var: Variant = d.get("blob_capacity", [])
		if cap_var is Array and (cap_var as Array).size() == SettlementBlob.direction_count():
			for v in cap_var:
				city["cap"].append(float(v))
		out.append(city)
	return out


## 出生聚落 id（出生包顶层字段；静态缓存——13 个 L2 包逐个加载时只读一次）
static var _cached_birth_spawn_id := ""


static func _birth_spawn_id() -> String:
	if _cached_birth_spawn_id.is_empty():
		var path := "res://config/strategic_map/l1_world.json"
		var parsed: Variant = null
		# 导出包只有 .bin（JSON 被排除），bin 优先读取
		var bin_path := path.get_basename() + ".bin"
		if FileAccess.file_exists(bin_path):
			var f := FileAccess.open(bin_path, FileAccess.READ)
			if f != null and f.get_buffer(4).get_string_from_ascii() == "LWDB":
				f.get_16()  # ver
				var got: Variant = bytes_to_var(f.get_buffer(f.get_length()))
				if got is Dictionary:
					parsed = got
		if parsed == null and FileAccess.file_exists(path):
			parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			_cached_birth_spawn_id = str((parsed as Dictionary).get("spawn_settlement_id", ""))
	return _cached_birth_spawn_id
