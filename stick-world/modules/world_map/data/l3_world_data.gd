class_name L3WorldData
extends RefCounted
## L3 大世界数据容器 —— M 键战略图（13 个 L2 地区分块）
##
## 数据来源：tools/worldgen/l2_export/export_l3_view.py 产出的 l3_world.json + PNG
## 渲染为纯矢量（色块+描边，见 L3MapRenderer），这里只提供：
##   - 索引图（hover/下钻像素查询，P 社 provinces.bmp 机制）
##   - 地区元数据（label/多边形/颜色）

## 分区索引图（label 直编，含海洋归边，NEAREST 采样）
var mask_image: Image = null

## 地区列表（label 1..N）
var regions: Array[Dictionary] = []

## 隔海直线链接（渲染描边用）：{"a","b","p1","p2"}
var sea_links: Array[Dictionary] = []

## 老 L1 视觉层（可选，l3_l1.json）：L3 直接显示 69 块老 L1（丰富配色），
## 交互（hover/下钻）仍按 L2 地区索引图
var l1_tiles: Array = []
## 城市视觉层（可选，l3_city.json）：原始矢量数据（备用；运行时城市模式直接用栅格贴图更快）
var city_tiles: Array = []
## 城市模式栅格贴图（l3_city_preview_8192.png，即 city_preview，花花绿绿最大方）
var city_preview_texture: Texture2D = null
## 地形模式底图（l3_terrain.png，B2 程序着色：群系基色×高度明度+hillshade+水体+海岸线）
var terrain_texture: Texture2D = null
## 政权 ID mask（l3_political_id_8192.png，R7/R9：单通道，像素值 = 政权 lut_index
## 1..80，0 = 海/无）。颜色不再烘焙——由 PoliticalLut 运行时查表上色（改 LUT 即
## 全图换色），本字段由 L3MapRenderer 后台线程解码填充
var political_id_image: Image = null
## 政治矢量 mesh（边界超分 S3，l3_political_mesh.json/bin）：fill 三角网顶点色 =
## lut code + 共享弧三级界线。fill_verts 非空 = POLITICAL 模式优先矢量路线
## （解析边界任意缩放零马赛克）；缺失/空 = mask 路线（political_id_image）回退。
## 字段：arcs(PackedFloat32Array 平铺 x,y)/arc_ptr/arc_code_a/arc_code_b/arc_border
##       /fill_verts(PackedVector2Array)/fill_code/fill_idx/arc_lakeshore(贴湖弧，
##       界线与 glow 均排除)/tiles(弧引用，运行时暂不消费)
var political_mesh: Dictionary = {}
## 政权表（P7，l3_city.json 顶层 "states"）：state_id -> {name,capital,culture,alliance,color,...}
var states: Dictionary = {}
## 老 L1 索引图（label 直编 2048）：hover 查询返回老 L1 地块
var l1_index_image: Image = null

var _l1_by_label: Dictionary = {}
var _city_by_label: Dictionary = {}

## 底图像素尺寸（渲染坐标系，8192 级网格）
var size: int = 0

var _region_by_label: Dictionary = {}


