extends Node
## 角色 V2 游戏内接入层 —— 把新运行时挂到真实 HD-2D 主地图。
##
## 数据源：hd2d_map_base.get_entities() 里的真实 StickmanEntity
##   （position / velocity / _current_anim / get_facing）。
## 投影：Hd2dHd2dPlacement.to_3d + Camera3D.unproject_position，与 3D 街景同一坐标契约。
## 输出：CanvasLayer 屏幕空间里**一个** CanvasItem 画全部单位。
##
## 开关为静态显式配置，不写进程级环境变量（旧实现靠 env 改渲染路径、
## 让外观取决于「谁先被创建」，是闪烁根因之一，已退役）。
## 开启时 hd2d_map_base._sync_character_render 整条跳过，旧 billboard 不再驱动。

const PoseTable := preload("res://modules/character/scripts/character_pose_table.gd")
const SoA := preload("res://modules/character/scripts/character_soa.gd")
const Kernel := preload("res://modules/character/scripts/character_kernel.gd")
const BatchRender := preload("res://modules/character/scripts/character_batch_render.gd")
const StickRigAPI := preload("res://modules/stick_rig/api.gd")
const LocomotionSolver := StickRigAPI.POSE_SOLVER_SCRIPT

static var enabled: bool = false


## 静态总开关的写入口：避免外部通过 const GDScript 引用直接给静态变量赋值
## （GDScript 会报 "Cannot assign a new value to a constant"）。
static func set_enabled_global(value: bool) -> void:
	enabled = value


static func is_enabled() -> bool:
	return enabled or OS.get_environment("STICK_CHARACTER_V2") == "1"


var map_node: Node = null
var hd_node: Node = null
var debug_units: int = 0
var debug_anim: String = ""
## 近景移动单位：下半身由步态求值器求，上半身叠姿态表当前帧（按髋重锚）。
## 求值器在 rig 空间独立积分（屏幕位移 ÷ RIG_TO_SCREEN），与投影缩放解耦；
## 站定 / 非移动动作仍由姿态表整份驱动。
var procedural_locomotion: bool = true

var _table = null
var _soa = null
var _kernel = null
var _render: Node2D = null
var _canvas: CanvasLayer = null
var _id_to_unit: Dictionary = {}
var _last_anim: Dictionary = {}
var _base_px: float = 516.0
## unit -> {solver, rig_x, px, base_rig, dir}；随实体生命周期增删
var _loco_units: Dictionary = {}
## 每拍从 kernel.pose 拷出的表帧（复用，避免逐拍分配）
var _frame_scratch := PackedFloat32Array()

## rig px → 屏幕 px。HD-2D 程序化宿主经 proc_stick_host.RIG_SCALE(0.35625) 把
## ~274 rig px 压成街景里的人形；V2 若把 rig px 直接当屏幕 px 画，角色会
## 大约放大 3 倍、挤成一团。与 hd2d/char_stage/proc_stick_host.gd 的 RIG_SCALE
## 同源，改那边需同步此处（tests/unit/test_hd2d_projection.gd 另有口径断言）。
const RIG_TO_SCREEN := 0.35625


func _ready() -> void:
	name = "CharacterV2Layer"
	if not is_enabled():
		set_process(false)
		return
	_table = PoseTable.new()
	if not _table.load_table():
		push_error("[CharV2Layer] 姿态表加载失败: " + _table.load_error)
		set_process(false)
		return
	_soa = SoA.new(2048)
	_kernel = Kernel.new()
	_kernel.setup(_table, _soa)
	if procedural_locomotion:
		_kernel.locomotion_hook = Callable(self, "_solve_locomotion")
	_canvas = CanvasLayer.new()
	_canvas.layer = 60
	add_child(_canvas)
	_render = BatchRender.new()
	_render.kernel = _kernel
	_render.show_ground = false
	_canvas.add_child(_render)
	if map_node != null and "depth_y_min" in map_node:
		_base_px = float(map_node.get("depth_y_min"))
	print("[CharV2Layer] 已启用，动作表 %d 条" % _table.action_count())


func _process(delta: float) -> void:
	if map_node == null or _table == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	_sync_entities(cam)
	_kernel.step(delta)
	_render.queue_redraw()


