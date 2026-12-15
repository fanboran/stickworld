extends Node3D
## proc_stick_host.gd —— 程序化 3D 火柴人角色视觉宿主。
##
## - 每实体零 2D 节点、零 SubViewport，仅持有纯算术 proc_stick_pose + proc_stick_writer；
## - 晚优先级 _process(1100) 将 20 关节写入全局 proc_stick_buckets 单 MultiMesh 桶；
## - 完整承接 hd2d_map_base._sync_character_render 全部 feed API、渲染帧插值与 LOD 节流。

const Pose := preload("res://modules/hd2d/scripts/char_stage/proc_stick_pose.gd")
const Writer := preload("res://modules/hd2d/scripts/char_stage/proc_stick_writer.gd")
const Extras := preload("res://modules/hd2d/scripts/char_stage/proc_stick_extras.gd")
const StickProf := preload("res://core/services/stick_prof.gd")

## 体型锚（原版 268.90 rig px × S = 3.9915 世界单位 = 1.72m）
const RIG_SCALE := 0.35625
const PX := 1.0 / 24.0
const S := RIG_SCALE * PX
const M2W := (268.90 * S) / 1.72
## billboard 髋高口径锚（rig px）：与 `hd2d_map_base.BILLBOARD_HIP_H_PX` 同步。
const HIP_ANCHOR_RIG_PX := 141.0
const _POS_WRITE_THRESH := 0.34

var last_fed_xz := Vector2.ZERO
var _buckets: Node = null
var _pure_sim := false
var _tilt_deg := 26.0
var _pose = Pose.new()
var _writer = Writer.new()
var _extras = Extras.new()
var _slot_base := -1
var _phase_seed := 0.0

var _anim := "idle"
var _anim_seq := -2
var _anim_speed := 1.0
var _aim_pitch := 0.0
var _stance_walk := ""
var _stance_idle := ""
var _flip := false
var _depth := 1.0
var _pos := Vector3.ZERO
var _master_alpha := 1.0
var _tint := Color(1, 1, 1)
var _hidden := false
var _bar_state: Dictionary = {}
var _weapon_type_cached := -1
var _shield_on := false

## 渲染帧插值（30Hz 物理 -> 渲染帧平滑）
var _pos_prev := Vector3.ZERO
var _pos_cur := Vector3.ZERO
var _pos_pf := -1
var _pos_valid := false
var _moved_this_tick := false

## LOD 频率帽 + 变化门控
var _min_write_ms := 0.0
var _last_write_msec := 0
var _accum_dt := 0.0
var _force_dirty := true
var _vis_pos := Vector3(1e9, 1e9, 1e9)
var _hz_lod_sent := -1.0


func _ready() -> void:
	process_priority = 1100


func build(_world: Node, buckets: Node, anim: String, tilt_deg: float) -> void:
	_buckets = buckets
	_tilt_deg = tilt_deg
	_anim = anim if not anim.is_empty() else "idle"
	_pure_sim = DisplayServer.get_name() == "headless"
	_phase_seed = float(get_instance_id() % 997) * 0.037
	if not _pure_sim:
		_extras.build_shadow(self)


func _exit_tree() -> void:
	_release_slot()
	_extras.release_bar(_buckets, get_instance_id())


# ─────────────────────────── feed API（hd2d_map_base 逐帧驱动） ───────────────────────────

func set_world_pos(x: float, z: float, flip: bool, depth: float = 1.0,
		ground_lift: float = 0.0) -> void:
	_flip = flip
	_depth = depth
	last_fed_xz = Vector2(x, z)
	_pos = _interp_render_pos(Vector3(x, ground_lift, z))
	_extras.sync_shadow(_pos, ground_lift, depth)
	_extras.layout_work_bar(_pos, _tilt_deg, _depth)


func set_anim(anim: String, seq: int = -1, swap: String = "") -> void:
	var eff := swap if not swap.is_empty() else anim
	if eff == "walk" and not _stance_walk.is_empty():
		eff = _stance_walk
	elif eff == "idle" and not _stance_idle.is_empty():
		eff = _stance_idle
	if eff == _anim and seq == _anim_seq:
		return
	var seq_bumped := seq != _anim_seq
	_anim = eff
	_anim_seq = seq
	if seq_bumped:
		_pose.restart_action()
		_force_dirty = true


func set_anim_speed(scale: float) -> void:
	_anim_speed = maxf(scale, 0.05)


func set_aim_pitch(rad: float) -> void:
	_aim_pitch = rad


func set_master_alpha(a: float) -> void:
	if not is_equal_approx(a, _master_alpha):
		_master_alpha = a
		_force_dirty = true


