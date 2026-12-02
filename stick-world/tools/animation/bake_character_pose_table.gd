extends SceneTree
## 角色姿态表离线烘焙器 —— 新角色系统唯一的姿态数据源（纯数值，不碰旧 rig）。
##
## 【口径】旧 .tres 只贡献三样**契约**：动画名、时长、事件时刻。
## 姿态一个都不要 —— 旧 K 帧是 SWL 旋转曲线直译到另一套 rest 骨架的产物，
## 丢 translate、丢握点、丢接地与重心，忠实搬运等于把问题搬进新系统。
##
## 新姿态全部由「行为族语义基元 + 运动学约束」离线求解：
##   locomotion  足底锁定 / 脚掌按踏面法线贴平 / 骨盆起伏 / 反相摆臂
##   idle        呼吸 / 重心微摆 / 持械差异
##   attack      预备 → 蓄力 → 挥击(Hit 对齐) → 跟随 → 收招，主手 IK 到目标
##   hit         方向性冲击 + 惯性化回弹
##   dead        倒地旋转 + 四肢跟随
##   block       举盾 IK + 微蹲
##   work        工具锚点 IK（打铁/摇晃/搅拌/建造/搬运/到达）
## 所有族共用 `_solve()`：两骨 IK 解膝/肘，支撑脚掌面严格与法线正交。
##
## 产物：modules/character/data/character_pose_table.json（禁止手改）
## 运行：
##   godot --headless --path stick-world --script res://tools/animation/bake_character_pose_table.gd
##   ... -- --check    # 只校验产物签名

const IK := preload("res://modules/stick_rig/scripts/character/character_two_bone_ik.gd")

const ANIM_DIR := "res://modules/stick_rig/animations/"
const OUT_PATH := "res://modules/character/data/character_pose_table.json"
const FPS := 30.0
const GROUND_Y := 131.0

## 关节顺序即姿态表通道顺序；渲染器按同一常量连线。
const JOINT_NAMES: Array[String] = [
	"hip", "spine_root", "lower_torso", "chest_mid", "upper_torso",
	"neck", "head",
	"upper_arm_outer", "forearm_outer", "hand_outer", "shield_hand",
	"upper_arm_inner", "forearm_inner", "hand_inner", "weapon_hand",
	"thigh_outer", "shin_outer", "foot_outer", "toe_outer",
	"thigh_inner", "shin_inner", "foot_inner", "toe_inner",
]

## 新系统不继承旧骨架 rest 的 x 偏移（脊柱链累计 +22.7px → 头偏右约 16°，
## 即创始人指出的「像图标被旋转了 20 度」）。躯干严格竖直，头在髋正上方。
const TORSO_REST := {
	"spine_root": Vector2(0.0, 0.0),
	"lower_torso": Vector2(0.0, -30.9),
	"chest_mid": Vector2(0.0, -46.15),
	"upper_torso": Vector2(0.0, -61.4),
	"neck": Vector2(0.0, -90.6),
	"head": Vector2(0.0, -78.7),
}
const SHOULDER := Vector2(0.0, -90.6)
const LEG_UPPER := Vector2(0.0, 66.0)
const LEG_LOWER := Vector2(0.0, 69.0)
const FOOT_LEN := 11.0
const HEAD_RADIUS := 19.0   ## 旧骨架 id=10 TYPE_CIRCLE length/2
const STRIDE := 88.0        ## 半幅 44；过大在双支撑帧像劈叉

var _fails: Array[String] = []


func _init() -> void:
	_run()