## 从 JSON/紧凑 bin + PNG 加载（bin 优先，见 _read_data_dict）
static func load_from(json_path: String, base_dir: String) -> L3WorldData:
	var world := L3WorldData.new()
	var data := _read_data_dict(json_path)
	if data.is_empty():
		push_error("[L3WorldData] 无法读取/解析 %s" % json_path)
		return world

	world.size = int(data.get("size", 8192))
	var mask_path := "%s/%s" % [base_dir, data.get("mask_texture", "l3_partition_2048.png")]
	if ResourceLoader.exists(mask_path):
		# 经导入资源加载（export 安全）：直接 Image.load() 从项目路径读原始文件
		# 无法在导出包内工作，且会告警。此处 get_image() 已验证字节保真（RGBA8）。
		var tex: Texture2D = load(mask_path)
		if tex != null:
			world.mask_image = tex.get_image()

	for rd in (data.get("regions", []) as Array):
		var r: Dictionary = rd
		world.regions.append(r)
		world._region_by_label[int(r.get("label", 0))] = r
	for sd in (data.get("sea_links", []) as Array):
		world.sea_links.append(sd)
	# 老 L1 视觉层（可选加载，不影响 L2 交互；bin 优先）
	var l1_path := "%s/l3_l1.json" % base_dir
	# 导出包只含 .bin（JSON 被排除），gate 须认 bin，否则视觉层静默丢失
	if FileAccess.file_exists(l1_path) or FileAccess.file_exists(_bin_of(l1_path)):
		var l1_data := _read_data_dict(l1_path)
		if not l1_data.is_empty():
			world.l1_tiles = l1_data.get("tiles", [])
	# 城市视觉层（可选；L3"模式:城市"用；bin 优先）
	var city_path := "%s/l3_city.json" % base_dir
	if FileAccess.file_exists(city_path) or FileAccess.file_exists(_bin_of(city_path)):
		var city_data := _read_data_dict(city_path)
		if not city_data.is_empty():
			world.city_tiles = city_data.get("tiles", [])
			# 政权表（P7 state_expand_lite 注入顶层；缺字段时为空表，渲染回退现状）
			for sd in (city_data.get("states", {}) as Dictionary):
				world.states[sd] = city_data["states"][sd]
	# 政治矢量 mesh（可选，S3；缺失时 POLITICAL 回退 mask 路线）
	var pm_path := "%s/l3_political_mesh.json" % base_dir
	if FileAccess.file_exists(pm_path) or FileAccess.file_exists(_bin_of(pm_path)):
		var pm := _read_data_dict(pm_path)
		if not pm.is_empty():
			_compact_political_mesh(pm)
			world.political_mesh = pm
	# C2 blob：population_score 就地做每局扰动（出生免疫，与 L1/L2 装配同口径；
	# label→settlement_city_%03d 与生成端 id 规则一致）
	for t in world.city_tiles:
		var td: Dictionary = t
		var sid := "settlement_city_%03d" % int(td.get("label", 0))
		td["population_score"] = SettlementRef.jitter_population_score(
			float(td.get("population_score", 0.0)), sid,
			WorldState.run_seed if WorldState else 0,
			sid == L2WorldData._birth_spawn_id())
	# 老 L1 索引图（hover 查询，l3_l1_index_8192.png）**异步加载**：8192 PNG 解码约
	# 158ms，由 L3MapRenderer 在后台线程解码（Image.load_png_from_buffer，纯 CPU 线程安全），
	# 完成前 query_l1_at_map_pos 因 l1_index_image 为 null 自然返回空（hover 静默），
	# 就绪后自动生效——L3 首次打开不阻塞
	# 城市模式栅格贴图（l3_city_preview_8192.png）**异步加载**：同样由 L3MapRenderer
	# 后台线程解码（省 ~143ms）；切到城市模式首次 _draw 时启动，完成前城市模式短暂无底图
	for r in world.l1_tiles:
		world._l1_by_label[int(r.get("label", 0))] = r
	for r in world.city_tiles:
		world._city_by_label[int(r.get("label", 0))] = r
	return world


## 根据地图坐标查询命中的地区
## map_pos: 底图坐标系像素坐标
func query_at_map_pos(map_pos: Vector2) -> Dictionary:
	var result := {"region": {}}
	if mask_image == null or map_pos.x < 0 or map_pos.y < 0 \
			or map_pos.x >= mask_image.get_width() or map_pos.y >= mask_image.get_height():
		return result
	var px := mask_image.get_pixel(int(map_pos.x), int(map_pos.y))
	# 分区索引图 = label 直编（RGB 编码，P 社 provinces.bmp 机制）
	var label := (int(px.r * 255.0) << 16) | (int(px.g * 255.0) << 8) | int(px.b * 255.0)
	if label <= 0:
		return result
	var r: Variant = _region_by_label.get(label, null)
	if r != null:
		result["region"] = r
	return result


func get_region(label: int) -> Dictionary:
	return _region_by_label.get(label, {})


## 根据地图坐标查询命中的老 L1 地块（hover 用，l1 索引图标直编）
## map_pos: 底图坐标系像素坐标
func query_l1_at_map_pos(map_pos: Vector2) -> Dictionary:
	var result := {"l1": {}}
	if l1_index_image == null or map_pos.x < 0 or map_pos.y < 0 \
			or map_pos.x >= l1_index_image.get_width() or map_pos.y >= l1_index_image.get_height():
		return result
	var px := l1_index_image.get_pixel(int(map_pos.x), int(map_pos.y))
	var label := (int(px.r * 255.0) << 16) | (int(px.g * 255.0) << 8) | int(px.b * 255.0)
	if label <= 0:
		return result
	var t: Variant = _l1_by_label.get(label, null)
	if t != null:
		result["l1"] = t
	return result


