class_name CameraRig
extends Camera2D
## 相机系统 —— 水平卷轴 + 自由镜头 + 缩放 + 震屏。
##
## 详见 docs/技术/架构/场景与战斗/场景与战斗架构.md §2.4。
## - 垂直显示范围限定：视野下边界固定在草坪下边界（ground_bottom），缩放时不变
##   （例外：居中模式可开 follow_target_y 纵向贴住跟随目标，RTS 观战类用）
## - 水平 1/4 区域跟随：角色进入屏幕两侧 1/4 才触发跟随
## - 手动控制：左键拖动 / 边缘滚动 / 滚轮缩放 / 小地图跳转
## - 缩放：1.0~2.0，水平以鼠标为锚点，垂直以地面线为基准（视野下边界不变）
## - 居中模式：强制角色到屏幕中心

# ─────────────────────────────── 常量 ────────────────────────────────
## 设计基准垂直像素（世界坐标恒定，= 1080P 垂直分辨率）
## 1080P 为默认设计分辨率，其他分辨率按此换算（base_zoom = vp_h / 1080）
const DESIGN_HEIGHT: float = 1080.0
## 用户缩放下限（0.45 = 半屏地平线构图档：战场行走带 93 格装进半屏地面
## 需要 uz ≤ 22.5/(sin26°×93.1) ≈ 0.464，1080p base_zoom=1 下旧下限 0.6667
## 够不到——2026-10-05 创始人"地面降到 1/2 屏幕"改约配套放宽）
const ZOOM_MIN: float = 0.45
## 用户缩放上限（最大迫近，2.6667=旧 2.0 档特写）
const ZOOM_MAX: float = 2.6667
## 缩放步长
const ZOOM_STEP: float = 0.075
## 边缘滚动死区（屏幕宽度比例）
const EDGE_DEAD_ZONE: float = 0.05
## 边缘滚动速度（世界坐标 px/s；设置面板 control/edge_scroll_speed 1~10 档可调，5 档 = 300）
var edge_scroll_speed: float = 300.0
## 滚轮缩放步长倍率（control/zoom_speed 1~10 档，5 档 = 1.0）
var zoom_speed_mult: float = 1.0
## 跟随平滑系数（值越大越跟手）
const FOLLOW_SMOOTHING: float = 8.0
## 居中模式平滑系数
const CENTER_SMOOTHING: float = 10.0
## 弹回过渡平滑系数（冷却结束后慢速缓动，约为 FOLLOW_SMOOTHING 的 1/3）
const RETURN_SMOOTHING: float = 2.5
## 弹回过渡持续时间（秒，超过后切回正常跟随）
const RETURN_TRANSITION_TIME: float = 1.5
## 手动控制冷却时间（拖动/缩放结束后等待 N 秒无操作才弹回跟随）
const MANUAL_COOLDOWN_TIME: float = 5.0

# ─────────────────────────────── 配置 ────────────────────────────────
## 地面线 Y（世界坐标）
var ground_y: float = 300.0
## 地面占屏幕高度比例（默认 0.4 = 2/5）
var ground_ratio: float = 0.4
## 地图水平边界
var map_left: float = 0.0
var map_right: float = 8192.0
## 是否已配置（未配置时不执行跟随逻辑）
var _configured: bool = false