func _run() -> void:
	var check := false
	for a in OS.get_cmdline_user_args():
		if a == "--check":
			check = true
	var table := {"generator": "tools/animation/bake_character_pose_table.gd",
			"fps": FPS, "joints": JOINT_NAMES, "head_radius": HEAD_RADIUS,
			"ground_y": GROUND_Y,
			"source_policy": "procedural_semantic_primitives+IK; legacy .tres = contract only",
			"actions": {}}
	var names: Array[String] = []
	for f in DirAccess.get_files_at(ANIM_DIR):
		if f.ends_with(".tres") and not f.begins_with("key_"):
			names.append(f.trim_suffix(".tres"))
	names.sort()
	for n in names:
		var anim: Animation = load(ANIM_DIR + n + ".tres") as Animation
		if anim == null:
			_fails.append("契约加载失败: " + n)
			continue
		_bake_action(table, n, float(anim.length),
				anim.loop_mode != Animation.LOOP_NONE,
				anim.get_meta("anim_events", []) as Array)
	# AI 手 K 的关键姿势作为独立基元注册（可作母版，也可直接播放）
	_bake_keyed(table)
	if check:
		if not FileAccess.file_exists(OUT_PATH):
			_fails.append("缺产物: " + OUT_PATH)
		else:
			var existing: Variant = JSON.parse_string(
					FileAccess.get_file_as_string(OUT_PATH))
			if _signature(existing) != _signature(table):
				_fails.append("姿态表签名漂移")
			else:
				print("[PoseBake] OK character_pose_table.json")
	else:
		DirAccess.make_dir_recursive_absolute(
				ProjectSettings.globalize_path(OUT_PATH.get_base_dir()))
		var f := FileAccess.open(OUT_PATH, FileAccess.WRITE)
		if f == null:
			_fails.append("姿态表写入失败")
		else:
			f.store_string(JSON.stringify(table))
			f.close()
			print("[PoseBake] 生成 %s actions=%d" % [
					ProjectSettings.globalize_path(OUT_PATH),
					(table["actions"] as Dictionary).size()])
	print("[PoseBake] %s failures=%d" % ["CHECK" if check else "BAKE", _fails.size()])
	for msg in _fails:
		push_error("[PoseBake] " + msg)
	quit(0 if _fails.is_empty() else 1)


## 旧资源只读 length / loop / events，姿态全部重新生成。
func _bake_action(table: Dictionary, name: String, length: float,
		loop: bool, events: Array) -> void:
	var count: int = maxi(2, roundi(length * FPS) + 1)
	var frames: Array = []
	for i in count:
		var t: float = length * float(i) / float(count - 1)
		var u: float = float(i) / float(count - 1)
		var targets := _targets_for(name, u, t, length, events)
		frames.append(_solve(targets))
	table["actions"][name] = {
		"length": length,
		"loop": loop,
		"fps": FPS,
		"events": events,
		"source": "procedural:" + _family(name),
		"frames": frames,
	}
	for fr in frames:
		if (fr as Array).size() != JOINT_NAMES.size() * 2:
			_fails.append("%s: 姿态通道数错误" % name)
			break
		for v in fr:
			if not is_finite(float(v)):
				_fails.append("%s: 姿态含 NaN" % name)
				break


func _bake_keyed(table: Dictionary) -> void:
	const KEY_TABLE := ANIM_DIR + "key_pose_table.json"
	if not FileAccess.file_exists(KEY_TABLE):
		return
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(KEY_TABLE))
	if not (raw is Dictionary):
		return
	const KEY_ACTIONS: Array[String] = ["key_walk", "key_attack"]
	for src_name in KEY_ACTIONS:
		var src: Dictionary = (raw as Dictionary).get("actions", {}).get(src_name, {}) as Dictionary
		if src.is_empty():
			continue
		var frames: Array = []
		for fr in src.get("frames", []):
			frames.append(_solve(_targets_from_keyed(fr as Dictionary)))
		var dst_name: String = src_name.replace("key_", "v2_")
		table["actions"][dst_name] = {
			"length": float(src.get("length", 1.0)),
			"loop": bool(src.get("loop", false)),
			"fps": FPS,
			"events": src.get("events", []),
			"source": "ai_keyed_ik",
			"frames": frames,
		}


