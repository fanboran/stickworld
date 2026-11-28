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
##   weapons 五类武器专属外观：剑/矛/弓/镐/杖/斧/锤/戟/弩/投石索 十人并排，
##           一张站姿整身图 + 一张攻击帧整身图；外加逐类单个角色的手部原尺寸
##           裁切 4× 最近邻放大（站姿 hand_* + 命中帧 atk_hand_* 两套）——
##           原尺寸判剪影：新武器要与各自占位（镐/矛/弓）可分、彼此也可分。
##
## 运行（带显示；headless 渲染不出画面；经 tools/dev/shot.sh 起在不可见桌面上）：
##   bash tools/dev/shot.sh res://tests/dev/equip_matrix_shots.tscn -- --mode=all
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
## 动画名真相源（武器类型 → 站姿/攻击动画；weapons 模式按类型取真名）
const _ANIMS := preload("res://modules/stick_rig/api.gd").ANIMS_SCRIPT
## 骨骼下标（= char_rig_3d._acc 的下标序：骨架建树后的 Bone2D 先序，**不是**
## stickman_skeleton.BONE_NAME_TO_ID 的 SWL id——两者的数完全对不上，按 id 取会
## 把「脚」对到「上躯干」。先序来自 SKELETON_DATA 的建骨顺序：
## 0 hip / 1 spine_root / 2 thigh_outer / 3 shin_outer / 4 foot_outer / 5 toe_outer /
## 6 thigh_inner / 7 shin_inner / 8 foot_inner / 9 toe_inner / 10 lower_torso /
## 11 chest_mid / 12 upper_torso / 13 neck / 14 head / 15 upper_arm_inner /
## 16 forearm_inner / 17 hand_inner / 18 weapon_hand / 19 upper_arm_outer /
## 20 forearm_outer / 21 hand_outer / 22 shield_hand（实跑 dump 校正过）
const _B_SPINE := 1
const _B_UPPER_TORSO := 12
const _B_CHEST_MID := 11
const _B_HEAD := 14
const _B_FOOT_INNER := 8
## 武器骨（武器挂在这里；手部裁切以它为中心）
const _B_WEAPON_HAND := 18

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

## weapons 模式的十类武器（wt = WeaponType 枚举序；顺序照任务书的排布）
const _WEAPON_LINEUP := [
	{"id": "01", "label": "剑", "wt": 0},
	{"id": "02", "label": "矛", "wt": 1},
	{"id": "03", "label": "弓", "wt": 2},
	{"id": "04", "label": "镐", "wt": 3},
	{"id": "05", "label": "杖", "wt": 4},
	{"id": "06", "label": "斧", "wt": 7},
	{"id": "07", "label": "锤", "wt": 8},
	{"id": "08", "label": "戟", "wt": 9},
	{"id": "09", "label": "弩", "wt": 10},
	{"id": "10", "label": "投石索", "wt": 11},
]
## 十人并排的相机缩放（整身约 340px 高，10 人在 1920 宽内排开且互不遮挡）
const WEAPON_ZOOM := 3.5
## 十人并排的世界间距（约 180 屏 px；持弩的横弓臂也不压邻位）
const WEAPON_GAP := 2.15
## 十人并排时髋骨落屏高度（头顶留出矛/戟的杆尖）
const WEAPON_HIP_Y := 610.0
## 手部裁切用的相机缩放（比并排大：武器细节在原尺寸下才判得清；裁切仍是
## 原始渲染像素，不是插值放大后的像素）
const HAND_ZOOM := 8.0
## 手部裁切边长（屏 px，原尺寸）：要装下矛/戟整杆（手为握点，杆向两侧各 ~190px）
const HAND_CROP_SIDE := 560
## 手部裁切的最近邻放大倍数
const HAND_UPSCALE := 4
## 攻击帧取样时刻（s）：取各自占位动画的命中帧（挥到前伸段，武器露出身体剪影）
const WEAPON_HIT_TIMES: Dictionary = {
	0: 1.0,      # 剑：Swordwrath-Attack1 Hit
	1: 0.8667,   # 矛：Spearton-Attack1 Hit
	2: 0.5333,   # 弓：Archidon-Draw Hit（放箭）
	3: 0.6667,   # 镐：Miner-Attack1 Hit
	4: 1.0,      # 杖：Magikill-Spell1 Hit
	7: 0.6667,   # 斧：占位=镐的挥法
	8: 0.6667,   # 锤：占位=镐的挥法
	9: 0.8667,   # 戟：占位=矛的刺法
	10: 0.5333,  # 弩：占位=放箭段
	11: 0.5333,  # 投石索：占位=放箭段
}
## 攻击帧取样时刻（s；镐挥/矛刺的命中帧在 0.6~0.86s，取 0.6 = 挥到前伸段）
const WEAPON_ATTACK_T := 0.6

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
	var modes: Array = ["probe", "lineup", "matrix", "anim", "multi", "weapons"] if _mode == "all" else [_mode]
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