# ─────────────────────────────── 跟随状态 ────────────────────────────────
## 跟随目标
var follow_target: Node2D = null
## 居中模式（强制角色到中心；可拖动，但禁用边缘滚动，松手即弹回）
var centered_mode: bool = false
## 居中模式 Y 跟随（默认关：常规居中镜头保持"视野下边界锚 ground_bottom"契约，
## 纵深不随目标走；RTS 观战类（战斗演练场）开此后镜头中心纵向贴住目标，
## 混战线南漂时大军不再沉出屏幕下沿。Y 限制在 [ground_y, ground_bottom] 带内）
var follow_target_y: bool = false
## 垂直锁定 y（NAN = 未锁）：一屏战场口径——战场=视野，竖直取景恒钉死
## （地面/地平线零漂移）；锁定后 follow_target_y/底锚计算全部让位
var _vertical_lock_y: float = NAN
## 手动控制激活中（拖动/边缘/小地图跳转）
var _manual_active: bool = false
## 手动控制冷却剩余时间（拖动/缩放结束后递减，归零时退出 manual）
var _manual_cooldown: float = 0.0
## 弹回过渡中（冷却结束后慢速缓动到跟随位置）
var _returning: bool = false
## 弹回过渡已用时间
var _return_elapsed: float = 0.0
## 边缘滚动方向（-1 左 / 0 无 / 1 右）
var _edge_scroll_dir: int = 0
## 边缘滚动总开关（建造放置期间关闭，避免拖动边界时世界跟着滚）
var _edge_scroll_enabled: bool = true
## 用户偏好：边缘滚动总开关（设置面板 control/edge_scroll）
var _user_edge_scroll_enabled: bool = true
## 用户偏好：中键拖拽平移开关（设置面板 control/middle_drag）
var _middle_drag_enabled: bool = true
## 拖动状态
var _dragging: bool = false
## 中键滚动状态（红警风格：方向滚动，非拖动）
var _middle_scrolling: bool = false
## 中键滚动锚点（屏幕坐标，鼠标偏离此点决定滚动方向和速度）
var _middle_anchor: Vector2 = Vector2.ZERO
## 拖动起始鼠标位置（屏幕坐标）
var _drag_start_mouse: Vector2 = Vector2.ZERO
## 拖动起始相机位置（世界坐标）
var _drag_start_cam: Vector2 = Vector2.ZERO

# ─────────────────────────────── 缩放状态 ────────────────────────────────
## 基础缩放（适配分辨率，= viewport_height / DESIGN_HEIGHT，使世界垂直范围恒定）
var base_zoom: float = 1.0
## 用户缩放（滚轮/滑块可调）。默认 1.0 = HD-2D 构图契约基准档（2026-09-16 换轨
## 24px/格 后归一）：1 格 = 24 世界单位 = 24 设计像素，前后景分界线压屏幕下
## **1/4 线**的构图与旧 0.75 档逐像素一致（旧档已折入世界常量）。
var user_zoom: float = 1.0:
	set(v):
		user_zoom = clampf(v, ZOOM_MIN, ZOOM_MAX)
		_apply_zoom()
## 有效缩放（= base_zoom * user_zoom，Camera2D 实际 zoom）
var effective_zoom: float = 1.0

# ─────────────────────────────── 震屏状态 ────────────────────────────────
var _shake_intensity: float = 0.0
var _shake_time: float = 0.0
var _shake_decay: float = 5.0


# ─────────────────────────────── 生命周期 ────────────────────────────────

func _ready() -> void:
	# Camera2D 默认即激活
	make_current()
	_recompute_base_zoom()
	_apply_zoom()
	EventBus.camera_shake_requested.connect(shake)
	# 设置面板持久化项（control/*，应用后实时 setter 生效，启动时读存量）
	if ConfigManager:
		if ConfigManager.has_key("control/edge_scroll"):
			_user_edge_scroll_enabled = bool(ConfigManager.get_value("control/edge_scroll"))
		if ConfigManager.has_key("control/edge_scroll_speed"):
			edge_scroll_speed = 400.0 * float(ConfigManager.get_value("control/edge_scroll_speed")) / 5.0
		if ConfigManager.has_key("control/zoom_speed"):
			zoom_speed_mult = float(ConfigManager.get_value("control/zoom_speed")) / 5.0
		if ConfigManager.has_key("control/middle_drag"):
			_middle_drag_enabled = bool(ConfigManager.get_value("control/middle_drag"))


