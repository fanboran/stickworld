class_name Hd2dProjection
extends RefCounted
## HD-2D 坐标/投影唯一换算出口（纯静态，无状态）。
## 契约：`docs/技术/架构/场景与战斗/HD-2D坐标与投影契约.md`
##
## 轴：2D 世界 (x 右, y 下) → 3D 场景 (x 右, y 上, z 近)。
## 唯一映射：z = (y2d − base_px) / 24；+z 朝镜头（屏幕下），−z 远方（屏幕上）。
## 业务侧只给地面坐标与高度，落位/贴地一律走本类——禁止自己推导 z 或混用 px/格。
##
## 注意：base_px 是该地图的行走基线（主街 516；战场用 arena 的 _spawn_y 同源基线），
## 不同地图调 to_3d 时显式传入，不要假定全局同一基线。

## 1 格 = 24 世界 px（HD-2D 场景口径；建筑卡的 32px/格是另一套，勿混）
const CELL_PX := 24.0
## 主街行走基线 px（= WALK_FRONT_PX 反推；战场/其他地图传自定义值）
const DEFAULT_BASE_PX := 516.0
## 相机俯角（契约固定值，业务侧只读）
const TILT_DEG := 26.0


## 2D 世界 y → 3D 地面 z（格）
static func ground_z(y2d: float, base_px: float = DEFAULT_BASE_PX) -> float:
	return (y2d - base_px) / CELL_PX


## 2D 地面坐标 (+高度) → 3D 场景坐标（格）。height 为向上高度，0 = 踩地。
static func to_3d(pos2d: Vector2, height: float = 0.0,
		base_px: float = DEFAULT_BASE_PX) -> Vector3:
	return Vector3(pos2d.x / CELL_PX, height, ground_z(pos2d.y, base_px))


## 世界 px → 格（置物坐标统一口径）
static func px_to_cells(px: float) -> float:
	return px / CELL_PX


## 3D 世界坐标 → 屏幕坐标（调试/布局自检用；相机须为 HD-2D 正交相机）
static func to_screen(cam: Camera3D, pos3d: Vector3) -> Vector2:
	if cam == null:
		return Vector2.ZERO
	return cam.unproject_position(pos3d)


## 地面纵深屏幕压缩率 = sin(俯角)（2D 画布特效重映射用）
static func ground_squash() -> float:
	return sin(deg_to_rad(TILT_DEG))