# ─────────────────────── 行为族语义基元 ───────────────────────
func _family(n: String) -> String:
	if n.begins_with("dead"):
		return "dead"
	if n.begins_with("hit_"):
		return "hit"
	if n.begins_with("block"):
		return "block"
	if n.begins_with("attack"):
		return "attack"
	if n.begins_with("walk") or n.begins_with("run"):
		return "locomotion"
	if n.begins_with("work_") or n == "build" or n == "arrive":
		return "work"
	return "idle"


## 返回统一 targets：hip / hip_rot / 四末端 / 贴地标记 / 法线 / 武器类型
func _targets_for(n: String, u: float, t: float, length: float,
		events: Array) -> Dictionary:
	match _family(n):
		"locomotion": return _gen_locomotion(n, u, length)
		"attack": return _gen_attack(n, u, t, length, events)
		"hit": return _gen_hit(n, u)
		"dead": return _gen_dead(n, u)
		"block": return _gen_block(n, u)
		"work": return _gen_work(n, u)
		_: return _gen_idle(n, u)


func _base_targets() -> Dictionary:
	return {
		"hip": Vector2(0.0, 0.0), "hip_rot": 0.0,
		"outfoot": Vector2(14.0, GROUND_Y),
		"innerfoot": Vector2(-14.0, GROUND_Y),
		"outhand": Vector2(-10.0, 6.0),
		"innerhand": Vector2(18.0, 4.0),
		"flat_outer": true, "flat_inner": true,
		"normal": Vector2(0.0, -1.0),
		"weapon": "sword",
	}


func _weapon_of(n: String) -> String:
	if "bow" in n: return "bow"
	if "spear" in n: return "spear"
	if "pickaxe" in n: return "pickaxe"
	if "staff" in n: return "staff"
	if "block" in n: return "shield"
	return "sword"


## 步态：两脚反相；支撑期足底世界锁定、脚掌按法线贴平；摆动期抬起。
## 骨盆双峰起伏，手臂与腿反相摆动，速度越快前倾越大。
func _gen_locomotion(n: String, u: float, length: float) -> Dictionary:
	var d := _base_targets()
	d["weapon"] = _weapon_of(n)
	var running := n.begins_with("run")
	var carrying := "carry" in n or "bow" in n
	var speed := 320.0 if running else (130.0 if carrying else 160.0)
	var stride := STRIDE * (1.45 if running else 1.0)
	# 一个循环内走整数个完整步（左右各一次），避免首尾不闭合
	var cycles := 2.0
	var ph := fposmod(u * cycles, 1.0)
	var ph2 := fposmod(ph + 0.5, 1.0)
	var bob := sin(u * TAU * cycles * 2.0)
	d["hip"] = Vector2(0.0, -absf(bob) * (5.0 if running else 3.0))
	d["hip_rot"] = deg_to_rad(-6.0 if running else -2.0)
	for side in [0, 1]:
		var p: float = ph if side == 0 else ph2
		var stance := p < 0.6
		var foot_x: float
		var foot_y: float
		if stance:
			# 支撑期：接触点在体下由前向后匀速滑过（相对骨盆），脚掌水平贴地
			foot_x = stride * 0.5 - stride * (p / 0.6)
		else:
			var s := (p - 0.6) / 0.4
			foot_x = -stride * 0.5 + stride * s
			# pass pose 必须明显抬脚，否则交叉瞬间两腿绞成菱形
			foot_y = GROUND_Y - sin(s * PI) * (46.0 if running else 30.0)
		var key_foot := "outfoot" if side == 0 else "innerfoot"
		var key_flat := "flat_outer" if side == 0 else "flat_inner"
		d[key_foot] = Vector2(foot_x, GROUND_Y if stance else foot_y)
		d[key_flat] = stance
	# 手臂与腿反相：手目标留在肩下方附近，不向两侧张开成大菱形
	var swing := cos(u * TAU * cycles) * (18.0 if running else 10.0)
	d["outhand"] = Vector2(-10.0 - swing, 6.0 - absf(swing) * 0.15)
	d["innerhand"] = Vector2(18.0 + swing, 4.0 - absf(swing) * 0.15)
	if carrying:
		d["outhand"] = Vector2(-30.0, -34.0)
		d["innerhand"] = Vector2(30.0, -34.0)
	return d