func _physics_process(delta: float) -> void:
	# 分辨率变化时重算 base_zoom
	var cur_base: float = _compute_base_zoom()
	if absf(cur_base - base_zoom) > 0.001:
		base_zoom = cur_base
		_apply_zoom()
	if not _configured:
		return
	# 震屏衰减
	if _shake_time > 0.0:
		_shake_time -= delta
		_shake_intensity = maxf(0.0, _shake_intensity - _shake_decay * delta)
	# 更新边缘滚动方向
	_update_edge_scroll()
	# 更新手动控制（拖动 + 边缘）
	_update_manual_control(delta)
	# 中键滚动（红警风格：鼠标偏离锚点方向 = 相机移动方向）
	# 暂停时掐灭存量状态（按住中键开 ESC 的情况），防继续平移
	if _middle_scrolling and TimeManager and TimeManager.is_paused():
		_middle_scrolling = false
	if _middle_scrolling:
		var mouse_pos: Vector2 = get_viewport().get_mouse_position()
		var mouse_delta: Vector2 = mouse_pos - _middle_anchor
		var dist: float = mouse_delta.length()
		var dead_zone: float = 8.0
		if dist > dead_zone:
			var speed: float = (dist - dead_zone) * 4.0
			var dir_x: float = mouse_delta.x / dist
			global_position.x = _clamp_camera_x(global_position.x + dir_x * speed * delta)
	# 手动控制冷却递减（拖动/缩放结束后等 N 秒无操作才弹回跟随）
	if _manual_active and not _dragging and not _middle_scrolling and _edge_scroll_dir == 0 and _manual_cooldown > 0.0:
		_manual_cooldown -= delta
		if _manual_cooldown <= 0.0:
			_manual_cooldown = 0.0
			_manual_active = false
			# 进入弹回过渡（慢速缓动），而非硬切到跟随
			_returning = true
			_return_elapsed = 0.0
	# 更新位置（在 _physics_process 中执行，与 StickmanEntity._physics_process 同步，避免渲染重影）
	_update_position(delta)


func _unhandled_input(event: InputEvent) -> void:
	# 暂停（模态打开）时禁止相机输入：滚轮缩放/左键拖动/中键平移一律不响应，
	# 防止鼠标在模态面板上时事件穿透到世界（UI 遮罩只挡下层派发，不拦 _unhandled_input）
	if TimeManager and TimeManager.is_paused():
		return
	# 拖动开始/结束（键判定走 InputBindings 动作表）
	if event is InputEventMouseButton:
		if event.is_action_pressed("world/drag"):
			_dragging = true
			_manual_active = true
			_manual_cooldown = 0.0
			_returning = false
			_drag_start_mouse = event.position
			_drag_start_cam = global_position
		elif event.is_action_released("world/drag"):
			if _dragging:
				_dragging = false
				if centered_mode:
					# 居中模式：松手立即进入弹回过渡（平滑缓动，非硬切）
					_manual_active = false
					_manual_cooldown = 0.0
					_returning = true
					_return_elapsed = 0.0
				elif _edge_scroll_dir != 0:
					# 边缘滚动持续中：保持 manual，不计时
					_manual_cooldown = 0.0
				else:
					# 自由镜头模式：启动 5 秒冷却，期间无操作才弹回
					_manual_cooldown = MANUAL_COOLDOWN_TIME
		# 中键滚动（红警风格：鼠标偏离锚点方向 = 相机移动方向；control/middle_drag 关闭时不响应）
		elif event.is_action_pressed("world/pan") and _middle_drag_enabled:
			_middle_scrolling = true
			_middle_anchor = event.position
			_manual_active = true
			_manual_cooldown = 0.0
			_returning = false
		elif event.is_action_released("world/pan"):
			# 松开不受开关限制（开关中途关闭也要能收住拖拽态）
			if _middle_scrolling:
				_middle_scrolling = false
				if centered_mode:
					_manual_active = false
					_manual_cooldown = 0.0
					_returning = true
					_return_elapsed = 0.0
				elif _edge_scroll_dir != 0:
					_manual_cooldown = 0.0
				else:
					_manual_cooldown = MANUAL_COOLDOWN_TIME
		# 滚轮缩放（09 文档 §二创始人定稿：接管态滚轮默认=切武器让位，
		# Shift+滚轮才是缩放；非接管滚轮=缩放。与 ShortcutGate 滚轮拦截双保险）
		elif event.is_action_pressed("world/zoom_in"):
			if not _user_control_wheel_weapon_mode(event):
				_zoom_at_mouse(ZOOM_STEP * zoom_speed_mult)
		elif event.is_action_pressed("world/zoom_out"):
			if not _user_control_wheel_weapon_mode(event):
				_zoom_at_mouse(-ZOOM_STEP * zoom_speed_mult)


