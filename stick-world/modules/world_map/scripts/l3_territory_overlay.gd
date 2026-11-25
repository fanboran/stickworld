extends Node2D
class_name L3TerritoryOverlay
## L3 城块归属覆染层（C4 占领全消费端同步）—— 运行时易手的城块按新政权色重染。
##
## 背景：L3 政治图取色链是「烘焙 ID mask（像素 = 原属政权 lut_index）→ LUT 查表」，
## 占领改变的是**城块归属**而不是政权色，LUT 查表改不了 mask 语义。本层以
## l3_city 城块多边形为几何、PoliticalLut 新主色为填充，把易手城块叠画在政治
## fill 之上——改到哪染到哪，烘焙产物零重烘。
##
## 挂载：L3 控制器 add_child 到 L3 渲染器（地图空间子节点，随相机变换，盖在
## 政治 fill/界线之上）；仅政治层开启时绘制（is_layer_on 静态表，层开关变化由
## 控制器转发 queue_redraw）。数据（L3WorldData.city_tiles / states）渲染就绪
## 后惰性拉取（set_override 触发 + 每帧 dirty 检查），装配早于 set_data 亦安全。
##
## LUT 改色（调试工具 set_state_color）→ state_color_changed → 置脏重烘，
## 覆染色与政治图保持同源。

## 多边形→顶点色 mesh 工具（与 L1 渲染器同源；同模块 preload，无 class_name）
const _GeoLib := preload("res://modules/world_map/scripts/map_renderer_geo.gd")

## 运行时归属覆写：{城块 label: 政权 state_id}（EventBus.territory_owner_changed
## 的 tile_key "city_%03d" 解析；world_map api 归属累积表为唯一事实来源）
var _overrides: Dictionary = {}
## 覆染 mesh（惰性重烘；脏标记驱动）
var _mesh: ArrayMesh = null
var _dirty := false
## LUT 改色订阅记忆（同一 LUT 只连一次）
var _lut_hooked: bool = false


## 归属覆写（L3 控制器经 EventBus.territory_owner_changed 转发）
func set_override(tile_key: String, state_id: String) -> void:
	var label := int(tile_key.trim_prefix("city_"))
	if label <= 0:
		return
	_overrides[label] = state_id
	_dirty = true
	queue_redraw()


func _process(_delta: float) -> void:
	if _dirty and is_visible_in_tree():
		_rebuild()


func _draw() -> void:
	# 仅政治层开启时画（L3 无独立开关实例；开关变化由控制器转发重绘）
	if not MapModeManager.is_layer_on(MapModeManager.Layer.POLITICAL):
		return
	if _dirty:
		_rebuild()
	if _mesh != null:
		draw_mesh(_mesh, null)


## 覆染 mesh 重烘：逐覆写城块取 l3_city 多边形 × PoliticalLut 新主色
func _rebuild() -> void:
	_dirty = false
	_mesh = null
	var renderer := get_parent()
	if renderer == null or not renderer.has_method("get_data"):
		return
	var data: L3WorldData = renderer.get_data()
	if data == null or _overrides.is_empty():
		return
	var lut := PoliticalLut.shared_from_states(data.states)
	if lut == null:
		return
	if not _lut_hooked:
		_lut_hooked = true
		lut.state_color_changed.connect(_on_lut_color_changed)
	var pairs: Array = []
	for label in _overrides:
		var tile: Dictionary = data.get_city_tile(int(label))
		for poly in tile.get("polygons", []):
			var pts := poly as PackedVector2Array
			if pts.size() < 3:
				continue
			# 取色走情报中枢统一口径（玩家 → 玩家疆域色；政权 → LUT 图色；
			# LUT 查无 → 无主灰）——与 L1 玩家染色/战争标记同源
			var col := WorldMapIntel.faction_color(str(_overrides[label]))
			pairs.append([pts, col])
	if not pairs.is_empty():
		_mesh = _GeoLib.mesh_from_pairs(pairs)


## LUT 改色（调试低频操作）：覆染色与政治图同源，置脏重烘
func _on_lut_color_changed(_sid: String, _col: Color) -> void:
	_dirty = true
	queue_redraw()
