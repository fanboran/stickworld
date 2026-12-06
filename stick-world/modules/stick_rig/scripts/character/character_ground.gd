class_name CharacterGround
extends RefCounted
## 地面子域（CharacterGait 的子域助手）：采样器注入与落点扫描。
##
## 职责边界：采样器只回答「地面在哪」，腿怎么迈由步态控制器决定。
## 采样器由导航 / 地形层注入，输入世界 x，输出脚底世界 y（y 向下为正，台阶向上
## = y 变小），或 {height, normal}（带坡面法线）。未注入时按 y = 0 的平地。

const Skeleton := preload("res://modules/stick_rig/scripts/character/character_skeleton.gd")

var host = null   # CharacterGait 回引（取朝向）
var _fn: Callable = Callable()


func set_sampler(fn: Callable) -> void:
	_fn = fn


static func as_height(v: Variant) -> float:
	if v is Dictionary:
		return float((v as Dictionary).get("height", 0.0))
	return float(v)


func height(x: float) -> float:
	if _fn.is_valid():
		return as_height(_fn.call(x))
	return 0.0


## 采样点处采样器给出的坡面法线（y 向下，水平地面 = (0,-1)）。
## 采样器只给高度时返回 ZERO。
func normal(x: float) -> Vector2:
	if _fn.is_valid():
		var v: Variant = _fn.call(x)
		if v is Dictionary:
			var n: Vector2 = (v as Dictionary).get("normal", Vector2.UP)
			if n.length() > 0.001:
				return n.normalized()
	return Vector2.ZERO


## 落点扫描：脚掌范围内取支撑面。脚尖位置比踝高一截 = 落点骑在台阶棱上，整只脚
## 上前一级踏面（不踩空、不磕脚尖）；脚跟悬空则回撤半个脚掌。
## 返回 {x, y, pitch}，pitch = 踏面切向对应的脚掌俯仰（正 = 脚尖一侧更低）。
func landing_spot(x: float) -> Dictionary:
	var foot: float = Skeleton.FOOT_LEN
	var dir: float = host.facing
	var y := height(x)
	var y_toe := height(x + foot * dir)
	if y_toe < y - 1.5:
		x += foot * dir
		y = height(x)
		y_toe = height(x + foot * dir)
	elif y_toe > y + 1.5:
		x -= foot * 0.5 * dir
		y = height(x)
		y_toe = height(x + foot * dir)
	var pitch := atan2(y_toe - y, foot)
	var n := normal(x)
	if n != Vector2.ZERO:
		var tangent := Vector2(-n.y, n.x)
		if tangent.x * dir < 0.0:
			tangent = -tangent
		pitch = atan2(tangent.y, tangent.x * dir)
	return {"x": x, "y": y, "pitch": pitch}