# ─────────────────────────────── 位置更新 ────────────────────────────────

## 接管态滚轮是否已让位武器切换（滚轮非 Shift 时相机不吃事件）
func _user_control_wheel_weapon_mode(event: InputEventMouseButton) -> bool:
	var d: Node = PlayerControlAPI.get_input_dispatcher()
	if d == null or not d.has_method("get_mode"):
		return false
	return d.get_mode() == PlayerControlAPI.Mode.USER_CONTROL and not event.shift_pressed

## 相机 X 边界约束：视野边缘不超出地图范围（不是中心点 clamp）
func _clamp_camera_x(x: float) -> float:
	var half_vp_w: float = get_viewport_rect().size.x / (2.0 * effective_zoom)
	var cam_x_min: float = map_left + half_vp_w
	var cam_x_max: float = map_right - half_vp_w
	if cam_x_min > cam_x_max:
		# 地图比视野窄，居中显示
		return (map_left + map_right) * 0.5
	return clampf(x, cam_x_min, cam_x_max)


func _update_position(delta: float) -> void:
	# 垂直锁定（一屏战场）：恒钉死，任何其他竖直逻辑让位
	if not is_nan(_vertical_lock_y):
		global_position.y = _vertical_lock_y
		_apply_x_only(delta)
		return
	# 垂直位置：默认视野下边界固定在 ground_bottom（缩放时以草坪下边界为锚点）；
	# 居中模式开 follow_target_y 时改为纵向贴住跟随目标
	var target_y: float = _compute_camera_y()
	if centered_mode and follow_target_y and follow_target != null and is_instance_valid(follow_target):
		var band_y: float = lerpf(global_position.y, follow_target.global_position.y,
				CENTER_SMOOTHING * delta)
		target_y = clampf(band_y, ground_y, ground_y + DESIGN_HEIGHT * ground_ratio)
	# 水平位置
	var target_x: float = global_position.x

	if _manual_active:
		# 手动控制期间，水平位置由拖动/边缘滚动驱动，不自动跟随
		if _edge_scroll_dir != 0 and not _dragging:
			target_x = global_position.x + _edge_scroll_dir * edge_scroll_speed * delta
		# 拖动时位置在 _update_manual_control 里直接设置
		target_x = _clamp_camera_x(target_x)
	elif _returning:
		# 弹回过渡：慢速缓动到跟随目标位置（非硬切，避免"Duang"一下）
		var return_target_x: float = _compute_return_target_x()
		target_x = lerp(global_position.x, return_target_x, RETURN_SMOOTHING * delta)
		target_x = _clamp_camera_x(target_x)
		_return_elapsed += delta
		if _return_elapsed >= RETURN_TRANSITION_TIME:
			_returning = false
	elif centered_mode and follow_target != null and is_instance_valid(follow_target):
		# 居中模式：强制角色到屏幕中心
		target_x = follow_target.global_position.x
		target_x = lerp(global_position.x, target_x, CENTER_SMOOTHING * delta)
		target_x = _clamp_camera_x(target_x)
	elif follow_target != null and is_instance_valid(follow_target):
		# 1/4 区域跟随
		target_x = _compute_follow_x(delta)

	global_position.x = target_x
	global_position.y = target_y
	# 震屏偏移
	if _shake_time > 0.0:
		var shake_offset := Vector2(
			randf_range(-_shake_intensity, _shake_intensity),
			randf_range(-_shake_intensity, _shake_intensity)
		)
		global_position += shake_offset