func _gen_idle(n: String, u: float) -> Dictionary:
	var d := _base_targets()
	d["weapon"] = _weapon_of(n)
	var breath := sin(u * TAU)
	d["hip"] = Vector2(0.0, breath * 1.6)
	d["hip_rot"] = deg_to_rad(breath * 0.8)
	d["outhand"] = Vector2(-24.0 + breath * 2.0, 14.0 - breath * 1.5)
	d["innerhand"] = Vector2(28.0 - breath * 2.0, 8.0 - breath * 1.5)
	if "bow" in n or "spear" in n:
		d["outhand"] = Vector2(-34.0, -20.0)
		d["innerhand"] = Vector2(24.0, -12.0)
	return d


## 攻击：Hit 事件时刻即挥击峰值（不硬编码 0.6），预备/蓄力/跟随/收招按
## 命中时刻归一化切段；主手 IK 到挥击目标，收招回腰侧。
func _gen_attack(n: String, u: float, t: float, length: float,
		events: Array) -> Dictionary:
	var d := _base_targets()
	d["weapon"] = _weapon_of(n)
	var hit_t := 0.5 * length
	for e in events:
		var ev: Dictionary = e as Dictionary
		if str(ev.get("name", "")) == "Hit":
			hit_t = float(ev.get("time", hit_t))
			break
	var h: float = clampf(hit_t / maxf(length, 0.0001), 0.15, 0.85)
	var is_bow := "bow" in n
	var is_throw := "throw" in n
	var is_spear := "spear" in n
	if is_bow:
		# 拉弓：持弓手前伸，拉弦手从胸前拉到耳后，Hit 时释放
		var pull: float = clampf(t / maxf(hit_t, 0.0001), 0.0, 1.0)
		d["outhand"] = Vector2(42.0, -18.0)
		d["innerhand"] = Vector2(lerpf(6.0, -34.0, pull), lerpf(-4.0, -26.0, pull))
		if t > hit_t:
			var rel: float = clampf((t - hit_t) / maxf(length - hit_t, 0.0001), 0.0, 1.0)
			d["innerhand"] = Vector2(lerpf(-34.0, 18.0, rel), -26.0 + rel * 22.0)
		d["hip_rot"] = deg_to_rad(-3.0)
		return d
	# 近战五段：预备 → 蓄力 → 挥击(Hit) → 跟随 → 收招
	var prep_end := h * 0.45
	var wind_end := h * 0.85
	var follow_end := h + (1.0 - h) * 0.45
	var p0 := Vector2(-40.0, -6.0)
	var p1 := Vector2(-48.0, -38.0)
	var p2 := Vector2(48.0, 4.0 if is_spear else -14.0)
	var p3 := Vector2(54.0, 18.0)
	var p4 := p0   # 收招回到预备姿势：单次动作首尾闭合，避免切回 idle 时跳变
	var hand: Vector2
	var rot: float
	if t < prep_end:
		hand = p0.lerp(p1, _ease(t / maxf(prep_end, 0.0001)))
		rot = -6.0
	elif t < wind_end:
		hand = p1
		rot = -10.0
	elif t < hit_t:
		# 挥击段加速：三次曲线，命中瞬间速度最大
		var s := (t - wind_end) / maxf(hit_t - wind_end, 0.0001)
		hand = p1.lerp(p2, s * s * s)
		rot = lerpf(-10.0, 9.0, s * s)
	elif t < follow_end:
		hand = p2.lerp(p3, _ease((t - hit_t) / maxf(follow_end - hit_t, 0.0001)))
		rot = 9.0
	else:
		hand = p3.lerp(p4, _ease((t - follow_end) / maxf(length - follow_end, 0.0001)))
		rot = lerpf(9.0, -6.0, (t - follow_end) / maxf(length - follow_end, 0.0001))
	if is_throw:
		p3 = Vector2(62.0, -30.0)
	d["innerhand"] = hand
	d["outhand"] = Vector2(-22.0 + hand.x * 0.12, 12.0)
	d["hip_rot"] = deg_to_rad(rot)
	d["outfoot"] = Vector2(20.0 + absf(rot) * 0.4, GROUND_Y)
	d["innerfoot"] = Vector2(-20.0 - absf(rot) * 0.4, GROUND_Y)
	return d


