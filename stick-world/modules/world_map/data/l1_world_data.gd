class_name L1WorldData
extends RefCounted
## L1 世界数据容器 —— P0 战略图单层数据（玩家第一阶段世界图 = 8 城邦）
##
## 详见 docs/技术/架构/世界与战略图/战略图架构.md §3（L1 单层版）
## 数据来源：tools/worldgen/l1/l1_worldgen.py 产出的 l1_world.json + l1_base.png + l1_mask.png
##
## 设计约束（08-程序化世界生成.md §0.19）：
##   - 1 个 L1 地块 = 1 个聚落（或空聚落）
##   - 8 聚落 = 1 中心城市 + 2 镇 + 5 部落，8 政权独立、全敌对
##   - 底图 = 卫星图风格；边界索引图每 L1 地块一色（P 社 provinces.bmp 机制）

## L1 地图 ID（= L2 的下辖地块，世界观揭晓用）
var map_id: String = ""

## L1 地图名
var name: String = ""

## 底图像素尺寸（正方形）
var size: int = 0

## 卫星图底图（地形色，不含聚落/道路）
var base_texture: Texture2D = null

## 边界索引图（每 L1 地块一个 RGB 编码，NEAREST 采样，点击查询用）
var mask_image: Image = null

## L1 地块列表（1 地块 = 1 聚落或空）
var tiles: Array[L1TileDef] = []

## 道路（E1/P3.5 贴地形折线，F5 渲染分级，P6 路网图消费端点）：
## [{"pts": PackedVector2Array(context 坐标), "from": String, "to": String,
##    "tier": "DIRT"/"PAVED", "length_px": float}]
## 全量含跨包/邻块显示段（from/to 可能是邻包聚落 id，polyline 为 context 窗口内的裁剪段）
## ——渲染层消费（邻省道路也要画出窗口内那截）。
var roads: Array = []

## 本包道路视图（roads 中 from/to 双端都在本包聚落集合内的条目）：
## 路网图/快速旅行建图**只**消费本视图——跨包段的 length_px 是裁剪段长（小于全边真值），
## 入图会把邻包聚落当孤立节点并按短距离计费，污染可达性与最短路。
var roads_local: Array = []

## 政权（state_id -> 信息）
var states: Dictionary = {}

## 玩家出生聚落 ID
var spawn_settlement_id: String = ""

## 所属老 L1 全局 label（1..69；L2 下钻打开的 L1 用此区分）
var parent_l1_label: int = 0

## 出生 L1 地块权威轮廓（context 像素坐标，L1 边界粗线用；贴 L1 边缘的城市套用该边界）
var l1_polygon: PackedVector2Array = []

## context 尺寸（正方形，含灰色邻居 L1 块扩展区域，渲染画布）
var context_size := Vector2i.ZERO

## 相邻老 L1 块（灰色显示）：[{label, polygons, holes}]（context 坐标）
var neighbors: Array = []

## 湖泊多边形（浅蓝显示）：[[(x,y),...]]（context 坐标）
var lakes: Array = []

## 河流折线（B3，与 L2/L3 底图同源 mask 骨架化提取）：
## [{"pts": PackedVector2Array(context 坐标), "w": float(地图单位宽)}]
var rivers: Array = []

## 资源点（资源层数据源）：[{"id": String(wood/stone/iron/diamond/gold),
## "pos": Vector2(context 坐标)}]；包内无该字段 = 空数组（资源层自然不画，不报错）
var resources: Array = []

## context 左上角在 8192 世界坐标中的原点（生成端注入；跨 L1 定位/河流裁切用）
var world_origin := Vector2i.ZERO

## 数据目录（res://，末尾无斜杠；渲染器按硬编码文件名约定取同目录产物如
## l1_terrain.png——R9 不占 json 字段，避免与并行数据写入冲突）
var base_dir: String = ""

## 状态（tile_id -> L1TileDef 快速索引）
var _tile_by_id: Dictionary = {}


