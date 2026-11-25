extends Node
## tests/dev/equip_matrix_shots.gd —— 装备外观矩阵出图工装（装备线验收工位）。
##
## 是什么：独立挂一张 hd2d_world（无 GameRoot、无实体），角色经生产入口
## spawn_character 装配，皮肤走 refit 入口 set_equip_skin（与实体 feed
## hd2d_map_base._sync_character_render 是同一 API）——出图像素与游戏内同源。
##
## 模式（--mode=，默认 all）：
##   probe   换装帧时探针：同一角色在几套外观间来回切，逐次记录换装调用耗时、
##           其后若干帧的最大帧时、关节图集版本增量（>0 = 触发了重烘）。
##   lineup  同一姿势多档并排一张（无/布/皮/锁子/板），带档位标签。
##   matrix  单槽 × 档位特写：每格一张以该槽骨骼为画面中心的裁切图，文件名可
##           排序——拼图交给 tools/dev/contact_sheet.py（--cols 4）。
##   anim    同一套装备下的 站/走/攻击/受击 帧（部件随骨骼的证据）。
##   multi   多角色同场交替换装：逐个角色核对槽块容量 ≥ 部件数、槽块互不重叠
##           （不串到别人身上的簿记证据）+ 换装后合影。
##
## 运行（带显示；headless 渲染不出画面；离屏 + 静音）：
##   <godot> --path stick-world res://tests/dev/equip_matrix_shots.tscn \
##     --audio-driver Dummy --position -3200,-2000 -- --mode=all
## 其他参数（-- 之后）：--rounds=N（probe 轮数）--settle=S（挂载后首次换装前静置秒）
## 产物：res://temp/equip-items/shots/<mode>/（gitignored；每张打印绝对路径）。
##
## 皮肤 spec 在本工装里直接按槽位喂（契约见 stickman_armor.gd 类头）；物品
## def → spec 的数据接线由 tests/unit/test_equip_skin.gd 与集成套件锁死。
##
## 摆位口径：横向走 set_cam_x（与正式宿主同口）+ 角色对称落位；纵向用**纵深行 z**
## （_put_anchor_at_y）。不直接平移相机——hd2d_world 的构图锚在取景时重设相机
## 纵距，手挪的纵向偏移不保（首版实测角色贴底、脚被切）。

## 3D 世界场景经 Hd2dAPI 契约取（不跨模块 preload hd2d 内部路径）
const _HD2D_WORLD_SCENE: PackedScene = preload("res://modules/hd2d/api.gd").WORLD_SCENE
## 骨骼 id（与 stickman_skeleton.BONE_NAME_TO_ID 同值；工装只读骨位，不引内部脚本）
const _B_HEAD := 10
const _B_UPPER_TORSO := 7
const _B_CHEST_MID := 22
const _B_SPINE := 21
const _B_FOOT_INNER := 12

## 探针每次换装后观测的帧数
const PROBE_FRAMES := 12
## 探针两次换装之间的静置秒
const PROBE_GAP_S := 0.8
## 特写缩放（相机缩放钳上限 8；约 2.85 屏 px / rig px）
const ZOOM_CLOSE := 8.0
## 五档并排的缩放（整身约 770px 高）
const ZOOM_LINEUP := 8.0
## 并排角色的世界间距（格；1 格 ≈ 24×zoom 屏 px）：留出持剑宽度不压邻位
const LINEUP_GAP := 1.9
## 并排时髋骨落屏高度（整身约 266 rig px、髋在身长 47% 处；脚下方留给标签）
const LINEUP_HIP_Y := 640.0
## 画面尺寸（验收图固定 1920×1080）
const VIEW := Vector2i(1920, 1080)

## 全身同档的档位名
const _TIER_NAMES := ["无", "布", "皮", "锁子", "板"]
## 七个外观槽
const _SLOTS := ["head", "shoulder", "chest", "hands", "legs", "feet", "back"]