# ─────────────────────────────── weapons ────────────────────────────────

## 五类武器专属外观的验收工位：十类武器（含五个占位对照）并排一张站姿整身图、
## 一张攻击帧整身图，再逐类出手部原尺寸裁切 4× 最近邻放大。
## 手部裁切单独逐个角色出（不并排）：邻位会挤进裁切框、黑色杆身又会和身体颜色
## 糊在一起，单个角色 + 无标签才有干净的剪影判读。
## 主协调要看的是**原尺寸剪影**：斧/锤 vs 镐、戟 vs 矛、弩/投石索 vs 弓 两两可分。
func _run_weapons() -> void:
	_prepare_dir("weapons")
	_clear_labels()
	# 先出手部裁切、再出十人并排：并排的相机取景（3.5 缩放）会把武器深度微移的
	# 分辨余量吃掉——之后再拉近裁切，武器头会被躯干按深度判掉（实跑核实）。
	# 裁切走干净的初始取景，武器与站姿/命中帧的遮挡关系才与单个角色的实测一致。
	await _shots_hand_crops()
	var chars: Array = await _spawn_weapon_row()
	await _shot("weapons_1_站姿_十人并排", "weapons")
	for i in chars.size():
		# 第三参 swap 把状态机的动画片段换成武器专属攻击段（不存在的状态名会报
		# "not found current state"——状态名统一用 idle/attack，片段名走 swap）
		chars[i].set_anim("attack", 200 + i,
				_ANIMS.anim_for_weapon(int(_WEAPON_LINEUP[i]["wt"])))
	await _settle(WEAPON_ATTACK_T)
	await _shot("weapons_2_攻击帧_十人并排", "weapons")
	for ch in chars:
		ch.queue_free()
	await get_tree().process_frame


## 十类武器一排：类型经生产入口 set_weapon_type 落（贴图/姿态镜像与游戏内同源），
## 摆位与 _spawn_row 同法（中间角色髋骨定行、其余同 z 同屏高），脚下一行标签。
func _spawn_weapon_row() -> Array:
	_hd.set_cam_x(0.0)
	_hd.set_cam_zoom(WEAPON_ZOOM)
	var n: int = _WEAPON_LINEUP.size()
	var chars: Array = []
	for i in n:
		var wt: int = int(_WEAPON_LINEUP[i]["wt"])
		var ch: Node = _spawn((float(i) - float(n - 1) * 0.5) * WEAPON_GAP, 7.0)
		ch.set_shield_visible(false)
		ch.set_equip_skin(_all_slots(0))
		ch.set_weapon_type(wt)
		ch.set_anim("idle", 0, _ANIMS.idle_for_weapon(wt))
		chars.append(ch)
	await _settle(_settle_s)
	var mid: int = n / 2
	await _put_anchor_at_y(chars[mid], _B_SPINE, WEAPON_HIP_Y)
	var z: float = float(chars[mid].get("last_fed_xz").y)
	for i in n:
		if i != mid:
			chars[i].set_world_pos((float(i) - float(n - 1) * 0.5) * WEAPON_GAP, z, false, 1.0, 0.0)
	await _settle(0.4)
	for i in n:
		# 标签落在脚下（纵深行 +z 在屏幕上往下），不压兵器剪影
		var foot: Vector3 = _rig_point(chars[i], _B_FOOT_INNER)
		_add_label("%s %s" % [_WEAPON_LINEUP[i]["id"], _WEAPON_LINEUP[i]["label"]],
				foot + Vector3(0.0, 0.0, 0.32))
	await _settle(0.2)
	return chars