## 从 JSON/紧凑 bin + PNG 加载 L1 世界数据
## json_path: l1_world.json 的 res:// 路径（bin 优先：同名 .bin 原样序列化，见 _read_data_dict）
## base_dir: 含 l1_base.png / l1_mask.png 的目录（res:// 路径，末尾无斜杠）
## shapes_only: 只装配渲染邻省所需的形状（tiles/states/context/world_origin）——
##   跳过底图/索引图、neighbors/lakes/rivers/resources 与 roads。
##   邻省完整渲染只消费城块多边形/政权色/窗口定位（地形与河流已在本包底图里），
##   按需装载邻包（2~17 个）时这几项是纯浪费（贴图常驻内存 + 大数组解析）。
static func load_from(json_path: String, base_dir: String, shapes_only: bool = false) -> L1WorldData:
	var world := L1WorldData.new()
	world.base_dir = base_dir
	var data := _read_data_dict(json_path)
	if data.is_empty():
		push_error("[L1WorldData] 无法读取/解析 %s" % json_path)
		return world

	world.map_id = data.get("map_id", "l1_main")
	world.name = data.get("name", "")
	world.size = int(data.get("size", 1024))
	world.spawn_settlement_id = data.get("spawn_settlement_id", "")
	world.parent_l1_label = int(data.get("parent_l1_label", 0))
	var l1poly: Variant = data.get("l1_polygon", [])
	if l1poly is Array:
		world.l1_polygon = _polygon_from(l1poly)
	# context（含灰色邻居 L1 块扩展区域）：context 尺寸 + 邻居/湖泊多边形
	var csz: Array = data.get("context_size", [])
	if csz.size() >= 2:
		world.context_size = Vector2i(int(csz[0]), int(csz[1]))
	var worg: Array = data.get("world_origin", [])
	if worg.size() >= 2:
		world.world_origin = Vector2i(int(worg[0]), int(worg[1]))
	if not shapes_only:
		world.neighbors = data.get("neighbors", [])
		world.lakes = data.get("lakes", [])
		world.rivers = _rivers_from(data.get("rivers", []))
		world.resources = _resources_from(data.get("resources", []))

	# 底图 + 索引图（shapes_only 不需要：邻省地形/河流已在本包底图内）
	if not shapes_only:
		var base_path := "%s/%s" % [base_dir, data.get("base_texture", "l1_base.png")]
		var mask_path := "%s/%s" % [base_dir, data.get("mask_texture", "l1_mask.png")]
		if ResourceLoader.exists(base_path):
			world.base_texture = load(base_path) as Texture2D
			if world.base_texture == null:
				push_warning("[L1WorldData] 底图资源类型非 Texture2D: %s" % base_path)
		else:
			push_warning("[L1WorldData] 底图不存在: %s" % base_path)
		if ResourceLoader.exists(mask_path):
			var mask_tex: Texture2D = load(mask_path) as Texture2D
			if mask_tex != null:
				world.mask_image = mask_tex.get_image()
			else:
				# 兼容直接导入为 Image 的资源
				world.mask_image = load(mask_path) as Image
				if world.mask_image == null:
					push_warning("[L1WorldData] 索引图资源类型非 Texture2D/Image: %s" % mask_path)
		else:
			push_warning("[L1WorldData] 索引图不存在: %s" % mask_path)

	# 政权
	for s in (data.get("states", []) as Array):
		var sd: Dictionary = s
		var color_arr: Array = sd.get("color", [150, 150, 150])
		world.states[sd.get("state_id", "")] = {
			"name": sd.get("name", ""),
			"capital_settlement_id": sd.get("capital_settlement_id", ""),
			"color": Color(
				float(color_arr[0]) / 255.0,
				float(color_arr[1]) / 255.0,
				float(color_arr[2]) / 255.0
			),
		}

	# 地块 + 聚落
	var settlement_ids: Dictionary = {}
	for td in (data.get("tiles", []) as Array):
		var tile := L1TileDef.new()
		var tile_dict: Dictionary = td
		tile.tile_id = tile_dict.get("tile_id", "")
		tile.polygon = _polygon_from(tile_dict.get("polygon", []))
		var owner: String = tile_dict.get("owner_state_id", "")
		if owner.is_empty():
			# 兜底：按聚落所属政权推导（生成器未写 owner 时用 cap 归属）
			owner = world._find_state_for_settlement(tile_dict, world.states)
		tile.owner_state_id = owner
		var sd: Variant = tile_dict.get("settlement")
		if sd != null and sd is Dictionary:
			var sref := SettlementRef.new()
			sref.settlement_id = sd.get("settlement_id", "")
			sref.name = sd.get("name", "")
			sref.level = int(sd.get("level", 1))
			var pos_arr: Array = sd.get("position_px", [0, 0])
			sref.position = Vector2(float(pos_arr[0]), float(pos_arr[1]))
			sref.map_id = sd.get("map_id", "")
			# 16 方向地形容量（C2 blob；生成端烘焙，长度不符忽略走均匀回退）
			var cap_var: Variant = sd.get("blob_capacity", [])
			if cap_var is Array and (cap_var as Array).size() == SettlementBlob.direction_count():
				for v in cap_var:
					sref.blob_capacity.append(float(v))
			sref.population_score = SettlementRef.jitter_population_score(
				float(sd.get("population_score", 0.0)), sref.settlement_id,
				WorldState.run_seed if WorldState else 0,
				sref.settlement_id == world.spawn_settlement_id)
			tile.settlement = sref
			settlement_ids[sref.settlement_id] = true
		world.tiles.append(tile)
		world._tile_by_id[tile.tile_id] = tile

	# 道路（F5 结构化：贴地形折线 + tier 分级；无 polyline 回退两端聚落直线）
	# shapes_only 不建路网（邻省完整渲染不画道路：本包底图已含邻省窗口内的道路像素）
	if not shapes_only:
		world.roads = _roads_from(data.get("roads", []), world.tiles)
		world.roads_local = local_roads(world.roads, settlement_ids)
	return world