## 受击：冲击方向决定后仰/前倾，先快冲后惯性化回弹（五次多项式衰减）。
func _gen_hit(n: String, u: float) -> Dictionary:
	var d := _base_targets()
	var back_ward := "back" in n or "head_back" in n
	var sign_dir := -1.0 if back_ward else 1.0
	var impulse: float = (1.0 - u) * (1.0 - u) * (1.0 - u)
	var shock := sin(u * TAU * 1.5) * (1.0 - u)
	d["hip"] = Vector2(sign_dir * 6.0 * impulse, 3.0 * impulse)
	d["hip_rot"] = deg_to_rad(sign_dir * 16.0 * impulse + 4.0 * shock)
	d["outhand"] = Vector2(-24.0 - sign_dir * 26.0 * impulse, 14.0 - 18.0 * impulse)
	d["innerhand"] = Vector2(28.0 - sign_dir * 22.0 * impulse, 8.0 - 16.0 * impulse)
	d["outfoot"] = Vector2(20.0 + sign_dir * 8.0 * impulse, GROUND_Y)
	d["innerfoot"] = Vector2(-20.0 - sign_dir * 8.0 * impulse, GROUND_Y)
	return d


## 倒地：躯干转到 ~78°，四肢跟随，最后定格；脚离地不再贴平。
func _gen_dead(n: String, u: float) -> Dictionary:
	var d := _base_targets()
	var s: float = clampf(u / 0.75, 0.0, 1.0)
	var fall: float = s * s * (3.0 - 2.0 * s)
	var back := "headshot" in n or "back" in n
	var dir := -1.0 if back else 1.0
	d["hip"] = Vector2(dir * 18.0 * fall, 74.0 * fall)
	d["hip_rot"] = deg_to_rad(dir * 78.0 * fall)
	d["flat_outer"] = false
	d["flat_inner"] = false
	d["outfoot"] = Vector2(20.0 + dir * 34.0 * fall, GROUND_Y - 46.0 * fall)
	d["innerfoot"] = Vector2(-20.0 + dir * 30.0 * fall, GROUND_Y - 58.0 * fall)
	d["outhand"] = Vector2(-24.0 + dir * 40.0 * fall, 14.0 - 30.0 * fall)
	d["innerhand"] = Vector2(28.0 + dir * 36.0 * fall, 8.0 - 44.0 * fall)
	return d


func _gen_block(n: String, u: float) -> Dictionary:
	var d := _base_targets()
	d["weapon"] = "shield"
	var brace := sin(u * TAU) * 2.0
	d["hip"] = Vector2(0.0, 5.0 + brace * 0.5)
	d["hip_rot"] = deg_to_rad(-4.0)
	d["outhand"] = Vector2(34.0, -28.0 + brace)
	d["innerhand"] = Vector2(20.0, 6.0)
	d["outfoot"] = Vector2(24.0, GROUND_Y)
	d["innerfoot"] = Vector2(-24.0, GROUND_Y)
	return d