## 仅水平定位（竖直锁定态的 x 通道：手动/弹回/居中跟随/1-4 跟随全保留）
func _apply_x_only(delta: float) -> void:
	var target_x: float = global_position.x
	if _manual_active:
		if _edge_scroll_dir != 0 and not _dragging:
			target_x = global_position.x + _edge_scroll_dir * edge_scroll_speed * delta
		target_x = _clamp_camera_x(target_x)
	elif _returning:
		var return_target_x: float = _compute_return_target_x()
		target_x = lerp(global_position.x, return_target_x, RETURN_SMOOTHING * delta)
		target_x = _clamp_camera_x(target_x)
		_return_elapsed += delta
		if _return_elapsed >= RETURN_TRANSITION_TIME:
			_returning = false
	elif centered_mode and follow_target != null and is_instance_valid(follow_target):
		target_x = follow_target.global_position.x
		target_x = lerp(global_position.x, target_x, CENTER_SMOOTHING * delta)
		target_x = _clamp_camera_x(target_x)
	elif follow_target != null and is_instance_valid(follow_target):
		target_x = _compute_follow_x(delta)
	global_position.x = target_x
	if _shake_time > 0.0:
		global_position += Vector2(
			randf_range(-_shake_intensity, _shake_intensity),
			randf_range(-_shake_intensity, _shake_intensity)
		)


func _compute_camera_y() -> float:
	# 视野下边界（屏幕底部）固定在草坪下边界 ground_bottom，缩放时不变
	# 屏幕底部 = camera_y + vp_h / (2 * effective_zoom) = ground_bottom
	# => camera_y = ground_bottom - vp_h / (2 * effective_zoom)
	# 其中 ground_bottom = ground_y + DESIGN_HEIGHT * ground_ratio（草坪下边界）
	var vp_h: float = get_viewport_rect().size.y
	var ground_bottom: float = ground_y + DESIGN_HEIGHT * ground_ratio
	return ground_bottom - vp_h / (2.0 * effective_zoom)


## 计算跟随目标 X（不经过 lerp，直接算"相机应该在哪"）
## 中间 1/2 不跟随（目标=当前位置）；两侧各 1/4 触发跟随（目标=让角色回到触发线）
func _compute_follow_target_x() -> float:
	if follow_target == null or not is_instance_valid(follow_target):
		return global_position.x
	var target_world_x: float = follow_target.global_position.x
	var cam_x: float = global_position.x
	var vp_w: float = get_viewport_rect().size.x
	var screen_x_ratio: float = (target_world_x - cam_x) / vp_w * effective_zoom + 0.5
	# 中间 1/2 范围 [1/4, 3/4] -> 不跟随；两侧各 1/4 触发跟随
	var left_trigger: float = 1.0 / 4.0
	var right_trigger: float = 3.0 / 4.0
	if screen_x_ratio < left_trigger:
		# 角色在左 1/4，相机目标 = 让角色回到 left_trigger
		return target_world_x - (left_trigger - 0.5) * vp_w / effective_zoom
	elif screen_x_ratio > right_trigger:
		# 角色在右 1/4，相机目标 = 让角色回到 right_trigger
		return target_world_x - (right_trigger - 0.5) * vp_w / effective_zoom
	else:
		# 中间 1/2，不跟随，目标 = 当前位置
		return cam_x


## 计算弹回过渡的目标 X（根据当前模式）
func _compute_return_target_x() -> float:
	if centered_mode and follow_target != null and is_instance_valid(follow_target):
		# 居中模式：目标 = 角色在屏幕中心
		return follow_target.global_position.x
	else:
		# 自由镜头模式：目标 = 1/4 跟随逻辑的目标位置
		return _compute_follow_target_x()


## 瞬时对准跟随目标（进入游戏/读档/跨图时调用）：
## 1/4 区域跟随机制下玩家只在触发线（1/4/3/4）被拉回，进入时若相机初始 X 与玩家 X 不一致，
## 玩家会停在 1/4 或 3/4 处而非屏幕中心。此方法把相机立即对准玩家（水平居中，clamp 内）。
## 运镜专用：直接设用户缩放（不经滚轮步进；开场推镜用）
func set_user_zoom_raw(v: float) -> void:
	user_zoom = v


