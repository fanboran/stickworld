extends Control
class_name L1Thumbnail
## L1 世界缩略窗 —— 顶部小地图区双窗之一（另一窗 = 场景俯视 Minimap，ui_global）。
##
## 顶部小地图区（A3 Tab 三态的"顶部小地图"态）双窗并列：
##   ① 本城市地图 = Minimap（ui_global）   ② 本窗 = 出生 L1 世界缩略
## 内容 = 出生 L1 视图上下文的地表缩略：风格化世界底图按出生包 context 窗口裁出
## （WorldStyle，与 Tab 大图同一张底图、同一世界坐标口径）；资源缺失时回退
## config/strategic_map/l1_base.png。静态缩放显示。
## 当前位置标记（A3 验收增补）：出生 L1 轮廓天蓝流动光描边 + 出生城市中心
## 标记（白点 + 蓝色脉冲扩散环）——数据来自 L1WorldData（装配层喂数）。
## 交互：左键点击 → 发 open_l1_requested（装配层接线切到"原 Tab 大图"态）。
##
## 布局：自定位（Minimap 右侧贴边、同高并列）——不入 zone，但**跟随 Minimap
## 的 resized 重定位**（小地图宽度随地图自适应，本窗必须让位跟随）。
## 由 SystemSetup 装配时调用 place_right_of_minimap 完成接线。

## 点击请求打开 L1 大图（Tab 三态第二步等效入口）
signal open_l1_requested

## 缩略窗尺寸（正方形，与 Minimap 同高——体量见 minimap.gd MAP_*，落位见 hud_zone_layout.gd）
const SIZE := Vector2(120.0, 120.0)

## 与 Minimap 的水平间隙（设计语言五档 4/6/8/12/16 取 8）
const GAP := 8.0

## 边框（与 Minimap 同款深灰描边）
const BORDER_WIDTH := 2.0
const BORDER_COLOR := Color(0.15, 0.15, 0.15, 0.9)

## 回退底图路径（风格化底图缺失时用；出生 L1 视图上下文，export_l1_view_context.py 产出）
const BASE_TEXTURE_PATH := "res://config/strategic_map/l1_base.png"
## 风格化缩略图边长（窗口 SIZE 的 2 倍：高分屏下仍清晰；贴图 ↔ 出生包 context 等比）
const STYLE_THUMB_PX := 240

## 当前位置流动描边（双色不透明：天蓝 ↔ 深蓝，与 M 大世界同视觉语言）+ 出生城市
## 中心标记（白点 + 蓝色脉冲扩散环，周期秒）
const GLOW_A := Color(0.45, 0.78, 1.0)
const GLOW_B := Color(0.20, 0.50, 0.95)
const GLOW_WIDTH := 2.0
const MARK_DOT_RADIUS := 2.5
const MARK_COLOR := Color(1.0, 1.0, 1.0, 0.95)
const PULSE_PERIOD := 1.4
const PULSE_MAX_RADIUS := 8.0
const PULSE_COLOR := Color(0.35, 0.70, 1.0)

var _texture: Texture2D = null
## 贴靠对象（顶部小地图；其宽度随地图自适应，本窗跟随重定位）
var _minimap: Control = null
## 越界告警一次性闸门
var _warned_overflow: bool = false
## L1 世界数据（装配层喂；为空时无当前位置标记，仅静态底图）
var _map_data: L1WorldData = null
## 出生 L1 轮廓分段缓存（窗口像素坐标，SIZE 固定可直接烘焙）
var _glow_outline: PackedVector2Array = PackedVector2Array()
## 出生聚落位置（窗口像素坐标；负值=无）
var _spawn_pos := Vector2(-1.0, -1.0)
## 动画相位（秒）
var _anim_time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_texture = load(BASE_TEXTURE_PATH)
	if _texture == null:
		push_warning("[L1Thumbnail] 底图缺失: %s" % BASE_TEXTURE_PATH)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# 跟随 Minimap 重定位（体量随地图自适应；位置没变则零开销，见 place_right_of_minimap）
	_reposition()
	# 无动画元素（无流动轮廓、无出生标记）时内容纯静态，跳过每帧重绘
	if _glow_outline.size() < 3 and _spawn_pos.x < 0.0:
		return
	_anim_time += delta
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		open_l1_requested.emit()


