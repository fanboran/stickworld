class_name Hd2dPlacement
extends RefCounted
## HD-2D 落位换算——坐标空间换算的集中出口（画布域 G → 场景域 S，场景域 → 屏幕）。
##
## HD-2D 场景有三个坐标空间（契约：docs/技术/架构/场景与战斗/HD-2D坐标与投影契约.md）：
##   画布域 G：2D 逻辑地面坐标（px；x 右、y 下，y 大 = 近）
##   场景域 S：3D 世界（格；x 右、y 上、**+z 朝镜头**——屏幕下，−z 远方——屏幕上）
##   视觉域 V：2D 直绘件要对齐 3D 地面时实际要落的画布位置（俯角压缩后）
## 本类管 G → S 与 S → 屏幕；G → V 的数学核是 `Hd2dProjection`（world 侧），
## 运行时出口是地图协议 `remap_fx_pos`（本类 `to_visual` 是它的薄壳）。
##
## 业务侧只给地面坐标与高度，禁止自己推导纵深或把 px 与格混用。

## 1 格 = 24 世界 px（HD-2D 场景口径；建筑卡记账格 32px 是另一套，换算走 card_width_px）
const CELL_PX := 24.0
## 纵深基线（px）：z=0 对应的画布域 y。主街与战场都是 516（= 地图的 depth_y_min）；
## 其他地图传各自基线，勿假定全局同一值
const DEFAULT_BASE_PX := 516.0
## 建筑卡记账格（cards.json units 的 px 单位；1 记账格 = 32 记账 px = 1 格 = 24 世界 px）
const CARD_CELL_PX := 32.0


## 画布域 y（px）→ 场景域地面 z（格）
static func ground_z(y2d: float, base_px: float = DEFAULT_BASE_PX) -> float:
	return (y2d - base_px) / CELL_PX


## 场景域地面 z（格）→ 画布域 y（px）（ground_z 的逆）
static func ground_y(z: float, base_px: float = DEFAULT_BASE_PX) -> float:
	return base_px + z * CELL_PX


## 画布域地面坐标 (+高度) → 场景域坐标（格）。height 向上，0 = 踩地。
static func to_3d(pos2d: Vector2, height: float = 0.0,
		base_px: float = DEFAULT_BASE_PX) -> Vector3:
	return Vector3(pos2d.x / CELL_PX, height, ground_z(pos2d.y, base_px))


## 画布域 → 视觉域（2D 直绘件落位）：走地图协议 remap_fx_pos。map 无该方法
## （2D 图/单测桩）时原样返回 = 2D 恒等。
static func to_visual(map: Node2D, pos2d: Vector2) -> Vector2:
	return (map.remap_fx_pos(pos2d) as Vector2) if map.has_method("remap_fx_pos") else pos2d


## 场景域 → 屏幕坐标（布局自检/调试；相机须为 HD-2D 正交相机）
static func to_screen(cam: Camera3D, pos3d: Vector3) -> Vector2:
	if cam == null:
		return Vector2.ZERO
	return cam.unproject_position(pos3d)


## 建筑卡面宽：cards.json 的 units[0]（记账 px）→ 画布域 px
static func card_width_px(card_units: float) -> float:
	return card_units * CELL_PX / CARD_CELL_PX


## 世界 px → 格（置物坐标统一口径）
static func px_to_cells(px: float) -> float:
	return px / CELL_PX