## 工作动作：工具锚点 IK。打铁=上下敲，摇晃=左右高频，搅拌=圆周，
## 建造=敲，搬运=双手托举，到达=收步。AI 只需给语义，不写曲线。
func _gen_work(n: String, u: float) -> Dictionary:
	var d := _base_targets()
	var cadence := 2.0
	var phase := fposmod(u * cadence, 1.0)
	var hand := Vector2(30.0, -6.0)
	if "hammer" in n or "build" in n:
		hand = Vector2(34.0, lerpf(-46.0, 6.0, _ease(minf(phase * 2.0, 1.0))))
		if phase > 0.5:
			hand.y = lerpf(6.0, -46.0, _ease((phase - 0.5) * 2.0))
	elif "shake" in n:
		hand = Vector2(30.0 + sin(phase * TAU * 3.0) * 16.0, -24.0)
	elif "stir" in n:
		var a := phase * TAU
		hand = Vector2(30.0 + cos(a) * 12.0, 12.0 + sin(a) * 10.0)
	elif "carry" in n:
		hand = Vector2(30.0, -36.0)
		d["outhand"] = Vector2(-30.0, -36.0)
	elif n == "arrive":
		hand = Vector2(lerpf(40.0, 24.0, _ease(u)), 8.0)
	d["innerhand"] = hand
	d["hip_rot"] = deg_to_rad(-3.0 if "stir" in n else 2.0)
	d["outfoot"] = Vector2(20.0, GROUND_Y)
	d["innerfoot"] = Vector2(-20.0, GROUND_Y)
	return d


func _targets_from_keyed(fr: Dictionary) -> Dictionary:
	var d := _base_targets()
	d["hip"] = Vector2(0.0, float(fr.get("hip_y", 0.0)))
	d["hip_rot"] = float(fr.get("hip_rot", 0.0))
	d["outfoot"] = _v2(fr, "outfoot")
	d["innerfoot"] = _v2(fr, "innerfoot")
	d["outhand"] = _v2(fr, "outhand")
	d["innerhand"] = _v2(fr, "innerhand")
	var flat: Dictionary = fr.get("foot_flat", {}) as Dictionary
	d["flat_outer"] = bool(flat.get("outer", true))
	d["flat_inner"] = bool(flat.get("inner", true))
	return d


# ─────────────────────── 统一运动学求解 ───────────────────────
## 两骨 IK 解膝/肘；支撑脚掌面严格与踏面法线正交（脚掌贴平地面）。
func _solve(t: Dictionary) -> Array:
	var hip: Vector2 = t["hip"]
	var hip_rot: float = float(t["hip_rot"])
	var normal: Vector2 = (t["normal"] if t.has("normal") else Vector2(0.0, -1.0)) as Vector2
	var tangent := Vector2(-normal.y, normal.x).normalized()
	var j: Dictionary = {}
	j["hip"] = hip
	j["spine_root"] = hip
	for key in TORSO_REST:
		j[key] = hip + (TORSO_REST[key] as Vector2).rotated(hip_rot)
	var shoulder: Vector2 = hip + SHOULDER.rotated(hip_rot)
	j["upper_arm_outer"] = shoulder
	j["upper_arm_inner"] = shoulder
	for side in ["outer", "inner"]:
		var ankle: Vector2 = t["outfoot"] if side == "outer" else t["innerfoot"]
		var wrist: Vector2 = t["outhand"] if side == "outer" else t["innerhand"]
		# 腿：两骨 IK 定膝。第三方 IK 的 bend 是「相对髋→踝方向」的
		# 旋转偏移，脚一前一后时膝会跟着翻转，两腿绞成菱形。2D 侧视里
		# 膝必须永远朝行进方向弯，故把弯曲方向改成绝对世界向量；余弦定理
		# 与距离钳制仍走 IK.cos_from_sides / 成熟口径，不是另造公式。
		# 抬脚收膝：支撑腿近直（画风），摆动腿按离地高度放大膝弯，
		# 否则整段步态只是两根棍子开合，看不出「迈步」。
		var lift: float = clampf((GROUND_Y - ankle.y) / 30.0, 0.0, 1.0)
		var bend_scale: float = lerpf(0.25, 0.78, lift)
		var knee: Vector2 = _knee_absolute(hip, ankle,
				LEG_UPPER.length(), LEG_LOWER.length(), bend_scale)
		# 臂：肘同样用绝对弯曲方向微弯，避免相对 perp 随挥手翻转成三角。
		var sw: Vector2 = wrist - shoulder
		var arm_dir: Vector2 = sw.normalized() if sw.length_squared() > 0.001 \
				else Vector2.DOWN
		var arm_bend: Vector2 = Vector2(-1.0, 0.0)
		var perp: Vector2 = arm_bend - arm_dir * arm_bend.dot(arm_dir)
		if perp.length_squared() < 0.0001:
			perp = Vector2(0.0, -1.0)
		perp = perp.normalized() * 8.0
		j["thigh_" + side] = hip
		j["shin_" + side] = knee
		j["foot_" + side] = ankle
		# 贴地是运动学状态（踝高），不是动画标记：只要脚踝仍在踏面上，
		# 脚掌面就必须水平，避免离地首帧出现「脚掌突然折断」的倾斜。
		var flat: bool = bool(t["flat_outer"] if side == "outer" else t["flat_inner"]) \
				or ankle.y >= GROUND_Y - 1.0
		# 脚掌面：落地时沿踏面切向水平伸出；腾空时沿小腿方向自然背屈
		j["toe_" + side] = ankle + (tangent * FOOT_LEN if flat \
				else (ankle - j["shin_" + side]).normalized() * FOOT_LEN)
		j["forearm_" + side] = shoulder + sw * 0.5 + perp
		j["hand_" + side] = wrist
	j["shield_hand"] = t["outhand"]
	j["weapon_hand"] = t["innerhand"]
	var out: Array = []
	for jn in JOINT_NAMES:
		var p: Vector2 = j.get(jn, Vector2.ZERO)
		out.append(snappedf(p.x, 0.1))
		out.append(snappedf(p.y, 0.1))
	return out