func snap_to_follow_target() -> void:
	if follow_target != null and is_instance_valid(follow_target):
		global_position.x = _clamp_camera_x(follow_target.global_position.x)
		if centered_mode and follow_target_y:
			global_position.y = clampf(follow_target.global_position.y,
					ground_y, ground_y + DESIGN_HEIGHT * ground_ratio)
		else:
			global_position.y = _compute_camera_y()


func _compute_follow_x(delta: float) -> float:
	var target_x := _compute_follow_target_x()
	return _clamp_camera_x(lerp(global_position.x, target_x, FOLLOW_SMOOTHING * delta))


# ─────────────────────────────── 手动控制 ────────────────────────────────

func _update_edge_scroll() -> void:
	# 暂停（模态打开）时冻结：边缘滚动读视口鼠标位置、不经输入派发，
	# _unhandled_input 的暂停拦截管不到它（ESC 界面鼠标蹭边屏幕平移的根因）
	if TimeManager and TimeManager.is_paused():
		if _edge_scroll_dir != 0:
			_edge_scroll_dir = 0
		return
	# 总开关：建造放置期间关闭，防止拖动边界时相机边缘滚动干扰；
	# 用户偏好开关（设置面板 control/edge_scroll）与总开关取交集
	if not _edge_scroll_enabled or not _user_edge_scroll_enabled:
		if _edge_scroll_dir != 0:
			_edge_scroll_dir = 0
		return
	# 居中模式：禁用边缘滚动（仅允许拖动/小地图跳转，松手即弹回）
	if centered_mode:
		if _edge_scroll_dir != 0:
			_edge_scroll_dir = 0
		return
	if _dragging or _middle_scrolling:
		_edge_scroll_dir = 0
		return
	var vp_size: Vector2 = get_viewport_rect().size
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	# 鼠标不在窗口内时不触发边缘滚动（headless 测试环境鼠标位置无效）
	if mouse_pos.x < 0 or mouse_pos.x > vp_size.x or mouse_pos.y < 0 or mouse_pos.y > vp_size.y:
		if _edge_scroll_dir != 0:
			_edge_scroll_dir = 0
			# 鼠标移出窗口：停止边缘滚动，但启动冷却（非居中模式），不瞬间弹回
			if not centered_mode:
				_manual_cooldown = MANUAL_COOLDOWN_TIME
		return
	if mouse_pos.x < vp_size.x * EDGE_DEAD_ZONE:
		_edge_scroll_dir = -1
		_manual_active = true
		_manual_cooldown = 0.0
		_returning = false
	elif mouse_pos.x > vp_size.x * (1.0 - EDGE_DEAD_ZONE):
		_edge_scroll_dir = 1
		_manual_active = true
		_manual_cooldown = 0.0
		_returning = false
	else:
		if _edge_scroll_dir != 0:
			_edge_scroll_dir = 0
			# 边缘滚动刚退出，启动 5 秒冷却
			_manual_cooldown = MANUAL_COOLDOWN_TIME


## 设置边缘滚动总开关（建造放置期间传入 false）
func set_edge_scroll_enabled(enabled: bool) -> void:
	_edge_scroll_enabled = enabled
	if not enabled:
		_edge_scroll_dir = 0


## 用户偏好：边缘滚动开关（设置面板 control/edge_scroll）
func set_user_edge_scroll(enabled: bool) -> void:
	_user_edge_scroll_enabled = enabled
	if not enabled:
		_edge_scroll_dir = 0


## 用户偏好：边缘滚动速度 1~10 档（5 档 = 默认 400px/s）
func set_edge_scroll_speed(level: float) -> void:
	edge_scroll_speed = 400.0 * clampf(level, 1.0, 10.0) / 5.0


## 用户偏好：滚轮缩放速度 1~10 档（5 档 = 默认步长 0.1）
func set_zoom_speed(level: float) -> void:
	zoom_speed_mult = clampf(level, 1.0, 10.0) / 5.0


