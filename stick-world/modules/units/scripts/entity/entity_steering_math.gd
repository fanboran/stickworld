extends RefCounted
## entity_steering_math.gd —— entity_motion 的转向几何纯函数子域（行数棘轮
## 口径拆出）。
##
## 无状态 static 库：让路横向绕行 / 椭圆归一距离——实体引用、实例 id、
## 力度常量全部由调用方传参，本文件零依赖。语义注释随码迁移自 entity_motion。

## 椭圆分离归一距离（1.0=椭圆边界，<1 过近）：横向/纵深双轴口径——
## 与旧圆形 (1-dist/r) 权重语义同构。
static func sep_ellipse_d(offset: Vector2, rx: float, ry: float) -> float:
	var ex: float = offset.x / rx
	var ey: float = offset.y / ry
	return sqrt(ex * ex + ey * ey)


## 由挡路累计（强度 mag / 左右偏向 side）解出横向绕行分量（9k）。
## 不变式红线（formation_spacing.gd"分离力对抗槽位"教训）：本分量只在
## "有移动意图 + 挡路者是友军 + 友军在意图方向锥面内"时产生（调用方保证）；
## 方向取意图向的垂直向——与目标方向点乘恒 0，不减速不顶牛；权重随
## "距离 × 前向点积"衰减，友军偏到身侧即消失，到位后意图归零整体消失；
## 静止列阵单位无意图不进本路径，队形不会被推散。
## 绕行侧按挡路权重投票（挡路者多在垂直向哪侧就往反侧绕）；对称僵局
## （side≈0）按实例奇偶固定拆半——一半向左一半向右自然分流。
static func ally_yield_lateral(dir_n: Vector2, side: float, mag: float,
		instance_id: int, lateral_force: float) -> Vector2:
	var s: float = signf(side)
	if s == 0.0:
		s = 1.0 if instance_id % 2 == 0 else -1.0
	var perp := Vector2(-dir_n.y, dir_n.x)  # cross(dir,to)>0 的挡路者在此侧，往反侧绕
	if s > 0.0:
		perp = -perp
	return perp * (minf(mag, 1.0) * lateral_force)