func get_l1(label: int) -> Dictionary:
	return _l1_by_label.get(label, {})


## 城块条目（label → l3_city tiles 条目：polygons/centroid/state_id 等）。
## 消费端：L3 城块归属覆染层（C4）/ 战争标记定位（M3）；查无返回空 Dictionary。
func get_city_tile(label: int) -> Dictionary:
	return _city_by_label.get(label, {})


func get_region_color(_label: int) -> Color:
	# 从 mask 采样该地区的一个像素取色（无独立色表）
	return Color(0.6, 0.8, 1.0)


## 读取 l*_world 数据：优先同名紧凑 bin（LWDB + var_to_bytes，见 tools/worldgen/l_world_bake.gd），
## bin 缺失/格式不符（Godot 升级等）自动回退 JSON。JSON 回退时把 polygon 顶点统一转成
## PackedVector2Array(Vector2(x,y))，与 bin 产物一致（下游只面对一种形态）。
static func _bin_of(json_path: String) -> String:
	return json_path.get_basename() + ".bin"


static func _read_data_dict(json_path: String) -> Dictionary:
	var bin_path := _bin_of(json_path)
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
	if d.has("regions"):
		var regions := []
		for r in (d["regions"] as Array):
			var rd: Dictionary = r
			for f in ["land_polygon", "land_polygons", "land_holes", "full_polygon"]:
				if rd.has(f):
					rd[f] = _compact_poly(rd[f], f)
			regions.append(rd)
		d["regions"] = regions
	if d.has("tiles"):
		var tiles := []
		for t in (d["tiles"] as Array):
			var td: Dictionary = t
			_compact_tile_polys(td)
			tiles.append(td)
		d["tiles"] = tiles
	return d


static func _compact_poly(poly: Variant, f: String) -> Variant:
	var single := f in ["land_polygon", "full_polygon"]
	if poly is Array and (poly as Array).size() > 0 and (poly as Array)[0] is Array:
		return _to_vec2(poly)
	if single and poly is Array and (poly as Array).size() > 0:
		return _to_vec2(poly)
	return poly


static func _compact_tile_polys(td: Dictionary) -> void:
	if td.has("polygon") and (td["polygon"] is Array):
		td["polygon"] = _to_vec2(td["polygon"])
	for f in ["polygons", "holes"]:
		if td.has(f) and (td[f] is Array) and (td[f] as Array).size() > 0 \
				and ((td[f] as Array)[0] is Array):
			var arr := []
			for poly in (td[f] as Array):
				arr.append(_to_vec2(poly))
			td[f] = arr


static func _to_vec2(poly: Array) -> PackedVector2Array:
	var arr := PackedVector2Array()
	arr.resize(poly.size())
	for i in poly.size():
		var p: Array = poly[i]
		arr[i] = Vector2(float(p[1]), float(p[0]))  # json [y,x] → Vector2(x,y)
	return arr


## 政治矢量 mesh 的 JSON 回退紧凑化（bin 产物已紧凑，幂等）：顶点 [x,y] 直转
## Vector2(x,y)（mesh 是新格式新约定，与老字段 [y,x] 不同）、数值数组转 Packed
static func _compact_political_mesh(pm: Dictionary) -> void:
	if pm.get("arcs") is Array:
		var fa := PackedFloat32Array()
		fa.resize((pm["arcs"] as Array).size())
		for i in fa.size():
			fa[i] = float(pm["arcs"][i])
		pm["arcs"] = fa
	for f in ["arc_ptr", "arc_code_a", "arc_code_b", "arc_border", "arc_lakeshore",
			"fill_code", "fill_idx"]:
		if pm.get(f) is Array:
			var ia := PackedInt32Array()
			ia.resize((pm[f] as Array).size())
			for i in ia.size():
				ia[i] = int(pm[f][i])
			pm[f] = ia
	if pm.get("fill_verts") is Array:
		var va := PackedVector2Array()
		va.resize((pm["fill_verts"] as Array).size())
		for i in va.size():
			var p: Array = pm["fill_verts"][i]
			va[i] = Vector2(float(p[0]), float(p[1]))
		pm["fill_verts"] = va