## 用户偏好：中键拖拽平移开关（设置面板 control/middle_drag）
func set_middle_drag_enabled(enabled: bool) -> void:
	_middle_drag_enabled = enabled


func _update_manual_control(_delta: float) -> void:
	if _dragging:
		# 拖动：鼠标移动量转换为相机世界移动量
		var mouse_delta: Vector2 = get_viewport().get_mouse_position() - _drag_start_mouse
		var world_delta: Vector2 = mouse_delta / effective_zoom
		var new_x: float = _drag_start_cam.x - world_delta.x
		global_position.x = _clamp_camera_x(new_x)


# ─────────────────────────────── 缩放 ────────────────────────────────

## 计算基础缩放（适配分辨率，使世界垂直可见范围 = DESIGN_HEIGHT）
func _compute_base_zoom() -> float:
	var vp_h: float = get_viewport_rect().size.y
	if vp_h <= 0.0:
		return 1.0
	return vp_h / DESIGN_HEIGHT


func _recompute_base_zoom() -> void:
	base_zoom = _compute_base_zoom()


func _apply_zoom() -> void:
	effective_zoom = base_zoom * user_zoom
	zoom = Vector2(effective_zoom, effective_zoom)
	_push_spatial_max_distance()


## 把"半屏"的听觉半径推给 AudioManager（音效空间化的衰减半径）。
##
## 为什么必须随缩放走：`AudioStreamPlayer2D` 的监听点是**屏幕中心**（实测），
## 超出 max_distance 即完全静音。而本机可视半屏随缩放 4 倍变化
## （ZOOM_MIN 0.5 → 半宽 1920px，ZOOM_MAX 2.0 → 480px）：写死一个值，要么拉到
## 最远时把**看得见的**单位静音，要么贴近时屏外噪音不肯消失。
## 取"半对角线 × 1.05"：可见范围全在衰减曲线内，屏外自然变轻/消失。
func _push_spatial_max_distance() -> void:
	if AudioManager == null or not AudioManager.has_method("set_spatial_max_distance"):
		return
	var half: Vector2 = get_viewport_rect().size * 0.5 / maxf(effective_zoom, 0.01)
	AudioManager.set_spatial_max_distance(half.length() * 1.05)


func _zoom_at_mouse(step: float) -> void:
	var old_user: float = user_zoom
	var new_user: float = clampf(user_zoom + step, ZOOM_MIN, ZOOM_MAX)
	if absf(new_user - old_user) < 0.001:
		return
	# 水平方向以鼠标为锚点：鼠标指向的世界 X 保持屏幕位置不变
	# 垂直方向以地面线为基准：缩放后重算 camera_y，使地面线始终在屏幕下方 ground_ratio 处
	var vp_size: Vector2 = get_viewport_rect().size
	var mouse_screen: Vector2 = get_viewport().get_mouse_position()
	var old_eff: float = base_zoom * old_user
	# 鼠标在世界坐标的 X 位置（缩放前）
	var mouse_world_x_before: float = global_position.x + (mouse_screen.x - vp_size.x * 0.5) / old_eff
	# 应用新缩放
	user_zoom = new_user
	# 调整 global_position.x 使鼠标世界 X 保持屏幕位置
	var mouse_world_x_after: float = global_position.x + (mouse_screen.x - vp_size.x * 0.5) / effective_zoom
	global_position.x += mouse_world_x_before - mouse_world_x_after
	# 重新约束 X 边界（视野边缘不超出地图）
	global_position.x = _clamp_camera_x(global_position.x)
	# 垂直方向以地面为基准：重算 camera_y（地面线在屏幕下方 ground_ratio 处，视野下边界不变）
	global_position.y = _compute_camera_y()
	# 缩放算作一次手动操作：重置冷却计时
	# 注：居中模式缩放不立即弹回（玩家可能在居中模式下也想调缩放），但保持居中模式行为
	if not centered_mode:
		if _returning:
			# 弹回过渡中被缩放打断：重新进入手动控制，启动冷却
			_returning = false
			_manual_active = true
			_manual_cooldown = MANUAL_COOLDOWN_TIME
		elif _manual_active and not _dragging and _edge_scroll_dir == 0:
			_manual_cooldown = MANUAL_COOLDOWN_TIME