## 绝对弯曲方向的两骨 IK：余弦定理沿用 CharacterTwoBoneIK.cos_from_sides，
## 但「哪一侧弯」由固定的行进方向决定，而非相对髋→踝向量。
## 这样左右脚交替前后时膝不会翻转，两腿不会绞成菱形。
static func _knee_absolute(hip: Vector2, ankle: Vector2,
		len_a: float, len_b: float, bend_scale: float) -> Vector2:
	var raw: Vector2 = ankle - hip
	var dist: float = raw.length()
	if dist < 0.001:
		return hip + Vector2(0.0, len_a)
	var dir: Vector2 = raw / dist
	var d: float = clampf(dist, absf(len_a - len_b) + 0.001,
			len_a + len_b - 0.001)
	var along: float = len_a * clampf(
			IK.cos_from_sides(len_a, d, len_b), -1.0, 1.0)
	var h: float = sqrt(maxf(len_a * len_a - along * along, 0.0))
	var bend: Vector2 = Vector2(1.0, 0.0)
	var perp: Vector2 = bend - dir * bend.dot(dir)
	if perp.length_squared() < 0.0001:
		perp = Vector2(0.0, -1.0)
	# 火柴人侧视：支撑腿近直、摆动腿收膝。bend_scale 由脚离地高度驱动，
	# h 全量会把两腿撑成菱形框；0 则退化成两根棍子开合。
	return hip + dir * along + perp.normalized() * (h * bend_scale)


static func _ease(u: float) -> float:
	var x := clampf(u, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


static func _v2(d: Dictionary, key: String) -> Vector2:
	var a: Array = d.get(key, [0.0, 0.0]) as Array
	return Vector2(float(a[0]), float(a[1]))


static func _signature(t: Variant) -> String:
	if not (t is Dictionary):
		return ""
	var d: Dictionary = t as Dictionary
	var parts := PackedStringArray()
	parts.append(str(d.get("joints", [])))
	parts.append(str(d.get("source_policy", "")))
	var actions: Dictionary = d.get("actions", {}) as Dictionary
	var names: Array = actions.keys()
	names.sort()
	for n in names:
		var a: Dictionary = actions[n] as Dictionary
		parts.append("%s:%.4f:%d:%s" % [str(n), float(a.get("length", 0.0)),
				(a.get("frames", []) as Array).size(), str(a.get("source", ""))])
	return "|".join(parts)