## 本包道路视图：只保留 from/to 双端都在 settlement_ids 内的条目。
## 跨包/邻块显示段（一端或两端为邻包聚落）在此剔除——其 length_px 是 context 窗口内的
## 裁剪段长，入路网图会低估且带来孤立节点（快速旅行可达性判定的污染源）。
static func local_roads(roads: Array, settlement_ids: Dictionary) -> Array:
	var out: Array = []
	for rd in roads:
		var d: Dictionary = rd if rd is Dictionary else {}
		var a := str(d.get("from", ""))
		var b := str(d.get("to", ""))
		if settlement_ids.has(a) and settlement_ids.has(b):
			out.append(d)
	return out


## 根据屏幕/地图坐标查询命中的聚落
## map_pos: 底图坐标系像素坐标
## 返回 {"tile": L1TileDef, "settlement": SettlementRef}（未命中 settlement 为 null）
func query_at_map_pos(map_pos: Vector2) -> Dictionary:
	var result := {"tile": null, "settlement": null}
	if mask_image == null or map_pos.x < 0 or map_pos.y < 0 \
			or map_pos.x >= mask_image.get_width() or map_pos.y >= mask_image.get_height():
		return result
	var px := mask_image.get_pixel(int(map_pos.x), int(map_pos.y))
	var code := (int(px.r * 255.0) << 16) | (int(px.g * 255.0) << 8) | int(px.b * 255.0)
	if code <= 0 or code > tiles.size():
		return result
	var tile: L1TileDef = tiles[code - 1]
	result["tile"] = tile
	result["settlement"] = tile.settlement
	return result


func get_settlement(settlement_id: String) -> SettlementRef:
	for tile in tiles:
		if tile.settlement != null and tile.settlement.settlement_id == settlement_id:
			return tile.settlement
	return null


func get_state_color(state_id: String) -> Color:
	var info: Dictionary = states.get(state_id, {})
	return info.get("color", Color.GRAY)


## 生成器数据兜底：无 owner_state_id 时按首都归属推导
func _find_state_for_settlement(tile_dict: Dictionary, state_map: Dictionary) -> String:
	var sd: Variant = tile_dict.get("settlement")
	if sd == null or not (sd is Dictionary):
		return ""
	var sid: String = sd.get("settlement_id", "")
	for state_id in state_map:
		var info: Dictionary = state_map[state_id]
		if info.get("capital_settlement_id", "") == sid:
			return state_id
	return ""


static func _polygon_from(arr: Array) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for pt in arr:
		if pt is Array and pt.size() >= 2:
			poly.append(Vector2(float(pt[0]), float(pt[1])))
	return poly


## 河流折线归一化：json 的 {"pts": [[x,y],...], "w": float} → PackedVector2Array
## （bin/json 同构处理：L1 bin 为 json 原样序列化，pts 始终是 Array of [x,y]；
## 不足 2 点的无效条目跳过）
static func _rivers_from(arr: Array) -> Array:
	var out: Array = []
	for rv in arr:
		var d: Dictionary = rv if rv is Dictionary else {}
		var pts := _polygon_from(d.get("pts", []))
		if pts.size() >= 2:
			out.append({"pts": pts, "w": float(d.get("w", 2.0))})
	return out


