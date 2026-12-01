class_name CharacterInertialization
extends RefCounted
## 惯性化过渡（Inertialization）—— 取代「同时求值两个动画再 crossfade」。
##
## 出处：David Bollo, "Inertialization: High-Performance Animation
## Transitions", GDC 2018（Gears of War）。公开参考实现：
##   - HogeTatu/UE4Sample_AnimInertialBlend（MIT）
##   - orangeduck/Motion-Matching（MIT，Learned Motion Matching 示例）
## 五次多项式系数口径与上述实现一致；本项目改写成纯数值、可单测的多通道版本。
##
## 为什么比 crossfade 好：
##   · 每帧只求值**新动作** + 一组衰减 offset，不必同时求值旧动作 →
##     过渡成本与动画库大小无关，对几百单位合批更友好；
##   · 从「上一帧姿态」和「上一帧速度」出发，速度连续，不会出现
##     crossfade 把两只脚的步幅平均后横向拖脚；
##   · 带 overshoot 保护（t1min = -5*x0/v0），不会甩过头。

const MIN_DT := 0.00001

## key -> {A,B,C,D,E,F,t1,t}
var _channels: Dictionary = {}
var duration: float = 0.0


func is_active() -> bool:
	return not _channels.is_empty()


func clear() -> void:
	_channels.clear()


## current  : 切换瞬间正在显示的各通道值
## previous : 上一拍的值（用于求初速度）
## target   : 新动作在第一拍的值
## dt       : 固定步时长
## duration : 偏移衰减到 0 的时间
func begin(current: Dictionary, previous: Dictionary, target: Dictionary,
		dt: float, p_duration: float = 0.25) -> void:
	_channels.clear()
	duration = maxf(p_duration, MIN_DT)
	var step := maxf(dt, MIN_DT)
	for k in target:
		var cur: float = float(current.get(k, 0.0))
		var prev: float = float(previous.get(k, 0.0))
		var dst: float = float(target[k])
		var x0 := cur - dst
		var v0 := (cur - prev) / step
		var t1 := duration
		# overshoot 保护：偏移正在远离 0 时不允许按原时长衰减
		if v0 != 0.0:
			var t1min := -5.0 * x0 / v0
			if t1min > 0.0:
				t1 = minf(t1, t1min)
		t1 = maxf(t1, MIN_DT)
		var t2 := t1 * t1
		var t3 := t2 * t1
		var t4 := t3 * t1
		var t5 := t4 * t1
		var a0: float = maxf(0.0, (-8.0 * v0 * t1 - 20.0 * x0) / t2)
		_channels[k] = {
			"A": -(a0 * t2 + 6.0 * v0 * t1 + 12.0 * x0) / (2.0 * t5),
			"B": (3.0 * a0 * t2 + 16.0 * v0 * t1 + 30.0 * x0) / (2.0 * t4),
			"C": -(3.0 * a0 * t2 + 12.0 * v0 * t1 + 20.0 * x0) / (2.0 * t3),
			"D": a0 * 0.5,
			"E": v0,
			"F": x0,
			"t1": t1,
			"t": 0.0,
		}


static func _offset_at(c: Dictionary, t: float) -> float:
	var t1: float = float(c["t1"])
	if t >= t1:
		return 0.0
	return float(c["A"]) * pow(t, 5) + float(c["B"]) * pow(t, 4) \
			+ float(c["C"]) * pow(t, 3) + float(c["D"]) * t * t \
			+ float(c["E"]) * t + float(c["F"])


## 推进并返回本拍各通道的加性 offset；衰减完毕后通道自动移除。
func advance(dt: float) -> Dictionary:
	var out: Dictionary = {}
	var done: Array = []
	for k in _channels:
		var c: Dictionary = _channels[k]
		c["t"] = float(c["t"]) + maxf(dt, 0.0)
		_channels[k] = c
		var t: float = float(c["t"])
		if t >= float(c["t1"]):
			done.append(k)
		else:
			out[k] = _offset_at(c, t)
	for k in done:
		_channels.erase(k)
	return out


static func sample_offset(c: Dictionary, t: float) -> float:
	return _offset_at(c, t)


## 把 offset 叠加到新动作姿态上（唯一写入点）。
static func apply(pose: Dictionary, offsets: Dictionary) -> Dictionary:
	var out := pose.duplicate()
	for k in offsets:
		out[k] = float(out.get(k, 0.0)) + float(offsets[k])
	return out
