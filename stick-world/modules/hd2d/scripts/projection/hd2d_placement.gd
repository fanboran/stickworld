class_name Hd2dPlacement
extends RefCounted
## HD-2D 落位换算（2D 地面坐标 → 3D 场景坐标）的唯一出口。
##
## 与 `Hd2dProjection`（world 侧俯角数学核：画布域↔视觉域压缩）分工：
## - `Hd2dProjection`（`modules/world/scripts/map/hd2d_projection.gd`）：屏幕/画布
##   域的俯角前缩数学（compress_y/expand_y 等），消费方是地图协议；
## - `Hd2dPlacement`（本类）：**世界坐标落位**——2D 世界 (x, y) 加高度换算成 3D
##   场景 (x, y, z)，供 combat/siege 等 L2 消费方使用（不依赖 world 模块）。
##
## 轴（契约：docs/技术/架构/场景与战斗/HD-2D坐标与投影契约.md）：
##   2D (x 右, y 下) → 3D (x 右, y 上, z 近)；+z 朝镜头（屏幕下），−z 远方（屏幕上）。
## 唯一映射：z = (y2d − base_px) / 24；业务侧只给地面坐标与高度，禁止自己推导 z。

## 1 格 = 24 世界 px（HD-2D 场景口径；建筑卡 32px/格是另一套，勿混）
const CELL_PX := 24.0
## 主街行走基线 px（战场/其他地图传各自基线，勿假定全局同一值）
const DEFAULT_BASE_PX := 516.0


## 2D 世界 y → 3D 地面 z（格）
static func ground_z(y2d: float, base_px: float = DEFAULT_BASE_PX) -> float:
	return (y2d - base_px) / CELL_PX


## 2D 地面坐标 (+高度) → 3D 场景坐标（格）。height 向上，0 = 踩地。
static func to_3d(pos2d: Vector2, height: float = 0.0,
		base_px: float = DEFAULT_BASE_PX) -> Vector3:
	return Vector3(pos2d.x / CELL_PX, height, ground_z(pos2d.y, base_px))


## 世界 px → 格（置物坐标统一口径）
static func px_to_cells(px: float) -> float:
	return px / CELL_PX


## 3D 世界坐标 → 屏幕坐标（布局自检/调试；相机须为 HD-2D 正交相机）
static func to_screen(cam: Camera3D, pos3d: Vector3) -> Vector2:
	if cam == null:
		return Vector2.ZERO
	return cam.unproject_position(pos3d)