## 矩阵行：序号 / 标签 / 槽 / 骨骼锚点 / 裁切边长(px) / 四档各自的 (档, 形态)
const _MATRIX_ROWS := [
	{"id": "01", "label": "头-头盔", "slot": "head", "bone": _B_HEAD, "crop": 400,
		"cells": [[1, 0], [2, 0], [3, 0], [4, 0]]},
	{"id": "02", "label": "头-兜帽", "slot": "head", "bone": _B_HEAD, "crop": 400,
		"cells": [[1, 1], [2, 1], [3, 1], [4, 1]]},
	{"id": "03", "label": "肩-护肩", "slot": "shoulder", "bone": _B_UPPER_TORSO, "crop": 560,
		"cells": [[1, 0], [2, 0], [3, 0], [4, 0]]},
	{"id": "04", "label": "肩-披风", "slot": "shoulder", "bone": _B_SPINE, "crop": 920,
		"cells": [[1, 1], [2, 1], [3, 1], [4, 1]]},
	{"id": "05", "label": "胸-胸甲", "slot": "chest", "bone": _B_UPPER_TORSO, "crop": 600,
		"cells": [[1, 0], [2, 0], [3, 0], [4, 0]]},
	{"id": "06", "label": "胸-罩袍", "slot": "chest", "bone": _B_SPINE, "crop": 920,
		"cells": [[1, 1], [2, 1], [3, 1], [4, 1]]},
	{"id": "07", "label": "手-护腕", "slot": "hands", "bone": _B_SPINE, "crop": 1000,
		"cells": [[1, 0], [2, 0], [3, 0], [4, 0]]},
	{"id": "08", "label": "腿-腿甲", "slot": "legs", "bone": _B_SPINE, "crop": 800,
		"cells": [[1, 0], [2, 0], [3, 0], [4, 0]]},
	{"id": "09", "label": "脚-靴", "slot": "feet", "bone": _B_FOOT_INNER, "crop": 480,
		"cells": [[1, 0], [2, 0], [3, 0], [4, 0]]},
	{"id": "10", "label": "背-背包箭袋", "slot": "back", "bone": _B_CHEST_MID, "crop": 640,
		"cells": [[1, 0], [2, 0], [3, 1], [4, 0]]},
]

var _hd: Node3D = null
var _cam: Camera3D = null
var _mode := "all"
var _out_dir := ""
var _probe_rounds := 2
var _settle_s := 1.5
var _probe_max_frame_ms := 0.0
var _probe_frames_left := 0
## 挂载时刻（探针时间轴原点）
var _t0_usec := 0
var _hud: CanvasLayer = null


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var s := str(a)
		if s.begins_with("--mode="):
			_mode = s.get_slice("=", 1)
		elif s.begins_with("--rounds="):
			_probe_rounds = maxi(1, int(s.get_slice("=", 1)))
		elif s.begins_with("--settle="):
			_settle_s = maxf(0.2, float(s.get_slice("=", 1)))
	_t0_usec = Time.get_ticks_usec()
	await _ensure_window_px(VIEW)
	_hd = _HD2D_WORLD_SCENE.instantiate()
	_hd.set("battlefield", true)   # 开阔野地：干净背景，特写可判读
	add_child(_hd)
	_hud = CanvasLayer.new()
	add_child(_hud)
	await get_tree().process_frame
	await get_tree().process_frame
	_cam = _hd.get("_cam") as Camera3D
	var modes: Array = ["probe", "lineup", "matrix", "anim", "multi"] if _mode == "all" else [_mode]
	for m: String in modes:
		if not has_method("_run_" + m):
			push_error("[equip_shots] 未知 --mode=%s" % m)
			break
		await call("_run_" + m)
	get_tree().quit(0)


func _process(delta: float) -> void:
	if _probe_frames_left > 0:
		_probe_max_frame_ms = maxf(_probe_max_frame_ms, delta * 1000.0)
		_probe_frames_left -= 1


# ─────────────────────────────── probe ────────────────────────────────

