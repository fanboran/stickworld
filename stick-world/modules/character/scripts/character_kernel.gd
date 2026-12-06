extends RefCounted
## 固定步角色内核 —— 全局唯一的动作时钟与姿态写入者。
##
## 旧链的五个写入者（AnimationTree / procedural_overlay / batch flush /
## HD-2D 镜像 / crowd hook）在这里全部消失：
##   · 行为层只写 SoA intent
##   · 本内核按固定步推进 phase，查离线姿态表，写唯一的 `pose` 缓冲
##   · 三种渲染后端只读 `pose`，绝不反向决定状态或伤害
##
## 步频匹配：locomotion 动作的 phase 速率 = 实际速度 / 名义速度，
## 脚的动画位移与世界位移同步，消除脚底打滑。

const FIXED_DT := 1.0 / 60.0
const MIN_RATE := 0.6
const MAX_RATE := 2.2
const WALK_REF := 160.0
const RUN_REF := 320.0

var table = null
var soa = null
## 唯一姿态输出：count * channels 个 float，渲染后端只读。
var pose := PackedFloat32Array()
## 可选：LOD0 移动单位的运动学钩子 (单位索引, 动作 id, dt)。kernel 先采样
## 该单位的表帧，钩子若接管则用「表上半身 + 步态下肢」整份覆盖 pose
## （CharacterV2Layer 注入）。未注入 = 纯表驱动。
var locomotion_hook: Callable = Callable()
## 本次 step 内跨越的事件（命中/脚步/声音），行为层消费，不由播放位置反推。
var events_fired: Array[Dictionary] = []
var elapsed: float = 0.0
var ticks: int = 0
var solved_units: int = 0
var _acc: float = 0.0
## 动作元数据按 id 缓存：避免每 tick 每单位做字符串判断/事件数组遍历。
var _loco := PackedByteArray()
var _ref_speed := PackedFloat32Array()
var _has_events := PackedByteArray()


func setup(pose_table, state) -> bool:
	table = pose_table
	soa = state
	if table == null or soa == null:
		return false
	_cache_actions()
	_ensure_pose()
	return true


func _cache_actions() -> void:
	_loco.resize(table.action_count())
	_ref_speed.resize(table.action_count())
	_has_events.resize(table.action_count())
	for id in int(table.action_count()):
		var n: String = str(table.action_name(id))
		var loc: bool = n.begins_with("walk") or n.begins_with("run") \
				or n == "v2_walk"
		_loco[id] = 1 if loc else 0
		_ref_speed[id] = RUN_REF if n.begins_with("run") else WALK_REF
		_has_events[id] = 1 if not (table.events_of(id) as Array).is_empty() else 0


func _ensure_pose() -> void:
	var need: int = int(soa.count) * int(table.channels)
	if pose.size() != need:
		pose.resize(need)
		pose.fill(0.0)


## 主入口：可变帧率输入，固定步求值；渲染帧只读 pose。
func step(dt: float) -> void:
	events_fired.clear()
	solved_units = 0
	_acc += clampf(dt, 0.0, 0.25)
	var guard: int = 0
	while _acc >= FIXED_DT and guard < 8:
		_fixed_tick(FIXED_DT)
		_acc -= FIXED_DT
		guard += 1


func _fixed_tick(dt: float) -> void:
	_ensure_pose()
	elapsed += dt
	ticks += 1
	for i in int(soa.count):
		var id: int = int(soa.action_id[i])
		if id < 0 or id >= int(table.action_count()):
			continue
		var length: float = float(table.length_of(id))
		var loop: bool = bool(table.is_loop(id))
		var rate: float = _phase_rate(id, float(soa.speed[i]))
		var prev: float = float(soa.phase[i])
		var next: float = prev + dt * rate
		# 事件：跨过绝对时刻即发一次，循环回绕也算一次。
		if _has_events[id] == 1:
			_emit_events(i, id, prev, next, length, loop)
		if next >= length:
			if loop:
				next = fposmod(next, length)
			else:
				next = length
				var back: int = int(soa.base_action[i])
				if back >= 0 and back != id:
					soa.action_id[i] = back
					soa.phase[i] = 0.0
					continue
		soa.phase[i] = next
		# 远景（LOD2）20Hz 求值、渲染帧复用上次姿态：立项「远景只更新
		# 相位索引、不逐单位逐帧求值」。相位与事件仍每固定步推进，不丢命中。
		var level: int = int(soa.lod[i])
		if level < 2 or ticks % 3 == 0:
			table.sample(id, next, pose, i * int(table.channels))
			if level == 0 and _loco[id] == 1 and locomotion_hook.is_valid():
				locomotion_hook.call(i, id, dt)
			solved_units += 1


func _emit_events(i: int, id: int, prev: float, next: float,
		length: float, loop: bool) -> void:
	for e in table.events_of(id):
		var d: Dictionary = e as Dictionary
		var at: float = float(d.get("time", 0.0))
		if at > length:
			continue
		var hit: bool = (prev < at and next >= at)
		if not hit and loop and next > length:
			hit = (prev < at or at <= fposmod(next, length))
		if hit:
			events_fired.append({
				"unit": i,
				"action": str(table.action_name(id)),
				"name": str(d.get("name", "")),
				"string": str(d.get("string", "")),
				"time": at,
				"tick": ticks,
			})


## 名义速度：与审查台步态采样同一口径（walk 160 / run 320 px/s）。
func _phase_rate(id: int, v: float) -> float:
	if _loco[id] == 0:
		return 1.0
	return clampf(absf(v) / _ref_speed[id], MIN_RATE, MAX_RATE)


## 供单测/审查台确定性推进：跳过累加器，直接跑一个固定步。
func tick_once() -> void:
	_fixed_tick(FIXED_DT)


## 读取某单位某关节的世界坐标（渲染/测试共用，不产生第二份姿态）。
func joint(i: int, name: String) -> Vector2:
	var k: int = int(table.joints.find(name))
	if k < 0 or i < 0 or i >= int(soa.count):
		return Vector2.ZERO
	var off: int = i * int(table.channels) + k * 2
	if off + 1 >= pose.size():
		return Vector2.ZERO
	return Vector2(pose[off], pose[off + 1])