## 逐类手部裁切：单个角色站在画面中央（无邻位、无标签），以武器骨的屏幕位置为
## 中心取原尺寸方块，再整数倍最近邻放大。长柄（矛/戟）放大裁切边长，短柄只取
## 手部周围；武器类型仍经 set_weapon_type 走生产入口装配。
## 站姿与命中帧各一套：镐/斧/锤的占位动画把武器搂在身侧，单看站姿大半被
## 躯干/手臂挡住——命中帧（挥砍前伸）才看得出刃/头的剪影。
func _shots_hand_crops() -> void:
	_clear_labels()
	_hd.set_cam_x(0.0)
	_hd.set_cam_zoom(HAND_ZOOM)
	for i in _WEAPON_LINEUP.size():
		var row: Dictionary = _WEAPON_LINEUP[i]
		var wt: int = int(row["wt"])
		var ch: Node = _spawn(0.0, 7.0)
		ch.set_shield_visible(false)
		ch.set_equip_skin(_all_slots(0))
		ch.set_weapon_type(wt)
		ch.set_anim("idle", 0, _ANIMS.idle_for_weapon(wt))
		await _settle(1.4)
		await _crop_at_weapon_hand(ch, "hand_%s_%s_%dx" % [
				row["id"], row["label"], HAND_UPSCALE])
		ch.set_anim("attack", 300 + i, _ANIMS.anim_for_weapon(wt))
		await _settle(WEAPON_HIT_TIMES.get(wt, 0.7))
		await _crop_at_weapon_hand(ch, "atk_hand_%s_%s_%dx" % [
				row["id"], row["label"], HAND_UPSCALE])
		ch.queue_free()
		await get_tree().process_frame


## 以当前武器骨的屏幕位置为中心裁一张原尺寸 4× 图
func _crop_at_weapon_hand(ch: Node, shot_name: String) -> void:
	var center: Vector2 = _cam.unproject_position(_rig_point(ch, _B_WEAPON_HAND))
	await _shot_crop_around(shot_name, center, HAND_CROP_SIDE, HAND_UPSCALE)


## 以屏坐标为中心的方形裁切 + 最近邻放大（原尺寸像素判读；截图不缩放）
func _shot_crop_around(shot_name: String, center: Vector2,
		side: int, upscale: int) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var s: int = mini(side, mini(img.get_width(), img.get_height()))
	var x: int = clampi(int(center.x) - s / 2, 0, img.get_width() - s)
	var y: int = clampi(int(center.y) - s / 2, 0, img.get_height() - s)
	img = img.get_region(Rect2i(Vector2i(x, y), Vector2i(s, s)))
	img.resize(s * upscale, s * upscale, Image.INTERPOLATE_NEAREST)
	var path := "%s/%s.png" % [_out_dir, shot_name]
	var err := img.save_png(path)
	if err != OK:
		push_error("[equip_shots] 截图失败 %s (err=%d)" % [path, err])
	else:
		print("[equip_shots] %s  %dx%d" % [
				ProjectSettings.globalize_path(path), img.get_width(), img.get_height()])


## 清掉 HUD 上的旧标签（标签是屏幕空间定位，换模式后位置就失效）
func _clear_labels() -> void:
	if _hud == null:
		return
	for ch in _hud.get_children():
		ch.queue_free()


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