## 换装帧时探针。外观序列覆盖三种可见集：无甲 / 全锁子 / 全皮——若图集指纹依赖
## 规格顺序（顺序又随可见集变），A→B→A 来回切也会每次重烘；指纹只随格位集合
## 变时，首烘之后版本增量恒为 0。
func _run_probe() -> void:
	var ch: Node = _spawn(0.0, 7.0)
	ch.set_anim("idle", 0)
	_hd.set_cam_zoom(2.0)
	await _settle(_settle_s)
	var atlas: Node = _atlas()
	if atlas == null:
		push_error("[equip_shots] 找不到关节图集（char_stage._joint_buckets.joint_atlas）")
		return
	var none := _all_slots(0)
	var mail := _all_slots(3)
	var leather := _all_slots(2)
	var seq: Array = [none, mail, none, mail, leather, mail, leather, none]
	var names: Array = ["无甲", "锁子", "无甲", "锁子", "皮", "锁子", "皮", "无甲"]
	print("[probe] 图集尺寸(rig px)=%s 版本=%d（首烘后基线）" % [
			str(atlas.get("_atlas_size")), int(atlas.version())])
	print("[probe] 序列=%s  每次换装后观测 %d 帧  轮数=%d" % [
			"无甲→锁子→无甲→锁子→皮→锁子→皮→无甲", PROBE_FRAMES, _probe_rounds])
	print("[probe] swap | 轮 | 换装 | 距挂载s | call_ms | max_frame_ms | atlas_version_delta")
	var prev_ver := int(atlas.version())
	var n := 0
	for round_i in _probe_rounds:
		for i in seq.size():
			var t0 := Time.get_ticks_usec()
			ch.set_equip_skin(seq[i])
			var call_ms := (Time.get_ticks_usec() - t0) / 1000.0
			var at_s := (t0 - _t0_usec) / 1000000.0
			_probe_max_frame_ms = 0.0
			_probe_frames_left = PROBE_FRAMES
			while _probe_frames_left > 0:
				await get_tree().process_frame
			var ver := int(atlas.version())
			print("[probe] %d | %d | %s | %.2f | %.2f | %.2f | %+d" % [
					n, round_i + 1, names[i], at_s, call_ms, _probe_max_frame_ms, ver - prev_ver])
			prev_ver = ver
			n += 1
			await _settle(PROBE_GAP_S)
	print("[probe] 图集尺寸(rig px)=%s" % str(atlas.get("_atlas_size")))


# ─────────────────────────────── lineup ────────────────────────────────

## 同一姿势五档并排：无 / 轻 / 中 / 重 / 板（七槽同档，默认形态；持剑）
func _run_lineup() -> void:
	_prepare_dir("lineup")
	var chars: Array = await _spawn_row(5, func(i: int) -> Dictionary: return _all_slots(i))
	await _settle(0.3)
	for i in 5:
		var foot: Vector3 = _rig_point(chars[i], _B_FOOT_INNER)
		_add_label("%s%s" % [_TIER_NAMES[i], "" if i == 0 else "甲"], foot + Vector3(0.0, -0.45, 0.0))
	await _settle(0.3)
	await _shot("lineup_五档并排_无布皮锁板", "lineup")
	for ch in chars:
		ch.queue_free()
	await get_tree().process_frame


# ─────────────────────────────── matrix ────────────────────────────────

## 单槽 × 四档特写：一格一张，以该槽骨骼锚点为画面中心的方形裁切
func _run_matrix() -> void:
	_prepare_dir("matrix")
	var ch: Node = _spawn(0.0, 7.0)
	ch.set_anim("idle", 0)
	ch.set_shield_visible(false)
	ch.set_weapon_type(0)
	_hd.set_cam_x(0.0)
	_hd.set_cam_zoom(ZOOM_CLOSE)
	await _settle(_settle_s)
	for row: Dictionary in _MATRIX_ROWS:
		var slot: String = row["slot"]
		var bone: int = int(row["bone"])
		await _put_anchor_at_y(ch, bone, 540.0)
		for col in row["cells"].size():
			var cell: Array = row["cells"][col]
			ch.set_equip_skin({slot: int(cell[0]), slot + "_kind": int(cell[1])})
			await _settle(0.35)
			await _put_anchor_at_y(ch, bone, 540.0)   # 骨位随 idle 微动，逐格对中
			var name := "%s_%s_%d%s" % [row["id"], row["label"], col + 1, _TIER_NAMES[col + 1]]
			await _shot(name, "matrix", int(row["crop"]))
	ch.queue_free()
	await get_tree().process_frame


# ─────────────────────────────── anim ────────────────────────────────

## 部件随骨骼：全套板甲在 站/走/攻击/受击 四个时刻的帧
func _run_anim() -> void:
	_prepare_dir("anim")
	var ch: Node = _spawn(0.0, 7.0)
	ch.set_shield_visible(false)
	ch.set_weapon_type(0)
	ch.set_equip_skin(_all_slots(4))
	_hd.set_cam_x(0.0)
	_hd.set_cam_zoom(4.6)
	await _settle(_settle_s)
	await _put_anchor_at_y(ch, _B_SPINE, 600.0)
	var frames := [
		["anim_1_站", "idle", 0.0],
		["anim_2_走", "walk", 0.42],
		["anim_3_攻击", "attack", 0.62],
		["anim_4_受击", "hit_front", 0.16],
	]
	var seq := 10
	for f: Array in frames:
		ch.set_anim(String(f[1]), seq)
		seq += 1
		await _settle(float(f[2]))
		await _shot(String(f[0]), "anim")
		await _settle(0.6)
	ch.queue_free()
	await get_tree().process_frame