func set_weapon_type(wt: int) -> void:
	if _pure_sim or _weapon_type_cached == wt:
		return
	_weapon_type_cached = wt
	_force_dirty = true
	_extras.set_weapon_type(wt)


func set_shield_visible(on: bool) -> void:
	if _pure_sim or on == _shield_on:
		return
	_shield_on = on
	_force_dirty = true
	_extras.set_shield_visible(on)


func set_equip_skin(_spec: Dictionary) -> void:
	pass


func set_stance_anims(walk_anim: String, idle_anim: String) -> void:
	_stance_walk = walk_anim
	_stance_idle = idle_anim


func apply_health_state(s: Dictionary) -> void:
	_bar_state = s


func set_light(tint: Color, _add: Color) -> void:
	if tint != _tint:
		_tint = tint
		_force_dirty = true
	_extras.sync_light(tint)


func set_chars_visible(v: bool) -> void:
	_hidden = not v
	if _extras.shadow != null:
		_extras.shadow.visible = v
	if _hidden:
		_release_slot()
		_extras.release_bar(_buckets, get_instance_id())
	else:
		_force_dirty = true


func set_perf_tier(_tier: int, anim_hz: float) -> void:
	if _pure_sim or anim_hz <= 0.0 or is_equal_approx(anim_hz, _hz_lod_sent):
		return
	_hz_lod_sent = anim_hz
	_min_write_ms = 0.0 if anim_hz >= 60.0 else 1000.0 / anim_hz
	_last_write_msec = 0


func set_work_progress(ratio: float) -> void:
	if not _pure_sim:
		_extras.set_work_progress(self, ratio, _pos, _tilt_deg, _depth)


func set_bracket_visible(v: bool) -> void:
	if not _pure_sim:
		_extras.set_bracket_visible(self, v, _pos, _depth)


# ─────────────────────────── 每帧解算与 MultiMesh 槽位直写 ───────────────────────────

func _process(delta: float) -> void:
	if _pure_sim or _buckets == null or not is_instance_valid(_buckets):
		return
	if _hidden:
		_extras.release_bar(_buckets, get_instance_id())
		return
	_extras.feed_bar(_buckets, get_instance_id(), _bar_state,
			_pos, _tilt_deg, _depth, _master_alpha, _tint, _flip)
	if not _ensure_slot():
		return
	_accum_dt += delta
	var forced := _force_dirty
	_force_dirty = false
	var now_ms := Time.get_ticks_msec()
	var m2w := M2W * _depth
	if not forced and _min_write_ms > 0.0 \
			and now_ms - _last_write_msec < int(_min_write_ms) \
			and _pos.distance_to(_vis_pos) < _POS_WRITE_THRESH:
		_extras.write_weapons(_buckets, _pose.pose, _pos, _tilt_deg, m2w, S, _depth, _flip, _tint, _master_alpha)
		return
	var _pt := StickProf.t0()
	_last_write_msec = now_ms
	_vis_pos = _pos
	var step_dt := _accum_dt
	_accum_dt = 0.0
	_pose.step(step_dt, _anim, _anim_speed, _aim_pitch, _phase_seed)
	var outline_w := float(_buckets.get("outline_eff")) * S * _depth
	_writer.write_character(_buckets.body, _slot_base, _pose.pose, _pose.is_front_clerk,
			_pos, _tilt_deg, m2w, _flip, outline_w, _tint, _master_alpha)
	_extras.write_weapons(_buckets, _pose.pose, _pos, _tilt_deg, m2w, S, _depth, _flip, _tint, _master_alpha)
	StickProf.t1("rig宿主", _pt)


func _ensure_slot() -> bool:
	if _slot_base >= 0:
		return true
	var b: Node = _buckets.get("body")
	if b == null:
		return false
	_slot_base = b.slot_block(Writer.ROW_COUNT)
	return _slot_base >= 0


func _release_slot() -> void:
	if _slot_base >= 0 and _buckets != null and is_instance_valid(_buckets):
		var b: Node = _buckets.get("body")
		if b != null:
			b.slot_release(_slot_base)
	_slot_base = -1
	_force_dirty = true


func _interp_render_pos(target: Vector3) -> Vector3:
	if not _pos_valid:
		_pos_prev = target
		_pos_cur = target
		_pos_pf = Engine.get_physics_frames()
		_pos_valid = true
		_moved_this_tick = false
		return target
	var pf := Engine.get_physics_frames()
	if pf != _pos_pf:
		_pos_prev = _pos_cur
		_pos_pf = pf
		_moved_this_tick = false
	if target != _pos_cur:
		if _moved_this_tick:
			_pos_prev = target
			_moved_this_tick = false
		else:
			_moved_this_tick = true
		_pos_cur = target
	return _pos_prev.lerp(_pos_cur, Engine.get_physics_interpolation_fraction())