func _sync_entities(cam: Camera3D) -> void:
	var alive: Dictionary = {}
	var alive_units: Dictionary = {}
	var entities: Array = map_node.call("get_entities") as Array
	for e in entities:
		if not is_instance_valid(e) or e is not Node2D:
			continue
		if e is not StickmanEntity:
			continue
		var body: Node2D = e as Node2D
		var eid: int = e.get_instance_id()
		alive[eid] = true
		var u: int = int(_id_to_unit.get(eid, -1))
		if u < 0:
			u = _soa.spawn(0.0, 0.0, _table.action_id("idle"), 1.0, 0, float(eid % 97), 0.0)
			if u < 0:
				continue
			_id_to_unit[eid] = u
		# 2D 画布地面坐标 → 3D 场景 → 屏幕，沿用主地图同一套投影。
		var pos: Vector2 = body.position
		var z: float = Hd2dPlacement.ground_z(pos.y, _base_px)
		var lift: float = 0.0
		if hd_node != null and hd_node.has_method("get_ground_lift_world"):
			lift = float(hd_node.call("get_ground_lift_world", pos.x / Hd2dPlacement.CELL_PX, z))
		var screen: Vector2 = Hd2dPlacement.to_screen(cam,
				Hd2dPlacement.to_3d(pos, lift, _base_px))
		_soa.world_x[u] = screen.x
		_soa.ground_y[u] = screen.y
		# 统一 rig→屏幕换算；近大远小已由 3D 投影承担，不再叠 2D 画布的
		# depth_scale_at(0.92~1.10)，否则缩放口径混用、线宽与身高不同步。
		_soa.unit_scale[u] = RIG_TO_SCREEN
		_soa.facing[u] = -1.0 if (e.has_method("get_facing") \
				and float(e.call("get_facing")) < 0.0) else 1.0
		var vel: Vector2 = (body as CharacterBody2D).velocity \
				if body is CharacterBody2D else Vector2.ZERO
		_soa.set_motion(u, screen.x, vel.length())
		alive_units[u] = true
		if procedural_locomotion:
			var st: Dictionary = _loco_units.get(u, {})
			if st.is_empty():
				st = {"solver": LocomotionSolver.new(),
						"rig_x": screen.x / RIG_TO_SCREEN, "px": pos}
				_loco_units[u] = st
			st["px"] = pos
			st["base_rig"] = screen.x / RIG_TO_SCREEN
			st["dir"] = signf(vel.x) if absf(vel.x) > 1.0 else float(_soa.facing[u])
		# 只在动作语义变化时切：每帧 set_action 会把 phase 归零、动作永远不动。
		var anim: String = str(e.get("_current_anim"))
		if anim.is_empty() or anim == "<null>":
			anim = "idle"
		if str(_last_anim.get(eid, "")) != anim:
			_last_anim[eid] = anim
			var aid: int = _action_id_for(anim)
			_soa.set_action(u, aid, anim.begins_with("dead"))
			debug_anim = anim
	# 实体被销毁 / 离开：对应求值器一并释放（单位索引只增，字典不能泄漏）
	if _loco_units.size() > alive_units.size():
		for u in _loco_units.keys():
			if not alive_units.has(u):
				_loco_units.erase(u)
	debug_units = _soa.count


## kernel 钩子：LOD0 移动单位的下半身由步态求值器求，上半身取表当前帧。
## 表帧此刻已在 kernel.pose 里（kernel 先采样再调钩子），按髋重锚 + 躯干
## 加性偏移叠回；移动方向 = 行为层朝向，速度符号取实体水平速度。
func _solve_locomotion(i: int, id: int, dt: float) -> void:
	var st: Dictionary = _loco_units.get(i, {})
	if st.is_empty():
		return
	var solver = st["solver"]
	var ch: int = int(_table.channels)
	if _frame_scratch.size() != ch:
		_frame_scratch.resize(ch)
	for k in ch:
		_frame_scratch[k] = _kernel.pose[i * ch + k]
	var action := str(_table.action_name(id))
	solver.set_upper_pose(_frame_scratch, action, 1.0)
	solver.set_facing(float(_soa.facing[i]), false)
	var dir: float = float(st.get("dir", 1.0))
	var rig_x: float = float(st["rig_x"]) 			+ dir * float(_soa.speed[i]) / RIG_TO_SCREEN * dt
	st["rig_x"] = rig_x
	var buf = solver.step(dt, rig_x, _rig_ground_y(st, rig_x), true, action, [])
	buf.write_pose(_kernel.pose, i * ch)
	for e in buf.events:
		var ev: Dictionary = (e as Dictionary).duplicate()
		ev["unit"] = i
		ev["tick"] = _kernel.ticks
		_kernel.events_fired.append(ev)


## 脚底的世界 y（rig 空间，向下为正）：取画面 2D 坐标处的地面抬升。
## lift_px 是 2D 画布域（SV px，zoom=1）的抬升，与旧 billboard 脚底同源；
## 除以 RIG_TO_SCREEN 换成 rig px，取负号对齐「y 向下为正」。
func _rig_ground_y(st: Dictionary, rig_x: float) -> float:
	if hd_node == null or not hd_node.has_method("get_ground_lift_px"):
		return 0.0
	var px: Vector2 = st.get("px", Vector2.ZERO)
	var base_rig: float = float(st.get("base_rig", rig_x))
	var x_px: float = px.x + (rig_x - base_rig) * RIG_TO_SCREEN
	if x_px < -2000.0 or x_px > 60000.0:
		return 0.0
	var lift_px: float = float(hd_node.call("get_ground_lift_px", x_px, px.y))
	return -lift_px / RIG_TO_SCREEN


## 变体名（attack_spear_3 / hit_mid_front_big / walk_bow_hold …）按最长前缀
## 回落到姿态表里已注册的动作；命中时刻仍由该动作的旧契约给出。
func _action_id_for(anim: String) -> int:
	if _table.has_action(anim):
		return _table.action_id(anim)
	var best: String = ""
	for n in _table.action_names:
		if anim.begins_with(str(n)) and str(n).length() > best.length():
			best = str(n)
	if not best.is_empty():
		return _table.action_id(best)
	if "bow" in anim:
		return _table.action_id("attack_bow_hold")
	if "spear" in anim:
		return _table.action_id("attack_spear")
	if "hit" in anim:
		return _table.action_id("hit_front")
	if "dead" in anim:
		return _table.action_id("dead")
	if "block" in anim:
		return _table.action_id("block")
	if "walk" in anim or "run" in anim:
		return _table.action_id("walk")
	if "build" in anim or "work" in anim:
		return _table.action_id("build")
	return _table.action_id("idle")