# ─────────────────────────────── multi ────────────────────────────────

## 多角色同场交替换装：5 个角色各自在「无甲」与「全板甲」之间交替（相邻角色
## 相位相反），逐次核对每个角色的槽块容量 ≥ 当次部件数、槽块互不重叠；终态合影。
func _run_multi() -> void:
	_prepare_dir("multi")
	var chars: Array = await _spawn_row(5, func(i: int) -> Dictionary: return _all_slots(i))
	var bad := 0
	var checks := 0
	for round_i in 8:
		for i in chars.size():
			var big: bool = (i + round_i) % 2 == 0
			chars[i].set_equip_skin(_all_slots(4 if big else 0))
		await _settle(0.25)
		var bases := {}
		for i in chars.size():
			var batch: RefCounted = chars[i].get("_batch")
			var n_parts: int = (chars[i].get("_parts") as Array).size()
			var base: int = int(batch.get("_slot_stroke"))
			var body_base: int = int(batch.get("_slot_body"))
			checks += 1
			var ok := base >= 0 and body_base >= 0 \
					and _slot_capacity("stroke", base) >= n_parts \
					and _slot_capacity("body", body_base) >= n_parts
			if bases.has(base):
				ok = false   # 两个角色领到同一块
			bases[base] = true
			if not ok:
				bad += 1
				print("[multi] 第 %d 轮 角色 %d 异常：stroke=%d/%d body=%d/%d parts=%d" % [
						round_i + 1, i, base, _slot_capacity("stroke", base),
						body_base, _slot_capacity("body", body_base), n_parts])
	print("[multi] 角色数=%d 轮数=8 核对=%d 异常=%d" % [chars.size(), checks, bad])
	for i in chars.size():
		chars[i].set_equip_skin(_all_slots(i))
	await _settle(0.5)
	await _shot("multi_五角色交替换装后", "multi")
	for ch in chars:
		ch.queue_free()
	await get_tree().process_frame


# ─────────────────────────────── 摆位 ────────────────────────────────

## 一排同纵深行的角色（对称落位、持剑不持盾、站姿），skin_of(i) 给各自皮肤
func _spawn_row(count: int, skin_of: Callable) -> Array:
	_hd.set_cam_x(0.0)
	_hd.set_cam_zoom(ZOOM_LINEUP)
	var chars: Array = []
	for i in count:
		var ch: Node = _spawn((float(i) - float(count - 1) * 0.5) * LINEUP_GAP, 7.0)
		ch.set_anim("idle", 0)
		ch.set_shield_visible(false)
		ch.set_weapon_type(0)
		ch.set_equip_skin(skin_of.call(i))
		chars.append(ch)
	await _settle(_settle_s)
	# 按中间角色的髋骨定纵深行，其余同 z（同 z = 同屏高）
	await _put_anchor_at_y(chars[count / 2], _B_SPINE, LINEUP_HIP_Y)
	var z: float = float(chars[count / 2].get("last_fed_xz").y)
	for i in count:
		if i != count / 2:
			chars[i].set_world_pos((float(i) - float(count - 1) * 0.5) * LINEUP_GAP, z, false, 1.0, 0.0)
	await _settle(0.3)
	return chars


func _spawn(x: float, z: float) -> Node:
	var ch: Node = _hd.spawn_character()
	ch.set_world_pos(x, z, false, 1.0, 0.0)
	return ch


## 骨骼当前的 rig 空间位置折成世界点（与 char_rig_3d_batch._write_body 同式：
## rig y-down 折 3D 取负、沿倾角上仰平面；只读宿主已写帧的累乘结果）
func _rig_point(ch: Node, bone_id: int) -> Vector3:
	var pos: Vector3 = ch.get("_pos")
	var acc: Array = ch.get("_acc")
	if acc == null or bone_id >= acc.size():
		return Vector3(pos.x, pos.y, pos.z)
	var s: float = float(ch.S) * float(ch.get("_depth"))
	var anchor: Vector2 = ch.FOOT_ANCHOR
	var pad: float = float(ch.get("_foot_pad_rig"))
	var p: Vector2 = (acc[bone_id] as Transform2D).origin
	var x: float = pos.x + s * (p.x - anchor.x)
	var oy: float = -s * (p.y - (anchor.y + pad))
	var t := deg_to_rad(float(ch.get("_tilt_deg")))
	return Vector3(x, pos.y + oy * cos(t), pos.z - oy * sin(t))


