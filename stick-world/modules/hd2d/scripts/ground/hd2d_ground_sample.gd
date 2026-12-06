extends RefCounted
## hd2d_ground_sample.gd —— 地面采样纯算法（hd2d_ground 的采样子域）。
##
## 角色脚底 / 2D 画布 / 程序化姿态求值器共用的唯一标高口径：路缘前后
## blend 格内 smoothstep 连续抬升，并给出踏面法线（2D y 向下，水平地面
## 法线 = (0,-1)）。纯函数、不持宿主回引——姿态求值器与单测可直接拿它
## 当地面采样器，不必经 hd2d_world 门面，也不必建 3D 世界。

const FLAT := {"height": 0.0, "normal": Vector2(0.0, -1.0), "kerb": false, "t": 0.0}


## 平地采样（每次新字典，调用方可改写）。
static func flat() -> Dictionary:
	return FLAT.duplicate()


## 旧实现是 `z < front ? PLAT_H : 0` 的阶跃：角色跨路缘的那一帧整个人瞬移
## 0.65 格（≈17px），既穿石坎又会造成可见跳变。现在在路缘前后 blend 内
## 连续抬升，踏面在过渡带内是一个缓坡。
##
## 返回 {height: float(格), normal: Vector2, kerb: bool, t: float}
##   x：采样点世界 x（格）。沿街各处路缘同高，当前不参与；门口落坡等
##      沿 x 变化的踏面接入时在本函数内展开，调用方签名不变
##   plat_h / front / blend：台面高、路缘 z、过渡带宽，均取自 hd2d_world
@warning_ignore("unused_parameter")
static func sample(x: float, z: float, plat_h: float, front: float,
		blend: float) -> Dictionary:
	var t := clampf((front + blend * 0.5 - z) / blend, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	# smoothstep 的导数 6t(1-t)：过渡带中点最陡，两端为 0
	var slope := 0.0
	if t > 0.0 and t < 1.0:
		slope = plat_h * 6.0 * t * (1.0 - t) / blend
	var n := Vector2(-slope, -1.0).normalized() if slope > 0.0 \
			else Vector2(0.0, -1.0)
	return {
		"height": plat_h * eased,
		"normal": n,
		"kerb": t > 0.0 and t < 1.0,
		"t": t,
	}


## 地面世界抬升（格）：台面/台后城内地面比街面高 plat_h。
static func lift_world(x: float, z: float, plat_h: float, front: float,
		blend: float) -> float:
	return float(sample(x, z, plat_h, front, blend)["height"])


## 2D 画布域抬升（px，zoom=1 基准）：世界抬升 × 每格像素 × cosθ——
## 与角色 billboard 脚底抬升同源同值。
static func lift_px(x_px: float, y_px: float, plat_h: float, front: float,
		blend: float, tilt_deg: float, cell_px: float = 24.0) -> float:
	var z: float = Hd2dPlacement.ground_z(y_px)
	return lift_world(x_px / cell_px, z, plat_h, front, blend) * cell_px \
			* cos(deg_to_rad(tilt_deg))
