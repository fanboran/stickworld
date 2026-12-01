class_name CharacterActionSpec
extends RefCounted
## 动作规格：行为层与时间线之间的唯一数据契约。
##
## 事件时刻、时长与循环属性一律从 Animation 资源读取，不另抄一份常量。
## 这样命中帧保持原值，但事件改由固定步时钟发出，不再靠扫描
## AnimationTree 当前播放位置猜测「是否越过 Hit」。
##
## .tres 是产物，不是真相源；本类只做只读投影，不写回资源。

const LAYER_FULL := "full"
const LAYER_LOWER := "lower"
const LAYER_UPPER := "upper"

var id: String = ""
var length: float = 1.0
var loop: bool = false
## [{t: float, name: String, string: String}]，按 t 升序、已去重
var events: Array[Dictionary] = []
var hit_time: float = -1.0
var layer: String = LAYER_FULL
## 步幅（rig px）。仅 locomotion 动作使用；0 表示不参与步态积分。
var stride_length: float = 0.0
var foot_lock: bool = false
## 可打断窗 [起, 止]（秒），空窗 = Vector2.ZERO
var cancel_window: Vector2 = Vector2.ZERO
var station_tags: PackedStringArray = PackedStringArray()


static func from_animation(p_id: String, anim: Animation) -> CharacterActionSpec:
	var spec := CharacterActionSpec.new()
	spec.id = p_id
	if anim == null:
		return spec
	spec.length = maxf(anim.length, 0.0001)
	# Animation.LOOP_NONE=0 / LOOP_LINEAR=1 / LOOP_PINGPONG=2
	spec.loop = anim.loop_mode != Animation.LOOP_NONE
	var raw: Array = anim.get_meta("anim_events", [])
	var seen := {}
	for e in raw:
		if not e is Dictionary:
			continue
		var t: float = float(e.get("time", 0.0))
		var n: String = str(e.get("name", ""))
		var key := "%.5f|%s" % [t, n]
		if seen.has(key):
			continue
		seen[key] = true
		spec.events.append({
			"t": clampf(t, 0.0, spec.length),
			"name": n,
			"string": str(e.get("string", "")),
		})
	spec.events.sort_custom(func(a, b): return a["t"] < b["t"])
	spec.hit_time = float(anim.get_meta("hit_time", -1.0))
	var tags: Array = anim.get_meta("station_tags", [])
	for tag in tags:
		spec.station_tags.append(str(tag))
	return spec


func is_locomotion() -> bool:
	return stride_length > 0.0 and foot_lock


func event_absolute_times(cycle: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in events:
		out.append({
			"t": float(cycle) * length + float(e["t"]),
			"name": e["name"],
			"string": e["string"],
			"cycle": cycle,
		})
	return out


func has_hit_at(t: float) -> bool:
	if hit_time < 0.0:
		return false
	return absf(t - hit_time) < 0.0002