# ─────────────────────────────── 公共 API（§2.4.7）────────────────────────────────

## 设置跟随目标
func set_follow_target(node: Node2D) -> void:
	follow_target = node


func clear_follow_target() -> void:
	follow_target = null


## 设置地面线 Y（地图加载时调用）
func set_ground_y(y: float) -> void:
	ground_y = y
	_recompute_vertical()


## 设置地面占比
func set_ground_ratio(ratio: float) -> void:
	ground_ratio = ratio
	_recompute_vertical()


## 设置地图水平边界
func set_map_bounds(left: float, right: float) -> void:
	map_left = left
	map_right = right
	_configured = true


## 设置用户缩放（1.0~2.0，玩家可调看特写；分辨率适配由 base_zoom 自动处理）
func set_user_zoom(level: float) -> void:
	user_zoom = level


func get_user_zoom() -> float:
	return user_zoom


## 获取有效缩放（= base_zoom * user_zoom，Camera2D 实际 zoom）
func get_effective_zoom() -> float:
	return effective_zoom


## 获取基础缩放（= viewport_height / DESIGN_HEIGHT，分辨率适配）
func get_base_zoom() -> float:
	return base_zoom


func shake(intensity: float) -> void:
	_shake_intensity = intensity
	_shake_time = 0.3


func is_shaking() -> bool:
	return _shake_time > 0.0


## 居中跟随开关
## 开启居中模式：保持当前镜头位置，但禁用边缘滚动，后续拖动/跳转松手立即弹回
## 关闭居中模式：恢复自由镜头（边缘滚动可用，拖动/缩放后 5 秒弹回）
func set_centered_mode(p_enabled: bool) -> void:
	centered_mode = p_enabled
	if p_enabled:
		# 切到居中模式：清除边缘滚动，但保持当前镜头（不立即弹回，等下次松手）
		_edge_scroll_dir = 0


## 居中模式纵向跟随开关（默认关，RTS 观战类镜头开；语义见 follow_target_y 注）
func set_follow_target_y(p_enabled: bool) -> void:
	follow_target_y = p_enabled


func is_centered_mode() -> bool:
	return centered_mode


# ─────────────────────────────── 中键滚动查询（供 UI 显示图标）──────────────────────────────────

func is_middle_scrolling() -> bool:
	return _middle_scrolling


func get_middle_anchor() -> Vector2:
	return _middle_anchor


## 垂直锁定（一屏战场口径）：y = 世界坐标 2D 相机中心。锁定后竖直取景恒定
## （地面零漂移），x 逻辑照常；clear 解锁回既有竖直逻辑
func set_vertical_lock(y: float) -> void:
	_vertical_lock_y = y


func clear_vertical_lock() -> void:
	_vertical_lock_y = NAN


## RTS 式跳转：相机跳到指定 X 位置，暂停自动跟随
## 居中模式：立即进入弹回过渡（平滑缓动）
## 自由镜头模式：启动 5 秒冷却
func jump_to_x(world_x: float) -> void:
	global_position.x = _clamp_camera_x(world_x)
	_manual_active = true
	if centered_mode:
		# 居中模式：立即进入弹回过渡
		_manual_cooldown = 0.0
		_manual_active = false
		_returning = true
		_return_elapsed = 0.0
	else:
		_manual_cooldown = MANUAL_COOLDOWN_TIME


## 获取当前视野世界矩形（供小地图用）
func get_viewport_rect_world() -> Rect2:
	var vp_size: Vector2 = get_viewport_rect().size / effective_zoom
	var pos: Vector2 = global_position - vp_size * 0.5
	return Rect2(pos, vp_size)


## 重算垂直位置（ground_y/ground_ratio 变化时）
func _recompute_vertical() -> void:
	global_position.y = _compute_camera_y()
