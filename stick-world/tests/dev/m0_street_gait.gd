extends RefCounted
## 灰盒角色用碰撞后的实际速度驱动现有 SDF 动画。纵深移动保留水平朝向。

var walking := false
var running := false
var cadence := 1.0
var _turn_time := 0.0


func advance(motion: Vector3, left: bool, delta: float) -> bool:
	var speed := Vector2(motion.x, motion.z).length()
	walking = speed > (0.09 if walking else 0.24)
	running = speed > (2.25 if running else 2.65)
	# 一个步态周期有两步。按原姿态的步幅和频率换算米/秒。
	var base := 4.0 * 0.54 * 2.55 if running else 4.0 * 0.33 * 1.75
	var rate := clampf(speed / base, 0.24, 1.4) if walking else 1.0
	cadence = move_toward(cadence, rate, delta * 5.0)
	if absf(motion.x) > maxf(0.18, speed * 0.28) and (motion.x < 0.0) != left:
		_turn_time += delta
		if _turn_time >= 0.06:
			left = not left
			_turn_time = 0.0
	else:
		_turn_time = 0.0
	return left


func animation() -> String:
	return "run" if running else ("walk" if walking else "idle")


static func check() -> bool:
	var gait := new()
	var dt := 1.0 / 30.0
	var left := gait.advance(Vector3.RIGHT * 0.3, false, dt)
	if gait.animation() != "walk":
		return false
	gait.advance(Vector3.RIGHT * 0.15, left, dt)
	if not gait.walking:
		return false
	gait.advance(Vector3.ZERO, left, dt)
	if gait.animation() != "idle":
		return false
	for i in 12:
		left = gait.advance(Vector3(-0.19, 0.0, 1.5), left, dt)
	if left or gait.cadence >= 0.8:
		return false
	left = gait.advance(Vector3.LEFT * 3.2, left, dt)
	if left or gait.animation() != "run":
		return false
	return gait.advance(Vector3.LEFT * 3.2, left, dt)
