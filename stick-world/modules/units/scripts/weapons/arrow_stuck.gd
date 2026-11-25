extends RefCounted
## 箭矢插身子域 —— 从 arrow_projectile.gd 拆出的插钉/冻结管理（RefCounted 持
## 宿主回引；插身状态（_stuck/_stuck_timer/_stuck_host）留在宿主，动线归本类）。
##
## 职责（复刻 SWL doesStickIn / InGroundArrows 两条插钉路径的插身半边）：
## - stick_into：箭钉在受击者身上随其移动；捕获插身瞬间地面线基线差（插身
##   瞬间与飞行线连续，此后随宿主脚线逐帧刷新——与宿主 billboard 视觉锚同源
##   同压缩，游移归零，根治"插身箭在身上乱飞"）。
## - freeze：宿主死亡即脱离回场景根、就地冻结插身瞬间世界位姿——宿主死亡
##   动画（倒地/翻滚/消散抖动）不再带着箭乱甩。
## - host_is_dead：死亡判定（有 is_dead() 按真值；测试桩无此方法永不冻结）。

## 宿主箭矢（Node；插身状态留在宿主）
var _arrow: Node = null


func _init(arrow: Node) -> void:
	_arrow = arrow


## 插在受击者身上：停用碰撞，换父到目标节点（保持世界位姿——箭钉在命中点，
## 跟随单位移动），复用插地淡出计时。目标被释放时箭随场景树一并消失。
## 调用链在物理回调内（_on_body_entered）：碰撞开关与换父必须 call_deferred，
## 否则报 "Removing a CollisionObject node during a physics callback"。
func stick_into(target: Node) -> void:
	# 插身地面线基线差（先于 _stuck 置位取飞行线）：命中瞬间的弹道地面线与
	# 宿主脚线的差——此后地面线 = 宿主当前脚线 + 该差（视觉子域 ground_line_y）
	var host_pos: Vector2 = (target as Node2D).global_position if target is Node2D \
			else _arrow.global_position
	_arrow._vis.stuck_line_offset = _arrow._vis.ground_line_y() - host_pos.y
	_arrow._stuck = true
	_arrow._stuck_timer = 0.0
	_arrow.set_deferred("monitoring", false)
	_stick_into_deferred.call_deferred(target)


func _stick_into_deferred(target: Node) -> void:
	if not is_instance_valid(target):
		_arrow.queue_free()
		return
	var xf: Transform2D = _arrow.global_transform
	var parent: Node = _arrow.get_parent()
	if parent != null:
		parent.remove_child(_arrow)
	target.add_child(_arrow)
	_arrow.global_transform = xf
	_arrow._stuck_host = target


## 宿主死亡冻结（修"落地后乱飞"）：插身箭 reparent 在宿主骨骼下，宿主死亡
## 动画（倒地/翻滚/消散抖动）会带着箭满屏甩——宿主一死立即脱离回场景根，
## 就地冻结插身瞬间的世界位姿，沿用既有淡出计时（_stuck_timer 不重置）。
## SWL 对照：原作箭挂受击者骨骼（UpdateStuckInArrow），尸体被 Remove 时箭
## 一并回收，不存在"钉在乱动尸体上"的观感；本作死亡动画期较长，脱离冻结
## 是等效语义。调用点在宿主 _physics_process（非物理回调），可直接改树。
func freeze() -> void:
	# 冻结线收口：把当前跟随宿主的地面线写回出弓线，再清宿主引用——脱离后
	# 地面线回落到该值，视觉偏移不因脱离宿主跳变
	_arrow._vis.launch_ground_y = _arrow._vis.ground_line_y()
	_arrow._stuck_host = null
	var xf: Transform2D = _arrow.global_transform
	# 先取场景根再拔箭：remove_child 后本节点不在树上，get_tree() 会是 null
	var tree := _arrow.get_tree()
	if tree == null:
		return
	var root: Node = tree.current_scene if tree.current_scene != null else tree.root
	var parent: Node = _arrow.get_parent()
	if parent != null:
		parent.remove_child(_arrow)
	root.add_child(_arrow)
	_arrow.global_transform = xf


## 宿主死亡判定：有 is_dead() 的实体按其真值；测试桩等无此方法的宿主
## 永不触发冻结（保持旧行为，兼容）
func host_is_dead(host: Node) -> bool:
	return host.has_method("is_dead") and bool(host.is_dead())