## 喂 L1 世界数据（幂等，装配层每次进入顶部小地图态时调用）：
## 解析出生 L1 轮廓与出生聚落位置，烘焙到窗口像素坐标缓存
func set_map_data(data: L1WorldData) -> void:
	_map_data = data
	_glow_outline = PackedVector2Array()
	_spawn_pos = Vector2(-1.0, -1.0)
	if data != null:
		var ctx := Vector2(maxf(float(data.context_size.x), 1.0),
				maxf(float(data.context_size.y), 1.0))
		var scale := Vector2(SIZE.x / ctx.x, SIZE.y / ctx.y)
		var outline := FlowOutline.resample_closed(data.l1_polygon, 96)
		for p in outline:
			_glow_outline.append(p * scale)
		for tile in data.tiles:
			if tile.settlement != null \
					and tile.settlement.settlement_id == data.spawn_settlement_id:
				_spawn_pos = tile.settlement.position * scale
			break
	WorldStyle.ensure(_on_style_state)
	queue_redraw()


## 风格化底图就绪 / 失败回调：就绪 → 换上出生包 context 窗口的风格化缩略；失败 → 保持回退底图
func _on_style_state() -> void:
	if _map_data == null or not WorldStyle.is_ready():
		return
	var world := Rect2i(Vector2i(_map_data.world_origin), Vector2i(_map_data.context_size))
	var img := WorldStyle.context_image(world, Vector2i(STYLE_THUMB_PX, STYLE_THUMB_PX))
	if img == null:
		return
	_texture = ImageTexture.create_from_image(img)
	queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, SIZE)
	if _texture != null:
		draw_texture_rect(_texture, rect, false)
	else:
		# 占位（与 Minimap 占位观感一致）
		draw_rect(rect, Color(0.2, 0.2, 0.2, 0.8), true)
	# 当前位置：出生 L1 双色蓝流动光描边
	if _glow_outline.size() >= 3:
		FlowOutline.draw_flow(self, _glow_outline, GLOW_A, GLOW_B, _anim_time, GLOW_WIDTH)
	# 当前位置：出生城市中心标记（白点 + 蓝色脉冲扩散环）
	if _spawn_pos.x >= 0.0:
		draw_circle(_spawn_pos, MARK_DOT_RADIUS, MARK_COLOR)
		var ph := fmod(_anim_time / PULSE_PERIOD, 1.0)
		var pr := MARK_DOT_RADIUS + ph * (PULSE_MAX_RADIUS - MARK_DOT_RADIUS)
		draw_arc(_spawn_pos, pr, 0.0, TAU, 32, Color(PULSE_COLOR, 1.0 - ph), 1.5, true)
	draw_rect(rect, BORDER_COLOR, false, BORDER_WIDTH)


## 定位到 Minimap 右侧（顶部小地图区双窗并列；装配层在两者 setup 完成后调用）。
##
## 联动让位：Minimap 宽度随地图自适应（见 minimap.gd）。跟随方式用**每帧比目标位置**
## 而非订阅 resized——小地图改体量后它的 rect 由 zone 的 deferred 重排写入，
## 信号时序不受本窗控制（实测会读到中间态 rect，把缩略窗推到按钮群外）；
## 每帧比一次、位置没变即零开销。越界只告警一次（按钮群是硬约束，不静默重叠）。
func place_right_of_minimap(minimap: Control) -> void:
	_minimap = minimap
	_reposition()


func _reposition() -> void:
	if _minimap == null or not is_instance_valid(_minimap):
		return
	var target: Vector2 = _minimap.position + Vector2(_minimap.size.x + GAP, 0.0)
	if position == target and size == SIZE:
		return
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = target
	size = SIZE
	var right_bound: float = HudZoneLayout.TOP_CENTER_FREE_RIGHT_PX
	if position.x + SIZE.x > right_bound and not _warned_overflow:
		_warned_overflow = true
		push_warning("[L1Thumbnail] 越出顶部空档右界（right=%.1f > %.1f）——小地图宽度上限失效，查 hud_zone_layout.gd"
				% [position.x + SIZE.x, right_bound])