## 资源点归一化：json {"id": String, "pos": [x, y]} → {"id": String, "pos": Vector2}
## （bin/json 同构处理：L1 bin 为 json 原样序列化，pos 始终是 Array；
## 缺 id / pos 不足 2 分的条目跳过——字段缺失 = 空数组，资源层不画）
static func _resources_from(arr: Array) -> Array:
	var out: Array = []
	for rv in arr:
		var d: Dictionary = rv if rv is Dictionary else {}
		var id := str(d.get("id", ""))
		var pos: Array = d.get("pos", [])
		if id.is_empty() or pos.size() < 2:
			continue
		out.append({"id": id, "pos": Vector2(float(pos[0]), float(pos[1]))})
	return out


## 道路归一化：json {"from","to","tier","length_px","polyline":[[x,y],...],"biomes":[int...]}
## → {"pts": PackedVector2Array, "from": String, "to": String, "tier": String,
## "length_px": float, "biomes": PackedInt32Array}。
## polyline ≥2 点用之（P3.5 贴地形折线）；缺失/无效回退 from/to 聚落直线
## （§5.9 向后兼容口径，旧包 MST 直连线）；两端聚落都未知则跳过该条。
## from/to 端点透传（P6 快速旅行路网图消费；F5 渲染只读 pts/tier 不受影响）。
## biomes 沿线群系标签透传（F6 道路场景色带消费；缺省空数组，消费端按 tier 兜底单色）。
static func _roads_from(arr: Array, tiles: Array[L1TileDef]) -> Array:
	var out: Array = []
	var pos_by_sid: Dictionary = {}
	for t in tiles:
		if t.settlement != null:
			pos_by_sid[t.settlement.settlement_id] = t.settlement.position
	for rd in arr:
		var d: Dictionary = rd if rd is Dictionary else {}
		var from_id := str(d.get("from", ""))
		var to_id := str(d.get("to", ""))
		var pts := _polygon_from(d.get("polyline", []))
		if pts.size() < 2:
			var a: Variant = pos_by_sid.get(from_id)
			var b: Variant = pos_by_sid.get(to_id)
			if a == null or b == null:
				continue
			pts = PackedVector2Array([a as Vector2, b as Vector2])
		var biomes := PackedInt32Array()
		for v in d.get("biomes", []):
			biomes.append(int(v))
		# length_px 兜底：个别包存在 null（如 l1_002 城20-城23 路），float(null) 报错
		var lp: Variant = d.get("length_px", 0.0)
		var length_px := float(lp) if (lp is float or lp is int) else 0.0
		out.append({
			"pts": pts,
			"from": from_id,
			"to": to_id,
			"tier": str(d.get("tier", "DIRT")),
			"length_px": length_px,
			"biomes": biomes,
		})
	return out


## L1 包数据探测：返回 base_dir 下可加载数据的路径（bin 优先，json 兜底），
## 两者皆缺返回空串。base_dir 接受任意 FileAccess 可达前缀（res:// / user://），
## 单元测试用 user:// 假目录即可验证 bin-only 场景。
## 导出 pck 排除 strategic_map 的 *.json（export_presets.cfg），非出生 L1 只有
## l1_world.bin——可用性 gate 必须认 bin（json-only 判定在导出包恒 false，
## 下钻静默失效）。与 _read_data_dict 的 bin 优先读取口径配对使用。
static func probe_data_file(base_dir: String) -> String:
	for file_name in ["l1_world.bin", "l1_world.json"]:
		var path := "%s/%s" % [base_dir, file_name]
		if FileAccess.file_exists(path):
			return path
	return ""


## 读取 l1_world 数据：优先同名紧凑 bin（LWDB + var_to_bytes，原样序列化——L1 顶点序
## [x,y] 与 L2/L3 不同，polygon 保持 Array，构造逻辑 _polygon_from 不变）；
## bin 缺失/格式不符（Godot 升级等）自动回退 JSON。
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
		return parsed
	return {}


## 出生聚落 id（出生包顶层字段；静态缓存——13 个 L2 包逐个加载时只读一次）
static var _cached_birth_spawn_id := ""


static func birth_spawn_id() -> String:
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
