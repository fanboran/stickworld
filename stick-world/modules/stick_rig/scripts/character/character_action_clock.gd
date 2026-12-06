class_name CharacterActionClock
extends RefCounted
## 固定步动作时间线：一个角色只有一个动作时钟。
##
## 与渲染帧率、LOD 求值频率完全解耦：渲染层降频只改「谁来读姿态」，
## 不改时钟推进，也不重发或漏发事件。事件按**全局绝对时刻**判定
## (cycle * length + event.t)，循环回绕不会产生边界漏发。
##
## 攻击命中、敲击、足音、放箭等事件由这里发出；行为层订阅事件，
## 不再从 AnimationTree 的播放位置反推命中帧。

const FIXED_DT: float = 1.0 / 60.0
const MAX_CATCHUP_STEPS: int = 8

var spec: CharacterActionSpec = null
## 全局绝对时间（秒），跨循环连续递增
var global_time: float = 0.0
var cycle: int = 0
var finished: bool = false
var interrupted: bool = false
## 最近一次 switch_to 的淡入信息，供姿态求值器做相位匹配混合
var fade_duration: float = 0.0
var fade_elapsed: float = 0.0
var previous_id: String = ""

var _accum: float = 0.0
var _finished_emitted: bool = false
var _step_index: int = 0


func _init(p_spec: CharacterActionSpec = null) -> void:
	spec = p_spec


func start(p_spec: CharacterActionSpec, p_fade: float = 0.0) -> void:
	if spec != null and p_spec != null and spec.id != p_spec.id:
		previous_id = spec.id
	spec = p_spec
	global_time = 0.0
	cycle = 0
	finished = false
	interrupted = false
	_accum = 0.0
	_step_index = 0
	_finished_emitted = false
	fade_duration = maxf(p_fade, 0.0)
	fade_elapsed = 0.0


## 打断当前动作。返回被取消的动作 id；事件轨迹里会带一条 interrupted，
## 便于单测断言「被取消的动作不会再发 Hit / finished」。
func interrupt(p_spec: CharacterActionSpec, p_fade: float = 0.0) -> String:
	var cancelled := spec.id if spec != null else ""
	if spec != null and not finished:
		interrupted = true
	start(p_spec, p_fade)
	previous_id = cancelled
	interrupted = cancelled != ""
	return cancelled


func phase() -> float:
	if spec == null or spec.length <= 0.0:
		return 0.0
	if spec.loop:
		return fposmod(global_time, spec.length) / spec.length
	return clampf(global_time / spec.length, 0.0, 1.0)


func normalized_time() -> float:
	if spec == null:
		return 0.0
	if spec.loop:
		return fposmod(global_time, spec.length)
	return clampf(global_time, 0.0, spec.length)


## 按真实 delta 累积固定步；返回本帧发出的事件（可能是空数组）。
## 每个事件含 name / string / t（绝对时刻）/ cycle / step / kind。
func advance(delta: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if spec == null:
		return out
	_accum += maxf(delta, 0.0)
	var steps := 0
	while _accum >= FIXED_DT and steps < MAX_CATCHUP_STEPS:
		_accum -= FIXED_DT
		steps += 1
		_step(FIXED_DT, out)
	if steps == MAX_CATCHUP_STEPS:
		# 长卡顿不追帧补发历史事件：丢弃积压，保持时间线与墙钟同步，
		# 避免一次掉帧后连发多个 Hit。
		_accum = 0.0
	return out


func _step(dt: float, out: Array[Dictionary]) -> void:
	var prev := global_time
	var now := prev + dt
	fade_elapsed = minf(fade_elapsed + dt, fade_duration)
	if not spec.loop and now >= spec.length:
		now = spec.length
	_emit_between(prev, now, out)
	global_time = now
	cycle = int(floor(now / spec.length))
	_step_index += 1
	if not spec.loop and global_time >= spec.length - 0.000001:
		if not _finished_emitted:
			_finished_emitted = true
			finished = true
			out.append({
				"kind": "finished", "name": "finished", "string": spec.id,
				"t": global_time, "cycle": cycle, "step": _step_index,
			})


func _emit_between(prev: float, now: float, out: Array[Dictionary]) -> void:
	if spec == null or spec.length <= 0.0 or spec.events.is_empty():
		return
	var c0: int = int(floor(prev / spec.length))
	var c1: int = int(floor(now / spec.length))
	for c in range(c0, c1 + 1):
		if not spec.loop and c > 0:
			continue
		for e in spec.event_absolute_times(c):
			var t: float = float(e["t"])
			if t > prev and t <= now:
				out.append({
					"kind": "event", "name": e["name"], "string": e["string"],
					"t": t, "cycle": c, "step": _step_index,
					"hit": e["name"] == "Hit",
				})
