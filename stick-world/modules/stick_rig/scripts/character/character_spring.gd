class_name CharacterSpring
extends RefCounted
## 加性层的两个基本件：临界阻尼跟随（SmoothDamp）与角度弹簧链。
##
## 临界阻尼跟随采用 SmoothDamp 口径（Game Programming Gems 4「Critically Damped
## Spring-Easing」；Unity Mathfx / Geometric Tools 同式）：带初速度、不过冲、
## 时间常数可控。用于手部 IK 目标的滞后与头部注视——手臂「追」目标，
## 急停 / 反向时自然带出跟随与甩动，而不是位置瞬移。
##
## 角度弹簧链是 Dynamic Bone / Godot SpringBoneSimulator3D 的同类算法（刚度 +
## 阻尼 + 沿链传播），这里以「各段绝对角」为状态，专用于 2D 侧视的躯干链：
## 冲击先到躯干与髋，头与四肢因继承父段滞后而弹性跟随。

const MIN_DT := 0.00001


## 二维临界阻尼跟随。state = {p: Vector2, v: Vector2}（就地更新），返回新位置。
static func damp2(state: Dictionary, target: Vector2, smooth_time: float,
		dt: float) -> Vector2:
	var w := 2.0 / maxf(smooth_time, MIN_DT)
	var x := w * maxf(dt, 0.0)
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var p: Vector2 = state["p"]
	var v: Vector2 = state["v"]
	var change := p - target
	var temp := (v + w * change) * dt
	v = (v - w * temp) * e
	p = target + (change + temp) * e
	state["p"] = p
	state["v"] = v
	return p


## 标量版（角度用）。
static func damp(state: Dictionary, target: float, smooth_time: float, dt: float) -> float:
	var w := 2.0 / maxf(smooth_time, MIN_DT)
	var x := w * maxf(dt, 0.0)
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var p: float = state["p"]
	var v: float = state["v"]
	var change := p - target
	var temp := (v + w * change) * dt
	v = (v - w * temp) * e
	p = target + (change + temp) * e
	state["p"] = p
	state["v"] = v
	return p


## 新建跟随状态。
static func state2(p: Vector2 = Vector2.ZERO) -> Dictionary:
	return {"p": p, "v": Vector2.ZERO}


static func state1(p: float = 0.0) -> Dictionary:
	return {"p": p, "v": 0.0}


## 角度弹簧链：n 段，各段一个绝对角（自竖直方向起算）。
class AngularChain:
	extends RefCounted
	var angle := PackedFloat32Array()
	var vel := PackedFloat32Array()
	## 刚度 / 阻尼（临界阻尼 = 2·√刚度）
	var stiffness := 170.0
	var damping := 16.0
	## 子段继承多少父段滞后：扰动沿链向末梢传播
	var inherit := 0.55

	func _init(n: int = 5) -> void:
		angle.resize(n)
		vel.resize(n)

	func size() -> int:
		return angle.size()

	## 归位到给定角度（长度不符则归零），速度清零；段数不变。
	func reset(values: PackedFloat32Array) -> void:
		if values.size() == angle.size():
			angle = values.duplicate()
		else:
			angle.fill(0.0)
		vel.fill(0.0)

	## 推进一拍：各段追「自身目标角 + 继承的父段滞后」。
	func update(target: PackedFloat32Array, dt: float) -> void:
		var n := angle.size()
		for i in n:
			var goal := target[i]
			if i > 0:
				goal += (angle[i - 1] - target[i - 1]) * inherit
			vel[i] += (stiffness * (goal - angle[i]) - damping * vel[i]) * dt
		for i in n:
			angle[i] += vel[i] * dt

	## 角冲量：末梢段拿得越多（头比腰甩得厉害）。
	func impulse(dv: float) -> void:
		var n := angle.size()
		for i in n:
			vel[i] += dv * (1.0 + 0.3 * float(i) / maxf(float(n - 1), 1.0))

	## 链是否已静止（验收用）。
	func is_settled(eps: float = 0.002) -> bool:
		for i in angle.size():
			if absf(vel[i]) > eps:
				return false
		return true
