extends RefCounted
## 角色 SoA 状态数组 —— 单位不再是场景树节点。
##
## 每单位 9 个标量（立项预算 8 个 + team 染色），全部 Packed*Array 连续内存：
##   action_id / phase / world_x / ground_y / facing / hit_stamp / lod / seed / team
## 外加 speed（步频匹配）与 base_action（单次动作回落目标）。
## 行为层只写 intent（动作 + 位移），不读动画播放位置。

const BASE_FIELDS := 9

var capacity: int = 0
var count: int = 0
var action_id := PackedInt32Array()
var phase := PackedFloat32Array()
var world_x := PackedFloat32Array()
var ground_y := PackedFloat32Array()
var facing := PackedFloat32Array()
var hit_stamp := PackedFloat32Array()
var lod := PackedFloat32Array()
var seed_value := PackedFloat32Array()
var team := PackedFloat32Array()
var speed := PackedFloat32Array()
var base_action := PackedInt32Array()
## HD-2D 纵深缩放（depth_scale_at）：屏幕空间绘制时每单位独立缩放
var unit_scale := PackedFloat32Array()


func _init(cap: int = 1024) -> void:
	capacity = maxi(1, cap)
	action_id.resize(capacity)
	phase.resize(capacity)
	world_x.resize(capacity)
	ground_y.resize(capacity)
	facing.resize(capacity)
	hit_stamp.resize(capacity)
	lod.resize(capacity)
	seed_value.resize(capacity)
	team.resize(capacity)
	speed.resize(capacity)
	base_action.resize(capacity)
	unit_scale.resize(capacity)


## 返回单位索引；-1 = 容量满。
func spawn(x: float, gy: float, act: int, face: float = 1.0,
		level: int = 0, seed_v: float = 0.0, tm: float = 0.0) -> int:
	if count >= capacity:
		return -1
	var i := count
	count += 1
	action_id[i] = act
	base_action[i] = act
	phase[i] = 0.0
	world_x[i] = x
	ground_y[i] = gy
	facing[i] = face
	hit_stamp[i] = -1.0
	lod[i] = float(level)
	seed_value[i] = seed_v
	team[i] = tm
	speed[i] = 0.0
	unit_scale[i] = 1.0
	return i


## 切到新动作。base_action 是**长期基础态**（spawn 时设定），不随 one-shot
## 覆写——否则攻击结束会「回落到自己」并无限重播。
## hold_last=true 用于 dead / 展示台：播完定格终态，显式置 -1。
func set_action(i: int, act: int, hold_last: bool = false) -> void:
	if i < 0 or i >= count:
		return
	action_id[i] = act
	phase[i] = 0.0
	if hold_last:
		base_action[i] = -1
	elif base_action[i] < 0:
		base_action[i] = act


func set_base_action(i: int, act: int) -> void:
	if i >= 0 and i < count:
		base_action[i] = act


func set_motion(i: int, x: float, v: float) -> void:
	if i < 0 or i >= count:
		return
	world_x[i] = x
	speed[i] = v


func set_ground(i: int, gy: float) -> void:
	if i < 0 or i >= count:
		return
	ground_y[i] = gy


func set_lod(i: int, level: int) -> void:
	if i < 0 or i >= count:
		return
	lod[i] = float(level)