## 把角色摆到「指定骨骼落在画面指定高度」的纵深行上。纵深 1 格沿屏幕竖向移动
## sin(倾角)×每格像素——斜率用 unproject 实测，不写死常数；宿主对摆位做渲染帧
## 插值，故每轮等插值走完再量，收敛（±2px）即返。
func _put_anchor_at_y(ch: Node, bone_id: int, target_y: float) -> void:
	for _iter in 4:
		var fed: Vector2 = ch.get("last_fed_xz")
		var w: Vector3 = _rig_point(ch, bone_id)
		var y0: float = _cam.unproject_position(w).y
		var slope: float = _cam.unproject_position(w + Vector3(0.0, 0.0, 1.0)).y - y0
		if absf(slope) < 0.001:
			return
		ch.set_world_pos(fed.x, fed.y + (target_y - y0) / slope, false, 1.0, 0.0)
		await _settle(0.25)
		if absf(target_y - _cam.unproject_position(_rig_point(ch, bone_id)).y) < 2.0:
			return


# ─────────────────────────────── 公共 ────────────────────────────────

## 七个外观槽同档的 spec（tier 0 = 无）
func _all_slots(tier: int) -> Dictionary:
	var spec := {}
	for slot: String in _SLOTS:
		spec[slot] = tier
	return spec


## 槽块容量（经桶节点的公开方法；base<0 = 未领）
func _slot_capacity(which: String, base: int) -> int:
	if base < 0:
		return -1
	var buckets: Variant = (_hd.get("char_stage") as RefCounted).get("_joint_buckets")
	if buckets == null:
		return -1
	return ((buckets as Node).get(which) as Node).slot_capacity(base)


## 关节图集节点（每 hd2d_world 一份，挂在角色桶下）
func _atlas() -> Node:
	var stage: Variant = _hd.get("char_stage")
	if stage == null:
		return null
	var buckets: Variant = stage.get("_joint_buckets")
	if buckets == null:
		return null
	return (buckets as Node).get("joint_atlas")


func _add_label(text: String, world: Vector3) -> void:
	if _cam == null:
		return
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 30)
	l.add_theme_color_override("font_color", Color(0.95, 0.93, 0.88))
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.06))
	l.add_theme_constant_override("outline_size", 8)
	_hud.add_child(l)
	var s: Vector2 = _cam.unproject_position(world)
	l.position = s - Vector2(l.get_minimum_size().x * 0.5, 0.0)


func _prepare_dir(mode: String) -> void:
	_out_dir = "res://temp/equip-items/shots/%s" % mode
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out_dir))


## 截屏落盘；crop > 0 = 取画面中心的方形裁切（特写格）
func _shot(shot_name: String, mode: String, crop: int = 0) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if crop > 0:
		var side := mini(crop, mini(img.get_width(), img.get_height()))
		var origin := Vector2i((img.get_width() - side) / 2, (img.get_height() - side) / 2)
		img = img.get_region(Rect2i(origin, Vector2i(side, side)))
	var path := "%s/%s.png" % [_out_dir, shot_name]
	var err := img.save_png(path)
	if err != OK:
		push_error("[equip_shots] 截图失败 %s (err=%d)" % [path, err])
	else:
		print("[equip_shots] %s  %dx%d" % [
				ProjectSettings.globalize_path(path), img.get_width(), img.get_height()])


## 把窗口内容区钉到目标像素：先按目标设窗，再按实测视口与窗口尺寸差
## （标题栏等装饰）补差重设（与 hd2d_shots_harness._ensure_window_px 同法；
## CLI --resolution 在本工程不生效，验收图尺寸须精确）
func _ensure_window_px(target: Vector2i) -> void:
	DisplayServer.window_set_size(target)
	await get_tree().process_frame
	await get_tree().process_frame
	var vp: Vector2i = Vector2i(get_viewport().get_visible_rect().size)
	var decor: Vector2i = Vector2i(DisplayServer.window_get_size()) - vp
	if decor != Vector2i.ZERO and decor.x < 80 and decor.y < 80:
		DisplayServer.window_set_size(target + decor)
		await get_tree().process_frame
		await get_tree().process_frame


func _settle(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
