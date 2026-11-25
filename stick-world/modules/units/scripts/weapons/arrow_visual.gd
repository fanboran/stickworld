extends RefCounted
## 箭矢视觉域与目标定位子域 —— 从 arrow_projectile.gd 拆出的 HD-2D 视觉链
## （RefCounted 持宿主回引；宿主保弹道/命中状态，视觉偏移与身体定位归本类）。
##
## 职责：
## - wrap_root / apply_offset：绘制子节点收进 VisualRoot，逐帧按图协议
##   （FxLibrary.remap_pos → remap_fx_pos）把弹道地面线压进视觉域——箭的物理
##   位置在画布域（Area2D 判定/命中距离都在画布域算），直接照画会落在
##   billboard 部队下方的草地上。**只压地面分量、弹道高度按原值保留**
##   （身体纵向不压缩，MapBase 视觉域协议铁律 2）。2D 图 remap 恒等 → 偏移恒 0。
## - ground_line_y / ground_progress：弹道地面线（画布域 y）与飞行进度——
##   插身态跟宿主脚线（宿主每移 1px 箭视觉游移 0.56px 的根治，见宿主头注）；
##   飞行态出弓点脚线 → 瞄准点脚线按进度插值。
## - target_body_pos / body_collider / body_pos_from：目标身体（碰撞体）世界
##   位置（Collider 引用宿主缓存；缺省回落 root + 典型偏移）。

## 出弓点脚线（画布域 y，0 = 未捕获）：视觉域偏移的地面分量起点。
## 宿主 _ready 时节点尚未定位，故在首帧 apply_offset 里惰性捕获。
var launch_ground_y: float = 0.0
## 视觉根（绘制子节点容器；碰撞形状留在宿主 Area2D 根上，判定不动）
var visual_root: Node2D = null
## 插身地面线基线差（画布域 y）：命中瞬间的弹道地面线 − 宿主脚线。插身态的
## 地面线 = 宿主当前脚线 + 该差——插身瞬间与飞行线连续（零跳变）。
var stuck_line_offset: float = 0.0

## 宿主箭矢（Node；弹道/插身状态留在宿主，经回引只读）
var _arrow: Node = null


func _init(arrow: Node) -> void:
	_arrow = arrow


## 绘制子节点收进 VisualRoot（碰撞形状/CollisionPolygon 留在宿主根上）
func wrap_root() -> void:
	visual_root = Node2D.new()
	visual_root.name = "VisualRoot"
	for ch in _arrow.get_children():
		if ch is CollisionShape2D or ch is CollisionPolygon2D:
			continue   # 碰撞形状必须是 Area2D 直接子级，留在根上
		_arrow.remove_child(ch)
		visual_root.add_child(ch)
	_arrow.add_child(visual_root)


## 逐帧视觉域偏移（宿主 _physics_tick 首行调用）
func apply_offset() -> void:
	if visual_root == null:
		return
	# 出弓点脚线（首帧位置 = 出弓位）：_ready 时节点还没定位，不能在 _ready 取
	if launch_ground_y == 0.0:
		launch_ground_y = _arrow.global_position.y + 70.0
	var ground := Vector2(_arrow.global_position.x, ground_line_y())
	# 偏移 = 地面线的投影压缩量：箭在视觉域的落点 = 视觉地面线 − 原值弧高
	#（弧高由 pos.y 与地面线的差隐含携带，此处不再单独减一次）
	visual_root.position = (FxLibrary.remap_pos(_arrow.get_tree(), ground) - ground).rotated(-_arrow.rotation)


## 弹道地面线（画布域 y）：
## - 插身态：跟宿主当前脚线（每帧重取宿主位置）；宿主死亡脱离冻结后收口在
##   脱离瞬间的宿主位（宿主 launch_ground_y 被冻结链回写）。
## - 飞行态：出弓点脚线 → 瞄准点脚线按飞行进度插值。
##   出弓点 = 出弓位 + 70 回推脚线（weapon_ranged 的 from = 脚线 − 70）；
##   瞄准点脚线 = 传入的插地线（aim_point + 65）回退 65。
func ground_line_y() -> float:
	if _arrow._stuck:
		var host: Node = _arrow._stuck_host
		if host != null and is_instance_valid(host) and host is Node2D:
			return (host as Node2D).global_position.y + stuck_line_offset
		return launch_ground_y
	if _arrow._solve_time <= 0.0 or _arrow._solve_ground_y <= 0.0:
		return launch_ground_y
	return lerpf(launch_ground_y, _arrow._solve_ground_y - 65.0, ground_progress())


## 飞行进度 [0,1]：按已飞距离 / 解算总程（抛物线模式下速度幅值近似恒定）
func ground_progress() -> float:
	if _arrow._solve_time <= 0.0:
		return 0.0
	var total: float = _arrow._vel.length() * _arrow._solve_time
	if total <= 1.0:
		return 0.0
	return clampf(_arrow._traveled / total, 0.0, 1.0)


## 目标身体（碰撞体）世界位置：Collider 节点优先，缺省回落 root + 典型偏移。
## Collider 引用宿主 setup 时缓存（箭雨每物理帧数百次查询免路径解析），
## 缓存失效（未缓存/已释放）时回落实时查找并重新缓存。
func target_body_pos(target: Node) -> Vector2:
	var col: Node2D = _arrow._target_collider
	if (col == null or not is_instance_valid(col)) and target != null:
		col = body_collider(target)
		_arrow._target_collider = col
	return body_pos_from(col, target)


## 目标 Collider 节点查找
func body_collider(target: Node) -> Node2D:
	if target == null:
		return null
	return target.get_node_or_null("Collider") as Node2D


## 身体位置空间换算（命中/近失两路共用）：碰撞体存在取其全局位，
## 否则 root + 典型偏移
func body_pos_from(col: Node2D, target: Node) -> Vector2:
	if col != null:
		return col.global_position
	return (target as Node2D).global_position + Vector2(8.5, 130)
