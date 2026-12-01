extends RefCounted
## hd2d_gate_prompt_sky.gd —— 城门选项框的"城外舆图"子域（天空悬浮图）。
##
## 弹窗时在对应城门外上空展开战略图同源数据（Tab 缩略窗同一份 L1WorldData）：
## l1_base 底图 + 地块描边 + 路网折线 + 城邦名字牌 + 出生城白点蓝脉冲；
## 悬浮聚落项 → 舆图对应地块金框高亮。数据未就绪（工具裸场景）时藏图只留菜单。
##
## 约定：_host = hd2d_gate_prompt（Node）回引，_init 注入；本类只管图的生命周期
## 与跟随摆放，选项框布局/旅行编排仍在宿主。UI 挂 UIRoot HudOverlay 槽
## （AGENTS 核心指令 5），与选项框同层。

const _SkyRegionMapScript := preload("res://modules/world/scripts/map/hd2d_sky_region_map.gd")
## 舆图锚：对应墙线外 ~11 格（墙外野地上空），随玩家视口投影横向跟随
const SKY_ANCHOR_OFF_PX := 360.0
const SKY_TOP_Y := 108.0

var _host: Node = null
var _sky_map: Control = null


func _init(host: Node) -> void:
	_host = host


## 弹窗时展开舆图（同一选项框复用；数据未就绪则藏图）
func show_map() -> void:
	var api: Node = _host._dest.api()
	if api == null:
		hide_map()
		return
	if _sky_map == null or not is_instance_valid(_sky_map):
		var ui_root: CanvasLayer = _host._find_ui_root()
		if ui_root == null:
			return
		_sky_map = _SkyRegionMapScript.new()
		_sky_map.name = "Hd2dSkyRegionMap"
		_sky_map.visible = false
		ui_root.add_to_slot("HudOverlay", _sky_map)
	_sky_map.set_data(api.get_data(), _host._dest.anchor_id(api))
	_sky_map.set_highlight("")
	_sky_map.visible = true
	_sky_map.modulate.a = 0.0
	var tw: Tween = _host.create_tween()
	tw.tween_property(_sky_map, "modulate:a", 1.0, 0.18)


## 锚 = 对应墙线外 SKY_ANCHOR_OFF_PX 的地面点投影 x；纵向钉在天空带上沿
func follow(side: int, wall_px: float) -> void:
	if _sky_map == null or not is_instance_valid(_sky_map) or not _sky_map.visible or side == 0:
		return
	var ui_root: CanvasLayer = _host._find_ui_root()
	if ui_root == null:
		return
	var anchor := Vector2(signf(side) * (wall_px + SKY_ANCHOR_OFF_PX), 688.0)
	var sx: Vector2 = ui_root.get_viewport().get_canvas_transform() * anchor
	var vp := ui_root.get_viewport().get_visible_rect().size
	var x := clampf(sx.x - _sky_map.size.x * 0.5, 8.0, vp.x - _sky_map.size.x - 8.0)
	_sky_map.position = Vector2(x, SKY_TOP_Y)


## 目的地悬浮 → 舆图对应地块高亮（聚落传 settlement_id，资源图无地块不亮）
func highlight(dest_id: String) -> void:
	if _sky_map != null and is_instance_valid(_sky_map):
		_sky_map.set_highlight(dest_id)


func hide_map() -> void:
	if _sky_map != null and is_instance_valid(_sky_map):
		_sky_map.visible = false
		_sky_map.set_highlight("")


## 宿主退树：释放舆图（挂在 UIRoot 下，不随选项框子节点自动销毁）
func dispose() -> void:
	if _sky_map != null and is_instance_valid(_sky_map):
		_sky_map.queue_free()
	_sky_map = null
